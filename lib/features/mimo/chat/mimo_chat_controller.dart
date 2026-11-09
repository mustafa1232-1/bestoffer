import 'dart:async';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/files/local_image_file.dart';

import '../../../core/diagnostics/build_info.dart';
import '../../../core/settings/app_settings_controller.dart';
import '../../auth/state/auth_controller.dart';
import '../../orders/state/cart_controller.dart';
import '../brain/mimo_directory.dart';
import '../brain/mimo_offline_brain.dart';
import '../mimo_character.dart';
import 'mimo_chat_api.dart';

enum MimoSender { user, mimo }

enum MimoTurnOutcome { idle, inProgress, completed, failed, cancelled }

/// A card/button block Mimo attached to his answer.
class MimoUiBlock {
  const MimoUiBlock(this.data);

  final Map<String, dynamic> data;

  String get type => '${data['type'] ?? ''}';

  List<Map<String, dynamic>> get items => [
    for (final e in (data['items'] as List? ?? const []))
      if (e is Map) Map<String, dynamic>.from(e),
  ];

  List<String> get options => [
    for (final e in (data['options'] as List? ?? const [])) '$e',
  ];

  String? get title {
    final t = '${data['title'] ?? ''}'.trim();
    return t.isEmpty ? null : t;
  }
}

class MimoChatMessage {
  const MimoChatMessage({
    required this.id,
    required this.sender,
    this.text = '',
    this.status,
    this.blocks = const [],
    this.streaming = false,
    this.refs,
    this.failed = false,
    this.feedback,
    this.cacheId,
    this.photos = const [],
  });

  final int id;
  final MimoSender sender;

  /// Raw text (Mimo's lisp is applied when rendering).
  final String text;

  /// What Mimo is doing right now ("searching grills...").
  final String? status;
  final List<MimoUiBlock> blocks;
  final bool streaming;

  /// Compact memory of the cards shown, sent back so Mimo remembers them.
  final String? refs;
  final bool failed;

  /// true = 👍, false = 👎, null = not rated.
  final bool? feedback;
  final int? cacheId;

  /// Photos the user attached (shown as thumbnails in their bubble).
  final List<Uint8List> photos;

  MimoChatMessage copyWith({
    String? text,
    String? status,
    bool clearStatus = false,
    List<MimoUiBlock>? blocks,
    bool? streaming,
    String? refs,
    bool? failed,
    bool? feedback,
    int? cacheId,
  }) {
    return MimoChatMessage(
      id: id,
      sender: sender,
      text: text ?? this.text,
      status: clearStatus ? null : (status ?? this.status),
      blocks: blocks ?? this.blocks,
      streaming: streaming ?? this.streaming,
      refs: refs ?? this.refs,
      failed: failed ?? this.failed,
      feedback: feedback ?? this.feedback,
      cacheId: cacheId ?? this.cacheId,
      photos: photos,
    );
  }
}

class MimoChatState {
  const MimoChatState({
    this.messages = const [],
    this.sending = false,
    this.mood = MimoMood.happy,
    this.summary = '',
    this.summarizedThroughId = 0,
    this.turnOutcome = MimoTurnOutcome.idle,
  });

  final List<MimoChatMessage> messages;
  final bool sending;
  final MimoMood mood;
  final MimoTurnOutcome turnOutcome;

  /// Mimo's running summary of the older part of a long conversation.
  final String summary;

  /// Messages up to this id are already inside [summary] (not re-sent).
  final int summarizedThroughId;

  MimoChatState copyWith({
    List<MimoChatMessage>? messages,
    bool? sending,
    MimoMood? mood,
    String? summary,
    int? summarizedThroughId,
    MimoTurnOutcome? turnOutcome,
  }) {
    return MimoChatState(
      messages: messages ?? this.messages,
      sending: sending ?? this.sending,
      mood: mood ?? this.mood,
      summary: summary ?? this.summary,
      summarizedThroughId: summarizedThroughId ?? this.summarizedThroughId,
      turnOutcome: turnOutcome ?? this.turnOutcome,
    );
  }
}

MimoMood mimoMoodFromName(String? name) {
  for (final m in MimoMood.values) {
    if (m.name == name) return m;
  }
  return MimoMood.happy;
}

/// The conversation with Mimo. Kept alive for the app session so reopening
/// the chat continues where the user left off.
final mimoChatControllerProvider =
    StateNotifierProvider<MimoChatController, MimoChatState>(
      (ref) => MimoChatController(ref),
    );

