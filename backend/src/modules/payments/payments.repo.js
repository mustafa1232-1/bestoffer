import { q } from "../../config/db.js";

/**
 * Data access for payment_checkout (see sql/237_payment_checkout.sql).
 * Every status change goes through transition(): an atomic
 * "UPDATE … WHERE status = ANY(from)" so concurrent workers (FIB callback,
 * app polling, background sweeper) can never apply the same step twice.
 */

const FIELD_COLUMNS = {
  status: "status",
  providerPaymentId: "provider_payment_id",
  providerStatus: "provider_status",
  readableCode: "readable_code",
  qrCode: "qr_code",
  personalAppLink: "personal_app_link",
  businessAppLink: "business_app_link",
  corporateAppLink: "corporate_app_link",
  validUntil: "valid_until",
  decliningReason: "declining_reason",
  paidAt: "paid_at",
  paidByName: "paid_by_name",
  paidByIban: "paid_by_iban",
  orderGroupId: "order_group_id",
  failureCode: "failure_code",
  refundReason: "refund_reason",
  refundRequestedAt: "refund_requested_at",
  refundedAt: "refunded_at",
  reviewNote: "review_note",
  lastCheckedAt: "last_checked_at",
  providerOrderRef: "provider_order_ref",
  redirectUrl: "redirect_url",
  cardMasked: "card_masked",
  authorizationCode: "authorization_code",
  providerReference: "provider_reference",
};

function setClause(fields, startIndex) {
  const parts = [];
  const values = [];
  for (const [key, value] of Object.entries(fields || {})) {
    const column = FIELD_COLUMNS[key];
    if (!column || value === undefined) continue;
    values.push(value);
    parts.push(`${column} = $${startIndex + values.length - 1}`);
  }
  return { parts, values };
}

export async function insertCheckout(row) {
  const r = await q(
    `INSERT INTO payment_checkout
       (public_id, customer_user_id, provider, status, amount_iqd, currency,
        checkout_payload, preview_totals, idempotency_key, callback_token)
     VALUES ($1,$2,$3,'awaiting_payment',$4,'IQD',$5::jsonb,$6::jsonb,$7,$8)
     ON CONFLICT (customer_user_id, idempotency_key) DO NOTHING
     RETURNING *`,
    [
      row.publicId,
      Number(row.customerUserId),
      row.provider,
      Number(row.amountIqd),
      JSON.stringify(row.payload),
      JSON.stringify(row.previewTotals || {}),
      row.idempotencyKey,
      row.callbackToken,
    ]
  );
  return r.rows[0] || null;
}

export async function findByIdempotencyKey(customerUserId, idempotencyKey) {
  const r = await q(
    `SELECT * FROM payment_checkout WHERE customer_user_id = $1 AND idempotency_key = $2`,
    [Number(customerUserId), String(idempotencyKey)]
  );
  return r.rows[0] || null;
}

export async function getById(id) {
  const r = await q(`SELECT * FROM payment_checkout WHERE id = $1`, [Number(id)]);
  return r.rows[0] || null;
}

export async function getByPublicId(publicId) {
  const r = await q(`SELECT * FROM payment_checkout WHERE public_id = $1`, [String(publicId)]);
  return r.rows[0] || null;
}

export async function getByProviderPaymentId(providerPaymentId) {
  const r = await q(`SELECT * FROM payment_checkout WHERE provider_payment_id = $1`, [String(providerPaymentId)]);
  return r.rows[0] || null;
}

/**
 * Atomically moves the checkout from one of [from] to [to] (plus fields).
 * Returns the updated row, or null when it was not in a [from] status anymore.
 */
export async function transition(id, from, to, fields = {}) {
  const { parts, values } = setClause({ ...fields, status: to }, 3);
  const r = await q(
    `UPDATE payment_checkout
        SET ${parts.join(", ")}, updated_at = NOW()
      WHERE id = $1 AND status = ANY($2::text[])
      RETURNING *`,
    [Number(id), from, ...values]
  );
  return r.rows[0] || null;
}

/** Updates non-status fields (provider data, last check) without a transition. */
export async function updateFields(id, fields = {}, { incrementAttempts = false } = {}) {
  const { parts, values } = setClause(fields, 2);
  if (incrementAttempts) parts.push("check_attempts = check_attempts + 1");
  if (!parts.length) return getById(id);
  const r = await q(
    `UPDATE payment_checkout SET ${parts.join(", ")}, updated_at = NOW()
      WHERE id = $1 RETURNING *`,
    [Number(id), ...values]
  );
  return r.rows[0] || null;
}

/** The customer's other checkouts still waiting for payment. */
export async function listOtherAwaiting(customerUserId, exceptId) {
  const r = await q(
    `SELECT * FROM payment_checkout
      WHERE customer_user_id = $1 AND id <> $2 AND status = 'awaiting_payment'`,
    [Number(customerUserId), Number(exceptId)]
  );
  return r.rows;
}

export async function findOrderGroupByCheckout(checkoutId) {
  const r = await q(
    `SELECT id, total_amount FROM order_group WHERE payment_checkout_id = $1`,
    [Number(checkoutId)]
  );
  return r.rows[0] || null;
}

