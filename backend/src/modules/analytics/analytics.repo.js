import { q } from "../../config/db.js";
import { createManyNotifications } from "../notifications/notifications.repo.js";

function periodStart(range) {
  if (range === "day") {
    return "(DATE_TRUNC('day', NOW() AT TIME ZONE 'Asia/Baghdad') AT TIME ZONE 'Asia/Baghdad')";
  }
  if (range === "week") {
    return "(DATE_TRUNC('week', NOW() AT TIME ZONE 'Asia/Baghdad') AT TIME ZONE 'Asia/Baghdad')";
  }
  if (range === "month") {
    return "(DATE_TRUNC('month', NOW() AT TIME ZONE 'Asia/Baghdad') AT TIME ZONE 'Asia/Baghdad')";
  }
  if (range === "year") {
    return "(DATE_TRUNC('year', NOW() AT TIME ZONE 'Asia/Baghdad') AT TIME ZONE 'Asia/Baghdad')";
  }
  return null;
}

export const __analyticsRepoTestables = Object.freeze({
  periodStart,
});

async function queryTotals(whereSql, whereParams, timeColumn = "o.created_at") {
  const ranges = ["day", "week", "month", "year", "all"];
  const out = {};

  for (const range of ranges) {
    const since = periodStart(range);
    const r = await q(
      `SELECT
         COUNT(*)::int AS orders_count,
         COUNT(*) FILTER (WHERE o.status IN ('delivered','delivered_by_courier','received_by_customer','completed'))::int AS delivered_orders_count,
         COUNT(*) FILTER (WHERE o.status IN ('cancelled','cancelled_by_customer','cancelled_by_store','cancelled_by_admin'))::int AS cancelled_orders_count,
         COALESCE(SUM(o.delivery_fee) FILTER (WHERE o.status IN ('delivered','delivered_by_courier','received_by_customer','completed')), 0) AS delivery_fees,
         COALESCE(SUM(o.total_amount) FILTER (WHERE o.status IN ('delivered','delivered_by_courier','received_by_customer','completed')), 0) AS total_amount,
         COALESCE(SUM(COALESCE(inv.app_receivable_amount, 0)) FILTER (WHERE o.status IN ('delivered','delivered_by_courier','received_by_customer','completed')), 0) AS app_fees,
         COALESCE(AVG(o.delivery_rating) FILTER (WHERE o.status IN ('delivered','delivered_by_courier','received_by_customer','completed')), 0) AS avg_delivery_rating,
         COALESCE(AVG(o.merchant_rating) FILTER (WHERE o.status IN ('delivered','delivered_by_courier','received_by_customer','completed')), 0) AS avg_merchant_rating,
         COALESCE(
           AVG(EXTRACT(EPOCH FROM (o.delivered_at - o.picked_up_at)) / 60)
             FILTER (WHERE o.delivered_at IS NOT NULL AND o.picked_up_at IS NOT NULL),
           0
         ) AS avg_delivery_minutes
       FROM customer_order o
       LEFT JOIN merchant_receivable_invoice inv ON inv.order_id = o.id
       WHERE ${whereSql}
         ${since ? `AND ${timeColumn} >= ${since}` : ""}`,
      whereParams,
    );

    out[range] = r.rows[0];
  }

  return out;
}

export async function getAdminAnalytics() {
  return queryTotals("1=1", []);
}

