/**
 * Purpose:
 * Persistence for live carts. The customer phone is deliberately never
 * selected here: nobody contacts a customer before they order.
 */
import { pool, q } from "../../config/db.js";
import {
  LIVE_CART_LIMITS,
  diffLines,
  nextStage,
  summarize,
} from "./live-carts.logic.js";

const LOCK_NAMESPACE = 719_251;

async function transaction(run) {
  const client = await pool.connect();
  try {
    await client.query("BEGIN");
    const out = await run(client);
    await client.query("COMMIT");
    return out;
  } catch (error) {
    await client.query("ROLLBACK").catch(() => {});
    throw error;
  } finally {
    client.release();
  }
}

function lockCustomer(client, userId) {
  return client.query(
    `SELECT pg_advisory_xact_lock($1::int, hashtext($2::text))`,
    [LOCK_NAMESPACE, String(userId)]
  );
}

/** Names/images come from our catalogue; lines with a foreign product are dropped. */
async function attachCatalog(client, lines) {
  if (!lines.length) return [];
  const result = await client.query(
    `SELECT p.id, p.merchant_id, p.name, p.image_url, m.name AS merchant_name
       FROM product p JOIN merchant m ON m.id = p.merchant_id
      WHERE p.id = ANY($1::bigint[])`,
    [lines.map((line) => line.productId)]
  );
  const byId = new Map(result.rows.map((row) => [Number(row.id), row]));
  return lines.flatMap((line) => {
    const row = byId.get(line.productId);
    if (!row || Number(row.merchant_id) !== line.merchantId) return [];
    const { optionsKey: _optionsKey, ...rest } = line;
    return [
      {
        ...rest,
        productName: row.name,
        imageUrl: row.image_url || null,
        merchantName: row.merchant_name,
      },
    ];
  });
}

async function findOpenCart(client, userId) {
  const r = await client.query(
    `SELECT *, EXTRACT(EPOCH FROM (NOW() - started_at))::int AS age_seconds
       FROM live_cart
      WHERE customer_user_id = $1
        AND status IN ('active','emptied')
        AND last_activity_at > NOW() - ($2::int * INTERVAL '1 minute')
        -- an order placed after an emptied cart closes that shopping trip
        AND NOT EXISTS (
          SELECT 1 FROM live_cart later
           WHERE later.customer_user_id = $1 AND later.id > live_cart.id)
      ORDER BY id DESC
      LIMIT 1`,
    [userId, LIVE_CART_LIMITS.idleMinutes]
  );
  return r.rows[0] || null;
}

