# Mimo architecture

Inspected on 2026-10-21 against the current worktree. This document describes source code, not a claim that the same revision is deployed. Detailed evidence is in [BACKEND_DISCOVERY.md](BACKEND_DISCOVERY.md), [VOICE_DISCOVERY.md](VOICE_DISCOVERY.md), [APP_DISCOVERY.md](APP_DISCOVERY.md), [APP_SCREENS.md](APP_SCREENS.md), and [API_ROUTES.md](API_ROUTES.md).

## End-to-end path

1. The customer opens Mimo from the Flutter overlay and half-screen chat sheet (`lib/features/mimo/mimo_overlay.dart`, `lib/features/mimo/chat/mimo_chat_sheet.dart`).
2. Text, optional uploaded images, conversation/turn IDs, language, cart and platform context are sent by `mimo_chat_api.dart` to authenticated `/api/mimo/chat`.
3. `mimo.controller.js` opens an SSE response, records the turn when storage is available, attempts a safe answer-cache lookup, loads user memory, and invokes the agent. Cache lookup first uses exact normalized text, then conservative keyword containment, then same-model embeddings. Personalized rows must match the user's HMAC actor reference in SQL and again in the in-process ranker; dynamic commerce/account questions are excluded from caching.
4. `mimo.agent.js` combines the persona, current app context and tool schemas. It can call real catalog, store, order, coupon, preview, support and navigation tools. Text/UI events stream back as `status`, `delta`, `ui`, and `done`.
5. The Flutter controller assembles streamed text and cards. Navigation actions use the application's existing screens; cart additions remain user-confirmed. Mimo cannot directly place or pay for an order.
6. If the network/model path fails, the Flutter offline brain can answer a limited set from a downloaded directory and deterministic rules. Pending local turns are queued for later storage.

Catalog questions take a faster path before cache or model routing. `mimo.catalog.js` normalizes Iraqi product words, expands conservative aliases and common one-character typos, then searches the authoritative live commerce catalog in parallel. Results therefore include newly added products without copying them into the separate Mimo database. An explicit phrase such as "ضيف ماي للسلة" produces the existing user-confirmed cart proposal; Mimo still cannot mutate the cart or order without the user's confirmation.

Entity spelling is handled by `mimo.entity-match.js`, a model-independent Unicode-aware similarity layer. It ranks misspelled input against live names instead of maintaining a manual alias for every record. Product/category candidates cover the full active catalog and are invalidated immediately by owner create/update/delete operations. The same matcher expands service names/categories and live job titles/categories/companies/areas. Taxi place correction is restricted to the authenticated user's own saved places; it never uses another rider's address and never books or prices a ride.

### Verified place directory

Mimo's separate database also contains a public-place gazetteer in `mimo_ai.place`, with official Arabic/English names, common/old/short names, coordinates, category and source provenance. `npm run mimo:places:sync` bulk-imports named OpenStreetMap objects through Overpass for the configured `MIMO_PLACES_BBOX`; it does not use the public Nominatim endpoint for autocomplete or bulk scraping. Search merges these stored public places with Maslaki's live store and service directory, so merchant changes appear without a second manual copy.

`npm run mimo:places:sync:baghdad` covers the Baghdad metropolitan area from 33.10–33.58 north and 44.10–44.70 east in 16 sequential tiles. Tiling bounds response size, records success/failure independently for each tile, and makes a partial retry possible without treating a timed-out capital-wide query as complete.

Common names learned later enter `mimo_ai.place_alias` as pending and are searchable only after verification. Mimo must show ambiguity rather than invent a coordinate, and private taxi saved places remain user-scoped outside this public directory. OpenStreetMap-derived results retain source metadata and require visible OpenStreetMap attribution in any map/result surface that displays them.

## Backend and model providers

The router is mounted at `/api/mimo` and customer chat is protected by authentication, role checks and rate limits. The current worktree contains an availability-aware gateway for custom OpenAI-compatible, Groq, Mistral, Cerebras, Cloudflare, OpenRouter, NVIDIA, Hugging Face, Gemini, Anthropic and OpenAI providers. A provider is enabled only when its environment credential exists. Calls fail over sequentially, with circuit cooldown after errors; failover stops after visible text has streamed to avoid duplicated beginnings.

The production deployment observed during this inspection reports revision `64149c65c682a2c1ac6d1bbf82b28244a71cfa39`. That revision predates the uncommitted multi-provider gateway/storage work, so local architecture and production behavior are not yet equivalent.

## Storage and privacy boundary

The new store uses the `mimo_ai` PostgreSQL schema and its own small pool. `MIMO_DATABASE_URL` selects a physically separate database; if absent it falls back to the main `DATABASE_URL`, giving schema separation only. It stores hashed actor references, conversations, messages, reusable answer cache and provider telemetry. Railway production now has both `MIMO_DATABASE_URL` and `MIMO_USER_REF_SECRET`; the secret-safe runtime audit confirms the distinct `maslaki_mimo` database, schema readiness and provider authentication.

