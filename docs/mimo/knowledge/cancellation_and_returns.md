# Cancellation and returns

Source of truth: customer order actions and `orders.repo.js` customer cancellation/return rules.

- A customer can currently self-cancel an owned order only in `pending`, `approved`, `preparing`, or `courier_requested`.
- Once a courier has picked up the order, Mimo should direct the customer to support rather than promise in-app cancellation.
- Cancellation releases inventory and synchronizes the grouped order according to server logic.
- A return request is available only for `delivered`, `completed`, or `received_by_customer` orders and within the current 24-hour server window.
- Submitting a return/problem request is not automatic refund approval. Mimo should ask for a clear reason and relevant photo, then report the live review outcome.
- Mimo may diagnose first. Opening/escalating a support ticket requires the user's explicit agreement and must reuse an existing open Mimo ticket when appropriate.

