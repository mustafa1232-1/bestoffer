# Mimo scoreboard

## 2026-10-21 phase-0 baseline

| Gate | Result | Evidence |
| --- | --- | --- |
| Architecture/source inventory | Complete for initial discovery | `ARCHITECTURE.md` and detailed discovery appendices |
| Flutter full tests | Failed: 1005 passed, 2 skipped, 1 failed | Re-run on 2026-10-21. The sole failure is an unrelated Knowledge Arena golden image difference (0.31%, 1024 px), reproduced in isolation. |
| Backend full tests | Blocked before tests by local QA PostgreSQL | `npm test` could not connect to `127.0.0.1:55433`; isolated Mimo tests remain green. |
| User web release build | Passed | `flutter build web --release` completed on 2026-10-21; Wasm dry-run reported third-party compatibility warnings, while the JavaScript web release built successfully |
| Flutter Mimo tests after baseline repair | Passed: 37/37 | `flutter test test/mimo` on 2026-10-21, including callback latency and IQD speech preparation |
| Flutter Mimo static analysis | Passed | `flutter analyze lib/features/mimo test/mimo` |
| Backend Mimo unit tests | Passed: 95/95 | All `mimo*.test.js` files on 2026-10-22; includes database separation, provider-outage guide ranking, default mood emission, account-deletion purge/rollback, conservative paraphrase recall and cross-user cache isolation; dependency seams used because local QA PostgreSQL was unavailable |
| Railway runtime configuration audit | Passed | Six Mimo variables are configured on `bestoffer`; `maslaki_mimo` is a distinct PostgreSQL database, `mimo_ai` migration 001 is applied, connectivity and schema readiness pass, and no secret is printed by the audit |
| Provider gateway resilience | Passed: 7/7 | Ordered failover/circuit recovery, no retry after visible streaming, redaction, body timeout, textual tool recovery, planning-preamble removal, and verified default order |
| Railway provider credentials | Passed: 6/6 auth checks | Final production-environment audit on 2026-10-22: Groq, Cerebras, Gemini, OpenRouter, Mistral, and OpenAI `/models` returned HTTP 200; no answer quality claim |
| Live model answer assertions | Latest full run 42/79; availability 47/79; quality when available 42/47 | `live-2026-10-21T20-03-22-948Z.json`: 30 HTTP 429 crashes, one timeout, one empty response, and five completed-answer quality failures. |
| Intent accuracy by intent/dialect | Passed: 420/420 | Eight intents and seven dialect/input variants in the latest unified evaluation history |
| Correct-tool rate | Passed: 420/420 | Suggested-tool routing in the latest unified evaluation history |
| Required/forbidden answer checks | Latest full live run: 42/79 overall; 42/47 when available | Live evaluator saves per-case checks and now separates provider availability from answer quality |
| Ungrounded numeric live claims | Runtime-blocked; scoped live check 0/47 visible violations | Validator covers price, fee, ETA, time, rating and similar numeric claims for live app intents; broader factual hallucination remains unmeasured |
| Contextual outage fallback | Passed: 20/20 deterministic scenarios plus 1/1 injected provider failure | Covers cancellation, PIN recovery, address, slow pages, taxi acceptance and order tracking with text, forbidden-claim and section-navigation assertions |
| Targeted live quality regressions | 2 passed; 2 provider failures recovered; 1 verification unavailable | Homework length/mood and base reorder passed. Cancellation/taxi returned correct contextual fallbacks after 429/empty provider failures. Dجلة was kept unverified when online verification was unavailable. |
| Deterministic calculation pass rate | Passed: 10/10 | Empty cart, quantities, grouped delivery, discounts, splitting, comparison and Arabic/Persian digits |
| Voice callback timing | Instrumented; physical result unmeasured | In-memory final-STT → request → reply → TTS-submit → TTS-start capture, no audio/transcript retained; see `VOICE_METRICS.md` |
| Acoustic STT accuracy | Not measured | Requires consented physical audio/device evidence; see `VOICE_METRICS.md` |

This scoreboard reports missing evidence explicitly. A green source review is not a runtime quality claim.

<!-- MIMO_EVAL_START -->
## Latest deterministic evaluation — 2026-10-23T07:03:47.480Z

Dataset: 8 files / 500 questions. Intent accuracy: **100.00%**. Suggested-tool accuracy: **100.00%**.

| Intent | Cases | Intent | Tool |
| --- | ---: | ---: | ---: |
| app_help | 110 | 100.00% | 100.00% |
| cart_delivery_math | 50 | 100.00% | 100.00% |
| catalog_search | 70 | 100.00% | 100.00% |
| complaint_escalation | 63 | 100.00% | 100.00% |
| general_question | 46 | 100.00% | 100.00% |
| greeting_chat | 44 | 100.00% | 100.00% |
| order_status_eta | 70 | 100.00% | 100.00% |
| out_of_scope | 47 | 100.00% | 100.00% |

Deterministic IQD calculations: **10/10**. Latest full live answer assertions: **42/79 (53.16%)** from 2026-10-21T20:03:22.948Z.
Live availability: **47/79 (59.49%)**. Answer quality when a response completed: **42/47 (89.36%)**.

Latest-per-case numeric grounding evidence: **0/47 violations (0.00%)** in its stated limited scope. Voice transcripts: **70/70 intent** and **70/70 tool**; physical acoustic latency and STT accuracy remain unmeasured.
Injected provider-failure fallback recovery: **2/2 (100.00%)** in its stated limited scope.
Deterministic provider-outage suite: **33/33 (100.00%)** for contextual text, forbidden claims and section navigation.

History: `docs/mimo/eval_history/2026-10-23T07-03-47-480Z.json`
<!-- MIMO_EVAL_END -->

