import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The table's sound effects: real card and chip recordings (Kenney «Casino
/// Audio», CC0; assets/audio/chathab, converted by
/// tool/chathab/sounds_convert.html). Short and quiet, under voice chat.
enum ChathabSound {
  deal(0.9),
  play(1),
  play2(1),
  play3(1),
  play4(1),
  call(1),
  reveal(0.9),
  sip(0.8),
  out(0.8),
  win(0.9),
  turn(0.8),
  react(0.7);

  const ChathabSound(this.volume);
  final double volume;

  /// A card laid on the felt: one of four real takes, never the same twice running.
  static const cards = [play, play2, play3, play4];
}

final chathabSoundsProvider = Provider<ChathabSounds>((ref) {
  final sounds = ChathabSounds();
  ref.onDispose(sounds.dispose);
  return sounds;
});

/// Plays the effects on a small pool of players, so a slap and a clink can
/// overlap. On by default; the choice is kept on the device.
class ChathabSounds {
  ChathabSounds() : _silent = false {
    unawaited(_load());
  }

  /// For tests and previews: never touches the audio plugin.
  ChathabSounds.silent() : _silent = true;

  static const _prefKey = 'chathab.sound';
  static const _poolSize = 4;

  final bool _silent;
  final on = ValueNotifier<bool>(true);
  final _pool = <AudioPlayer>[];
  final _lastAt = <ChathabSound, DateTime>{};
  int _next = 0;
  bool _disposed = false;

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      on.value = prefs.getBool(_prefKey) ?? true;
    } catch (_) {
      // No storage: sound stays on for this session.
    }
  }

  Future<void> toggle() async {
    on.value = !on.value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefKey, on.value);
    } catch (_) {
      // Kept for this session only.
    }
  }

  void play(ChathabSound sound, {Duration delay = Duration.zero}) {
    if (_silent || _disposed || !on.value) return;
    if (delay > Duration.zero) {
      Timer(delay, () => play(sound));
      return;
    }
    // The same effect twice within a blink is one.
    final now = DateTime.now();
    final last = _lastAt[sound];
    if (last != null &&
        now.difference(last) < const Duration(milliseconds: 90)) {
      return;
    }
    _lastAt[sound] = now;
    unawaited(_start(sound));
  }

  Future<void> _start(ChathabSound sound) async {
    try {
      if (_pool.length < _poolSize) {
        _pool.add(AudioPlayer()..setReleaseMode(ReleaseMode.stop));
      }
      final player = _pool[_next++ % _pool.length];
      await player.stop();
      await player.play(
        AssetSource('audio/chathab/${sound.name}.wav'),
        volume: sound.volume,
        mode: PlayerMode.lowLatency,
      );
    } catch (_) {
      // Best effort: the game goes on without the sound.
    }
  }

  void dispose() {
    _disposed = true;
    on.dispose();
    for (final p in _pool) {
      unawaited(p.dispose().catchError((Object _) {}));
    }
    _pool.clear();
  }
}
