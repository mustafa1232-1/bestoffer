/**
 * Purpose:
 * Live carts: staff see what a signed-in customer is adding before checkout.
 *
 * Critical notes:
 * - A cart is a "get ready" signal. Nothing here creates, reserves, prices or
 *   starts preparing an order.
 * - It must never slow down or break the customer: failures mean "no live cart".
 */
import { AppError } from "../../shared/utils/errors.js";
import { listBackofficeNotificationUserIds } from "../admin/admin-notification-recipients.js";
import { createManyNotifications } from "../notifications/notifications.repo.js";
import * as repo from "./live-carts.repo.js";

export const LIVE_CART_READ_PERMISSION = "orders.live_carts.read";

const OFF = new Set(["0", "false", "off", "no"]);
export function liveCartsEnabled() {
  return !OFF.has(String(process.env.LIVE_CARTS_ENABLED ?? "true").trim().toLowerCase());
}

/** "browsing" alerts on the first product; the default waits for an opened cart. */
function notifyFrom() {
  return process.env.LIVE_CART_NOTIFY_FROM === "browsing" ? "browsing" : "opened";
}

function iqd(value) {
  return `${Math.round(Number(value) || 0).toLocaleString("en-US")} د.ع`;
}

export function buildStaffAlerts({ kind, cart, customerName, recipientUserIds }) {
  const stores = [...new Set(cart.items.map((line) => line.merchantName))].join("، ");
  const cartId = Number(cart.id);
  const checkout = kind === "checkout";
  const details = `${stores} · ${cart.items_count} قطعة · ${iqd(cart.estimated_subtotal)}`;
  return recipientUserIds.map((userId) => ({
    userId,
    type: checkout ? "admin_live_cart_checkout" : "admin_live_cart_started",
    title: checkout ? "🔴 زبون على وشك الطلب" : "🟠 أحدهم يعبّئ السلة",
    body: `${customerName || "زبون"} · ${details}`,
    textEn: {
      title: checkout ? "🔴 Customer is about to order" : "🟠 Someone is filling a cart",
      body: `${customerName || "Customer"} · ${stores} · ${cart.items_count} items · ${Math.round(Number(cart.estimated_subtotal)).toLocaleString("en-US")} IQD`,
    },
    payload: {
      target: "admin_live_carts",
      targetModule: "admin",
      roleScope: "admin",
      targetEntity: "live_cart",
      entityId: cartId,
      liveCartId: cartId,
      requiresAction: checkout,
    },
  }));
}

async function alertStaff(cart) {
  const claim = await repo.claimAlert(cart.id, { notifyFrom: notifyFrom() });
  if (!claim) return;
  const [recipientUserIds, customerName] = await Promise.all([
    listBackofficeNotificationUserIds({ permissionKey: LIVE_CART_READ_PERMISSION }),
    repo.getCustomerName(claim.cart.customer_user_id),
  ]);
  await createManyNotifications(
    buildStaffAlerts({ ...claim, customerName, recipientUserIds })
  );
}

export async function syncCustomerCart(userId, dto) {
  if (!liveCartsEnabled()) return { enabled: false };
  const out = await repo.syncCart({ userId: Number(userId), ...dto });
  if (out.cart?.status === "active") {
    void alertStaff(out.cart).catch((error) =>
      console.warn("[live-carts] staff alert failed", error?.message || error)
    );
  }
  return { enabled: true, stale: out.stale === true };
}

/** Called after an order exists. Never throws into checkout. */
export async function linkOrderToLiveCart(userId, created) {
  try {
    if (!liveCartsEnabled()) return;
    const orders =
      Array.isArray(created?.children) && created.children.length
        ? created.children
        : [created];
    const ids = (pick) => [
      ...new Set(orders.map((o) => Number(pick(o || {}))).filter((n) => n > 0)),
    ];
    const orderIds = ids((o) => o.id ?? o.orderId);
    const merchantIds = ids((o) => o.merchant_id ?? o.merchantId);
    if (!orderIds.length || !merchantIds.length) return;
    await repo.markConverted({ userId: Number(userId), orderIds, merchantIds });
  } catch (error) {
    console.warn("[live-carts] order link failed", error?.message || error);
  }
}

function presentEvent(row) {
  return {
    id: Number(row.id),
    action: row.action,
    merchantId: Number(row.merchant_id),
    productId: Number(row.product_id),
    productName: row.product_name,
    optionsLabel: row.options_label || null,
    quantityBefore: row.quantity_before,
    quantityAfter: row.quantity_after,
    createdAt: row.created_at,
  };
}

