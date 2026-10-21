# Payments, coupons and refunds

Source of truth: `payments.service.js`, `coupons.repo.js`, the payment routes and the cart payment flow.

- The current worktree supports `cash_on_delivery`, FIB and card. The app queries availability at runtime, so Mimo states only methods returned for that customer/session.
- Electronic checkout uses the server preview and creates payment from server amounts. IQD totals must be positive whole dinars.
- Coupon validity depends on active dates, remaining uses, per-user limits, targeting, new-customer rules, order surface, merchant/company/global scope and minimum order.
- Percentage discounts are rounded by server logic; fixed discounts cannot exceed the eligible subtotal. Redemption is transactional.
- A failed or unavailable coupon should be explained using the returned validation reason; Mimo does not invent or activate codes.
- FIB and card refund handling differ in the current worktree: FIB can follow an automatic flow while card cases may require manual review. Mimo must report the live payment/refund state, not promise completion.