export async function getOwnerAnalytics(ownerUserId) {
  const out = {};
  for (const range of ["day", "week", "month", "year", "all"]) {
    const since = periodStart(range);
    const r = await q(
      `SELECT
         COUNT(*)::int AS orders_count,
         COUNT(*) FILTER (WHERE o.status IN ('delivered','delivered_by_courier','received_by_customer','completed'))::int AS delivered_orders_count,
         COUNT(*) FILTER (WHERE o.status IN ('cancelled','cancelled_by_customer','cancelled_by_store','cancelled_by_admin'))::int AS cancelled_orders_count,
         COALESCE(SUM(o.delivery_fee) FILTER (WHERE o.status IN ('delivered','delivered_by_courier','received_by_customer','completed')), 0) AS delivery_fees,
         COALESCE(SUM(o.total_amount) FILTER (WHERE o.status IN ('delivered','delivered_by_courier','received_by_customer','completed')), 0) AS total_amount,
         COALESCE(SUM(COALESCE(inv.app_receivable_amount, 0)) FILTER (WHERE o.status IN ('delivered','delivered_by_courier','received_by_customer','completed')), 0) AS app_fees,
         COALESCE(AVG(o.merchant_rating) FILTER (WHERE o.status IN ('delivered','delivered_by_courier','received_by_customer','completed')), 0) AS avg_merchant_rating,
         COALESCE(AVG(o.delivery_rating) FILTER (WHERE o.status IN ('delivered','delivered_by_courier','received_by_customer','completed')), 0) AS avg_delivery_rating
       FROM customer_order o
       JOIN merchant m ON m.id = o.merchant_id
       LEFT JOIN merchant_receivable_invoice inv ON inv.order_id = o.id
       WHERE m.owner_user_id = $1
         ${since ? `AND o.created_at >= ${since}` : ""}`,
      [ownerUserId],
    );
    out[range] = r.rows[0];
  }

  const blockR = await q(
    `SELECT
       o.customer_block,
       COUNT(*)::int AS orders_count
     FROM customer_order o
     JOIN merchant m ON m.id = o.merchant_id
     WHERE m.owner_user_id = $1
       AND o.status NOT IN ('cancelled','cancelled_by_customer','cancelled_by_store','cancelled_by_admin')
       AND o.created_at >= DATE_TRUNC('day', NOW())
     GROUP BY o.customer_block
     ORDER BY orders_count DESC`,
    [ownerUserId],
  );

  const topProductsR = await q(
    `SELECT
       oi.product_id,
       oi.product_name,
       SUM(oi.quantity)::int AS total_qty
     FROM order_item oi
     JOIN customer_order o ON o.id = oi.order_id
     JOIN merchant m ON m.id = o.merchant_id
     WHERE m.owner_user_id = $1
       AND o.status IN ('delivered','delivered_by_courier','received_by_customer','completed')
       AND o.created_at >= DATE_TRUNC('day', NOW())
     GROUP BY oi.product_id, oi.product_name
     ORDER BY total_qty DESC, oi.product_name ASC
     LIMIT 5`,
    [ownerUserId],
  );

  const statusTodayR = await q(
    `SELECT
       o.status,
       COUNT(*)::int AS orders_count
     FROM customer_order o
     JOIN merchant m ON m.id = o.merchant_id
     WHERE m.owner_user_id = $1
       AND o.created_at >= DATE_TRUNC('day', NOW())
     GROUP BY o.status
     ORDER BY orders_count DESC`,
    [ownerUserId],
  );

  return {
    ...out,
    blocksToday: blockR.rows,
    topProductsToday: topProductsR.rows,
    statusToday: statusTodayR.rows,
  };
}

