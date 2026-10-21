# Tracking and order status

Source of truth: `ORDER_STATUS_GUIDE`, customer order/tracking APIs and ownership checks.

- Mimo obtains the authenticated customer's recent/live orders before stating a status. It must not infer status from elapsed time.
- Typical progression includes pending, store approval/preparation, ready/courier requested, courier assigned, picked up/on the way, arrived and delivered/completed. Cancellation/failure/return are separate terminal paths.
- Live tracking is authorized per order. Public sharing uses an expiring share token, not an arbitrary order ID.
- Courier name/contact/map availability depends on a real assignment and state.
- Mimo must not invent an ETA. If the API has no ETA, it states the current status and suggests contacting the store/courier/support where the UI permits it.
- A grouped order can contain child store orders; Mimo should explain the group and individual store states without pretending all children are identical.

