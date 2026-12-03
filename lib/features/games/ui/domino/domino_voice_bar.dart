import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/domino_api.dart';
import '../../data/games_api.dart';
import '../../state/team_code_voice_controller.dart';

/// Voice between the friends of one private table, or the people of a
/// tournament table (who may talk only before the first deal and between
/// hands: [canTalk]). Nothing is asked for, and nothing connects, before the
/// first tap.
class DominoVoiceBar extends ConsumerStatefulWidget {
  const DominoVoiceBar({
    required this.roomId,
    this.canTalk = true,
    this.tournament = false,
    super.key,
  });

  final int roomId;

  /// False while tiles move at a tournament table: listening only.
  final bool canTalk;
  final bool tournament;

  @override
  ConsumerState<DominoVoiceBar> createState() => _DominoVoiceBarState();
}

class _DominoVoiceBarState extends ConsumerState<DominoVoiceBar> {
  final _voice = TeamCodeVoiceController();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _voice.addListener(_changed);
  }

  @override
  void dispose() {
    _voice
      ..removeListener(_changed)
      ..dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(DominoVoiceBar old) {
    super.didUpdateWidget(old);
    // The talk window closed: the server stops the microphone anyway; the
    // button follows so nobody thinks they are heard.
    if (old.canTalk &&
        !widget.canTalk &&
        _voice.isConnected &&
        _voice.microphoneEnabled) {
      unawaited(_voice.toggleMicrophone());
    }
  }

  Future<Map<String, dynamic>> _access(DominoApi api) async {
    try {
      return {
        ...await api.voice(widget.roomId),
        'enabled': true,
        'permissions': {'canPublish': widget.canTalk},
      };
    } on DioException catch (error) {
      // A refusal is final; only a lost connection is tried again.
      if (error.response == null) rethrow;
      return {'enabled': false, 'reason': dominoErrorText(error)};
    }
  }

  Future<void> _tap() async {
    if (_busy) return;
    _busy = true;
    try {
      if (!_voice.isConnected) {
        final api = ref.read(dominoApiProvider);
        await _voice.connect(
          ref.read(gamesApiProvider),
          widget.roomId,
          force: true,
          startMuted: true,
          accessProvider: () => _access(api),
        );
        if (!mounted || !_voice.isConnected) return;
        // Between deals only: during play the tap just joins to listen.
        if (!widget.canTalk) return;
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
      TeamCodeVoiceState.idle =>
        widget.tournament ? 'اسمع وتكلم مع الطاولة' : 'تكلم مع أصدقائك',
      TeamCodeVoiceState.connected when !widget.canTalk =>
        'تسمع بس. الكلام بين الجولات 🤫',
      TeamCodeVoiceState.connected => on ? 'مايكك مفتوح' : 'مايكك مغلق',
      TeamCodeVoiceState.disabled =>
        (_voice.error ?? '').isEmpty ? 'الصوت غير متاح الآن.' : _voice.error!,
      TeamCodeVoiceState.error =>
        _voice.error == 'MICROPHONE_PERMISSION_DENIED'
            ? 'لم تسمح باستخدام المايك.'
            : 'تعذر اتصال الصوت',
      _ => 'جارٍ ربط الصوت…',
    };
    return Material(
      color: const Color(0xFF1B120C),
      child: IconTheme.merge(
        data: const IconThemeData(color: Color(0xFFF6ECD9)),
        child: Row(
          children: [
            IconButton(
              key: const ValueKey('domino-voice'),
              tooltip: on ? 'غلق المايك' : 'فتح المايك',
              color: on ? Colors.greenAccent : const Color(0xFFF6ECD9),
              onPressed: waiting || (!widget.canTalk && _voice.isConnected)
                  ? null
                  : () => unawaited(_tap()),
              icon: Icon(on ? Icons.mic_rounded : Icons.mic_off_rounded),
            ),
            Expanded(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Color(0xFFF6ECD9)),
              ),
            ),
            if (_voice.needsAudioStart)
              IconButton(
                tooltip: 'تشغيل الصوت',
                onPressed: () => unawaited(_voice.startAudio()),
                icon: const Icon(Icons.play_circle_outline_rounded),
              ),
            if (_voice.isConnected || waiting)
              IconButton(
                key: const ValueKey('domino-voice-off'),
                tooltip: 'اخرج من الصوت',
                onPressed: () => unawaited(_voice.disconnect()),
                icon: const Icon(Icons.call_end_rounded),
              ),
          ],
        ),
      ),
    );
  }
}