export async function getDeliveryAnalytics(deliveryUserId) {
  const out = {};
  for (const range of ["day", "week", "month", "year", "all"]) {
    const since = periodStart(range);
    const r = await q(
      `SELECT
          COUNT(*)::int AS delivered_orders_count,
          COALESCE(SUM(o.total_amount), 0) AS delivered_total_amount,
          COALESCE(SUM(o.delivery_fee), 0) AS delivery_fees,
          COALESCE(SUM(o.service_fee), 0) AS service_fee_amount,
          COALESCE(SUM(o.store_net_received_amount), 0) AS store_net_received_amount,
          COALESCE(SUM(o.app_due_from_delivery), 0) AS app_due_from_delivery,
          COALESCE(SUM(o.difference_amount), 0) AS difference_amount,
          COALESCE(SUM(COALESCE(inv.commission_amount, 0)), 0) AS commission_amount,
          COALESCE(AVG(o.delivery_rating), 0) AS avg_rating,
          COALESCE(
            SUM(
              CASE
                WHEN o.estimated_delivery_minutes IS NOT NULL
                 AND o.picked_up_at IS NOT NULL
                 AND o.delivered_at IS NOT NULL
                 AND (EXTRACT(EPOCH FROM (o.delivered_at - o.picked_up_at)) / 60) <= o.estimated_delivery_minutes
                THEN 1
                ELSE 0
              END
            ),
            0
          )::int AS on_time_deliveries
        FROM customer_order o
        LEFT JOIN merchant_receivable_invoice inv ON inv.order_id = o.id
        WHERE o.delivery_user_id = $1
          AND o.status IN ('delivered','delivered_by_courier','received_by_customer','completed')
          ${since ? `AND o.delivered_at >= ${since}` : ""}
          ${range === "day" ? "AND COALESCE(o.archived_by_delivery, FALSE) = FALSE" : ""}`,
      [deliveryUserId],
    );
    const row = r.rows[0];
    const delivered = Number(row.delivered_orders_count || 0);
    const onTime = Number(row.on_time_deliveries || 0);

    out[range] = {
      ...row,
      on_time_rate: delivered > 0 ? (onTime / delivered) * 100 : 0,
    };
  }
  return out;
}

export async function listPendingMerchants() {
  const r = await q(
    `SELECT
       m.id,
       m.name,
       m.type,
       m.phone,
       m.description,
       m.approval_status,
       m.created_at,
       u.id AS owner_user_id,
       u.full_name AS owner_full_name,
       u.phone AS owner_phone
     FROM merchant m
     LEFT JOIN app_user u ON u.id = m.owner_user_id
     WHERE COALESCE(m.approval_status, CASE WHEN m.is_approved THEN 'approved' ELSE 'pending_admin_review' END)
           IN ('pending_admin_review', 'rejected')
     ORDER BY m.id DESC`,
  );
  return r.rows;
}

export async function approveMerchant(merchantId, approvedByUserId) {
  const r = await q(
    `UPDATE merchant
     SET is_approved = TRUE,
         approved_by_user_id = $2,
         approved_at = NOW()
     WHERE id = $1
       AND is_approved = FALSE
     RETURNING id, owner_user_id, name`,
    [merchantId, approvedByUserId],
  );
  const row = r.rows[0];
  if (!row) return false;

  await createManyNotifications(
    [
      row.owner_user_id
        ? {
            userId: row.owner_user_id,
            type: "owner_merchant_approved",
            title: "تمت الموافقة على المتجر",
            body: `تمت الموافقة على متجر ${row.name}`,
            merchantId: row.id,
            payload: {
              merchantId: row.id,
            },
          }
        : null,
    ].filter(Boolean),
  );

  return true;
}

export async function getOwnerOutstanding(ownerUserId) {
  const approvedR = await q(
    `SELECT cutoff_delivered_at
     FROM merchant_settlement
     WHERE owner_user_id = $1
       AND status = 'approved'
     ORDER BY approved_at DESC
     LIMIT 1`,
    [ownerUserId],
  );
  const cutoff = approvedR.rows[0]?.cutoff_delivered_at || null;

  const pendingR = await q(
    `SELECT id, amount, requested_at
     FROM merchant_settlement
     WHERE owner_user_id = $1
       AND status = 'pending'
     ORDER BY requested_at DESC
     LIMIT 1`,
    [ownerUserId],
  );

  const dueR = await q(
    `SELECT
       m.id AS merchant_id,
       COALESCE(SUM(COALESCE(inv.app_receivable_amount, 0)), 0) AS outstanding_amount,
       COUNT(*)::int AS orders_count,
       MAX(COALESCE(o.completed_at, o.delivered_at)) AS cutoff_delivered_at
      FROM merchant m
      LEFT JOIN customer_order o
        ON o.merchant_id = m.id
       AND o.status IN ('delivered', 'delivered_by_courier', 'received_by_customer', 'completed')
       AND COALESCE(o.completed_at, o.delivered_at) IS NOT NULL
       AND ($2::timestamptz IS NULL OR COALESCE(o.completed_at, o.delivered_at) > $2::timestamptz)
      LEFT JOIN merchant_receivable_invoice inv ON inv.order_id = o.id
      WHERE m.owner_user_id = $1
      GROUP BY m.id`,
    [ownerUserId, cutoff],
  );

  const row = dueR.rows[0];
  if (!row) {
    return {
      merchantId: null,
      outstandingAmount: 0,
      ordersCount: 0,
      cutoffDeliveredAt: null,
      pendingSettlement: pendingR.rows[0] || null,
    };
  }

  return {
    merchantId: row.merchant_id,
    outstandingAmount: Number(row.outstanding_amount || 0),
    ordersCount: Number(row.orders_count || 0),
    cutoffDeliveredAt: row.cutoff_delivered_at,
    pendingSettlement: pendingR.rows[0] || null,
  };
}

