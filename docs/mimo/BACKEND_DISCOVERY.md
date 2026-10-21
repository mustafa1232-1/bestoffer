# Mimo backend discovery

Inspected on 2026-10-21 for phase 0. This document records the current worktree, including pre-existing uncommitted Mimo gateway/storage changes. It does not describe the deployed Railway revision. No production data, remote model API, or database was accessed for this inspection. Build/test baseline is owned by the main phase-0 task.

## Request path and module map

`backend/src/app.js:416` mounts `mimoRouter` at `/api/mimo`. `mimo.routes.js:23` protects chat with authentication, customer role and rate limits (12/minute and 120/day by default, configurable). The router also exposes feedback, cart conversion, local/offline turn storage, directory, proactive suggestions, and admin dashboard/knowledge/provider endpoints (`mimo.routes.js:30`).

| File | Current responsibility |
| --- | --- |
| `backend/src/modules/mimo/mimo.controller.js:431` | Validates requests, opens SSE, tries answer cache, loads first name and memory, runs agent, stores reply/usage, handles fallback and interruption. |
| `backend/src/modules/mimo/mimo.agent.js:148` | Sanitizes up to 40 text turns; summarizes long history; runs up to five LLM/tool rounds; emits status, text, UI and done. |
| `backend/src/modules/mimo/mimo.persona.js:26` | LLM identity, Iraqi style, catalog/tool instructions, safety, user/time/cart context. |
| `backend/src/modules/mimo/mimo.tools.js:57` | JSON tool schemas; real application adapters at line 605; per-turn data/tool/UI caches and runtime at line 656. |
| `backend/src/modules/mimo/mimo.llm.js:141` | OpenAI-compatible streaming/non-streaming client and per-model fallback. Multi-provider gateway starts at line 531. |
| `backend/src/modules/mimo/mimo.embedding.js:29` | Optional Cloudflare/Mistral/OpenAI embeddings and cooldown. |
| `backend/src/modules/mimo/mimo.store.js:86` | New conversation/message storage, exact/keyword/embedding answer cache and provider telemetry. |
| `backend/src/config/mimo-db.js:37` | Dedicated small Postgres pool and automatic Mimo schema migration. |
| `backend/src/modules/mimo/mimo.knowledge.js:73` | Legacy learned community facts; web verification and recall. |
| `backend/src/modules/mimo/mimo.memory.js:74` | User AI consent/profile/memories, learned synonyms, learning events. |
| `backend/src/modules/mimo/mimo.appguide.js:29` | Handwritten app instructions and order-status explanations; keyword retrieval at line 141. |
| `backend/src/modules/mimo/mimo.support.js:33` | Live user/account/order/ride/ticket diagnostics, escalation, admin alerts and resolved-case playbooks. |
| `backend/src/modules/mimo/mimo.directory.js:24` | Real stores and services for the on-device brain; 60-second in-process cache. |
| `backend/src/modules/mimo/mimo.proactive.js:53` | Suggestion selection from real history/coupons and time. |
| `backend/src/modules/mimo/mimo.dashboard.js:166` | Legacy analytics, cost estimates, learned knowledge and support summaries. |

Chat SSE uses `status`, `delta`, `ui`, and `done`; its heartbeat is 15 seconds (`mimo.controller.js:459`). Closing an unfinished response aborts model work (`:466`). Cache hits directly emit saved text/UI (`:504`). Cache misses load first name and memory concurrently (`:542`) then run the agent. The final `respond` tool's JSON text streams as it is generated (`mimo.agent.js:255`). This is text streaming, not backend audio streaming.

## Providers and persistence

The gateway enables providers only from environment credentials. Configured adapters: custom/OpenAI-compatible, Groq, Mistral, Cerebras, Cloudflare, OpenRouter, NVIDIA, Hugging Face, Gemini, Anthropic and OpenAI (`mimo.llm.js:428`). Model lists are environment-overridable; the usual per-request provider timeout is 22 seconds (`:415`). Provider failures open a cooldown circuit (`:496`). Requests proceed sequentially to the next candidate; once visible text has streamed, failover is stopped to avoid duplicate answers (`:617`). Web-search completion only selects providers marked search-capable (`:558`). No network availability was verified in this discovery.

New storage uses schema `mimo_ai` on `MIMO_DATABASE_URL` if set; otherwise it uses the primary `DATABASE_URL` (`mimo-db.js:10`). This is logical schema separation by default, not a physically separate database. The pool defaults to three connections (`:16`). Startup migrates it and continues without cache if that fails (`backend/src/server.js:486`). Docker includes `mimo-sql` (`backend/Dockerfile:10`).

