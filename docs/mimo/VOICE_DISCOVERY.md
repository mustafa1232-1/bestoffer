# Mimo voice and Flutter discovery

Observed 2026-10-21, Phase 0. This document describes the current source; it is not a claim that physical-device voice performance has passed. Discovery made no application-source changes. Existing dirty Flutter changes were preserved.

## Current providers and data path

| Stage | Actual implementation | Evidence |
| --- | --- | --- |
| Microphone/STT | `speech_to_text` 7.5.0 using the platform recognizer. Mimo does not record an audio file or upload PCM/audio to its backend. | `pubspec.yaml:88`, `lib/features/mimo/chat/mimo_speech.dart:34`, `lib/features/mimo/chat/mimo_speech.dart:58` |
| Android STT engine | Android `SpeechRecognizer`, selected by the installed device speech service. No particular vendor is selected by Mimo. | Installed package `speech_to_text-7.5.0/android/src/main/kotlin/com/csdcorp/speech_to_text/SpeechToTextPlugin.kt:603` |
| Apple STT engine | Apple's `SFSpeechRecognizer`. | Installed package `speech_to_text-7.5.0/darwin/speech_to_text/Sources/speech_to_text/SpeechToTextPlugin.swift:373` |
| Web STT engine | Browser `SpeechRecognition` / `webkitSpeechRecognition`; support is checked by the plugin. | Installed package `speech_to_text-7.5.0/lib/speech_to_text_web.dart:37` |
| Text transport | STT partial text fills the input; final text is submitted through the same controller/API as typed text. `POST /api/mimo/chat` returns SSE `status`, `delta`, `ui`, `done`. | `lib/features/mimo/chat/mimo_chat_sheet.dart:77`, `lib/features/mimo/chat/mimo_chat_api.dart:267`, `backend/src/modules/mimo/mimo.routes.js:23` |
| TTS | `flutter_tts` 4.2.5 uses the platform's TTS engine/installed voices. No backend TTS API, cloud TTS credentials, or selected commercial voice provider exists in Mimo. | `pubspec.yaml:89`, `lib/features/mimo/chat/mimo_speech.dart:39`, `lib/features/mimo/chat/mimo_speech.dart:100` |
| Conversation persistence | Recognized text is treated as chat text. Local answers are posted to `/api/mimo/local-turn`, with secure-storage outbox on failure. No audio recording is persisted by Mimo. | `lib/features/mimo/chat/mimo_chat_api.dart:96`, `lib/features/mimo/chat/mimo_chat_controller.dart:233` |

The comments saying recognition is "on-device" are stronger than the code establishes. Mimo does not pass `onDevice: true`; the installed `SpeechListenOptions` default is false (`speech_to_text_platform_interface-2.5.0/lib/speech_to_text_platform_interface.dart:84`). Whether a particular recognition session needs the internet depends on the platform engine and language availability. There is no per-call voice API bill configured by Mimo, but this is not proof of offline operation.

The project also depends on `record` for other features (`pubspec.yaml:60`). No Mimo microphone path uses that recorder. Social calls, team games and voice messages have different audio implementations and are outside this audit.

## End of speech, partial text and errors

- `listenFor` is 30 seconds and `pauseFor` is 3 seconds; dictation mode, partial results and `cancelOnError` are enabled (`mimo_speech.dart:59`). No application-owned acoustic VAD or sound-level callback is present. The plugin documents `pauseFor` as a maximum which the platform can shorten (`speech_to_text-7.5.0/lib/speech_to_text.dart:401`), so 3 seconds is configured behavior, not measured latency.
- Locale preference is `ar_IQ`, then `ar_SA`, `ar_EG`, `ar_AE`, `ar_JO`, then any Arabic; English prefers `en_US`/`en_GB` (`mimo_speech.dart:77`). If unavailable, null is passed and the platform chooses its default. The UI is not told that the desired locale was unavailable.
- The final STT callback auto-submits nonempty text; partial text is visible/editable in the input (`mimo_chat_sheet.dart:88`). The UI sets `_listening = true` after awaiting `listen`, without a session token. A sufficiently early final/error callback or repeated taps can race with this assignment.
- STT initialization discards asynchronous errors: `initialize(onError: (_) {})` (`mimo_speech.dart:54`). There is no `onStatus`, `onSoundLevelChange`, timeout/no-speech classification, or permission-state model. If recognition terminates without a final result, the widget may remain marked as listening.
- Synchronous start failures return false and show one generic permission hint (`mimo_chat_sheet.dart:101`). This conflates denied permission, missing recognizer, unsupported browser, unavailable language and network failure.
- TTS exceptions only reach `debugPrint` (`mimo_speech.dart:120`). No user-visible unavailable-voice message exists.
- Chat text has an offline directory/rules fallback (`mimo_chat_controller.dart:199`, `mimo_chat_controller.dart:497`), but the speech recognizer itself does not have an application-managed offline fallback. The text input remains available.
- `MimoChatController._onEvent` handles status/delta/ui/done but has no explicit `error` branch although the API contract includes one (`mimo_chat_controller.dart:474`, `mimo_chat_api.dart:35`). Stream exceptions are handled separately at controller line 433.

