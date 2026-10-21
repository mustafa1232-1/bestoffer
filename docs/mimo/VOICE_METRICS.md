# Mimo voice metrics

Baseline recorded 2026-10-21. Numeric performance remains **unmeasured** until timestamp instrumentation and physical device/browser trials exist. Injected text tests are not acoustic evidence.

| Metric | Baseline evidence | Target / next proof |
| --- | --- | --- |
| End of actual speech to first audible Mimo audio | Not measured. The recognizer silence window was reduced from 3 s to 1.5 s, but source configuration is not acoustic evidence. | Under 1.5 s; p50/p95 and sample count per device, engine, locale and network, using acoustic speech-end and audible-onset evidence. |
| STT final callback to TTS start callback | Instrumented in-app on 2026-10-21: final → request → reply complete → TTS submit → TTS start. Keeps the latest 100 timing samples in memory and logs totals without audio/transcript. Mock path recorded 2 ms; this is test evidence only. | Collect physical Android/iPhone/browser p50/p95 and sample counts. Label as callback latency, not acoustic latency. |
| Iraqi STT accuracy | Not measured. Existing tests inject strings. | Consented reference audio: WER/CER plus store/entity, quantity and currency accuracy for Baghdadi, southern, Mosuli, formal and mixed English. |
| Text transcript intent robustness | 56/56 intent and 56/56 suggested-tool cases pass in the 380-case deterministic evaluation. | Keep expanding clipped/noisy transcripts; never label this STT acoustic accuracy. |
| Interruption latency | Not measured. Mic tap stops TTS, but there is no spoken barge-in and Stop may speak a partial cancelled reply. | Measure tap/voice activity to audio stop and prove cancelled responses never resume or speak. |
| Permission/no-speech/network recovery | Mocked unavailable-mic, cancellation/no-speak, and callback-timing paths pass. | Android/iPhone/browser deny, revoke, no-speech, noise, offline and interruption trials. |
| Arabic TTS preparation | IQD abbreviations are expanded, thousands separators removed, pitch lowered from 1.35 to 1.05, and speech rate set to 0.48; voice/media tests pass 8/8. | Listening panel on supported Iraqi Android/iPhone/browser voices; source settings cannot prove naturalness. |

Telemetry must avoid retaining raw audio or sensitive transcript content. Real voice quality and the 1.5-second target cannot be claimed from source inspection or mocked tests.

