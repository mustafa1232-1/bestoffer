# Application discovery for Mimo

Inspected 2026-10-21 against the current worktree. This is source evidence, not a claim that every surface is enabled or deployed in production. No commerce, payment, price, or order behavior was changed during this inventory.

The exhaustive static inventories are [APP_SCREENS.md](APP_SCREENS.md) and [API_ROUTES.md](API_ROUTES.md). They include staff/merchant/courier applications so that Mimo does not confuse those capabilities with customer capabilities.

## Entry points and navigation

| Surface | Source and navigation |
| --- | --- |
| Customer application | `lib/main.dart:1` calls `runUserAppBootstrap`; `lib/app_user_bootstrap.dart:1175` selects maintenance/onboarding/authenticated home/login and `:1197` builds `MaterialApp`. |
| Customer shell | `lib/features/customer/ui/maslaki_user_shell.dart:159` uses five nested navigators: home, orders, social home, messages, account. Tabs orders/messages/account require login (`:125`). Navigation is primarily `Navigator` + `MaterialPageRoute`, not a centralized URL route table. |
| Store / pharmacy | `lib/main_store.dart` / `lib/main_pharmacy.dart` use the store bootstrap. Both are separate entry points; screen presence does not imply the customer can enter them. |
| Courier | `lib/main_delivery.dart` and `lib/app_delivery_bootstrap.dart`. |
| Taxi captain | `lib/main_captain.dart` and `lib/app_taxi_captain_bootstrap.dart`. |
| Company | `lib/main_company.dart` and `lib/app_company_bootstrap.dart`. |
| QA entry | `lib/main_qa_pharmacy_surface.dart` is a QA surface, not a user destination. |
| Authorization | `lib/core/auth/app_permission_matrix.dart:74` defines capability visibility; server routes enforce their own authentication/permissions. Mimo must not infer authorization from a visible screen class. |

Mimo's executable navigation handler is `lib/features/customer/ui/customer_home_selector_screen.dart:287`. It opens orders and community through shell tabs, individual support tickets (`:325`), individual service offerings (`:335`), and a real merchant/product (`:343`). Its section switch (`:371`) handles `shopping`, `taxi`, `services`, `pharmacy`, `offers`, `cars`, `real_estate`, `jobs`, `cart`, and `login`. These are internal Mimo action keys, not public URL routes. A named action that has no handler must not be described as having opened a screen.

## Customer journeys and source of truth