## Streaming, cancellation and interruption

Text streams end to end. The backend incrementally extracts `respond.text` from streamed tool arguments (`backend/src/modules/mimo/mimo.agent.js:95`, `:257`), emits `delta`, and the controller appends chunks (`mimo_chat_controller.dart:478`).

Audio does not stream while the answer is generated. `_onChatChanged` waits for `sending` to transition from true to false, then reads the full final message (`mimo_chat_sheet.dart:117`). TTS's `awaitSpeakCompletion(false)` means the Dart future is not an audible-playback completion signal (`mimo_speech.dart:43`). No start/completion/progress handlers are registered, although the installed plugin exposes them (`flutter_tts-4.2.5/lib/flutter_tts.dart:572`).

The microphone stops current TTS before listening (`mimo_chat_sheet.dart:85`), so tapping the mic after a finished response gives a manual interruption path. During generation the mic is replaced with a Stop button (`mimo_chat_sheet.dart:2418`); there is no acoustic barge-in while Mimo speaks or generates. Stopping the controller flips `sending` to false (`mimo_chat_controller.dart:524`), which satisfies the same `_onChatChanged` condition used to speak a successful answer: the incomplete text can be spoken after Stop. Cancellation needs an explicit reason/state rather than using `sending == false` as proof of successful completion.

Closing the sheet stops listening and speaking (`mimo_chat_sheet.dart:146`), but a separate explicit listening/speaking session generation is absent. Voice behavior on backgrounding, interruptions from calls and audio-route changes is delegated to plugins and has no Mimo-specific lifecycle handling.

## Hints and pronunciation

- Mimo passes no store/product vocabulary hints to STT.
- Installed `speech_to_text_platform_interface` 2.5.0 declares `contextualPhrases` and forwards it over the method channel (`lib/speech_to_text_platform_interface.dart:69`, `lib/method_channel_speech_to_text.dart:135`). However, searching the installed `speech_to_text` 7.5.0 native Android/Darwin implementations found no consumption of `contextualPhrases`, `contextualStrings` or `BIASING_STRINGS`. Passing that option alone cannot be presented as verified native hint support. A capability-aware adapter/native implementation or compatible plugin version must be checked first. The web implementation also does not expose application hint wiring here.
- TTS tries `ar-IQ`, `ar-SA`, then `ar`; rate is 0.5, pitch 1.35 (`mimo_speech.dart:106`). Voice identity, quality and installed-language availability are not recorded.
- `mimoSpeakableText` removes URLs, markdown and emoji; it does not format Arabic/Indian digits or expand Iraqi dinar prices (`mimo_speech.dart:140`).
- The sheet applies `mimoLisp` before TTS, replacing every Arabic `س` with `ث` and some English `s` with `th` (`mimo_chat_sheet.dart:124`, `lib/features/mimo/mimo_voice.dart:1`). This also affects functional words and proper names. It conflicts with clear pronunciation of store/product names and may damage intelligibility. A correctness-focused voice path should preserve the actual words.

## Platform permissions and production path

The primary Android manifest declares `RECORD_AUDIO` (`android/app/src/main/AndroidManifest.xml:8`) and package visibility queries for recognition/TTS services (`:106`). The primary iOS plist declares speech-recognition and microphone usage text (`ios/Runner/Info.plist:46`). The iOS microphone description mentions social/call features, while the separate speech-recognition description explicitly names Mimo.

The alternative `apps/app_user` shell's Android manifest and iOS plist do not declare those Mimo permissions/queries. The checked-in Android production script builds the root `lib/main.dart` with flavor `user` (`scripts/build_android_production_artifacts.ps1:17`), so the omission is not evidence that the normal Android release lacks permission. If standalone `apps/app_user` or its iOS shell is released, that path needs its own permission review. Native plist changes do not configure Safari/PWA permissions; browser speech support must be measured separately on iPhone.

## Flutter interaction and navigation contracts