class MimoChatController extends StateNotifier<MimoChatState> {
  MimoChatController(this.ref) : super(const MimoChatState());

  final Ref ref;
  int _nextId = 1;
  String _conversationId = _newConversationId();

  static String _newConversationId() {
    final random = Random.secure().nextInt(0x7fffffff).toRadixString(36);
    return 'app_${DateTime.now().microsecondsSinceEpoch}_$random';
  }

  /// What the offline brain last listed (for "أعلى تقييم" follow-ups).
  MimoTopic? _topic;

  /// The user's text of the turn in flight (to rescue a failed AI reply).
  String _turnText = '';

  MimoOfflineBrain _brain() {
    final lang = ref.read(appSettingsControllerProvider).locale.languageCode;
    final name = ref.read(authControllerProvider).user?.fullName ?? '';
    return MimoOfflineBrain(
      ref.read(mimoDirectoryProvider),
      lang: lang == 'en' ? 'en' : 'ar',
      firstName: name.trim().isEmpty
          ? null
          : name.trim().split(RegExp(r'\s+')).first,
    );
  }

  /// Compact memory of the cards shown, so the AI later knows them too.
  static String _refsOf(List<Map<String, dynamic>> blocks) {
    final parts = <String>[];
    for (final b in blocks) {
      for (final e in (b['items'] as List? ?? const [])) {
        if (e is! Map) continue;
        final name = '${e['name'] ?? e['title'] ?? ''}'.replaceAll('"', "'");
        final kind = b['type'] == 'services' ? 'service' : 'store';
        parts.add('$kind#${e['id']} "$name"');
      }
    }
    return parts.take(10).join(' ');
  }

  /// Instant answer from the app's own directory (no AI, no network).
  Future<MimoOfflineReply?> _offline(String text) async {
    final directory = ref.read(mimoDirectoryProvider.notifier);
    if (ref.read(mimoDirectoryProvider).isEmpty) {
      // First launch: wait briefly for the directory instead of guessing.
      await directory.refresh().timeout(
        const Duration(seconds: 3),
        onTimeout: () {},
      );
      if (ref.read(mimoDirectoryProvider).isEmpty) return null;
    } else {
      unawaited(directory.refresh());
    }
    return _brain().answer(text, topic: _topic);
  }

  void _showOffline(
    int replyId,
    MimoOfflineReply reply, {
    String? question,
    int? turnId,
  }) {
    if (reply.topic != null) _topic = reply.topic;
    _replaceMessage(
      replyId,
      (m) => m.copyWith(
        text: reply.text,
        blocks: [for (final b in reply.blocks) MimoUiBlock(b)],
        refs: _refsOf(reply.blocks),
        streaming: false,
        clearStatus: true,
        failed: false,
      ),
    );
    state = state.copyWith(
      sending: false,
      mood: reply.mood,
      turnOutcome: MimoTurnOutcome.completed,
    );
    if (question != null && turnId != null) {
      final lang = ref.read(appSettingsControllerProvider).locale.languageCode;
      unawaited(
        ref
            .read(mimoChatApiProvider)
            .localTurn(
              question: question,
              answer: reply.text,
              lang: lang == 'en' ? 'en' : 'ar',
              context: _context(turnId: turnId),
              ui: reply.blocks,
            ),
      );
    }
  }

  CancelToken? _cancel;
  StreamSubscription<MimoStreamEvent>? _sub;

  void _replaceMessage(int id, MimoChatMessage Function(MimoChatMessage) f) {
    state = state.copyWith(
      messages: [for (final m in state.messages) m.id == id ? f(m) : m],
    );
  }

  /// A local Mimo line (no server round-trip), e.g. after adding to cart.
  void sayLocally(String text, {MimoMood mood = MimoMood.happy}) {
    state = state.copyWith(
      mood: mood,
      messages: [
        ...state.messages,
        MimoChatMessage(id: _nextId++, sender: MimoSender.mimo, text: text),
      ],
    );
  }

  void setMood(MimoMood mood) => state = state.copyWith(mood: mood);