export async function createOwnerSettlementRequest(ownerUserId, requestedNote) {
  const due = await getOwnerOutstanding(ownerUserId);
  if (!due.merchantId) return null;

  if (due.pendingSettlement) {
    const err = new Error("SETTLEMENT_ALREADY_PENDING");
    err.status = 409;
    throw err;
  }

  if (Number(due.outstandingAmount || 0) <= 0) {
    const err = new Error("NO_OUTSTANDING_FEES");
    err.status = 400;
    throw err;
  }

  const r = await q(
    `INSERT INTO merchant_settlement
      (merchant_id, owner_user_id, amount, cutoff_delivered_at, requested_note, status)
     VALUES ($1,$2,$3,$4,$5,'pending')
     RETURNING *`,
    [
      due.merchantId,
      ownerUserId,
      due.outstandingAmount,
      due.cutoffDeliveredAt,
      requestedNote || null,
    ],
  );

  const settlement = r.rows[0];

  const backofficeUsersResult = await q(
    `SELECT id
     FROM app_user
     WHERE role IN ('admin', 'deputy_admin')`,
  );

  await createManyNotifications(
    backofficeUsersResult.rows.map((user) => ({
      userId: user.id,
      type: "admin_settlement_requested",
      title: "طلب تسديد جديد",
      body: `صاحب متجر طلب تسديد مستحقات بقيمة ${Number(settlement.amount || 0).toFixed(0)} د.ع`,
      merchantId: settlement.merchant_id,
      payload: {
        settlementId: settlement.id,
        merchantId: settlement.merchant_id,
      },
    })),
  );

  return settlement;
}

export async function listPendingSettlements() {
  const r = await q(
    `SELECT
       s.*,
       m.name AS merchant_name,
       u.full_name AS owner_full_name,
       u.phone AS owner_phone
     FROM merchant_settlement s
     JOIN merchant m ON m.id = s.merchant_id
     JOIN app_user u ON u.id = s.owner_user_id
     WHERE s.status = 'pending'
     ORDER BY s.requested_at DESC`,
  );
  return r.rows;
}

export async function approveSettlement(
  settlementId,
  approvedByUserId,
  adminNote,
) {
  const r = await q(
    `UPDATE merchant_settlement
     SET status = 'approved',
         approved_by_user_id = $2,
         approved_at = NOW(),
         admin_note = $3
     WHERE id = $1
       AND status = 'pending'
     RETURNING id, owner_user_id, merchant_id, amount`,
    [settlementId, approvedByUserId, adminNote || null],
  );
  const row = r.rows[0];
  if (!row) return false;

  await createManyNotifications([
    {
      userId: row.owner_user_id,
      type: "owner_settlement_approved",
      title: "تمت المصادقة على التسديد",
      body: `تمت المصادقة على طلب التسديد #${row.id} بقيمة ${Number(row.amount || 0).toFixed(0)} د.ع`,
      merchantId: row.merchant_id,
      payload: {
        settlementId: row.id,
      },
    },
  ]);

  return true;
}

