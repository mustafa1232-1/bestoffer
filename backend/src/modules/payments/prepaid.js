/**
 * Prepaid (electronic) orders: the customer already paid through the app, so
 * the courier must collect NOTHING at the door. order_group.payment_status is
 * the source of truth ('paid' only for orders created after a confirmed
 * electronic payment).
 */
export async function isOrderGroupPrepaidTx(client, orderGroupId) {
  if (!orderGroupId) return false;
  const r = await client.query(
    `SELECT payment_status FROM order_group WHERE id = $1`,
    [Number(orderGroupId)]
  );
  return String(r.rows[0]?.payment_status || "") === "paid";
}

/** Prepaid → the courier must report 0 received from the customer. */
export function assertNoCashForPrepaid(prepaid, customerReceivedActual, AppError) {
  if (prepaid && Number(customerReceivedActual) > 0) {
    throw new AppError("PREPAID_ORDER_NO_CASH", { status: 400 });
  }
}