  /// 👍/👎 — sent to the server so Mimo learns what helps.
  void rate(int messageId, {required bool up, String? reason}) {
    final index = state.messages.indexWhere((m) => m.id == messageId);
    if (index < 0) return;
    final answer = state.messages[index];
    if (answer.feedback != null) return;
    final question = state.messages
        .take(index)
        .lastWhere(
          (m) => m.sender == MimoSender.user,
          orElse: () => const MimoChatMessage(id: 0, sender: MimoSender.user),
        )
        .text;
    _replaceMessage(messageId, (m) => m.copyWith(feedback: up));
    state = state.copyWith(mood: up ? MimoMood.love : MimoMood.sad);
    ref
        .read(mimoChatApiProvider)
        .feedback(
          up: up,
          question: question,
          answer: answer.text,
          refs: answer.refs,
          cacheId: answer.cacheId,
          reason: reason,
        );
  }

  /// Tells the server the user accepted Mimo's suggestion (learning signal).
  void reportCartAdded(List<Map<String, dynamic>> items) {
    ref.read(mimoChatApiProvider).cartAdded(items);
  }

  /// Messages sent to Mimo this turn (older ones live in the summary).
  List<MimoChatMessage> _sentForTurn = const [];

  List<Map<String, dynamic>> _history() {
    final out = <Map<String, dynamic>>[];
    final sent = <MimoChatMessage>[];
    for (final m in state.messages) {
      if (m.id <= state.summarizedThroughId) continue;
      if (m.streaming || m.failed || m.text.trim().isEmpty) continue;
      sent.add(m);
      out.add({
        'role': m.sender == MimoSender.user ? 'user' : 'assistant',
        'content': m.text,
        if (m.refs != null && m.refs!.isNotEmpty) 'refs': m.refs,
      });
    }
    const max = 40;
    _sentForTurn = sent.length > max ? sent.sublist(sent.length - max) : sent;
    return out.length > max ? out.sublist(out.length - max) : out;
  }

  Map<String, dynamic> _context({required int turnId}) {
    final cart = ref.read(cartControllerProvider);
    return {
      'cart': {
        'items': cart.totalItems,
        'stores': cart.storeIds.length,
        'total': cart.total.round(),
      },
      // Helps Mimo diagnose app problems (no personal data).
      'client': {
        'platform': kIsWeb ? 'web' : defaultTargetPlatform.name,
        'appVersion': BuildInfo.compileTime.appVersion,
      },
      'conversationId': _conversationId,
      'turnId': '${_conversationId}_$turnId',
    };
  }

  Future<void> send(
    String text, {
    List<LocalImageFile> photos = const [],
  }) async {
    var clean = text.trim();
    if ((clean.isEmpty && photos.isEmpty) || state.sending) return;
    final lang0 = ref.read(appSettingsControllerProvider).locale.languageCode;
    if (clean.isEmpty) clean = lang0 == 'en' ? '📷 A photo' : '📷 صورة';
    final userMsg = MimoChatMessage(
      id: _nextId++,
      sender: MimoSender.user,
      text: clean,
      photos: [
        for (final p in photos)
          if (p.hasBytes) p.bytes!,
      ],
    );
    final reply = MimoChatMessage(
      id: _nextId++,
      sender: MimoSender.mimo,
      streaming: true,
    );
    state = state.copyWith(
      messages: [...state.messages, userMsg, reply],
      sending: true,
      mood: MimoMood.thinking,
      turnOutcome: MimoTurnOutcome.inProgress,
    );
    _turnText = clean;
    if (photos.isEmpty) {
      final offline = await _offline(clean);
      if (offline != null) {
        _showOffline(reply.id, offline, question: clean, turnId: userMsg.id);
        return;
      }
    }

    final history = _history();
    final lang = lang0;

    final attachments = <Map<String, dynamic>>[];
    if (photos.isNotEmpty) {
      _replaceMessage(
        reply.id,
        (m) => m.copyWith(
          status: lang == 'en' ? 'Uploading your photo…' : 'دا أرفع الصورة…',
        ),
      );
      try {
        for (final p in photos.take(4)) {
          attachments.add(await ref.read(mimoChatApiProvider).uploadPhoto(p));
        }
      } catch (_) {
        final failureText = lang == 'en'
            ? "I couldn't upload the photo, try again"
            : 'ما گدرت أرفع الصورة، جرب مرة ثانية';
        _replaceMessage(
          reply.id,
          (m) => m.copyWith(
            text: failureText,
            streaming: false,
            clearStatus: true,
            failed: true,
          ),
        );
        unawaited(
          ref
              .read(mimoChatApiProvider)
              .localTurn(
                question: clean,
                answer: failureText,
                lang: lang == 'en' ? 'en' : 'ar',
                context: _context(turnId: userMsg.id),
              ),
        );
        state = state.copyWith(
          sending: false,
          mood: MimoMood.sad,
          turnOutcome: MimoTurnOutcome.failed,
        );
        return;
      }
    }

    _cancel = CancelToken();
    final done = Completer<void>();
    _sub = ref
        .read(mimoChatApiProvider)
        .chat(
          messages: history,
          lang: lang == 'en' ? 'en' : 'ar',
          context: _context(turnId: userMsg.id),
          summary: state.summary,
          attachments: attachments,
          cancelToken: _cancel,
        )
        .listen(
          (e) => _onEvent(reply.id, e),
          onError: (Object error) {
            var visibleAnswer = '';
            _replaceMessage(reply.id, (m) {
              visibleAnswer = m.text.isNotEmpty
                  ? m.text
                  : (lang == 'en'
                        ? "I couldn't reach my brain, try again"
                        : 'ما گدرت أوصل لدماغي، جرب مرة ثانية');
              return m.copyWith(
                text: visibleAnswer,
                streaming: false,
                clearStatus: true,
                failed: m.text.isEmpty,
              );
            });
            unawaited(
              ref
                  .read(mimoChatApiProvider)
                  .localTurn(
                    question: clean,
                    answer: visibleAnswer,
                    lang: lang == 'en' ? 'en' : 'ar',
                    context: _context(turnId: userMsg.id),
                  ),
            );
            state = state.copyWith(
              sending: false,
              mood: MimoMood.sad,
              turnOutcome: MimoTurnOutcome.failed,
            );
            if (!done.isCompleted) done.complete();
          },
          onDone: () {
            _replaceMessage(
              reply.id,
              (m) => m.copyWith(streaming: false, clearStatus: true),
            );
            if (state.sending) {
              state = state.copyWith(
                sending: false,
                turnOutcome: MimoTurnOutcome.failed,
              );
            }
            if (!done.isCompleted) done.complete();
          },
          cancelOnError: true,
        );
    await done.future;
  }