const COMPLETED_SQL =
  "('delivered','delivered_by_courier','received_by_customer','completed')";
const CANCELLED_SQL =
  "('cancelled','cancelled_by_customer','cancelled_by_store','cancelled_by_admin')";
const REPORT_PERIODS = ["day", "week", "month", "all"];

function normalizePeriod(value, fallback) {
  const period = String(value || "").trim().toLowerCase();
  return REPORT_PERIODS.includes(period) ? period : fallback;
}

/**
 * What a courier's completed orders owe, split the way couriers ask for it:
 * material price differences (product value - what the store was paid), service
 * fees, and their total. Positive differences are the app's money, negative
 * ones are cash the courier advanced. Coupons and collection differences are
 * kept apart, so that for recorded orders:
 *   total - coupons + collection differences = net due to the app.
 * Totals cover the whole period; rows are the latest 500 orders.
 */
export async function getDeliveryEarningsBreakdown(deliveryUserId, periodValue) {
  const period = normalizePeriod(periodValue, "day");
  const since = periodStart(period);
  const when = "COALESCE(o.delivered_at, o.customer_confirmed_at, o.created_at)";
  const where = `o.delivery_user_id = $1
        AND o.status IN ${COMPLETED_SQL}
        ${since ? `AND ${when} >= ${since}` : ""}`;
  const params = [Number(deliveryUserId)];
  const [totals, rows] = await Promise.all([
    q(
      `SELECT COUNT(*)::int AS orders_count,
              COUNT(*) FILTER (WHERE o.merchant_paid_actual IS NULL)::int AS unrecorded_count,
              COALESCE(SUM(o.purchase_difference_amount), 0) AS difference_total,
              COALESCE(SUM(GREATEST(o.purchase_difference_amount, 0)), 0) AS difference_for_app,
              COALESCE(SUM(GREATEST(-o.purchase_difference_amount, 0)), 0) AS difference_for_courier,
              COALESCE(SUM(o.service_fee), 0) AS service_fee_total,
              COALESCE(SUM(o.delivery_fee), 0) AS delivery_fee_total,
              COALESCE(SUM(o.coupon_discount_total), 0) AS coupon_total,
              COALESCE(SUM(o.collection_difference_amount), 0) AS collection_difference_total,
              COALESCE(SUM(o.app_due_from_delivery), 0)
                - COALESCE(SUM(o.courier_due_from_app), 0) AS net_due_to_app
         FROM customer_order o
        WHERE ${where}`,
      params,
    ),
    q(
      `SELECT o.id, o.subtotal, o.total_amount, o.service_fee, o.delivery_fee,
              o.coupon_discount_total, o.merchant_paid_actual,
              o.customer_cash_received_actual, o.purchase_difference_amount,
              o.collection_difference_amount, o.app_due_from_delivery,
              o.courier_due_from_app, ${when} AS completed_at,
              m.name AS merchant_name, c.full_name AS customer_name
         FROM customer_order o
         JOIN merchant m ON m.id = o.merchant_id
         LEFT JOIN app_user c ON c.id = o.customer_user_id
        WHERE ${where}
        ORDER BY ${when} DESC, o.id DESC
        LIMIT 500`,
      params,
    ),
  ]);
  const t = totals.rows[0];
  const num = (value) => Number(value || 0);
  const maybe = (value) => (value == null ? null : Number(value));
  return {
    period,
    ordersCount: num(t.orders_count),
    unrecordedCount: num(t.unrecorded_count),
    priceDifferenceTotal: num(t.difference_total),
    priceDifferenceForApp: num(t.difference_for_app),
    priceDifferenceForCourier: num(t.difference_for_courier),
    serviceFeeTotal: num(t.service_fee_total),
    total: num(t.difference_total) + num(t.service_fee_total),
    couponTotal: num(t.coupon_total),
    collectionDifferenceTotal: num(t.collection_difference_total),
    netDueToApp: num(t.net_due_to_app),
    deliveryFeeTotal: num(t.delivery_fee_total),
    rows: rows.rows.map((o) => ({
      orderId: Number(o.id),
      merchantName: o.merchant_name || null,
      customerName: o.customer_name || null,
      completedAt: o.completed_at,
      productValue: num(o.subtotal),
      paidToStore: maybe(o.merchant_paid_actual),
      receivedFromCustomer: maybe(o.customer_cash_received_actual),
      invoiceTotal: num(o.total_amount),
      priceDifference: num(o.purchase_difference_amount),
      serviceFee: num(o.service_fee),
      total: num(o.purchase_difference_amount) + num(o.service_fee),
      deliveryFee: num(o.delivery_fee),
      coupon: num(o.coupon_discount_total),
      collectionDifference: num(o.collection_difference_amount),
      netDueToApp: num(o.app_due_from_delivery) - num(o.courier_due_from_app),
    })),
  };
}

