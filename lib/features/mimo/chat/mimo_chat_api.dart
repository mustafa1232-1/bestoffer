import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/files/image_picker_service.dart';
import '../../../core/files/local_image_file.dart';
import '../../../core/storage/secure_storage.dart';
import '../../auth/state/auth_controller.dart';

final mimoChatApiProvider = Provider<MimoChatApi>((ref) {
  return MimoChatApi(
    ref.read(dioClientProvider).dio,
    hasAuthenticatedSession: () => ref.read(authControllerProvider).isAuthed,
    outboxOwnerId: () => ref.read(authControllerProvider).user?.id,
  );
});

/// Picks a photo for Mimo (camera or gallery). Overridable in tests.
final mimoPhotoPickerProvider =
    Provider<Future<LocalImageFile?> Function({required bool camera})>(
      (ref) =>
          ({required bool camera}) =>
              camera ? captureImageFromCamera() : pickImageFromDevice(),
    );

/// One server-sent event from Mimo's brain.
class MimoStreamEvent {
  const MimoStreamEvent(this.event, this.data);

  /// status | delta | ui | done | error
  final String event;
  final Map<String, dynamic> data;
}

class MimoChatApi {
  MimoChatApi(
    this.dio, {
    bool Function()? hasAuthenticatedSession,
    int? Function()? outboxOwnerId,
  }) : _hasAuthenticatedSession = hasAuthenticatedSession ?? (() => true),
       _outboxOwnerId = outboxOwnerId ?? (() => null);

  static const _localTurnOutboxPrefix = 'mimo_local_turn_outbox_v1';
  static const _maxLocalTurnOutbox = 30;

  final Dio dio;
  final bool Function() _hasAuthenticatedSession;
  final int? Function() _outboxOwnerId;
  final SecureStore _secureStore = SecureStore();
  Future<void> _outboxSerial = Future<void>.value();
  bool _flushingLocalTurns = false;

  String get _localTurnOutboxKey =>
      '${_localTurnOutboxPrefix}_${_outboxOwnerId() ?? 'pending'}';

  /// 👍/👎 on an answer — Mimo learns which answers helped. Never throws.
  Future<void> feedback({
    required bool up,
    required String question,
    required String answer,
    String? refs,
    int? cacheId,
    String? reason,
  }) async {
    try {
      await dio.post(
        '/api/mimo/feedback',
        data: {
          'rating': up ? 'up' : 'down',
          'question': question,
          'answer': answer,
          'refs': ?refs,
          'cacheId': ?cacheId,
          'reason': ?reason,
        },
      );
    } catch (_) {}
  }

  /// The user confirmed one of Mimo's cart proposals. Never throws.
  Future<void> cartAdded(List<Map<String, dynamic>> items) async {
    try {
      await dio.post('/api/mimo/cart-added', data: {'items': items});
    } catch (_) {}
  }

  /// Durably queues a turn answered by Mimo's on-device brain. The queue is
  /// flushed by the next authenticated Mimo network operation. Keeping this
  /// method local-only avoids leaving a detached HTTP request alive after the
  /// chat sheet or its provider container has been disposed.
  Future<void> localTurn({
    required String question,
    required String answer,
    required String lang,
    required Map<String, dynamic> context,
    List<Map<String, dynamic>> ui = const [],
  }) async {
    final safeUi = [
      for (final item in ui)
        if (const {
          'open_section',
          'replies',
          'mood',
        }.contains('${item['type']}'))
          item,
    ];
    final payload = <String, dynamic>{
      'question': question,
      'answer': answer,
      'lang': lang,
      'context': context,
      if (safeUi.isNotEmpty) 'ui': safeUi,
    };
    try {
      await _queueLocalTurn(payload);
    } catch (_) {}
  }

  Future<void> _withOutboxLock(Future<void> Function() action) {
    final run = _outboxSerial.then((_) => action());
    _outboxSerial = run.catchError((Object _) {});
    return run;
  }

  Future<List<Map<String, dynamic>>> _readLocalTurnOutbox() async {
    final raw = await _secureStore.readString(_localTurnOutboxKey);
    if (raw == null || raw.trim().isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      return [
        for (final item in decoded)
          if (item is Map) Map<String, dynamic>.from(item),
      ];
    } catch (_) {
      return [];
    }
  }

  Future<void> _queueLocalTurn(Map<String, dynamic> payload) =>
      _withOutboxLock(() async {
        final rows = await _readLocalTurnOutbox();
        final turnId = '${_map(payload['context'])['turnId'] ?? ''}';
        if (turnId.isNotEmpty) {
          rows.removeWhere(
            (row) => '${_map(row['context'])['turnId'] ?? ''}' == turnId,
          );
        }
        rows.add(payload);
        final kept = rows.length > _maxLocalTurnOutbox
            ? rows.sublist(rows.length - _maxLocalTurnOutbox)
            : rows;
        await _secureStore.writeString(_localTurnOutboxKey, jsonEncode(kept));
      });