| Journey | Actual surfaces / actions | Authoritative API / implementation |
| --- | --- | --- |
| Register / sign in / recover | `RegisterScreen`, `LoginScreen`, phone/PIN recovery; guest browsing is separate from actions requiring login. | `lib/features/auth/data/auth_api.dart:21`: `/api/auth/register`, `/register-with-card`, `/login`, `/pin-reset/request`, `/pin-reset/complete`, `/session/recover`; auth routes contain the actual checks. |
| Account / privacy / sessions | `CustomerAccountHubScreen`, settings account/security screens, social profile, logout. | `lib/features/customer/ui/customer_account_hub_screen.dart:27`; `auth_api.dart:191` updates account, `:196` logs out, `:200` logs out all sessions. |
| Saved delivery address | Account or home → `DeliveryAddressesScreen`; choose existing address or add/update/set default. | `lib/features/orders/data/orders_api.dart:460`: `/api/auth/account/addresses`; checkout resolves an address owned by authenticated user in `orders.service.js:212`. |
| Browse / search | Home → shopping hub → activity/category → merchants → `MerchantProductsScreen`; cross-store search uses `CustomerGlobalProductSearchScreen`. | `lib/features/orders/data/orders_api.dart:604` calls `/api/commerce/search/products`; merchant/category/product APIs in route inventory. |
| Add products / variants | Product display → select available options/modifiers → add quantity to local cart; stores are grouped within cart. | `lib/features/orders/state/cart_controller.dart:159`; `lib/core/utils/product_offer_pricing.dart:29` selects variant combination or option price. |
| Multi-store cart | Add from another merchant, open `CartScreen`, review grouped items, coupon and address, then final review. | `cart_controller.dart:94` and `orders.validators.js:51` cap current checkout at **three stores**; Mimo's current `quote_order` also limits to three (`mimo.tools.js:900`). |
| Exact price / final review | Cart submits preview, shows server totals, asks confirmation, then starts selected payment or creates order. | `lib/features/orders/ui/cart_screen.dart:622`; `orders_api.dart:73` POST `/api/orders/preview`; backend `orders.service.js:339`, `orders.repo.js:3230` (group preview). |
| Cash checkout | Selected cash method → order submission after preview/confirmation. | `orders_api.dart:69` POST `/api/orders`; route requires customer (`orders.routes.js:20`). |
| Electronic checkout | Select enabled FIB/card → hosted payment / FIB screen → server checks status → order appears after confirmed payment. | `payments_api.dart:165` GET `/api/payments/methods`, `:179` POST `/api/payments/checkout`; `payments.service.js:155` creates payment from server preview. |
| Track / communicate | Orders tab → order details / live tracking; order chat and courier contact depend on actual order state and assignment. | `orders_api.dart:100` GET `/api/orders/:id/tracking`; `orders.repo.js:3967` authorizes owner/customer/courier/admin per order. Public sharing uses an expiring token (`:4022`), not an arbitrary order ID. |
| Cancel | Order details → cancel with reason, only while eligible. | `customer_orders_screen.dart:851`; POST `/api/orders/:id/cancel`; `orders.repo.js:4084`. |
| Return request | Delivered order details → request return with reason; request does not itself guarantee refund approval. | `customer_orders_screen.dart:877`; POST `/api/orders/:id/request-return`; `orders.repo.js:4183`. |
| Reorder / reviews | Reorder previous order, rate merchant/courier, review purchased product. | `orders.routes.js:37`, `:71`; current catalog/availability must be revalidated on reorder. |
| Coupons | Account/home → `CustomerCouponsHubScreen`; validate entered coupon in cart. | `/api/coupons/validate` (`orders_api.dart:520`); `coupons.repo.js:46` validates lifecycle, scope and user eligibility. |
| Support | Open support conversation/ticket, send text/attachment, attach a relevant active order/ride/service, reopen or rate. | `support.routes.js:18`; `support.repo.js:1076` builds suggestions from authenticated user's active entities. |
| Taxi | Home → `MapPage`, pickup/dropoff, fare/ride request, live ride. | `lib/pages/map_page.dart`; `/api/taxi` routes; taxi pricing is not shopping delivery pricing. |
| Services | Service marketplace → offering → request; provider workspace only for authorized providers. | `customer_home_selector_screen.dart:598`; `/api/services/public`, `/provider`, `/requests`, `/reviews`. |
| Social | Shell social tab → feed/reels/stories/profile/friends/community; messages tab → chat/calls. | `maslaki_user_shell.dart:169`; `lib/features/social/ui` and `/api/feed`, `/api/realtime` routes. |
| Cars / real estate / jobs | Home → market/listing/details; owner/provider workspace where role allows. | `customer_home_selector_screen.dart:528`, `:583`, `:640`; `/api/cars`, `/real-estate`, `/jobs`. |
| Pharmacy | Shopping pharmacy activity, pharmacist conversation, medication requests. | `customer_home_selector_screen.dart:378`; `lib/features/pharmacy/ui`; `/api/pharmacy`. |
| Notifications / favorites / upgrades / guides | Account, drawer or home shortcuts to their respective surfaces. | `customer_account_hub_screen.dart:10` imports surfaces; API route appendix covers each domain. |

## Pricing and delivery: what Mimo may actually say

1. **Read live catalog prices.** Mimo's current dependency adapter calls `commerce.repo.searchProductsGlobal`, `merchants.service.listMerchantProducts`, and `merchants.repo.getAllMerchants` (`backend/src/modules/mimo/mimo.tools.js:605`). Product base prices, discounts, variant combinations and modifier prices can differ. `products.repo.js:271` and `:465` read product and rich catalog information. Never produce a catalog price merely from memory or a static document.
2. **Exact totals come from checkout preview.** `orders.service.js:212` resolves the authenticated customer and their delivery address; `:339` calls the pricing preview. `orders.repo.js:2489` calculates subtotal after discounts + service fee + delivery fee. The final response carries the per-store and group totals.
3. **Displayed early cart figures are estimates.** `lib/core/constants/pricing.dart:1` explicitly labels them estimates: service fee 500 IQD per positive store subtotal, default delivery 1000 IQD, group cap 2000 IQD. Server `merchant-financial.logic.js:93` normalizes each merchant billing profile; service fee can be fixed or percentage (`:252`), and delivery values depend on the billing/delivery mode (`:340`). Therefore Mimo must not promise one static fee to every merchant or customer.
4. **Grouped delivery uses each store's live fee.** `orders.repo.js:350` builds the plan, preserving pickup/store/creation sequence. First store multiplier = 1; subsequent = 0.5 (`:416`). For multiple stores the cumulative customer delivery charge is capped at 2000 IQD (`:319`, `:405`). If all relevant store fees are 1000 and no free-delivery adjustment applies, this yields 1000, 1500, 2000 for one/two/three stores. This example is conditional, not a universal tariff. Single-store fee is not capped by this grouped rule.
5. **Free delivery and other offers may change the result.** `orders.repo.js:2481` and `:2877` feed free-delivery effects into the financial snapshot. The static estimate also checks `product.freeDelivery` (`cart_controller.dart:76`). The preview is the final authority.
6. **Discount eligibility is separate from discount math.** `coupons.repo.js:46` checks active/scheduled/expired/exhausted, targeted user, per-user use limit, new-customer criteria, shopping/all surface, merchant/company/global scope and minimum order. `:275` rounds percentage discounts and caps fixed discounts to eligible subtotal. Redemption is transactional (`:286`). Mimo should explain the returned validation reason, not invent a valid coupon or assume every code applies.
7. **Money unit is IQD.** Electronic checkout calls `wholeIqd` (`payments.service.js:61`) and rejects nonpositive, fractional or invalid totals. Cart/preview arithmetic is the authority even if UI rounds formatting. An exact-looking number must never hide a failed preview.

