# Mimo open questions

Updated 2026-10-21. Work should continue around these questions without inventing answers.

1. Resolved 2026-10-22: Mimo uses the distinct `maslaki_mimo` logical PostgreSQL database through `MIMO_DATABASE_URL`; `MIMO_USER_REF_SECRET` is generated, migration 001 is applied, and the secret-safe runtime audit confirms connection, separation and `mimo_ai` schema readiness.
2. Partially resolved 2026-10-22: deleting an account now purges its conversations, messages and user-scoped cache from `mimo_ai`, removes its Mimo memories and attributed learning events from the primary database, and removes its id from shared-knowledge provenance. The product still needs to choose normal retention periods and an export format; support-linked records continue to follow the existing account/legal retention policy.
3. Should storing raw question/answer text require the existing AI-memory consent, a separate explicit consent, or a documented service-necessity basis? New turn storage currently precedes memory loading.
4. The app and backend currently enforce a maximum of three stores, while an earlier product expectation mentioned five stores. Mimo will describe the actual three-store rule until product code deliberately changes it.
5. What exact boundary should apply between allowed general/light conversation and out-of-scope questions? Safety/privacy and actions outside Maslaki are clearly out of scope, but general knowledge breadth needs a product decision.
6. Which iPhone delivery is authoritative: native iOS application or Safari/PWA? Speech support, permissions and latency differ and require separate device evidence.
7. Which Iraqi TTS voices and speech-recognition engines are present on supported Android/iPhone devices? Package configuration cannot prove installed voice quality or offline availability.
8. May a consented, de-identified Iraqi audio corpus be retained for STT measurement, and for how long? Text-only `voice_transcript` cases cannot establish acoustic WER/CER.
9. What is the final production model/provider cost ceiling and routing preference? Six provider credentials passed non-generative `/models` authentication checks through Railway variables on 2026-10-21. Generation quality, quotas, billing limits, and the deployed gateway still require runtime evidence after deployment.
10. Should cached answers be invalidated by an application-policy/version identifier, and which answers may be global versus user-specific? Current similarity cache has no fact provenance ledger.
11. Should Mimo answer with a short explanation when quote input exceeds three stores or contains unsupported variants/modifiers? It must not silently truncate and call the result exact.
12. The full backend suite cannot start while the local QA PostgreSQL endpoint `127.0.0.1:55433` is unavailable. The latest full Flutter run passed 1005 tests, skipped 2 and failed only the unrelated Knowledge Arena 390px RTL golden (0.31% / 1024px), reproduced alone. This Mimo phase must not update an unrelated game golden without product review.
13. The latest full 79-case live evaluation completed only 47 cases (59.49% availability): 30 failed with HTTP 429, one timed out and one returned empty across the configured provider pool. Of completed cases, 42/47 passed quality checks (89.36%). A paid production quota/cost decision is required before claiming sustained AI availability under load.