export async function syncCart({ userId, clientId, seq, signal, lines }) {
  return transaction(async (client) => {
    await lockCustomer(client, userId);

    // Out-of-order delivery from the same app run never rolls the cart back.
    const last = (
      await client.query(
        `SELECT id, status, client_id, client_seq, items, cleared_at,
                closed_at > NOW() - ($2::int * INTERVAL '1 minute') AS recent
           FROM live_cart
          WHERE customer_user_id = $1 ORDER BY id DESC LIMIT 1`,
        [userId, LIVE_CART_LIMITS.idleMinutes]
      )
    ).rows[0];
    if (last && last.client_id === clientId && Number(last.client_seq) >= seq) {
      return { cart: null, stale: true };
    }

    let cart = await findOpenCart(client, userId);
    const next = await attachCatalog(client, lines);
    if (last?.status === "converted" && last.recent && !last.cleared_at) {
      // The app may still hold the basket it already ordered (killed during an
      // electronic payment, late retry): that is not a new shopping trip.
      if (!next.length) {
        await client.query(`UPDATE live_cart SET cleared_at = NOW() WHERE id = $1`, [last.id]);
        return { cart: null };
      }
      if (diffLines(last.items, next).length === 0) return { cart: null };
    }
    if ((!cart || cart.status === "emptied") && (!next.length || signal === "dwell")) {
      return { cart: null };
    }

    if (!cart) {
      // An older active cart past the idle window is over.
      await client.query(
        `UPDATE live_cart SET status = 'abandoned', closed_at = NOW()
          WHERE customer_user_id = $1 AND status = 'active'`,
        [userId]
      );
      cart = (
        await client.query(
          `INSERT INTO live_cart (customer_user_id) VALUES ($1)
           RETURNING *, 0 AS age_seconds`,
          [userId]
        )
      ).rows[0];
    }

    const removed = new Set(
      (
        await client.query(
          `SELECT DISTINCT line_key FROM live_cart_event
            WHERE cart_id = $1 AND action = 'removed'`,
          [cart.id]
        )
      ).rows.map((row) => row.line_key)
    );
    const events = diffLines(cart.items, next, removed);
    for (const event of events) {
      await client.query(
        `INSERT INTO live_cart_event
           (cart_id, action, line_key, merchant_id, product_id, product_name,
            options_label, quantity_before, quantity_after)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9)`,
        [
          cart.id,
          event.action,
          event.line.key,
          event.line.merchantId,
          event.line.productId,
          event.line.productName,
          event.line.optionsLabel || null,
          event.before,
          event.after,
        ]
      );
    }

    const stage = next.length
      ? nextStage(cart.stage, signal, { ageSeconds: Number(cart.age_seconds) })
      : cart.stage;
    const totals = summarize(next);
    const touched =
      events.length > 0 || signal === "cart_opened" || signal === "checkout";
    const opened = next.length > 0 && (signal === "cart_opened" || signal === "checkout");
    const dwelled =
      next.length > 0 &&
      signal === "dwell" &&
      Number(cart.age_seconds) >= LIVE_CART_LIMITS.dwellSeconds;
    const updated = (
      await client.query(
        `UPDATE live_cart SET
           status = $2::varchar,
           stage = $3::varchar,
           client_id = $4, client_seq = $5,
           items = $6::jsonb,
           -- kept while emptied so an order placed seconds ago can still match
           merchant_ids = CASE WHEN $2::varchar = 'active' THEN $7::bigint[] ELSE merchant_ids END,
           items_count = $8, estimated_subtotal = $9,
           change_count = change_count + $10::int,
           last_activity_at = CASE WHEN $11::boolean THEN NOW() ELSE last_activity_at END,
           serious_at = CASE WHEN $3::varchar <> 'browsing' THEN COALESCE(serious_at, NOW()) ELSE serious_at END,
           checkout_at = CASE WHEN $3::varchar = 'checkout' THEN COALESCE(checkout_at, NOW()) ELSE checkout_at END,
           opened_at = CASE WHEN $12::boolean THEN COALESCE(opened_at, NOW()) ELSE opened_at END,
           dwelled_at = CASE WHEN $13::boolean THEN COALESCE(dwelled_at, NOW()) ELSE dwelled_at END,
           closed_at = CASE WHEN $2::varchar = 'active' THEN NULL ELSE NOW() END
         WHERE id = $1 RETURNING *`,
        [
          cart.id,
          next.length ? "active" : "emptied",
          stage,
          clientId,
          seq,
          JSON.stringify(next),
          totals.merchantIds,
          totals.itemsCount,
          totals.estimatedSubtotal,
          events.length,
          touched,
          opened,
          dwelled,
        ]
      )
    ).rows[0];
    return { cart: updated, events };
  });
}

/**
 * Atomically takes the right to alert staff: at most one "someone is filling a
 * cart" and one "about to order" per cart. Reaching checkout consumes both.
 * Staying a minute without opening the cart is never worth an alert.
 */
export async function claimAlert(cartId, { notifyFrom = "opened" } = {}) {
  const checkout = await q(
    `UPDATE live_cart SET checkout_alerted_at = NOW(), alerted_at = COALESCE(alerted_at, NOW())
      WHERE id = $1 AND status = 'active' AND stage = 'checkout' AND checkout_alerted_at IS NULL
      RETURNING *`,
    [cartId]
  );
  if (checkout.rows[0]) return { kind: "checkout", cart: checkout.rows[0] };
  const first = await q(
    `UPDATE live_cart SET alerted_at = NOW()
      WHERE id = $1 AND status = 'active' AND alerted_at IS NULL
        AND ($2::boolean OR opened_at IS NOT NULL)
      RETURNING *`,
    [cartId, notifyFrom === "browsing"]
  );
  return first.rows[0] ? { kind: "started", cart: first.rows[0] } : null;
}

export async function getCustomerName(userId) {
  const r = await q(`SELECT full_name FROM app_user WHERE id = $1`, [userId]);
  return r.rows[0]?.full_name || null;
}

export async function markConverted({ userId, orderIds, merchantIds }) {
  return transaction(async (client) => {
    await lockCustomer(client, userId);
    const r = await client.query(
      `UPDATE live_cart SET status = 'converted', closed_at = NOW(),
              converted_order_ids = $2::bigint[],
              stage = 'checkout',
              serious_at = COALESCE(serious_at, NOW()),
              opened_at = COALESCE(opened_at, NOW()),
              checkout_at = COALESCE(checkout_at, NOW())
        WHERE customer_user_id = $1
          AND merchant_ids && $3::bigint[]
          AND (status = 'active'
               OR (status = 'emptied' AND closed_at > NOW() - INTERVAL '2 minutes'))
        RETURNING id`,
      [userId, orderIds, merchantIds]
    );
    return r.rows.map((row) => Number(row.id));
  });
}

