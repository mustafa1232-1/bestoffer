import crypto from "node:crypto";
import { isDeepStrictEqual } from "node:util";

import { normalizeSelectionIds } from "../budget-recipes/logic.js";
import { AppError } from "../../shared/utils/errors.js";
import { newGatewayOrderId } from "./fib-card.client.js";
import { FibError } from "./fib.client.js";

/**
 * Electronic checkout (FIB, FIB card, ZainCash) — the money-safety rules:
 *
 *  1. The amount is ALWAYS computed by the server (order preview), never sent
 *     by the app. Only whole IQD amounts can be paid electronically.
 *  2. The real order is created only after FIB itself confirms PAID (status
 *     API), never because a callback or the app says so. Callbacks only
 *     trigger a re-check.
 *  3. Exactly one order per payment: an atomic paid → creating_order claim, and
 *     order_group.payment_checkout_id is UNIQUE in the database.
 *  4. Paid but no order can be made (price/stock changed, store closed…) →
 *     automatic full refund. Paid after the customer cancelled → refund.
 *     Order fully cancelled later (within FIB's 24h refund window) → refund.
 *  5. Anything that can't be resolved automatically (amount mismatch, partial
 *     cancellation, refund window passed, refund rejected) → needs_review and
 *     an ops alert. Money is never silently lost or double-charged.
 */

export const PAYMENT_METHODS = ["cash_on_delivery", "fib", "card", "zaincash"];
const REFUND_WINDOW_MS = 23.5 * 60 * 60 * 1000; // FIB allows refunds within 24h of payment
const FIB_UNCERTAIN_AFTER_MS = 40 * 60 * 1000;
/** The card gateway has no expiry of its own: we close an unpaid card payment after this. */
const CARD_WINDOW_MS = 30 * 60 * 1000;
/** …and keep watching a closed card payment this long in case it completes late. */
const CARD_LATE_WATCH_MS = 3 * 60 * 60 * 1000;
const PROVIDER_BY_METHOD = { fib: "fib", card: "fib_card", zaincash: "zaincash" };
const METHOD_BY_PROVIDER = { fib: "fib", fib_card: "card", zaincash: "zaincash" };
const CANCELLED_STATUSES = new Set([
  "cancelled",
  "cancelled_by_customer",
  "cancelled_by_store",
  "cancelled_by_admin",
  "rejected",
]);
const ALLOWED_PAYLOAD_KEYS = ["addressId", "note", "merchantId", "items", "couponId", "couponCode", "storeOrders"];

/** The order part of the checkout, reduced to what pricing needs (no images). */
export function sanitizeCheckoutPayload(raw) {
  const payload = {};
  if (!raw || typeof raw !== "object") return payload;
  for (const key of ALLOWED_PAYLOAD_KEYS) {
    if (raw[key] !== undefined && raw[key] !== null) payload[key] = raw[key];
  }
  const recipeSelectionIds = normalizeSelectionIds(raw.recipeSelectionIds);
  if (recipeSelectionIds.length) payload.recipeSelectionIds = recipeSelectionIds;
  if (Array.isArray(payload.storeOrders)) {
    payload.storeOrders = payload.storeOrders.map((s) => {
      const { imageUrl, imageFile, ...rest } = s || {};
      return rest;
    });
  }
  return payload;
}

/** Whole-IQD amount, or null when the total has a fraction / is invalid. */
export function wholeIqd(total) {
  const n = Number(total);
  if (!Number.isFinite(n) || n <= 0) return null;
  const rounded = Math.round(n);
  return Math.abs(n - rounded) < 0.000001 ? rounded : null;
}

function maskIban(iban) {
  const s = String(iban || "").replace(/\s+/g, "");
  if (s.length < 8) return s || null;
  return `${s.slice(0, 4)}…${s.slice(-4)}`;
}

function isUniqueCheckoutViolation(error) {
  return String(error?.code) === "23505" && /payment_checkout/i.test(String(error?.constraint || error?.detail || error?.message || ""));
}

/**
 * Only an explicit client-side rejection proves the provider did not create a
 * payment. Timeouts, 5xx responses, malformed success responses, and failures
 * while persisting a successful response are financially ambiguous.
 */
function isDefinitiveCreateRejection(error) {
  const status = Number(error?.httpStatus);
  return Number.isInteger(status) && status >= 400 && status < 500 && error?.providerCode !== "NO_PAYMENT_ID";
}

