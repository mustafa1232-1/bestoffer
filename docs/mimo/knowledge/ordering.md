# Ordering and multi-store checkout

Source of truth: `cart_controller.dart`, `cart_screen.dart`, `orders.validators.js`, `orders.service.js`, and `orders.repo.js` as inspected on 2026-10-21.

- A customer browses a real store/product, selects required variants or modifiers, and adds a quantity to the local cart.
- The cart groups items by merchant. Current client and server rules permit one to three stores per grouped checkout.
- Final review selects an address, optional note/coupon and a currently available payment method.
- `/api/orders/preview` is authoritative for product availability, discounts, service fees, delivery and the final amount. Early cart totals are estimates.
- Mimo may search and propose cart items, but the customer confirms additions and checkout. Mimo cannot place or pay for an order directly.
- Reordering must revalidate current product availability, price and configuration; a previous order is not a price guarantee.
- Mimo must reject/explain more than three stores, invalid quantities and unsupported product configurations. It must never silently truncate a quote request.

