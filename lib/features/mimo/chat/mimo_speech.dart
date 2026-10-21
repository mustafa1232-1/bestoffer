import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// Mimo's ears and mouth, using the speech services exposed by the device or
/// browser. Depending on the operating system, recognition may use a network.
abstract class MimoSpeech {
  /// Starts listening; [onText] gets the live transcript, `isFinal` once the
  /// user stops talking. Returns false if the mic/recognizer is unavailable.
  Future<bool> listen({
    required String lang,
    required void Function(String text, bool isFinal) onText,
    void Function(String message)? onError,
    VoidCallback? onDone,
  });

  Future<void> stopListening();

  /// Reads [text] aloud (stops anything already being read).
  Future<void> speak(
    String text, {
    required String lang,
    VoidCallback? onStart,
  });

  Future<void> stopSpeaking();
}

final mimoSpeechProvider = Provider<MimoSpeech>((ref) {
  final speech = DeviceMimoSpeech();
  ref.onDispose(speech.dispose);
  return speech;
});

/// Whether Mimo reads his replies aloud (toggled from the chat header).
final mimoSpeakRepliesProvider = StateProvider<bool>((ref) => false);

class MimoVoiceTimingSample {
  const MimoVoiceTimingSample({
    required this.lang,
    required this.finalToRequestMs,
    required this.requestToReplyMs,
    required this.replyToSubmitMs,
    required this.submitToTtsStartMs,
    required this.finalToTtsStartMs,
  });

  final String lang;
  final int finalToRequestMs;
  final int requestToReplyMs;
  final int replyToSubmitMs;
  final int submitToTtsStartMs;
  final int finalToTtsStartMs;
}

/// Callback timing only: it deliberately stores no audio and no transcript.
class MimoVoiceMetrics {
  Stopwatch? _clock;
  String _lang = 'ar';
  int? _sttFinalMs;
  int? _requestMs;
  int? _replyMs;
  int? _submitMs;
  final List<MimoVoiceTimingSample> _samples = [];

  List<MimoVoiceTimingSample> get samples => List.unmodifiable(_samples);

  void markSttFinal(String lang) {
    _clock = Stopwatch()..start();
    _lang = lang;
    _sttFinalMs = 0;
    _requestMs = null;
    _replyMs = null;
    _submitMs = null;
  }

  void markRequestStarted() => _requestMs ??= _clock?.elapsedMilliseconds;
  void markReplyCompleted() => _replyMs ??= _clock?.elapsedMilliseconds;
  void markTtsSubmitted() => _submitMs ??= _clock?.elapsedMilliseconds;

  void markTtsStarted() {
    final clock = _clock;
    final finalMs = _sttFinalMs;
    final requestMs = _requestMs;
    final replyMs = _replyMs;
    final submitMs = _submitMs;
    if (clock == null ||
        finalMs == null ||
        requestMs == null ||
        replyMs == null ||
        submitMs == null) {
      return;
    }
    final started = clock.elapsedMilliseconds;
    final sample = MimoVoiceTimingSample(
      lang: _lang,
      finalToRequestMs: requestMs - finalMs,
      requestToReplyMs: replyMs - requestMs,
      replyToSubmitMs: submitMs - replyMs,
      submitToTtsStartMs: started - submitMs,
      finalToTtsStartMs: started - finalMs,
    );
    _samples.add(sample);
    if (_samples.length > 100) _samples.removeAt(0);
    debugPrint(
      '[mimo-voice] callback-latency final_to_tts_start_ms=${sample.finalToTtsStartMs} lang=${sample.lang}',
    );
    _clock = null;
  }

  void cancel() => _clock = null;
}

final mimoVoiceMetricsProvider = Provider<MimoVoiceMetrics>(
  (ref) => MimoVoiceMetrics(),
);

class DeviceMimoSpeech implements MimoSpeech {
  final SpeechToText _stt = SpeechToText();
  FlutterTts? _tts;
  bool _sttReady = false;
  void Function(String message)? _activeError;
  VoidCallback? _activeDone;

  Future<FlutterTts> _ensureTts() async {
    final existing = _tts;
    if (existing != null) return existing;
    final tts = FlutterTts();
    await tts.awaitSpeakCompletion(false);
    _tts = tts;
    return tts;
  }