`backend/mimo-sql/001_mimo_ai_gateway.sql` creates conversation, message, answer-cache, provider-call and provider-health tables. User references are HMAC hashes (`mimo-db.js:91`); conversation IDs are scoped to that actor (`mimo.store.js:35`). Stored text and provider-bound text have regex redaction. This does not mean all Mimo information is in this schema: legacy `mimo_learning_event`, `mimo_learned_synonym`, `mimo_knowledge`, AI profile/memory and support tickets still use the main application pool (`mimo.memory.js:74`, `mimo.knowledge.js:73`, `mimo.support.js:33`).

Cache eligibility excludes known live/account/order/location terms, multi-turn context and nonempty carts (`mimo.store.js:44`). Retrieval permits global answers or the current actor only (`:93`), then searches up to 180 candidates for keyword or cosine similarity (`:109`). A semantic threshold of 0.92 or lexical threshold of 0.82 can qualify (`:130`). Static safe replies are cached for 14 days (`mimo.controller.js:599`). Candidate answers have no source-fact ledger or app-policy version.

## Actual application data adapters

| Mimo capability | Authoritative source currently used |
| --- | --- |
| Store activities/subcategories | Merchant activity registry (`mimo.tools.js:608`). |
| Stores / hours / ratings | `merchants.repo.getAllMerchants` (`:616`), formatted at `:493`; `store_info` at `:1024`. |
| Product search / prices | `commerce.repo.searchProductsGlobal(userId, params)` (`:624`). |
| Store menu | `merchants.service.listMerchantProducts` (`:629`). |
| Customer orders | `orders.repo.listCustomerOrders(userId, ...)` (`:633`, `:883`). |
| Coupons | `coupons.repo.listCustomerCoupons({customerId})` (`:637`, `:1210`). |
| Bill quote | `orders.service.previewOrder(userId, dto)` (`:641`, `:909`); current-order pricing is not reimplemented by Mimo. |
| Public services | `services.service.searchPublicOfferings(query, userId)` (`:645`). |
| Account, saved-address/push state | Queries scoped by authenticated user ID (`mimo.support.js:37`, `:58`). |
| Ride / support history | Current customer ride and own tickets (`mimo.support.js:50`, `:66`). |

The real checkout preview at `orders.repo.js:3232` computes store drafts and grouped delivery, and returns `stores`, `totals` and `maxStoresAllowed: 3` (`:3315`). Both preview and placement currently reject more than three stores (`:3242`, `:3355`). The grouped delivery cap is 2,000 IQD (`:319`); the cart displays the 1,000 + 500-per-extra-store explanation (`lib/features/orders/ui/cart_screen.dart:540`, `:1354`). Payment methods in the current worktree include cash, FIB and card (`backend/src/modules/payments/payments.service.js:26`), with availability resolved at runtime; the cart sends electronic checkout through its FIB/card path (`cart_screen.dart:649`). These are application facts to document, not authorization to change order/payment logic.

`quote_order` returns values from the real preview and marks them exact; if preview fails, it returns a clearly non-exact subtotal from already seen products and omits a final total (`mimo.tools.js:934`). The separate arithmetic parser supports basic operations, parentheses and Arabic-Indic digits without `eval` (`:422`). It uses JS numbers rounded to two decimals (`:483`); no dedicated splitting/comparison/discount tool exists yet.

Tool UI is constrained to known records: product/store/service cards are taken from retrieved maps, cart addition is a client confirmation proposal, and section links are from an allowlist (`mimo.tools.js:1231`, `:1289`, `:1303`). The assistant cannot directly place or pay for orders. Escalation is a real support mutation protected by explicit-user-consent logic (`mimo.tools.js:409`, `mimo.support.js:192`).

## Existing evaluation evidence and missing gates

Five backend Mimo unit suites exist: agent, memory, knowledge, support and dashboard (`backend/src/tests/mimo.*.unit.test.js`). They cover tool retrieval/display, conversation streaming, single-provider parsing, memory consent, allergies, real-preview delegation with fake dependencies, support escalation and knowledge verification with fake LLMs. Test existence is not a passing baseline; no tests were run by this discovery agent.

`backend/src/scripts/mimoEval.js` is a separate live-LLM fixture evaluation. It declares fixture stores/products/orders at lines 18/40/89, creates `createMimoLlm()` at line 478, requires OpenAI/custom credentials, runs concurrently, checks requested tools/UI/mentions/length and budget values, and prints `PASSED` at line 519. It does not persist evaluation history, emit per-dialect/intent metrics, establish a full hallucination metric, or set failure exit status from failed cases. `backend/package.json` currently has no `mimo:eval` script. The existing whole-backend test command uses local test DB preparation (`package.json:53`).