export async function listGroupChildren(orderGroupId) {
  const r = await q(
    `SELECT id, status, total_amount FROM customer_order WHERE order_group_id = $1 ORDER BY id`,
    [Number(orderGroupId)]
  );
  return r.rows;
}

export async function updateOrderGroupPaymentStatus(orderGroupId, status) {
  const allowed = new Set(["paid", "refund_pending", "refund_review", "refunded"]);
  const normalized = String(status || "").trim().toLowerCase();
  if (!allowed.has(normalized)) throw new TypeError("INVALID_ORDER_GROUP_PAYMENT_STATUS");
  const r = await q(
    `UPDATE order_group
        SET payment_status = $2, updated_at = NOW()
      WHERE id = $1
      RETURNING id, payment_status`,
    [Number(orderGroupId), normalized]
  );
  return r.rows[0] || null;
}

/**
 * Work for the background sweeper:
 *  - unpaid / cancelled-but-not-yet-declined payments (≤ 40 min old) to re-check
 *  - stuck steps (paid, creating_order) and pending refunds
 *  - paid orders whose children became cancelled, at any age: refund inside
 *    the provider window or raise a manual-review alert after it
 */
export async function listForSweep({ limit = 100 } = {}) {
  const r = await q(
    `SELECT * FROM payment_checkout
      WHERE (
              status = 'awaiting_payment'
              AND created_at > NOW() - CASE WHEN provider = 'fib_card' THEN INTERVAL '4 hours' ELSE INTERVAL '60 minutes' END
              AND (last_checked_at IS NULL OR last_checked_at < NOW() - INTERVAL '12 seconds')
            )
         OR (
              status = 'cancelled'
              AND provider_payment_id IS NOT NULL
              AND COALESCE(provider_status, '') <> 'DECLINED'
              AND created_at > NOW() - CASE WHEN provider = 'fib_card' THEN INTERVAL '4 hours' ELSE INTERVAL '60 minutes' END
              AND (last_checked_at IS NULL OR last_checked_at < NOW() - INTERVAL '12 seconds')
            )
         OR (
              -- closed card payments: watch for a late success (no cancel API)
              status = 'declined' AND provider = 'fib_card' AND provider_payment_id IS NOT NULL
              AND created_at > NOW() - INTERVAL '3 hours 30 minutes'
              AND (last_checked_at IS NULL OR last_checked_at < NOW() - INTERVAL '60 seconds')
            )
         OR (status = 'awaiting_payment' AND provider_payment_id IS NULL
              AND created_at < NOW() - INTERVAL '2 minutes')
         OR (status = 'paid' AND updated_at < NOW() - INTERVAL '20 seconds')
         OR (status = 'creating_order' AND updated_at < NOW() - INTERVAL '2 minutes')
         OR (
              status = 'refund_pending'
              AND (last_checked_at IS NULL OR last_checked_at < NOW() - INTERVAL '30 seconds')
            )
         OR (
              status = 'order_created'
              AND EXISTS (
                SELECT 1
                  FROM customer_order cancelled_child
                 WHERE cancelled_child.order_group_id = payment_checkout.order_group_id
                   AND cancelled_child.status IN (
                     'cancelled', 'cancelled_by_customer', 'cancelled_by_store',
                     'cancelled_by_admin'
                   )
              )
              AND (last_checked_at IS NULL OR last_checked_at < NOW() - INTERVAL '60 seconds')
            )
      ORDER BY updated_at ASC
      LIMIT $1`,
    [Math.max(1, Math.min(500, Number(limit) || 100))]
  );
  return r.rows;
}

/** Admin list (newest first), optionally by status. QR images excluded. */
export async function listForAdmin({ status = null, limit = 100, offset = 0 } = {}) {
  const r = await q(
    `SELECT id, public_id, customer_user_id, provider, status, amount_iqd, currency,
            provider_payment_id, provider_status, declining_reason, paid_at, paid_by_name,
            card_masked, authorization_code, provider_reference,
            order_group_id, failure_code, refund_reason, refund_requested_at, refunded_at,
            review_note, created_at, updated_at
       FROM payment_checkout
      WHERE ($1::text IS NULL OR status = $1)
      ORDER BY created_at DESC
      LIMIT $2 OFFSET $3`,
    [status, Math.max(1, Math.min(200, Number(limit) || 100)), Math.max(0, Number(offset) || 0)]
  );
  return r.rows;
}

/** Money-safety alert for the operations team (best effort, deduplicated). */
export async function raiseAlert({ checkoutId, eventType, title, details = {}, severity = "high", customerUserId = null }) {
  try {
    await q(
      `INSERT INTO ops_alert
         (source, event_type, severity, title, details, dedupe_key, affected_user_id, affected_role, entity_type, entity_id)
       VALUES ('payments', $1, $2, $3, $4::jsonb, $5, $6, 'user', 'payment_checkout', $7)`,
      [
        String(eventType),
        String(severity),
        String(title).slice(0, 240),
        JSON.stringify(details),
        `payment:${Number(checkoutId)}:${eventType}`.slice(0, 160),
        customerUserId ? Number(customerUserId) : null,
        Number(checkoutId),
      ]
    );
  } catch (error) {
    // Duplicate dedupe keys or an unmigrated ops table must never break payments.
    if (String(error?.code) !== "23505") {
      console.error("[payments] ops alert failed:", error?.message || error);
    }
  }
}
