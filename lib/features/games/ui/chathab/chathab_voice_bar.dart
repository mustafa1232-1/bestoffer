import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/chathab_api.dart';
import '../../data/games_api.dart';
import '../../state/team_code_voice_controller.dart';
import 'chathab_cards.dart';

/// Voice between the players of one table (domino_voice_bar.dart). Nothing
/// is asked for, and nothing connects, before the first tap; the microphone
/// starts closed.
typedef ChathabMotionSender = Future<void> Function(Map<String, dynamic> data);

class ChathabVoiceBar extends ConsumerStatefulWidget {
  const ChathabVoiceBar({
    required this.roomId,
    this.onSpeakers,
    this.onMotion,
    this.onMotionSender,
    super.key,
  });

  final int roomId;

  /// Who is talking now, by user id, to light up their chairs.
  final ValueChanged<Set<int>>? onSpeakers;
  final void Function(int userId, Map<String, dynamic> data)? onMotion;
  final ValueChanged<ChathabMotionSender?>? onMotionSender;

  @override
  ConsumerState<ChathabVoiceBar> createState() => _ChathabVoiceBarState();
}

class _ChathabVoiceBarState extends ConsumerState<ChathabVoiceBar> {
  final _voice = TeamCodeVoiceController();
  Set<int> _speakers = const {};
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _voice.onTransientData = widget.onMotion;
    _voice.addListener(_changed);
  }

  @override
  void dispose() {
    widget.onMotionSender?.call(null);
    _voice
      ..removeListener(_changed)
      ..dispose();
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    final speakers = _voice.isConnected
        ? _voice.activeSpeakerUserIds
        : const <int>{};
    if (speakers.length != _speakers.length ||
        !speakers.containsAll(_speakers)) {
      _speakers = speakers;
      widget.onSpeakers?.call(speakers);
    }
    widget.onMotionSender?.call(
      _voice.isConnected ? _voice.sendTransientData : null,
    );
    setState(() {});
  }

  Future<Map<String, dynamic>> _access(ChathabApi api) async {
    try {
      return {
        ...await api.voice(widget.roomId),
        'enabled': true,
        'permissions': {'canPublish': true},
      };
    } on DioException catch (error) {
      // A refusal is final; only a lost connection is tried again.
      if (error.response == null) rethrow;
      return {'enabled': false, 'reason': chathabErrorText(error)};
    }
  }

  Future<void> _tap() async {
    if (_busy) return;
    _busy = true;
    try {
      if (!_voice.isConnected) {
        final api = ref.read(chathabApiProvider);
        await _voice.connect(
          ref.read(gamesApiProvider),
          widget.roomId,
          force: true,
          startMuted: true,
          accessProvider: () => _access(api),
        );
        if (!mounted || !_voice.isConnected) return;
      }
      // After a refused permission the wish is still on: ask again.
      if (_voice.microphoneRequested && !_voice.microphoneEnabled) {
        await _voice.toggleMicrophone();
      }
      await _voice.toggleMicrophone();
    } finally {
      _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = _voice.state;
    final waiting =
        state == TeamCodeVoiceState.connecting ||
        state == TeamCodeVoiceState.reconnecting ||
        state == TeamCodeVoiceState.requestingPermission;
    final on = _voice.isConnected && _voice.microphoneEnabled;
    final text = switch (state) {
      TeamCodeVoiceState.idle => 'احچي ويا اللي على الطاولة',
      TeamCodeVoiceState.connected =>
        on ? 'المايك مفتوح 🎙️' : 'تسمعهم، والمايك مغلق',
      TeamCodeVoiceState.disabled =>
        (_voice.error ?? '').isEmpty ? 'الصوت غير متاح الآن.' : _voice.error!,
      TeamCodeVoiceState.error =>
        _voice.error == 'MICROPHONE_PERMISSION_DENIED'
            ? 'لم تسمح للتطبيق باستخدام المايك.'
            : 'تعذر اتصال الصوت',
      _ => 'جاري ربط الصوت…',
    };
    return Material(
      color: chathabRoast,
      child: IconTheme.merge(
        data: const IconThemeData(color: chathabCream),
        child: Row(
          children: [
            IconButton(
              key: const ValueKey('chathab-voice'),
              tooltip: on ? 'إغلاق المايك' : 'فتح المايك',
              color: on ? Colors.greenAccent : chathabCream,
              onPressed: waiting ? null : () => unawaited(_tap()),
              icon: Icon(on ? Icons.mic_rounded : Icons.mic_off_rounded),
            ),
            Expanded(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: chathabCream),
              ),
            ),
            if (_voice.needsAudioStart)
              IconButton(
                tooltip: 'شغّل الصوت',
                onPressed: () => unawaited(_voice.startAudio()),
                icon: const Icon(Icons.play_circle_outline_rounded),
              ),
            if (_voice.isConnected || waiting)
              IconButton(
                key: const ValueKey('chathab-voice-off'),
                tooltip: 'مغادرة المحادثة الصوتية',
                onPressed: () => unawaited(_voice.disconnect()),
                icon: const Icon(Icons.call_end_rounded),
              ),
          ],
        ),
      ),
    );
  }
}