const PUBLIC_COLUMNS = `
  c.id, c.status, c.stage, c.items, c.items_count, c.estimated_subtotal,
  c.change_count, c.started_at, c.last_activity_at, c.serious_at, c.checkout_at,
  c.closed_at, c.converted_order_ids, c.opened_at,
  c.handled_by_user_id, c.handled_at,
  (SELECT h.full_name FROM app_user h WHERE h.id = c.handled_by_user_id) AS handled_by_name,
  u.full_name AS customer_name, u.block AS customer_block,
  u.building_number AS customer_building,
  (SELECT COUNT(*)::int FROM customer_order o
    WHERE o.customer_user_id = c.customer_user_id AND o.delivered_at IS NOT NULL) AS delivered_orders,
  (SELECT COUNT(*)::int FROM customer_order o
    WHERE o.customer_user_id = c.customer_user_id AND o.status::text LIKE 'cancelled%') AS cancelled_orders`;

export async function listCarts({ scope, stage, limit }) {
  const r = await q(
    `SELECT ${PUBLIC_COLUMNS}
       FROM live_cart c LEFT JOIN app_user u ON u.id = c.customer_user_id
      WHERE (CASE WHEN $1::text = 'active'
                  THEN c.status = 'active'
                       AND c.last_activity_at > NOW() - ($4::int * INTERVAL '1 minute')
                  ELSE c.status <> 'active' AND c.customer_user_id IS NOT NULL END)
        AND ($2::text IS NULL OR c.stage = $2::text)
      ORDER BY
        CASE WHEN $1::text <> 'active' THEN 0
             WHEN c.stage = 'checkout' THEN 0
             WHEN c.stage = 'serious' THEN 1 ELSE 2 END,
        COALESCE(c.closed_at, c.last_activity_at) DESC, c.id DESC
      LIMIT $3`,
    [scope, stage, limit, LIVE_CART_LIMITS.idleMinutes]
  );
  return r.rows;
}

export async function getCart(cartId) {
  const r = await q(
    `SELECT ${PUBLIC_COLUMNS}
       FROM live_cart c LEFT JOIN app_user u ON u.id = c.customer_user_id
      WHERE c.id = $1 AND c.customer_user_id IS NOT NULL`,
    [cartId]
  );
  return r.rows[0] || null;
}

export async function listEvents(cartId, limit = 100) {
  const r = await q(
    `SELECT * FROM live_cart_event WHERE cart_id = $1 ORDER BY id DESC LIMIT $2`,
    [cartId, limit]
  );
  return r.rows;
}

/** Last few changes for many carts at once (list screen). */
export async function listRecentEvents(cartIds, perCart = 4) {
  const out = new Map();
  if (!cartIds.length) return out;
  const r = await q(
    `SELECT * FROM (
       SELECT e.*, ROW_NUMBER() OVER (PARTITION BY cart_id ORDER BY id DESC) AS rn
         FROM live_cart_event e WHERE cart_id = ANY($1::bigint[])) t
      WHERE rn <= $2 ORDER BY cart_id, id DESC`,
    [cartIds, perCart]
  );
  for (const row of r.rows) {
    const key = Number(row.cart_id);
    if (!out.has(key)) out.set(key, []);
    out.get(key).push(row);
  }
  return out;
}

export async function getCounters() {
  const r = await q(
    `SELECT COUNT(*)::int AS active,
            COUNT(*) FILTER (WHERE stage = 'serious')::int AS serious,
            COUNT(*) FILTER (WHERE stage = 'checkout')::int AS at_checkout
       FROM live_cart
      WHERE status = 'active'
        AND last_activity_at > NOW() - ($1::int * INTERVAL '1 minute')`,
    [LIVE_CART_LIMITS.idleMinutes]
  );
  const row = r.rows[0] || {};
  return {
    activeCarts: row.active || 0,
    seriousCarts: row.serious || 0,
    cartsAtCheckout: row.at_checkout || 0,
  };
}

/**
 * Finished carts: of those that reached a step, how many became an order, and
 * how long after reaching it. "stayed" = a minute in the app, never opened.
 */
export async function getStats(days = 14) {
  const r = await q(
    `WITH finished AS (
       SELECT * FROM live_cart
        WHERE status <> 'active' AND started_at > NOW() - ($1::int * INTERVAL '1 day')),
     reached AS (
       SELECT 'browsing' AS stage, started_at AS at, status, closed_at FROM finished
       UNION ALL
       SELECT 'stayed', dwelled_at, status, closed_at FROM finished
        WHERE dwelled_at IS NOT NULL AND opened_at IS NULL
       UNION ALL
       SELECT 'opened', opened_at, status, closed_at FROM finished WHERE opened_at IS NOT NULL
       UNION ALL
       SELECT 'checkout', checkout_at, status, closed_at FROM finished WHERE checkout_at IS NOT NULL)
     SELECT stage, COUNT(*)::int AS total,
            COUNT(*) FILTER (WHERE status = 'converted')::int AS converted,
            PERCENTILE_CONT(0.5) WITHIN GROUP (
              ORDER BY EXTRACT(EPOCH FROM (closed_at - at))::float8)
              FILTER (WHERE status = 'converted') AS median_seconds_to_order
       FROM reached GROUP BY stage`,
    [days]
  );
  return r.rows;
}