function presentCart(row, events = [], viewerUserId = null) {
  const items = row.items;
  const stores = new Map();
  for (const line of items) {
    const id = Number(line.merchantId);
    if (!stores.has(id)) {
      stores.set(id, {
        merchantId: id,
        merchantName: line.merchantName,
        items: [],
      });
    }
    stores.get(id).items.push({
      productId: Number(line.productId),
      productName: line.productName,
      imageUrl: line.imageUrl || null,
      optionsLabel: line.optionsLabel || null,
      quantity: line.quantity,
      unitPrice: line.unitPrice || 0,
    });
  }
  return {
    id: Number(row.id),
    status: row.status,
    stage: row.stage,
    customerName: row.customer_name || null,
    customerBlock: row.customer_block || null,
    customerBuilding: row.customer_building || null,
    deliveredOrders: row.delivered_orders,
    cancelledOrders: row.cancelled_orders,
    itemsCount: row.items_count,
    estimatedSubtotal: Number(row.estimated_subtotal),
    changeCount: row.change_count,
    startedAt: row.started_at,
    lastActivityAt: row.last_activity_at,
    seriousAt: row.serious_at,
    checkoutAt: row.checkout_at,
    closedAt: row.closed_at,
    openedAt: row.opened_at,
    handledByName: row.handled_by_user_id ? row.handled_by_name || "موظف" : null,
    handledByMe:
      row.handled_by_user_id != null &&
      Number(row.handled_by_user_id) === Number(viewerUserId),
    handledAt: row.handled_at,
    orderIds: row.converted_order_ids.map(Number),
    stores: [...stores.values()],
    events: events.map(presentEvent),
  };
}

export async function listForStaff(filters, viewerUserId = null) {
  const [rows, counters] = await Promise.all([
    repo.listCarts(filters),
    repo.getCounters(),
  ]);
  const events = await repo.listRecentEvents(rows.map((row) => Number(row.id)));
  return {
    enabled: liveCartsEnabled(),
    counters,
    carts: rows.map((row) => presentCart(row, events.get(Number(row.id)), viewerUserId)),
    serverTime: new Date().toISOString(),
  };
}

export async function getForStaff(cartId, viewerUserId = null) {
  const row = await repo.getCart(cartId);
  if (!row) throw new AppError("LIVE_CART_NOT_FOUND", { status: 404 });
  return presentCart(row, await repo.listEvents(cartId), viewerUserId);
}

export async function setHandling({ cartId, actorUserId, isSuperAdmin, handled }) {
  const changed = handled
    ? await repo.claimHandling({ cartId, actorUserId })
    : await repo.releaseHandling({ cartId, actorUserId, isSuperAdmin });
  const cart = await getForStaff(cartId, actorUserId);
  if (!changed) {
    if (cart.status !== "active") {
      throw new AppError("LIVE_CART_NOT_ACTIVE", { status: 409 });
    }
    // Releasing what nobody holds is already the requested result.
    if (handled || cart.handledByName) {
      throw new AppError("LIVE_CART_HANDLED_BY_OTHER", {
        status: 409,
        details: { handledByName: cart.handledByName },
      });
    }
  }
  return cart;
}

export async function statsForStaff(days) {
  const rows = new Map((await repo.getStats(days)).map((row) => [row.stage, row]));
  const stages = ["browsing", "stayed", "opened", "checkout"].map((stage) => {
    const row = rows.get(stage);
    const total = row?.total || 0;
    const converted = row?.converted || 0;
    const median = row?.median_seconds_to_order;
    return {
      stage,
      total,
      converted,
      conversionRate: total ? Math.round((converted / total) * 1000) / 10 : null,
      medianSecondsToOrder: median == null ? null : Math.round(Number(median)),
    };
  });
  return { days, stages };
}

/** One gentle push per abandoned cart (see repo.claimCartReminders). */
export async function sendAbandonedCartReminders() {
  const carts = await repo.claimCartReminders();
  if (!carts.length) return 0;
  await createManyNotifications(
    carts.map((cart) => ({
      userId: Number(cart.customer_user_id),
      type: "cart_reminder",
      title: "سلتك بانتظارك 🛒",
      body: "منتجاتك ما زالت في السلة، أكمل طلبك بضغطة واحدة.",
      textEn: {
        title: "Your cart is waiting 🛒",
        body: "Your items are still in the cart. Finish your order in one tap.",
      },
      payload: { target: "customer_cart", liveCartId: Number(cart.id) },
    }))
  );
  return carts.length;
}

let timer = null;
let inFlight = null;

export function startLiveCartWorker() {
  if (timer) return;
  const run = () => {
    if (inFlight) return;
    inFlight = (async () => {
      try {
        await repo.closeIdleCarts();
        await repo.anonymizeOldCarts();
      } catch (error) {
        console.warn("[live-carts] maintenance failed", error?.message || error);
      }
      try {
        await sendAbandonedCartReminders();
      } catch (error) {
        console.warn("[live-carts] reminders failed", error?.message || error);
      } finally {
        inFlight = null;
      }
    })();
  };
  run();
  timer = setInterval(run, 60_000);
  timer.unref?.();
}

export async function stopLiveCartWorker() {
  if (timer) clearInterval(timer);
  timer = null;
  await inFlight;
}