/** What the app sees (never the callback token or raw payload). */
export function checkoutView(row, { children = null } = {}) {
  if (!row) return null;
  return {
    id: row.public_id,
    provider: row.provider,
    status: row.status,
    amount: Number(row.amount_iqd),
    currency: row.currency,
    readableCode: row.readable_code || null,
    qrCode: row.status === "awaiting_payment" ? row.qr_code || null : null,
    appLinks: {
      personal: row.personal_app_link || null,
      business: row.business_app_link || null,
      corporate: row.corporate_app_link || null,
    },
    validUntil: row.valid_until ? new Date(row.valid_until).toISOString() : null,
    redirectUrl: row.status === "awaiting_payment" ? row.redirect_url || null : null,
    method: METHOD_BY_PROVIDER[row.provider] || row.provider,
    cardMasked: row.card_masked || null,
    paidAt: row.paid_at ? new Date(row.paid_at).toISOString() : null,
    orderGroupId: row.order_group_id ? Number(row.order_group_id) : null,
    orderIds: Array.isArray(children) ? children.map((c) => Number(c.id)) : [],
    failureCode: row.failure_code || null,
    refundReason: row.refund_reason || null,
    createdAt: row.created_at ? new Date(row.created_at).toISOString() : null,
  };
}

/**
 * @param {{
 *   repo: typeof import("./payments.repo.js"),
 *   fib: ReturnType<typeof import("./fib.client.js").createFibClient>,
 *   orders: { previewOrder: Function, createPrepaidOrderGroup: Function },
 *   notify?: (n: object) => Promise<unknown>,
 *   now?: () => number,
 *   log?: { warn: Function, error: Function },
 * }} deps
 */