  @override
  Future<bool> listen({
    required String lang,
    required void Function(String text, bool isFinal) onText,
    void Function(String message)? onError,
    VoidCallback? onDone,
  }) async {
    try {
      _activeError = onError;
      _activeDone = onDone;
      if (!_sttReady) {
        _sttReady = await _stt.initialize(
          onError: (error) {
            final message = error.permanent
                ? 'تعذر تشغيل التعرف الصوتي. تحقق من إذن الميكروفون وخدمة الكلام.'
                : 'توقف التعرف الصوتي. جرّب مرة ثانية أو اكتب رسالتك.';
            _activeError?.call(message);
          },
          onStatus: (status) {
            if (status == 'done' || status == 'notListening') {
              _activeDone?.call();
            }
          },
        );
      }
      if (!_sttReady) return false;
      final localeId = await _pickLocale(lang);
      await _stt.listen(
        listenOptions: SpeechListenOptions(
          localeId: localeId,
          listenFor: const Duration(seconds: 30),
          pauseFor: const Duration(milliseconds: 1500),
          partialResults: true,
          cancelOnError: true,
          listenMode: ListenMode.dictation,
        ),
        onResult: (r) => onText(r.recognizedWords, r.finalResult),
      );
      return true;
    } catch (e) {
      debugPrint('[mimo-speech] listen failed: $e');
      return false;
    }
  }

  /// Iraqi Arabic when the phone has it, otherwise any Arabic.
  Future<String?> _pickLocale(String lang) async {
    final locales = await _stt.locales();
    final ids = locales.map((l) => l.localeId.replaceAll('-', '_')).toList();
    final wanted = lang == 'en'
        ? const ['en_US', 'en_GB']
        : const ['ar_IQ', 'ar_SA', 'ar_EG', 'ar_AE', 'ar_JO'];
    for (final w in wanted) {
      final i = ids.indexWhere((id) => id.toLowerCase() == w.toLowerCase());
      if (i >= 0) return locales[i].localeId;
    }
    final prefix = lang == 'en' ? 'en' : 'ar';
    final i = ids.indexWhere((id) => id.toLowerCase().startsWith(prefix));
    return i >= 0 ? locales[i].localeId : null;
  }

  @override
  Future<void> stopListening() async {
    try {
      await _stt.stop();
    } catch (_) {}
    _activeDone = null;
    _activeError = null;
  }

  @override
  Future<void> speak(
    String text, {
    required String lang,
    VoidCallback? onStart,
  }) async {
    final clean = mimoSpeakableText(text);
    if (clean.isEmpty) return;
    try {
      final tts = await _ensureTts();
      await tts.stop();
      final langs = (await tts.getLanguages as List?)?.cast<Object?>() ?? [];
      final codes = langs.map((e) => '$e').toList();
      final wanted = lang == 'en'
          ? const ['en-US', 'en-GB']
          : const ['ar-IQ', 'ar-SA', 'ar'];
      final pick = wanted.firstWhere(
        (w) => codes.any((c) => c.toLowerCase() == w.toLowerCase()),
        orElse: () => lang == 'en' ? 'en-US' : 'ar',
      );
      await tts.setLanguage(pick);
      tts.setStartHandler(() => onStart?.call());
      // Keep Mimo warm without the sharp/cartoon pitch that made longer
      // answers tiring to hear.
      await tts.setPitch(1.05);
      await tts.setSpeechRate(0.48);
      await tts.speak(clean);
    } catch (e) {
      debugPrint('[mimo-speech] speak failed: $e');
    }
  }

  @override
  Future<void> stopSpeaking() async {
    try {
      await _tts?.stop();
    } catch (_) {}
  }

  void dispose() {
    stopListening();
    stopSpeaking();
  }
}

/// Text that sounds right when read aloud: no emoji, links or markdown.
String mimoSpeakableText(String text) => text
    .replaceAll(RegExp(r'https?://\S+'), '')
    .replaceAll(RegExp(r'[*_`#>\[\]]'), '')
    .replaceAllMapped(
      RegExp(
        r'(\d{1,3}(?:[٬,]\d{3})+|\d+)\s*(?:د\.?\s*ع|IQD)',
        caseSensitive: false,
      ),
      (match) =>
          '${match.group(1)!.replaceAll(RegExp(r'[٬,]'), '')} دينار عراقي',
    )
    .replaceAll(
      RegExp(
        r'[\u{1F000}-\u{1FAFF}\u{2600}-\u{27BF}\u{FE0F}\u{200D}]',
        unicode: true,
      ),
      '',
    )
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();