/**
 * Sales picture of one store: best and least sellers, products that never
 * sold, customers, busy hours and days, and the previous period of the same
 * elapsed length. Sales are product value of completed orders, without
 * delivery or service fees. Days and hours are Baghdad time.
 */
export async function getMerchantSalesInsights(merchantId, periodValue) {
  const period = normalizePeriod(periodValue, "month");
  const since = periodStart(period);
  const inPeriod = since ? `AND o.created_at >= ${since}` : "";
  const params = [Number(merchantId)];
  // Previous period up to the same elapsed point, so a half day is compared
  // with the same half of yesterday.
  const previous = since
    ? `AND o.created_at >= ${since} - INTERVAL '1 ${period}'
       AND o.created_at < NOW() - INTERVAL '1 ${period}'`
    : null;
  const summarySql = (range) => `SELECT
      COUNT(*)::int AS orders_count,
      COUNT(*) FILTER (WHERE o.status IN ${COMPLETED_SQL})::int AS completed_count,
      COUNT(*) FILTER (WHERE o.status IN ${CANCELLED_SQL})::int AS cancelled_count,
      COALESCE(SUM(o.subtotal) FILTER (WHERE o.status IN ${COMPLETED_SQL}), 0) AS sales
    FROM customer_order o
    WHERE o.merchant_id = $1 ${range}`;
  const salesCte = `WITH sold AS (
      SELECT oi.product_id,
             MAX(oi.product_name) AS product_name,
             SUM(oi.quantity)::int AS quantity,
             SUM(oi.line_total) AS revenue,
             COUNT(DISTINCT oi.order_id)::int AS orders_count
        FROM order_item oi
        JOIN customer_order o ON o.id = oi.order_id
       WHERE o.merchant_id = $1
         AND o.status IN ${COMPLETED_SQL}
         ${inPeriod}
       GROUP BY oi.product_id, CASE WHEN oi.product_id IS NULL THEN oi.product_name END
    )`;

  const [summary, before, best, least, catalog, customers, hours, days] =
    await Promise.all([
      q(summarySql(inPeriod), params),
      previous ? q(summarySql(previous), params) : null,
      q(
        `${salesCte}
         SELECT s.product_id, COALESCE(p.name, s.product_name) AS name,
                p.image_url, p.price, s.quantity, s.revenue, s.orders_count,
                (p.id IS NOT NULL AND p.deleted_at IS NULL) AS in_catalog,
                COALESCE(p.is_available, FALSE) AS is_available
           FROM sold s
           LEFT JOIN product p ON p.id = s.product_id
          ORDER BY s.quantity DESC, s.revenue DESC, name ASC
          LIMIT 10`,
        params,
      ),
      q(
        `${salesCte}
         SELECT p.id AS product_id, p.name, p.image_url, p.price,
                COALESCE(s.quantity, 0)::int AS quantity,
                COALESCE(s.revenue, 0) AS revenue,
                COALESCE(s.orders_count, 0)::int AS orders_count,
                TRUE AS in_catalog, TRUE AS is_available
           FROM product p
           LEFT JOIN sold s ON s.product_id = p.id
          WHERE p.merchant_id = $1
            AND p.deleted_at IS NULL
            AND p.is_available = TRUE
          ORDER BY quantity ASC, revenue ASC, p.created_at ASC, p.id ASC
          LIMIT 10`,
        params,
      ),
      q(
        `${salesCte}
         SELECT COUNT(*)::int AS products_count,
                COUNT(*) FILTER (WHERE p.is_available = FALSE)::int AS unavailable_count,
                COUNT(*) FILTER (WHERE p.is_available = TRUE AND s.product_id IS NULL)::int AS unsold_count,
                (SELECT COALESCE(SUM(quantity), 0)::int FROM sold) AS items_sold
           FROM product p
           LEFT JOIN sold s ON s.product_id = p.id
          WHERE p.merchant_id = $1
            AND p.deleted_at IS NULL`,
        params,
      ),
      q(
        `SELECT COUNT(*)::int AS customers_count,
                COUNT(*) FILTER (WHERE c.orders_all > 1)::int AS returning_count
           FROM (
             SELECT o.customer_user_id,
                    (SELECT COUNT(*) FROM customer_order x
                      WHERE x.merchant_id = $1
                        AND x.customer_user_id = o.customer_user_id
                        AND x.status IN ${COMPLETED_SQL}) AS orders_all
               FROM customer_order o
              WHERE o.merchant_id = $1
                AND o.status IN ${COMPLETED_SQL}
                ${inPeriod}
              GROUP BY o.customer_user_id
           ) c`,
        params,
      ),
      q(
        `SELECT EXTRACT(HOUR FROM o.created_at AT TIME ZONE 'Asia/Baghdad')::int AS hour,
                COUNT(*)::int AS orders_count
           FROM customer_order o
          WHERE o.merchant_id = $1
            AND o.status NOT IN ${CANCELLED_SQL}
            ${inPeriod}
          GROUP BY 1 ORDER BY 1`,
        params,
      ),
      q(
        `SELECT EXTRACT(DOW FROM o.created_at AT TIME ZONE 'Asia/Baghdad')::int AS weekday,
                COUNT(*)::int AS orders_count
           FROM customer_order o
          WHERE o.merchant_id = $1
            AND o.status NOT IN ${CANCELLED_SQL}
            ${inPeriod}
          GROUP BY 1 ORDER BY 1`,
        params,
      ),
    ]);

  const totals = (row) => {
    const completed = Number(row.completed_count || 0);
    const sales = Number(row.sales || 0);
    return {
      orders: Number(row.orders_count || 0),
      completed,
      cancelled: Number(row.cancelled_count || 0),
      sales,
      averageOrder: completed > 0 ? Math.round(sales / completed) : 0,
    };
  };
  const product = (row) => ({
    productId: row.product_id == null ? null : Number(row.product_id),
    name: row.name,
    imageUrl: row.image_url || null,
    price: row.price == null ? null : Number(row.price),
    quantity: Number(row.quantity || 0),
    revenue: Number(row.revenue || 0),
    ordersCount: Number(row.orders_count || 0),
    inCatalog: row.in_catalog === true,
    isAvailable: row.is_available === true,
  });
  const c = catalog.rows[0];
  return {
    period,
    summary: { ...totals(summary.rows[0]), itemsSold: Number(c.items_sold || 0) },
    previous: before ? totals(before.rows[0]) : null,
    bestSellers: best.rows.map(product),
    leastSellers: least.rows.map(product),
    catalog: {
      products: Number(c.products_count || 0),
      unavailable: Number(c.unavailable_count || 0),
      unsold: Number(c.unsold_count || 0),
    },
    customers: {
      total: Number(customers.rows[0].customers_count || 0),
      returning: Number(customers.rows[0].returning_count || 0),
    },
    hours: hours.rows.map((r) => ({ hour: r.hour, orders: r.orders_count })),
    weekdays: days.rows.map((r) => ({ weekday: r.weekday, orders: r.orders_count })),
  };
}
