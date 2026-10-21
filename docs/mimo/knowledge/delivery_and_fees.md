# Delivery and fees

Source of truth: grouped-delivery and order-preview logic in `orders.repo.js`, billing logic in `merchant-financial.logic.js`, and the cart presentation.

- Exact delivery and service fees come from the authenticated server preview for the selected address and stores.
- In grouped multi-store delivery, the first store uses its full live delivery fee multiplier; later stores use half. The cumulative group delivery charge is capped at 2,000 IQD.
- If every relevant store has a 1,000-IQD base fee and no offer changes it, one/two/three stores produce the familiar 1,000/1,500/2,000-IQD example. This is conditional, not a universal tariff.
- Free-delivery offers and merchant billing profiles can change the result. A single-store fee is not made universally 1,000 IQD by the grouped cap rule.
- Service fees can vary by billing profile. Mimo must not quote a fixed service fee from memory.
- Multi-store orders are represented as one grouped delivery flow with multiple pickup stops. Mimo should not promise independent couriers or separate arrivals without live assignment evidence.