No `data/mimo/dataset` tree or `docs/mimo` evaluation scoreboard/history existed at inspection start. No backend speech recognition/audio-generation module was found in Mimo; client voice architecture is being inspected separately.

## Prioritized gaps against the new objective

1. **App guidance is stale.** `mimo.appguide.js:34` says cash only and that each store arrives separately. The current checkout has FIB/card support and grouped delivery. The three-store limit in the same sentence is still an actual application rule and must not be silently changed. Verify each guide claim against actual screens/services and record source references.
2. **No measured deterministic intent layer.** Current selection is LLM-driven with prompt descriptions (`mimo.agent.js:246`). Existing `normalizeText` handles character variants only (`mimo.knowledge.js:28`); it is not the requested Iraqi synonym/voice-transcript normalizer or intent taxonomy. Need a consistent runtime classifier and disjoint evaluation examples across the required variants.
3. **Financial facts are not enforced on visible text.** Data tools read real prices and `quote_order` delegates the real bill, but plain model content and final text stream without fact validation (`mimo.agent.js:236`). Prompt rules alone cannot prove that every price/fee/time/policy comes from evidence. Need grounded reply validation/fallback and numeric evidence tests, while retaining card/live-preview data.
4. **Quote inputs silently change.** `quote_order` slices to three stores, 20 products each and clamps quantity 1..50 (`mimo.tools.js:900`). It can label the altered request exact. The Mimo adapter should reject/explain invalid or truncated requests. Do not raise the application's store limit. Similarly missing prices in fallback must not imply a complete subtotal.
5. **Style conflicts with new scope.** Persona is always Iraqi for Arabic (`mimo.persona.js:40`; agent reminder at `mimo.agent.js:221`), rather than mirroring formal Arabic. It invites unrestricted general companionship (`persona:32`, `:85`), while the new task asks an explicit out-of-scope category with a return to app assistance. Define the boundary between allowed small talk/general questions and out-of-scope questions in the taxonomy.
6. **Cache similarity lacks semantic invariants.** Keyword extraction removes question words and negation (`mimo.knowledge.js:45`), and lexical matching can then accept an answer for a different logical question. Cache entry metadata has no intent/knowledge-version/fact provenance validation. Add adversarial negation, digit, entity, language and policy-change cases before permitting reusable answers.
7. **Gateway/storage paths lack focused tests.** Existing suites test `createMimoLlm`, not the new multi-provider circuit/partial-stream behavior, cache isolation, storage upserts or semantic-cache selection. Add meaningful local mock tests; never put API keys or real production records in fixtures.
8. **Evaluation is not a repeatable quality gate.** The live script uses the old single-provider factory and stdout-only result. Add the requested one-command offline evaluation and recorded metrics/history/regression gate; keep live-provider checks explicit and distinct from deterministic scores.
9. **Latency target is unmeasured and the current chain is costly.** Before an uncached static reply, controller can wait 450 ms cache lookup + 1,800 ms embedding + 450 ms lookup (`mimo.controller.js:481`). Provider timeouts accumulate across fallbacks, summarization can precede the first chat call, and tools run sequentially (`mimo.agent.js:300`) despite the prompt asking parallel independent tools. Instrument end-of-speech through first audible speech; do not claim the 1.5-second target based on text-only timings.
10. **Data-isolation/privacy boundary is incomplete.** New redaction applies to the new message store/gateway, but legacy question logging still stores cleaned original text (`mimo.memory.js:112`). New turn capture occurs before memory consent is loaded (`mimo.controller.js:446`, `:542`). Define retention/deletion/consent semantics and use consistent redaction. The presence of a separate schema does not prove that all Mimo data is isolated from the user DB.

## Open items for the main phase-0 record

- Confirm frontend voice providers/device permissions and whether first-audio instrumentation exists.
- Resolve the current actual three-store limit versus older user expectations about five stores; record without modifying checkout logic.
- Confirm runtime FIB/card availability from configuration only when later authorized runtime checks are in scope; source code supports them but does not prove live credentials are ready.
- Determine the intended general-knowledge/out-of-scope boundary from the latest objective while preserving safe ordinary greetings and app-related knowledge.
- Record actual baseline builds/tests in the main architecture/scoreboard; the above is source evidence, not a test verdict.