## Cancellation, returns and payment outcomes

- Customer cancellation currently updates only `pending`, `approved`, `preparing`, `courier_requested` orders owned by that user (`orders.repo.js:4102`). It releases inventory, closes assignment, and synchronizes the order group. The general owner transition rules are different (`order-flow.logic.js:70`); Mimo must use the customer rule for customer questions.
- Return request eligibility: status `delivered`, `completed` or `received_by_customer`, delivered/created timestamp within 24 hours (`orders.repo.js:4201`). It records a reason and timestamp; this code does not promise every request will be accepted.
- `/api/payments/methods` reports cash available and FIB/card availability according to configured clients (`payments.service.js:142`). A declared method is not proof it is enabled in production.
- Electronic order amount is server-derived and order creation follows provider-confirmed paid status (`payments.service.js:173`, `:410`). A client redirect/callback alone is not proof that payment succeeded.
- FIB automatic refund path exists for paid checkout that cannot create an order, late paid cancellation, and qualifying full order-group cancellation. The internal automatic deadline is 23.5 hours after payment (`payments.service.js:27`, `:372`). This is a provider processing path, not a blanket shopping returns policy.
- Card refunds require manual support review because the configured card client exposes no refund API (`payments.service.js:350`). Partial cancellation, expired automatic window, rejected/stuck refunds and other mismatches enter review. Mimo must consult the checkout status or direct the user to support instead of claiming funds were returned.
- Mimo must never request card credentials, PIN or OTP to resolve a payment. User-visible payment status can be read without forwarding private gateway tokens.

## Tracking, availability and support boundaries

- Order status comes from `customer_order` through authenticated `listCustomerOrders` (`orders.repo.js:3710`) or the authorized tracking snapshot (`:3884`, `:3967`). Do not read a different customer's order based only on an ID supplied in chat.
- Preparation/delivery estimates are stored on the order (`orders.repo.js:4894`); merchant averages can also be computed from history (`merchants.repo.js:1103`). They are estimates, not guaranteed arrival timestamps. If no order-specific current estimate exists, Mimo should say it is unavailable.
- `support.repo.js:1076` returns only the user's active orders, rides and service requests as link suggestions. Creating a ticket or escalating should respect the existing consent rule (`mimo.tools.js:409`) and never claim a human was contacted until the operation succeeds.
- Realtime, notification, permission and session errors have dedicated network/UI paths. Diagnosing one user's issue requires its actual error/status; generic recovery guidance must not imply the root cause is known.

## Findings that need confirmation or Mimo-only remediation

1. Current checkout supports at most **three** stores. Earlier conversational examples mentioned five; there is no source evidence for five-store customer checkout. Keep knowledge aligned to three until the business deliberately changes it.
2. `quote_order` currently accepts product IDs/quantities but does not preserve variant selections/modifiers (`mimo.tools.js:899`). A quote for a customizable product should obtain the required selections or explicitly state it is incomplete; avoid describing a base-product quote as exact for a selected variant.
3. The return-request endpoint exists but a complete published product-specific returns/refund policy was not discovered. Distinguish endpoint eligibility from commercial promises. Do not create additional deadlines or guarantees.
4. The payment and Mimo files contain existing uncommitted work. This inventory describes the current tree, not the last release. Production feature/configuration status needs separate runtime evidence.
5. Mimo's current `my_recent_orders` tool returns up to five statuses/totals, but no dedicated ETA/tracking data (`mimo.tools.js:883`). Precise ETA answers need a tool that reads the existing authorized tracking data.
6. Mimo's current section handler does not include direct `addresses`, `account`, `support`, `payment`, or `messages` keys. Existing app screens are available, but adding those Mimo action handlers is a Mimo navigation task; until then use working parent destinations and accurate steps.

## Inventory interpretation

The screen appendix is generated from public widget classes and screen/page/shell/sheet/dialog source names. It includes reusable sheets and gated administration surfaces; it is deliberately a superset of navigable customer screens. The API appendix lists static Express registration declarations and mount prefixes, including administrative endpoints. Middleware, role checks and service ownership checks remain authoritative. Neither appendix proves production availability.