Account deletion computes the same HMAC actor reference while the authenticated account id is still available, then transactionally deletes that actor's messages, conversations and user-scoped cache from the dedicated Mimo database before the primary account is anonymized. The primary account transaction also removes Mimo memories and attributed learning events; shared learned knowledge is deleted when that account was its only teacher, otherwise the account id is removed from the teacher list. This makes retries safe and prevents the separate database from bypassing the application's account-deletion flow.

Some older Mimo learning, memory, synonyms, knowledge and support data still use the main application database. Therefore the current worktree does not yet satisfy a strict claim that every Mimo record is physically isolated. Retention, deletion and consent behavior must be unified before making that claim.

## Voice path

Voice is client-side. `speech_to_text` uses the platform/device/browser recognition service and `flutter_tts` uses its installed TTS engine. No raw microphone audio is uploaded to the backend by Mimo. Recognition prefers Iraqi Arabic and falls back through other Arabic locales. It currently allows a 30-second utterance and up to a 3-second pause, returns partial transcripts, then auto-submits the final text.

Backend text streams, but audio does not. TTS starts only after the complete response finishes. The current implementation has no measured acoustic VAD, no end-of-speech to audible-start timestamps, no verified native vocabulary hints, no acoustic Iraqi test corpus, and no automatic spoken barge-in. The Stop path can also make a cancelled partial answer eligible for TTS. These are measured/implementation gaps, not assumptions about runtime quality.

## Application surfaces and navigation

The customer shell exposes home, orders, social, messages and account. Mimo navigation can open shopping, taxi, services, pharmacy, offers, cars, real estate, jobs, cart, login, orders/community tabs, support tickets, services, real stores and products. Staff, merchant, courier, captain and company entry points are separate applications and must never be inferred as customer capabilities merely because their screens exist in the repository.

The exhaustive screen and route inventories are generated in `APP_SCREENS.md` and `API_ROUTES.md`. Runtime authorization remains enforced by the server and application permission matrix.

## Sources of truth for factual answers

- Store/product availability, variants and prices: live commerce and merchant repositories through Mimo tools.
- Exact order totals, delivery/service fees, coupon effects and grouped delivery: authenticated `/api/orders/preview` via `orders.service.previewOrder`.
- Payment methods: runtime payment-method availability. The current worktree supports cash, FIB and card; availability can vary.
- Order state/tracking: the authenticated customer's live order and tracking APIs.
- Cancellation and return eligibility: server order rules, including state and time-window checks.
- Coupons: live lifecycle, scope, minimum, targeting and usage validation.
- Support, rides and account diagnostics: queries scoped to the authenticated user.

Mimo must not invent a price, fee, ETA, product, payment availability or policy. Static knowledge may explain a flow, while exact facts must come from the applicable tool and failed retrieval must be stated plainly.

## Current checkout facts Mimo may explain

The current application permits one to three stores in a grouped checkout. Delivery uses each store's live fee: the first store is charged at its full multiplier and later stores at half, with a 2,000 IQD group cap; offers such as free delivery can change the result. A common 1,000-IQD base example produces 1,000/1,500/2,000 IQD for one/two/three stores, but this is not a universal tariff. The server preview is authoritative.

## Existing tests and evaluation

Backend unit suites cover the agent, memory, knowledge, dashboard and support with fake dependencies. Flutter suites cover chat, cards, offline rules/directory, voice UI contracts, tours, overlay and proactive suggestions. Existing voice tests inject transcript strings and fake speech; they do not prove real microphone recognition or audible latency.

`backend/src/scripts/mimoEval.js` is a legacy live-model fixture runner. It uses one provider factory, prints results only, lacks per-intent/per-dialect metrics and history, and does not reliably fail the command for bad cases. There is no current `npm run mimo:eval` script or required JSONL intent dataset. A deterministic offline evaluator and separately labelled optional provider checks are required.

## Baseline status

The first whole Flutter run on 2026-10-21 completed 999 passing, 2 skipped and 4 failing tests. Three failures involved Mimo (`mimo_offline_chat_test` twice and `mimo_proactive_test` once); the fourth was the game arena layout test. The two offline-chat failures reported pending timers; the proactive test expected one navigation event and observed zero. These require isolated reproduction before attributing them to product code or parallel-suite interference.

The first whole backend run started against the guarded local QA database and reached broad commerce/coupon/delivery coverage, but its process ended without a final result artifact. Its log includes at least two coupon failures and is not a valid completed baseline. It must be rerun or split with final exit-code capture. No production database was used.

After isolating the Mimo failures, offline-turn persistence was changed to queue locally and flush during the next authenticated Mimo operation, removing detached requests after provider disposal. The Mimo Flutter suite then passed 34/34, focused static analysis passed, backend Mimo unit tests passed 55/55, and the JavaScript web release built successfully. The Wasm dry run emitted compatibility warnings from third-party web plugins; the normal production web artifact was still generated.

