# مصروفي ووصفات اليوم — isolated development release

Starting point: `6e6293793a5d097e8c089b781abef892da3798f9` (the production
`/version` reported this commit on 2026-12-28, **gitDirty=true**). It is the
closest committed base, not a guarantee of the uncommitted production tree.
Do not merge/deploy until the actual current source has been reconciled.

## Features

- Customer budget: calendar months in Asia/Baghdad, income, savings target,
  fixed/variable expense categories, planned amount vs spent and reserved,
  idempotent manual outside expenses, deletion and adjustable plan. No new
  consent gate for existing accounts; disclosure on the budget save form.
  New registrations include the disclosure in existing terms when enabled.
- Recipes: home entry, today's featured recipe, weekly collection; image,
  animation (fire/ice/steam), servings, time, ingredients, cooking instruction
  cards. Users can submit recipes and link to exact in-app products, or
  preserve free-text ingredients without a fake catalog match. Moderators can
  publish/archive/reject and pick featured day/week; official recipes can
  be created by Super Admin. Ratings, comments, likes and saving.
- Catalog lookup recognizes common Iraqi ingredient words (e.g. كيلو تمن ->
  رز). Explicit number of purchasable packages is separate from cooking
  amounts. Missing, closed, deleted, out-of-stock and variant-required products
  are not added automatically. The user sees the missing list and chooses
  whether to continue. Exclude items already at home. Multi-item cart add is
  atomic and respects the pre-existing 6-store limit. Checkout re-prices and
  validates stock using the existing order paths. Recipe estimate excludes
  delivery/service and is not a payment quote.
- Recipe selection tokens are scoped to the customer, expire, and are
  consumed once. Cart persists tokens and clears on checkout. The existing
  order transactions check actual purchased product IDs, merchants and
  quantities; no new prices, payment amounts, stock reservations, or orders
  are created by the recipe feature. The optional attribution savepoint
  cannot block a valid ordinary order. Usage count = distinct completed
  purchases with all linked children completed and recipe quantities present,
  not taps, cart adds, cancelled orders or refunded payment.
- Budget recalculates from current persisted child order totals (not group
  plus children), taxi fares and manually entered expenses. Cash cancellation
  releases; captured/uncertain electronic funds are held until refund is
  confirmed. Order commitments belong to the Baghdad calendar month when
  created, not duplicated on completion. Recipe grocery charges are allocated
  proportionally to the purchased ingredient line totals; other products in
  the same suborder remain shopping. No accounting/settlement mutation.
- Recommendations are deterministic, filtered by available product estimate
  and remaining food and overall budget. A café/restaurant offer links to
  the existing product/merchant screen. Neither suggestions nor recipe add
  sends an order. Admin can enable/disable recommendations per monthly plan;
  customer opt-out remains authoritative.
- Super Admin dashboard has budget list/detail and recipe management. Budget
  data is not returned to other roles, no phone/payment credentials exported,
  and individual detail access is audited. Responses are private/no-store.
  Customer budget data is isolated by authenticated ID. No automatic login
  prompt for existing accounts opening the budget.
- No production resources or external payment providers used during development.

## Preview / deployment gate

Migration `backend/sql/267_customer_budget_and_recipes.sql` is additive.
It must be applied and smoke-tested in a **separate QA database**. Preview
the app using the established app_user entrypoint plus
`--dart-define=BUDGET_RECIPES=true`. The same compile-time flag reveals admin
cards and updated new-account notice. Default **false** preserves existing
screens when the feature is not intentionally activated. Do not enable on a
published customer build before backend and app QA. Do not run any
production migration or deploy using this branch without approval and source
reconciliation (the reported production build had uncommitted changes).

## Tests and limitations

- New integration tests exercise actual HTTP authentication, customer
  isolation, Super Admin access, manual expenses, moderator publication,
  Iraqi search, missing product choice, real two-store checkout, recipe
  attribution, cancellation, engagement, and a real local payment checkout
  with a simulated FIB response and confirmed refund (no real money).
- Existing payment, order guarding, live cart regressions run locally.
  Two pre-existing FIB DB tests fail identically at the base commit:
  duplicate-payment and repricing tests invoke prepaid creation without a
  current confirmed checkout and receive ORDER_PAYMENT_NOT_CONFIRMED from
  the pre-existing fail-closed guard. Do not weaken the payment guard just
  to satisfy those older assertions.
- No live devices, payment providers, actual shopping inventory, legal
  sufficiency of consent wording, production build, or releases verified.
  UI and backend tests use synthetic data only. Remaining live QA: verify
  Arabic layout on actual devices, Android/iOS app build/entrypoint, actual
  checkout with sandbox provider plus stock races, privacy review, and
  verified production migration/rollout. Recipes need their real images
  and catalog-linked ingredients entered by admins; no fake recipes or
  prices are seeded in production.

Verified 2026-12-28: full local PostgreSQL migration template succeeded;
79 targeted backend tests passed (including the new HTTP/DB + simulated FIB
integration), 36 targeted Flutter tests passed, and analysis on all changed
Dart files and new tests reported no issues. A separate regression comparison
of the 4 existing FIB DB tests returned 2 passed / 2 identical failures on
both this branch and the untouched base. No provider calls or production writes.