  Future<void> _flushLocalTurnOutbox() async {
    if (_flushingLocalTurns || !_hasAuthenticatedSession()) return;
    _flushingLocalTurns = true;
    try {
      await _withOutboxLock(() async {
        final rows = await _readLocalTurnOutbox();
        if (rows.isEmpty) return;
        var sent = 0;
        for (final row in rows) {
          try {
            await dio.post('/api/mimo/local-turn', data: row);
            sent += 1;
          } catch (_) {
            break;
          }
        }
        if (sent == 0) return;
        final remaining = rows.skip(sent).toList(growable: false);
        if (remaining.isEmpty) {
          await _secureStore.delete(_localTurnOutboxKey);
        } else {
          await _secureStore.writeString(
            _localTurnOutboxKey,
            jsonEncode(remaining),
          );
        }
      });
    } finally {
      _flushingLocalTurns = false;
    }
  }

  static Map<String, dynamic> _map(Object? value) => value is Map
      ? Map<String, dynamic>.from(value)
      : const <String, dynamic>{};

  /// Uploads a chat photo to our own server (same storage as support
  /// attachments) and returns {fileUrl, storageKey, fileName, mimeType, ...}.
  Future<Map<String, dynamic>> uploadPhoto(LocalImageFile file) async {
    final data = FormData.fromMap({'file': await file.toMultipartFile()});
    final response = await dio.post('/api/support/attachments', data: data);
    final map = Map<String, dynamic>.from(response.data as Map);
    return Map<String, dynamic>.from(map['attachment'] as Map);
  }

  /// Today's proactive suggestion, or null. Never throws.
  Future<Map<String, dynamic>?> nudge(String lang) async {
    if (!_hasAuthenticatedSession()) return null;
    unawaited(_flushLocalTurnOutbox());
    try {
      final r = await dio.get(
        '/api/mimo/nudge',
        queryParameters: {'lang': lang},
        options: Options(extra: const {'requiresAuth': true}),
      );
      final n = (r.data is Map) ? (r.data as Map)['nudge'] : null;
      return n is Map ? Map<String, dynamic>.from(n) : null;
    } catch (_) {
      return null;
    }
  }

  /// shown | tapped — so the admin dashboard knows if nudges help. Never throws.
  Future<void> proactiveEvent({
    required String nudgeId,
    required String event,
    String? kind,
  }) async {
    if (!_hasAuthenticatedSession()) return;
    try {
      await dio.post(
        '/api/mimo/proactive',
        data: {'nudgeId': nudgeId, 'event': event, 'kind': ?kind},
        options: Options(extra: const {'requiresAuth': true}),
      );
    } catch (_) {}
  }

  /// Streams Mimo's answer: what he's doing, his words as they are written,
  /// cards/buttons, then `done`.
  Stream<MimoStreamEvent> chat({
    required List<Map<String, dynamic>> messages,
    required String lang,
    Map<String, dynamic> context = const {},
    String summary = '',
    List<Map<String, dynamic>> attachments = const [],
    CancelToken? cancelToken,
  }) async* {
    unawaited(_flushLocalTurnOutbox());
    final response = await dio.post<ResponseBody>(
      '/api/mimo/chat',
      data: {
        'messages': messages,
        'lang': lang,
        'context': context,
        if (summary.isNotEmpty) 'summary': summary,
        if (attachments.isNotEmpty) 'attachments': attachments,
      },
      cancelToken: cancelToken,
      options: Options(
        responseType: ResponseType.stream,
        sendTimeout: const Duration(seconds: 20),
        receiveTimeout: const Duration(seconds: 90),
        headers: const {'Accept': 'text/event-stream'},
      ),
    );
    final body = response.data;
    if (body == null) return;

    final lines = body.stream
        .cast<List<int>>()
        .transform(utf8.decoder)
        .transform(const LineSplitter());

    var eventName = 'message';
    var data = '';
    await for (final line in lines) {
      if (line.startsWith(':')) continue; // heartbeat
      if (line.startsWith('event:')) {
        eventName = line.substring(6).trim();
        continue;
      }
      if (line.startsWith('data:')) {
        final chunk = line.substring(5).trimLeft();
        data = data.isEmpty ? chunk : '$data\n$chunk';
        continue;
      }
      if (line.isNotEmpty || data.isEmpty) continue;
      Map<String, dynamic> decoded;
      try {
        final raw = jsonDecode(data);
        decoded = raw is Map ? Map<String, dynamic>.from(raw) : {'value': raw};
      } catch (_) {
        decoded = const {};
      }
      yield MimoStreamEvent(eventName, decoded);
      eventName = 'message';
      data = '';
    }
  }
}