  void _onEvent(int id, MimoStreamEvent e) {
    switch (e.event) {
      case 'status':
        _replaceMessage(id, (m) => m.copyWith(status: '${e.data['text']}'));
      case 'delta':
        _replaceMessage(
          id,
          (m) => m.copyWith(
            text: '${m.text}${e.data['text'] ?? ''}',
            clearStatus: true,
          ),
        );
        if (state.mood == MimoMood.thinking) {
          state = state.copyWith(mood: MimoMood.happy);
        }
      case 'ui':
        final block = MimoUiBlock(e.data);
        if (block.type == 'mood') {
          state = state.copyWith(mood: mimoMoodFromName('${e.data['mood']}'));
        } else {
          _replaceMessage(id, (m) => m.copyWith(blocks: [...m.blocks, block]));
        }
      case 'done':
        if (e.data['fallback'] == true) {
          // The AI is unavailable: answer from the app's own data instead.
          final rescue =
              _brain().answer(_turnText, topic: _topic) ??
              _brain().search(_turnText);
          if (rescue != null) {
            _showOffline(id, rescue, question: _turnText, turnId: id - 1);
            return;
          }
        }
        final refs = '${e.data['refs'] ?? ''}';
        final summarized = (e.data['summarized'] as num?)?.toInt() ?? 0;
        if (summarized > 0 && summarized <= _sentForTurn.length) {
          state = state.copyWith(
            summary: '${e.data['summary'] ?? state.summary}',
            summarizedThroughId: _sentForTurn[summarized - 1].id,
          );
        }
        _replaceMessage(
          id,
          (m) => m.copyWith(
            streaming: false,
            clearStatus: true,
            refs: refs,
            cacheId: (e.data['cacheId'] as num?)?.toInt(),
          ),
        );
        state = state.copyWith(
          sending: false,
          turnOutcome: MimoTurnOutcome.completed,
        );
    }
  }

  /// Stops Mimo mid-answer.
  void stop() {
    _cancel?.cancel();
    _sub?.cancel();
    state = state.copyWith(
      sending: false,
      turnOutcome: MimoTurnOutcome.cancelled,
      messages: [
        for (final m in state.messages)
          m.streaming ? m.copyWith(streaming: false, clearStatus: true) : m,
      ],
    );
  }

  void reset() {
    stop();
    _conversationId = _newConversationId();
    state = const MimoChatState();
  }

  @override
  void dispose() {
    _cancel?.cancel();
    _sub?.cancel();
    super.dispose();
  }
}