export function createPaymentsService({
  repo,
  fib,
  card = null,
  zaincash = null,
  orders,
  notify = async () => {},
  now = () => Date.now(),
  log = console,
}) {
  const notifySafe = (n) => Promise.resolve().then(() => notify(n)).catch((e) => log.warn?.("[payments] notify failed:", e?.message || e));

  // ---- one face over all providers -----------------------------------------
  const isCard = (row) => row?.provider === "fib_card";
  const isZaincash = (row) => row?.provider === "zaincash";
  const clientFor = (provider) => (provider === "fib_card" ? card : provider === "zaincash" ? zaincash : fib);
  const providerStatus = (row) =>
    isCard(row)
      ? card.getStatus({ orderId: row.provider_order_ref, paymentId: row.provider_payment_id })
      : clientFor(row.provider).getStatus(row.provider_payment_id);
  // The card gateway and ZainCash can't cancel a hosted payment: closing it
  // locally is enough (a late success is caught by the sweeper and refunded).
  const providerCancel = (row) =>
    isCard(row) || isZaincash(row) || !row?.provider_payment_id ? Promise.resolve() : fib.cancel(row.provider_payment_id);
  const providerRefund = (row) => clientFor(row.provider).refund(row.provider_payment_id, row.refund_reason || undefined);
  const methodLabel = (row) => (isCard(row) ? "بالبطاقة" : isZaincash(row) ? "عبر زين كاش" : "عبر FIB");
  const methodLabelEn = (row) => (isCard(row) ? " by card" : isZaincash(row) ? " via ZainCash" : " via FIB");
  const refundTarget = (row) => (isZaincash(row) ? "لمحفظتك بزين كاش" : "لحسابك بـ FIB");
  const refundTargetEn = (row) => (isZaincash(row) ? "your ZainCash wallet" : "your FIB account");

  function availableMethods() {
    return {
      methods: [
        { key: "cash_on_delivery", available: true },
        { key: "fib", available: fib?.enabled === true, environment: fib?.environment || null },
        { key: "card", available: card?.enabled === true, environment: card?.environment || null },
        { key: "zaincash", available: zaincash?.enabled === true, environment: zaincash?.environment || null },
      ],
    };
  }

  // ---------------------------------------------------------------------------
  // Start
  // ---------------------------------------------------------------------------

  async function startCheckout(customerUserId, { method, idempotencyKey, order, callbackBaseUrl }) {
    const provider = PROVIDER_BY_METHOD[method];
    if (!provider) throw new AppError("PAYMENT_METHOD_UNAVAILABLE", { status: 400 });
    if (!clientFor(provider)?.enabled) throw new AppError("PAYMENT_METHOD_UNAVAILABLE", { status: 503 });
    const key = String(idempotencyKey || "").trim();
    if (!/^[A-Za-z0-9_-]{8,80}$/.test(key)) throw new AppError("IDEMPOTENCY_KEY_REQUIRED", { status: 400 });

    // Same tap retried → same payment.
    const payload = sanitizeCheckoutPayload(order);
    const existing = await repo.findByIdempotencyKey(customerUserId, key);
    if (existing) {
      if (existing.provider !== provider || !isDeepStrictEqual(existing.checkout_payload || {}, payload)) {
        throw new AppError("PAYMENT_IDEMPOTENCY_CONFLICT", { status: 409 });
      }
      return checkoutView(existing);
    }
    // Server-side price: the exact amount the order will cost.
    const preview = await orders.previewOrder(customerUserId, payload);
    const amountIqd = wholeIqd(preview?.totals?.totalAmount);
    if (!amountIqd) {
      throw new AppError("PAYMENT_AMOUNT_NOT_WHOLE_IQD", {
        status: 409,
        details: { totalAmount: Number(preview?.totals?.totalAmount) || null },
      });
    }

    const row = await repo.insertCheckout({
      publicId: crypto.randomUUID(),
      customerUserId,
      provider,
      amountIqd,
      payload,
      previewTotals: preview.totals,
      idempotencyKey: key,
      callbackToken: crypto.randomBytes(24).toString("hex"),
    });
    if (!row) {
      // Lost a race with the same key.
      const again = await repo.findByIdempotencyKey(customerUserId, key);
      if (!again || again.provider !== provider || !isDeepStrictEqual(again.checkout_payload || {}, payload)) {
        throw new AppError("PAYMENT_IDEMPOTENCY_CONFLICT", { status: 409 });
      }
      return checkoutView(again);
    }

    const base = String(callbackBaseUrl).replace(/\/+$/, "");
    const callbackUrl = `${base}/api/payments/fib/callback/${row.public_id}/${row.callback_token}`;
    let ready;
    let providerCreated = null;
    let providerOrderRef = null;
    try {
      if (provider === "fib_card") {
        providerOrderRef = newGatewayOrderId();
        providerCreated = await card.initiate({
          orderId: providerOrderRef,
          amountIqd,
          redirectUrl: `${base}/api/payments/card/return/${row.public_id}`,
          callbackUrl,
        });
        ready = await repo.updateFields(row.id, {
          providerPaymentId: providerCreated.paymentId,
          providerOrderRef,
          redirectUrl: providerCreated.redirectUrl,
          providerStatus: "UNPAID",
          validUntil: new Date(now() + CARD_WINDOW_MS),
        });
      } else if (provider === "zaincash") {
        // Our reference at ZainCash: its externalReferenceId (UUID, unique per attempt).
        providerOrderRef = crypto.randomUUID();
        const returnUrl = `${base}/api/payments/zaincash/return/${row.public_id}`;
        providerCreated = await zaincash.initiate({
          orderId: row.public_id,
          amountIqd,
          externalReferenceId: providerOrderRef,
          successUrl: `${returnUrl}?result=success`,
          failureUrl: `${returnUrl}?result=failure`,
        });
        ready = await repo.updateFields(row.id, {
          providerPaymentId: providerCreated.paymentId,
          providerOrderRef,
          redirectUrl: providerCreated.redirectUrl,
          providerStatus: "UNPAID",
          validUntil: providerCreated.validUntil || new Date(now() + 15 * 60 * 1000),
        });
      } else {
        providerCreated = await fib.createPayment({
          amountIqd,
          description: `Maslaki ${row.public_id}`,
          callbackUrl,
        });
        ready = await repo.updateFields(row.id, {
          providerPaymentId: providerCreated.paymentId,
          providerStatus: "UNPAID",
          readableCode: providerCreated.readableCode,
          qrCode: providerCreated.qrCode,
          personalAppLink: providerCreated.personalAppLink,
          businessAppLink: providerCreated.businessAppLink,
          corporateAppLink: providerCreated.corporateAppLink,
          validUntil: providerCreated.validUntil,
        });
      }
    } catch (error) {
      const uncertain = Boolean(providerCreated?.paymentId) || !isDefinitiveCreateRejection(error);
      if (uncertain) {
        await needsReview(
          row,
          "PROVIDER_CREATE_UNCERTAIN",
          "تعذّر التأكد من نتيجة إنشاء الدفعة عند مزود الدفع",
          {
            provider,
            providerPaymentId: providerCreated?.paymentId || null,
            providerOrderRef,
            errorCode: error?.code || null,
          },
          ["awaiting_payment"]
        ).catch((reviewError) =>
          log.error?.(`[payments] failed to persist provider-create review ${row.public_id}: ${reviewError?.message || reviewError}`)
        );
      } else {
        await repo.transition(row.id, ["awaiting_payment"], "declined", {
          failureCode: error?.code || "PROVIDER_CREATE_FAILED",
        });
      }
      log.warn?.(`[payments] ${provider} create failed: ${error?.code || error?.message} (${error?.providerCode || "-"})`);
      throw new AppError("PAYMENT_PROVIDER_UNAVAILABLE", { status: 502 });
    }

    // Only one open payment per customer: close older ones (if one of them was
    // paid at the same moment, its sync turns it into a refund).
    const others = await repo.listOtherAwaiting(customerUserId, row.id).catch(() => []);
    for (const other of others) {
      const closed = await repo.transition(other.id, ["awaiting_payment"], "cancelled", { failureCode: "REPLACED" });
      if (closed) await providerCancel(closed).catch(() => {});
    }
    return checkoutView(ready);
  }

  // ---------------------------------------------------------------------------
  // Read / cancel / callback
  // ---------------------------------------------------------------------------

  async function viewWithChildren(row) {
    const children = row?.order_group_id ? await repo.listGroupChildren(row.order_group_id).catch(() => []) : null;
    return checkoutView(row, { children });
  }

  async function getCheckout(customerUserId, publicId, { sync = true } = {}) {
    let row = await repo.getByPublicId(publicId);
    if (!row || Number(row.customer_user_id) !== Number(customerUserId)) {
      throw new AppError("PAYMENT_NOT_FOUND", { status: 404 });
    }
    const lastCheck = row.last_checked_at ? new Date(row.last_checked_at).getTime() : 0;
    const due = now() - lastCheck > 2500;
    if (sync && due && ["awaiting_payment", "paid", "creating_order", "refund_pending"].includes(row.status)) {
      row = (await syncCheckout(row.id).catch((e) => {
        log.warn?.(`[payments] sync on read failed: ${e?.code || e?.message}`);
        return null;
      })) || (await repo.getById(row.id));
    }
    return viewWithChildren(row);
  }

  async function cancelCheckout(customerUserId, publicId) {
    const row = await repo.getByPublicId(publicId);
    if (!row || Number(row.customer_user_id) !== Number(customerUserId)) {
      throw new AppError("PAYMENT_NOT_FOUND", { status: 404 });
    }
    const cancelled = await repo.transition(row.id, ["awaiting_payment"], "cancelled", { failureCode: "CUSTOMER_CANCELLED" });
    if (!cancelled) {
      // Already paid / finished: tell the app the real state.
      return viewWithChildren(await syncCheckout(row.id).catch(() => row) || row);
    }
    await providerCancel(cancelled).catch((e) =>
      log.warn?.(`[payments] provider cancel failed (sweeper will re-check): ${e?.code || e?.message}`)
    );
    return viewWithChildren(cancelled);
  }

  /** FIB status callback: only a hint to re-check with FIB. */
  async function handleCallback(publicId, token) {
    const row = await repo.getByPublicId(publicId);
    if (!row) return false;
    const a = Buffer.from(String(row.callback_token));
    const b = Buffer.from(String(token || ""));
    if (a.length !== b.length || !crypto.timingSafeEqual(a, b)) return false;
    await syncCheckout(row.id);
    return true;
  }

  // ---------------------------------------------------------------------------
  // The state machine
  // ---------------------------------------------------------------------------

  async function needsReview(row, eventType, title, details = {}, from = null) {
    const updated = await repo.transition(row.id, from || [row.status], "needs_review", {
      reviewNote: `${eventType}: ${title}`.slice(0, 900),
      failureCode: eventType,
    });
    await repo.raiseAlert({
      checkoutId: row.id,
      eventType,
      title: `💳 ${title}`,
      details: { publicId: row.public_id, amountIqd: Number(row.amount_iqd), paymentId: row.provider_payment_id, ...details },
      customerUserId: row.customer_user_id,
    });
    return updated || (await repo.getById(row.id));
  }

  async function requestRefund(row, from, reason, extraFields = {}) {
    const paidAtRaw = extraFields.paidAt || row.paid_at;
    const paidAt = paidAtRaw ? new Date(paidAtRaw).getTime() : null;
    if (isCard(row)) {
      // No refund API for card payments: a person refunds it, never silently.
      const review = await needsReview(
        row,
        "MANUAL_REFUND_REQUIRED",
        `دفع بالبطاقة يحتاج استرجاع يدوي (${reason}) — ${Number(row.amount_iqd)} د.ع`,
        { reason, cardMasked: extraFields.cardMasked || row.card_masked || null },
        from
      );
      await repo.updateFields(row.id, { refundReason: reason, ...extraFields }).catch(() => {});
      if (row.order_group_id) {
        await repo.updateOrderGroupPaymentStatus(row.order_group_id, "refund_review").catch(() => {});
      }
      notifySafe({
        userId: row.customer_user_id,
        type: "order_payment_refund_review",
        title: "↩️ راح نرجعلك فلوسك",
        body: `الطلب ما اكتمل، وفريق الدعم راح يرجعلك ${Number(row.amount_iqd).toLocaleString("en-US")} د.ع على بطاقتك.`,
        textEn: { title: "↩️ We'll refund you", body: `The order didn't go through; support will refund ${row.amount_iqd} IQD to your card.` },
        payload: { paymentId: row.public_id, reason, target: "orders" },
      });
      return review;
    }
    if (paidAt && now() - paidAt > REFUND_WINDOW_MS) {
      const review = await needsReview(
        row,
        "REFUND_WINDOW_PASSED",
        `استرجاع يدوي مطلوب (${reason}) — مرّت 24 ساعة على الدفع`,
        { reason },
        from
      );
      if (row.order_group_id) {
        await repo.updateOrderGroupPaymentStatus(row.order_group_id, "refund_review").catch(() => {});
      }
      return review;
    }
    // One atomic step from [from] → refund_pending: no other worker can turn
    // this payment into an order in between.
    const pending = await repo.transition(row.id, from, "refund_pending", {
      ...extraFields,
      refundReason: reason,
      refundRequestedAt: new Date(now()),
    });
    if (!pending) return repo.getById(row.id);
    if (pending.order_group_id) {
      await repo.updateOrderGroupPaymentStatus(pending.order_group_id, "refund_pending").catch(() => {});
    }
    try {
      await providerRefund(pending);
    } catch (error) {
      if (error instanceof FibError && !error.retryable && error.httpStatus && error.httpStatus < 500) {
        const review = await needsReview(
          pending,
          "REFUND_REJECTED",
          `${isZaincash(pending) ? "زين كاش" : "FIB"} رفض الاسترجاع (${reason})`,
          { providerCode: error.providerCode },
          ["refund_pending"]
        );
        if (pending.order_group_id) {
          await repo.updateOrderGroupPaymentStatus(pending.order_group_id, "refund_review").catch(() => {});
        }
        return review;
      }
      log.warn?.(`[payments] refund request failed, will retry: ${error?.code || error?.message}`);
    }
    return pending;
  }

  /** Paid → create the order exactly once (or refund if it can't be made). */
  async function fulfill(row) {
    const claimed = await repo.transition(row.id, ["paid"], "creating_order");
    if (!claimed) return repo.getById(row.id);
    const payload = claimed.checkout_payload || {};

    // Re-price right now: the customer must get exactly what they paid for.
    let preview;
    try {
      preview = await orders.previewOrder(claimed.customer_user_id, payload);
    } catch (error) {
      return requestRefund(claimed, ["creating_order"], `ORDER_UNAVAILABLE:${error?.message || "PREVIEW_FAILED"}`.slice(0, 80));
    }
    const currentAmount = wholeIqd(preview?.totals?.totalAmount);
    if (currentAmount !== Number(claimed.amount_iqd)) {
      return requestRefund(claimed, ["creating_order"], "PRICE_CHANGED");
    }

    let created;
    try {
      created = await orders.createPrepaidOrderGroup(claimed.customer_user_id, payload, {
        paymentMethod: METHOD_BY_PROVIDER[claimed.provider] || "fib",
        paymentCheckoutId: claimed.id,
        expectedAmountIqd: Number(claimed.amount_iqd),
      });
    } catch (error) {
      if (isUniqueCheckoutViolation(error)) {
        const group = await repo.findOrderGroupByCheckout(claimed.id);
        if (group) {
          return repo.transition(claimed.id, ["creating_order"], "order_created", { orderGroupId: group.id });
        }
      }
      log.error?.(`[payments] order creation failed after payment ${claimed.public_id}: ${error?.message}`);
      return requestRefund(claimed, ["creating_order"], `ORDER_CREATE_FAILED:${error?.message || "ERROR"}`.slice(0, 80));
    }

    const groupId = Number(created?.orderGroup?.id);
    const done = await repo.transition(claimed.id, ["creating_order"], "order_created", { orderGroupId: groupId });
    const groupTotal = Number(created?.orderGroup?.total_amount);
    if (Number.isFinite(groupTotal) && Math.abs(groupTotal - Number(claimed.amount_iqd)) > 0.001) {
      await repo.raiseAlert({
        checkoutId: claimed.id,
        eventType: "ORDER_TOTAL_MISMATCH",
        title: `💳 مبلغ الطلب (${groupTotal}) يختلف عن المدفوع (${claimed.amount_iqd})`,
        details: { orderGroupId: groupId, paid: Number(claimed.amount_iqd), orderTotal: groupTotal },
        customerUserId: claimed.customer_user_id,
      });
    }
    const firstOrderId = Number(created?.children?.[0]?.id) || null;
    notifySafe({
      userId: claimed.customer_user_id,
      type: "order_payment_confirmed",
      title: "✅ تم الدفع وطلبك صار عند المتجر",
      body: `استلمنا ${Number(claimed.amount_iqd).toLocaleString("en-US")} د.ع ${methodLabel(claimed)} وطلبك قيد التنفيذ.`,
      textEn: { title: "✅ Payment received — your order is placed", body: `We received ${claimed.amount_iqd} IQD${methodLabelEn(claimed)}. Your order is on its way to the store.` },
      orderId: firstOrderId,
      payload: { orderGroupId: groupId, paymentId: claimed.public_id, target: "order_details" },
    });
    return done || (await repo.getById(claimed.id));
  }

  /** After the order exists: a fully cancelled order is refunded automatically. */
  async function watchOrder(row) {
    await repo.updateFields(row.id, { lastCheckedAt: new Date(now()) });
    if (!row.order_group_id) return row;
    const children = await repo.listGroupChildren(row.order_group_id);
    if (!children.length) return row;
    const cancelled = children.filter((c) => CANCELLED_STATUSES.has(String(c.status)));
    if (cancelled.length === children.length) {
      return requestRefund(row, ["order_created"], "ORDER_CANCELLED");
    }
    if (cancelled.length > 0) {
      const due = cancelled.reduce((sum, c) => sum + Number(c.total_amount || 0), 0);
      return needsReview(row, "PARTIAL_CANCELLATION", `جزء من طلب مدفوع إلكترونياً انلغى — يستحق استرجاع ${due} د.ع يدوياً`, {
        orderGroupId: Number(row.order_group_id),
        cancelledOrderIds: cancelled.map((c) => Number(c.id)),
        refundDueIqd: due,
      }, ["order_created"]);
    }
    return row;
  }

  async function checkProvider(row) {
    try {
      const status = await providerStatus(row);
      await repo.updateFields(
        row.id,
        {
          providerStatus: status.attemptFailed ? "ATTEMPT_FAILED" : status.status,
          ...(status.attemptFailed ? { decliningReason: status.attemptFailed } : {}),
          lastCheckedAt: new Date(now()),
        },
        { incrementAttempts: true }
      );
      return status;
    } catch (error) {
      await repo.updateFields(row.id, { lastCheckedAt: new Date(now()) }, { incrementAttempts: true });
      if (error?.code === "FIB_PAYMENT_NOT_FOUND") {
        return { status: "NOT_FOUND" };
      }
      throw error;
    }
  }

  function paidFields(status) {
    return {
      providerStatus: "PAID",
      paidAt: status.paidAt || new Date(now()),
      paidByName: status.paidBy?.name ? String(status.paidBy.name).slice(0, 160) : null,
      paidByIban: maskIban(status.paidBy?.iban),
      cardMasked: status.cardMasked || undefined,
      authorizationCode: status.authorizationCode || undefined,
      providerReference: status.reference || undefined,
    };
  }

  /** Brings one checkout up to date with FIB and moves it forward. Idempotent. */
  async function syncCheckout(id) {
    const row = await repo.getById(id);
    if (!row) return null;

    switch (row.status) {
      case "awaiting_payment":
      case "cancelled": {
        if (!row.provider_payment_id) {
          // FIB payment was never created (crash between insert and create).
          const createdAt = new Date(row.created_at).getTime();
          if (row.status === "awaiting_payment" && now() - createdAt > 2 * 60 * 1000) {
            return needsReview(
              row,
              "PROVIDER_CREATE_UNCERTAIN",
              "تعطّل إنشاء الدفعة قبل حفظ رقمها عند مزود الدفع",
              { provider: row.provider },
              ["awaiting_payment"]
            );
          }
          return row;
        }
        let st;
        try {
          st = await checkProvider(row);
        } catch (error) {
          const age = now() - new Date(row.created_at).getTime();
          const uncertainAfter = isCard(row)
            ? CARD_WINDOW_MS + CARD_LATE_WATCH_MS
            : FIB_UNCERTAIN_AFTER_MS;
          if (age >= uncertainAfter) {
            return needsReview(
              row,
              "PROVIDER_STATUS_UNAVAILABLE",
              "تعذّر التحقق من الحالة النهائية للدفعة عند مزود الدفع",
              { provider: row.provider, errorCode: error?.code || null },
              [row.status]
            );
          }
          throw error;
        }
        if (st.status === "PAID") {
          if (isZaincash(row) && String(st.paymentId || "") !== String(row.provider_payment_id || "")) {
            return needsReview(row, "TRANSACTION_ID_MISMATCH", "معرّف عملية زين كاش لا يطابق الدفعة", { received: st.paymentId || null });
          }
          if (isZaincash(row) && String(st.externalReferenceId || "") !== String(row.provider_order_ref || "")) {
            return needsReview(row, "EXTERNAL_REFERENCE_MISMATCH", "مرجع زين كاش لا يطابق الدفعة", { received: st.externalReferenceId || null });
          }
          if (isZaincash(row) && String(st.orderId || "") !== String(row.public_id || "")) {
            return needsReview(row, "PROVIDER_ORDER_ID_MISMATCH", "رقم الطلب عند زين كاش لا يطابق الدفعة", { received: st.orderId || null });
          }
          if (!st.currency || st.currency !== "IQD") {
            return needsReview(row, "CURRENCY_MISMATCH", `عملة الدفع ${st.currency} مو IQD`, { currency: st.currency });
          }
          if (!Number.isFinite(Number(st.amountIqd)) || Number(st.amountIqd) !== Number(row.amount_iqd)) {
            return needsReview(row, "AMOUNT_MISMATCH", `المبلغ المدفوع (${st.amountIqd}) يختلف عن المطلوب (${row.amount_iqd})`, { paid: st.amountIqd });
          }
          if (row.status === "cancelled") {
            // Paid at the same moment the customer cancelled → give it back
            // (never an order: cancelled goes straight to refund_pending).
            return requestRefund(
              row,
              ["cancelled"],
              row.failure_code === "REPLACED" ? "REPLACED_BY_NEWER_PAYMENT" : "CUSTOMER_CANCELLED",
              paidFields(st)
            );
          }
          const paid = await repo.transition(row.id, ["awaiting_payment"], "paid", paidFields(st));
          if (!paid) return repo.getById(row.id);
          return fulfill(paid);
        }
        if (st.status === "DECLINED") {
          if (row.status === "cancelled") {
            return repo.updateFields(row.id, { providerStatus: "DECLINED", decliningReason: st.decliningReason });
          }
          return repo.transition(row.id, ["awaiting_payment"], "declined", {
            providerStatus: "DECLINED",
            decliningReason: st.decliningReason,
            failureCode: st.decliningReason || "DECLINED",
          });
        }
        if (st.status === "REFUNDED" || st.status === "REFUND_REQUESTED") {
          return needsReview(row, "UNEXPECTED_REFUND", "FIB يقول الدفعة مسترجعة قبل ما نسوي طلب", { providerStatus: st.status });
        }
        if (st.status === "NOT_FOUND") {
          return needsReview(row, "PAYMENT_NOT_FOUND", "الدفعة مو موجودة عند مزود الدفع");
        }
        if (isCard(row) && row.status === "awaiting_payment") {
          // The card gateway never expires a payment itself (a failed attempt
          // is retryable on its page): only our window closes it.
          const until = row.valid_until ? new Date(row.valid_until).getTime() : 0;
          if (until && now() > until) {
            return repo.transition(row.id, ["awaiting_payment"], "declined", {
              failureCode: "PAYMENT_EXPIRATION",
              decliningReason: "PAYMENT_EXPIRATION",
            });
          }
        }
        return repo.getById(row.id); // UNPAID — keep waiting (FIB declines it after 15 min)
      }

      case "declined": {
        // A closed card payment can still complete on FIB's page (no cancel
        // API). Measured from created_at: each check bumps updated_at.
        const createdAt = new Date(row.created_at).getTime();
        if (!isCard(row) || !row.provider_payment_id || now() - createdAt > CARD_WINDOW_MS + CARD_LATE_WATCH_MS) {
          return row;
        }
        let st;
        try {
          st = await checkProvider(row);
        } catch (error) {
          // Escalate before the sweeper's late-payment watch ends. Otherwise a
          // provider outage across the final checks could hide a late success.
          if (now() - createdAt >= CARD_WINDOW_MS + CARD_LATE_WATCH_MS - 2 * 60 * 1000) {
            return needsReview(
              row,
              "CARD_FINAL_STATUS_UNAVAILABLE",
              "تعذّر التأكد من الحالة النهائية لدفعة البطاقة بعد إغلاقها",
              { errorCode: error?.code || null },
              ["declined"]
            );
          }
          throw error;
        }
        if (st.status !== "PAID") return repo.getById(row.id);
        return requestRefund(row, ["declined"], "PAID_AFTER_EXPIRY", paidFields(st));
      }

      case "paid":
        return fulfill(row);

      case "creating_order": {
        const since = now() - new Date(row.updated_at).getTime();
        if (since < 2 * 60 * 1000) return row; // another worker is on it
        // Crashed mid-creation: did the order get created?
        const group = await repo.findOrderGroupByCheckout(row.id);
        if (group) {
          return repo.transition(row.id, ["creating_order"], "order_created", { orderGroupId: group.id });
        }
        const back = await repo.transition(row.id, ["creating_order"], "paid");
        return back ? fulfill(back) : repo.getById(row.id);
      }

      case "refund_pending": {
        let st;
        try {
          st = await checkProvider(row);
        } catch (error) {
          const requestedAt = row.refund_requested_at ? new Date(row.refund_requested_at).getTime() : 0;
          if (requestedAt && now() - requestedAt > 10 * 60 * 1000) {
            const review = await needsReview(
              row,
              "REFUND_STATUS_UNAVAILABLE",
              `تعذّر التأكد من الاسترجاع بعد 10 دقائق (${row.refund_reason})`,
              { errorCode: error?.code || null },
              ["refund_pending"]
            );
            if (row.order_group_id) {
              await repo.updateOrderGroupPaymentStatus(row.order_group_id, "refund_review").catch(() => {});
            }
            return review;
          }
          throw error;
        }
        if (st.status === "REFUNDED") {
          const refunded = await repo.transition(row.id, ["refund_pending"], "refunded", {
            refundedAt: new Date(now()),
            providerStatus: "REFUNDED",
          });
          if (refunded) {
            if (refunded.order_group_id) {
              await repo.updateOrderGroupPaymentStatus(refunded.order_group_id, "refunded").catch(() => {});
            }
            notifySafe({
              userId: row.customer_user_id,
              type: "order_payment_refunded",
              title: "↩️ رجّعنالك فلوسك",
              body: `رجعنا ${Number(row.amount_iqd).toLocaleString("en-US")} د.ع ${refundTarget(row)} لأن الطلب ما اكتمل.`,
              textEn: { title: "↩️ Your money was refunded", body: `${row.amount_iqd} IQD was returned to ${refundTargetEn(row)} because the order didn't go through.` },
              payload: { paymentId: row.public_id, reason: row.refund_reason, target: "orders" },
            });
          }
          return refunded || (await repo.getById(row.id));
        }
        if (st.status === "PAID") {
          // Refund request didn't stick — retry, give up to a human after 10 minutes.
          const requestedAt = row.refund_requested_at ? new Date(row.refund_requested_at).getTime() : 0;
          if (now() - requestedAt > 10 * 60 * 1000) {
            const review = await needsReview(
              row,
              "REFUND_STUCK",
              `الاسترجاع ما تم بعد 10 دقائق (${row.refund_reason})`,
              {},
              ["refund_pending"]
            );
            if (row.order_group_id) {
              await repo.updateOrderGroupPaymentStatus(row.order_group_id, "refund_review").catch(() => {});
            }
            return review;
          }
          await providerRefund(row).catch(() => {});
        }
        return repo.getById(row.id);
      }

      case "order_created":
        return watchOrder(row);

      default:
        return row; // declined / refunded / needs_review: final
    }
  }

  /**
   * ZainCash redirect / webhook: only a hint to re-check (by our public id or
   * by ZainCash's transaction id). The inquiry API decides what happened.
   */
  async function handleZaincashHint({ publicId = null, transactionId = null } = {}) {
    const row = publicId ? await repo.getByPublicId(publicId) : transactionId ? await repo.getByProviderPaymentId(transactionId) : null;
    if (!row || !isZaincash(row)) return null;
    if (transactionId && String(row.provider_payment_id || "") !== String(transactionId)) return null;
    return syncCheckout(row.id);
  }

  /** Background pass over everything that still needs attention. */
  async function sweep() {
    const rows = await repo.listForSweep();
    let processed = 0;
    for (const row of rows) {
      try {
        await syncCheckout(row.id);
        processed += 1;
      } catch (error) {
        log.warn?.(`[payments] sweep ${row.public_id}: ${error?.code || error?.message}`);
      }
    }
    return { checked: rows.length, processed };
  }

  return {
    availableMethods,
    startCheckout,
    getCheckout,
    cancelCheckout,
    handleCallback,
    handleZaincashHint,
    syncCheckout,
    sweep,
  };
}