/** First staff member wins; repeating your own claim is fine. */
export async function claimHandling({ cartId, actorUserId }) {
  const r = await q(
    `UPDATE live_cart SET handled_by_user_id = $2, handled_at = COALESCE(handled_at, NOW())
      WHERE id = $1 AND status = 'active' AND customer_user_id IS NOT NULL
        AND (handled_by_user_id IS NULL OR handled_by_user_id = $2)
      RETURNING id`,
    [cartId, actorUserId]
  );
  return r.rowCount > 0;
}

export async function releaseHandling({ cartId, actorUserId, isSuperAdmin }) {
  const r = await q(
    `UPDATE live_cart SET handled_by_user_id = NULL, handled_at = NULL
      WHERE id = $1 AND status = 'active'
        AND (handled_by_user_id = $2 OR ($3::boolean AND handled_by_user_id IS NOT NULL))
      RETURNING id`,
    [cartId, actorUserId, isSuperAdmin]
  );
  return r.rowCount > 0;
}

export async function closeIdleCarts() {
  const r = await q(
    `UPDATE live_cart SET status = 'abandoned', closed_at = NOW()
      WHERE status = 'active' AND last_activity_at <= NOW() - ($1::int * INTERVAL '1 minute')`,
    [LIVE_CART_LIMITS.idleMinutes]
  );
  return r.rowCount;
}

/**
 * Claims abandoned carts that deserve one reminder push: the customer showed
 * intent (opened the cart or reached checkout), did not order afterwards, and
 * got no other cart reminder in the last day. Claimed atomically so two
 * workers never remind twice. Quiet hours (Baghdad 23:00-09:00) are skipped;
 * a cart is only eligible for 2 hours after it was abandoned.
 */
export async function claimCartReminders({ limit = 50 } = {}) {
  const r = await q(
    `UPDATE live_cart lc SET reminder_sent_at = NOW()
      WHERE lc.id IN (
        SELECT c.id FROM live_cart c
         WHERE c.status = 'abandoned'
           AND c.reminder_sent_at IS NULL
           AND c.customer_user_id IS NOT NULL
           AND c.items_count > 0
           AND c.stage IN ('serious', 'checkout')
           AND c.closed_at >= NOW() - INTERVAL '2 hours'
           AND c.closed_at <= NOW() - INTERVAL '15 minutes'
           AND EXTRACT(HOUR FROM NOW() AT TIME ZONE 'Asia/Baghdad') BETWEEN 9 AND 22
           AND NOT EXISTS (
             SELECT 1 FROM customer_order o
              WHERE o.customer_user_id = c.customer_user_id
                AND o.created_at >= c.started_at
           )
           AND NOT EXISTS (
             SELECT 1 FROM live_cart p
              WHERE p.customer_user_id = c.customer_user_id
                AND p.reminder_sent_at >= NOW() - INTERVAL '24 hours'
           )
         ORDER BY c.closed_at
         LIMIT $1
         FOR UPDATE SKIP LOCKED
      )
      RETURNING lc.id, lc.customer_user_id, lc.items_count`,
    [limit]
  );
  return r.rows;
}

/** Old carts become nameless statistics: no customer, order link or history. */
export async function anonymizeOldCarts() {
  return transaction(async (client) => {
    const ids = (
      await client.query(
        `SELECT id FROM live_cart
          WHERE anonymized_at IS NULL AND closed_at < NOW() - ($1::int * INTERVAL '1 day')
          ORDER BY id LIMIT 500 FOR UPDATE SKIP LOCKED`,
        [LIVE_CART_LIMITS.anonymizeAfterDays]
      )
    ).rows.map((row) => row.id);
    if (!ids.length) return 0;
    await client.query(`DELETE FROM live_cart_event WHERE cart_id = ANY($1::bigint[])`, [ids]);
    await client.query(
      `UPDATE live_cart SET customer_user_id = NULL, client_id = NULL,
              converted_order_ids = '{}', handled_by_user_id = NULL,
              anonymized_at = NOW()
        WHERE id = ANY($1::bigint[])`,
      [ids]
    );
    // Alerts in the staff inbox carry the customer's name: same retention.
    await client.query(
      `DELETE FROM app_notification
        WHERE type IN ('admin_live_cart_started','admin_live_cart_checkout')
          AND (payload->>'liveCartId') = ANY($1::text[])`,
      [ids.map(String)]
    );
    return ids.length;
  });
}