- Entry: `showMimoChat` opens a half-screen sheet (`mimo_chat_sheet.dart:35`), with text, up to four photos, microphone and speaker toggle.
- Controller keeps session conversation state, adds conversation/turn IDs and cart/platform context (`mimo_chat_controller.dart:147`, `:322`). Photo uploads use support attachments (`mimo_chat_api.dart:210`). STT currently sends no marker that a turn came from voice, so the backend cannot choose a shorter voice-specific response style reliably.
- Navigation is a `ValueNotifier<MimoNavRequest?>` with section/store/product/service/support-ticket targets (`lib/features/mimo/mimo_navigation.dart:7`). The chat closes before issuing navigation (`mimo_chat_sheet.dart:227`).
- `CustomerHomeSelectorScreen` receives the request (`lib/features/customer/ui/customer_home_selector_screen.dart:287`), uses existing section-access functions, and may run the guided tour. Requests can open shopping, taxi, services, pharmacy, offers, cars, real estate, jobs, cart and login; orders/community go to the user-shell tabs. Store/product goes to `MerchantProductsScreen`; service to `ServiceOfferingDetailsScreen`; support to `SupportTicketDetailsScreen`.
- Mimo product/bundle cards add through the normal cart controller after user tap, and products with variants open the real product UI (`mimo_chat_sheet.dart:232`). No Mimo voice route directly creates an order or performs payment.

## Existing tests and what they prove

`test/mimo/mimo_media_voice_test.dart` uses a fake MimoSpeech and fake API. It checks photo upload contract, partial transcript input, final auto-send, speaker-on whole-response call, generic unavailable-mic hint, and markdown/emoji cleaning (lines 184, 208, 228, 245, 253). It does **not** use a microphone, the real STT/TTS plugins, Iraqi audio, runtime permissions, browser engines or actual playback timestamps.

Related suites cover streamed text/cards/cart, offline directory/rules, tours and overlay: `mimo_chat_test.dart`, `mimo_chat_cards_test.dart`, `mimo_offline_chat_test.dart`, `mimo_offline_brain_test.dart`, `mimo_guided_tour_test.dart`, `mimo_overlay_test.dart`, `mimo_proactive_test.dart`. Parent workflow owns baseline execution to avoid concurrent Flutter build locks; this discovery document records no test pass claim.

Useful baseline/check commands:

```powershell
flutter test test/mimo/mimo_media_voice_test.dart
flutter test test/mimo
flutter analyze lib/features/mimo test/mimo
```

## Proposed VOICE_METRICS evidence model

These are requirements for the later metrics artifact, not fabricated baseline values:

| Metric | Current evidence | Needed measurement |
| --- | --- | --- |
| End of actual user speech to first audible Mimo speech, target <1500 ms | **Not measured.** No timestamps connect audio activity to playback. `pauseFor: 3s` plus whole-answer TTS can consume the target budget, but source alone does not prove a numeric runtime failure. | Monotonic session/turn timing; measured acoustic speech-end marker; platform TTS start callback as an explicitly labelled proxy; external audio loopback for real audible-onset validation. Report p50/p95 and sample count per device/browser/network. |
| STT final callback to first TTS start callback | **Not measured.** Can be instrumented without raw audio storage. | Separate STT final, request start, first text delta, first ready sentence, TTS submitted and TTS start timestamps. This excludes endpointing latency and must not be labelled end-of-speech latency. |
| Iraqi recognition accuracy | **Not measured.** Existing tests inject strings directly. | Consented audio clips with verbatim reference transcripts, device/engine/locale, transcript hypotheses, WER/CER and separate entity/quantity/currency accuracy. Include Iraqi dialects, noise and mixed English. |
| Text-transcript intent robustness | Available to future dataset evaluator; this is NLP robustness, **not acoustic STT accuracy**. | Run `voice_transcript` dataset variants through normalization/intent/tool evaluator and label the result accordingly. |
| Interruption latency | **Not measured.** Tap stops TTS; no acoustic barge-in. | Time from user tap/voice activity to playback cancellation; ensure cancelled generation never speaks later. |
| Permissions/network/no-speech recovery | One mocked unavailable-mic assertion. | Unit state-transition/error-classification tests plus device/browser deny/revoke, no-speech, noise, offline and interruption scenarios. |
| Provider latency | Backend persists total provider call latency (`mimo.store.js:286`). | Keep separate from end-to-end voice latency; it includes neither mic endpointing nor audible TTS start. |

Record timing and engine metadata without retaining raw microphone audio or sensitive transcript text in telemetry. Human listening and audio fixtures are needed to establish natural Arabic voice quality; package configuration and mocked success do not establish it.

## Recommended implementation order after baseline

1. Explicit speech lifecycle, start/final/error/stop session guards; typed permission/unsupported/no-speech/network states; preserve transcript when retry is needed. Instrument callbacks before changing thresholds.
2. Configurable shorter endpointing with platform-specific verification; do not claim true VAD from a transcript-pause timer. Never auto-send the same final transcript twice.
3. Sentence queue over streamed answer text; actual TTS start/completion callbacks; stop queue plus generation when interrupted. Correct separation of cancelled/failed/completed turns.
4. Speech-safe formatting for Iraqi dinars and digits, preserve correct names, short voice-specific responses. Hints only where real native support is present.
5. Physical Android/iPhone browser/native acoustic benchmark with measured endpoints and audio reference corpus. Until available, metrics remain explicitly unmeasured.
