import assert from "node:assert/strict";
import test from "node:test";

import { calculateCourierOrderReconciliation } from "../modules/commerce/courier-reconciliation.logic.js";
import { createFibClient, fibConfigFromEnv } from "../modules/payments/fib.client.js";
import {
  checkoutView,
  createPaymentsService,
  sanitizeCheckoutPayload,
  wholeIqd,
} from "../modules/payments/payments.service.js";

// ---------------------------------------------------------------------------
// In-memory fakes with the same atomic semantics as the SQL repo
// ---------------------------------------------------------------------------

function fakeRepo() {
  const rows = [];
  const groups = [];
  const alerts = [];
  let seq = 0;
  const col = {
    status: "status", providerPaymentId: "provider_payment_id", providerStatus: "provider_status",
    readableCode: "readable_code", qrCode: "qr_code", personalAppLink: "personal_app_link",
    businessAppLink: "business_app_link", corporateAppLink: "corporate_app_link", validUntil: "valid_until",
    decliningReason: "declining_reason", paidAt: "paid_at", paidByName: "paid_by_name", paidByIban: "paid_by_iban",
    orderGroupId: "order_group_id", failureCode: "failure_code", refundReason: "refund_reason",
    refundRequestedAt: "refund_requested_at", refundedAt: "refunded_at", reviewNote: "review_note",
    lastCheckedAt: "last_checked_at", providerOrderRef: "provider_order_ref", redirectUrl: "redirect_url",
    cardMasked: "card_masked", authorizationCode: "authorization_code", providerReference: "provider_reference",
  };
  const apply = (row, fields) => {
    for (const [k, v] of Object.entries(fields)) if (col[k] && v !== undefined) row[col[k]] = v;
    row.updated_at = new Date();
  };
  return {
    rows, groups, alerts,
    async insertCheckout(r) {
      if (rows.some((x) => x.customer_user_id === r.customerUserId && x.idempotency_key === r.idempotencyKey)) return null;
      const row = {
        id: ++seq, public_id: r.publicId, customer_user_id: r.customerUserId, provider: r.provider,
        status: "awaiting_payment", amount_iqd: r.amountIqd, currency: "IQD", checkout_payload: r.payload,
        preview_totals: r.previewTotals, idempotency_key: r.idempotencyKey, callback_token: r.callbackToken,
        created_at: new Date(), updated_at: new Date(), check_attempts: 0,
      };
      rows.push(row);
      return { ...row };
    },
    async findByIdempotencyKey(u, k) {
      const r = rows.find((x) => x.customer_user_id === u && x.idempotency_key === k);
      return r ? { ...r } : null;
    },
    async getById(id) {
      const r = rows.find((x) => x.id === id);
      return r ? { ...r } : null;
    },
    async getByPublicId(p) {
      const r = rows.find((x) => x.public_id === p);
      return r ? { ...r } : null;
    },
    async transition(id, from, to, fields = {}) {
      const r = rows.find((x) => x.id === id);
      if (!r || !from.includes(r.status)) return null;
      apply(r, { ...fields, status: to });
      return { ...r };
    },
    async updateFields(id, fields = {}, { incrementAttempts = false } = {}) {
      const r = rows.find((x) => x.id === id);
      apply(r, fields);
      if (incrementAttempts) r.check_attempts += 1;
      return { ...r };
    },
    async listOtherAwaiting(u, exceptId) {
      return rows.filter((x) => x.customer_user_id === u && x.id !== exceptId && x.status === "awaiting_payment").map((x) => ({ ...x }));
    },
    async findOrderGroupByCheckout(checkoutId) {
      return groups.find((g) => g.payment_checkout_id === checkoutId) || null;
    },
    async listGroupChildren(groupId) {
      return groups.find((g) => g.id === groupId)?.children || [];
    },
    async updateOrderGroupPaymentStatus(groupId, status) {
      const group = groups.find((g) => g.id === Number(groupId));
      if (!group) return null;
      group.payment_status = status;
      return { id: group.id, payment_status: status };
    },
    async listForSweep() {
      return rows.map((x) => ({ ...x }));
    },
    async raiseAlert(a) {
      alerts.push(a);
    },
  };
}

function fakeFib({ amount = 25000 } = {}) {
  const payments = new Map();
  const calls = { create: 0, cancel: 0, refund: 0 };
  let n = 0;
  return {
    enabled: true,
    environment: "stage",
    calls,
    payments,
    setStatus(id, status, extra = {}) {
      payments.set(id, { ...payments.get(id), status, ...extra });
    },
    async createPayment({ amountIqd }) {
      calls.create += 1;
      const paymentId = `pay-${++n}`;
      payments.set(paymentId, { status: "UNPAID", amountIqd: amountIqd ?? amount });
      return {
        paymentId, readableCode: "ABCD-EFGH-IJKL", qrCode: "data:image/png;base64,AAA",
        validUntil: new Date(Date.now() + 15 * 60_000), personalAppLink: "https://p-stage.fib.iq/x",
        businessAppLink: null, corporateAppLink: null,
      };
    },
    async getStatus(id) {
      const p = payments.get(id);
      return {
        paymentId: id, status: p.status, amountIqd: p.paidAmount ?? p.amountIqd, currency: p.currency || "IQD",
        paidAt: p.status === "PAID" ? new Date() : null, decliningReason: p.decliningReason || null,
        paidBy: p.status === "PAID" ? { name: "علي حسن", iban: "IQ69FIQB004129069110001" } : null,
      };
    },
    async cancel(id) {
      calls.cancel += 1;
      payments.set(id, { ...payments.get(id), cancelRequested: true });
    },
    async refund(id) {
      calls.refund += 1;
      payments.set(id, { ...payments.get(id), status: "REFUND_REQUESTED" });
    },
  };
}

function fakeOrders(repo, { total = 25000 } = {}) {
  const state = { total, previewError: null, createError: null, created: 0, groupTotal: null };
  let gid = 100;
  return {
    state,
    async previewOrder() {
      if (state.previewError) throw state.previewError;
      return { totals: { totalAmount: state.total } };
    },
    async createPrepaidOrderGroup(_user, _payload, { paymentMethod, paymentCheckoutId, expectedAmountIqd }) {
      if (state.createError) throw state.createError;
      state.expectedAmountIqd = expectedAmountIqd;
      if (repo.groups.some((g) => g.payment_checkout_id === paymentCheckoutId)) {
        throw Object.assign(new Error("duplicate key"), { code: "23505", constraint: "idx_order_group_payment_checkout_unique" });
      }
      state.created += 1;
      const group = {
        id: ++gid, payment_checkout_id: paymentCheckoutId, payment_method: paymentMethod,
        total_amount: state.groupTotal ?? state.total, payment_status: "paid",
        children: [{ id: gid * 10, status: "pending", total_amount: state.total }],
      };
      repo.groups.push(group);
      return { orderGroup: group, children: group.children };
    },
  };
}

function fakeCard() {
  const payments = new Map();
  const calls = { initiate: 0 };
  return {
    enabled: true,
    environment: "uat",
    supportsRefund: false,
    calls,
    payments,
    async initiate({ orderId, amountIqd, redirectUrl }) {
      calls.initiate += 1;
      const paymentId = `card-${calls.initiate}`;
      payments.set(paymentId, { orderId, status: "UNPAID", amountIqd, redirectUrl });
      return { paymentId, redirectUrl: `https://uatswitch.fib.iq/pay/${paymentId}` };
    },
    async getStatus({ orderId, paymentId }) {
      const p = payments.get(paymentId);
      assert.equal(p.orderId, orderId, "status uses the order the token was bound to");
      return {
        paymentId, status: p.status === "ATTEMPT_FAILED" ? "UNPAID" : p.status, amountIqd: p.status === "PAID" ? p.amountIqd : null, currency: "IQD",
        paidAt: p.status === "PAID" ? new Date() : null, decliningReason: null,
        attemptFailed: p.status === "ATTEMPT_FAILED" ? "Do not honor" : null,
        paidBy: null, cardMasked: "410000******5000", authorizationCode: "667615", reference: "629314000054",
      };
    },
  };
}

function setup(opts = {}) {
  const repo = fakeRepo();
  const fib = fakeFib();
  const card = fakeCard();
  const orders = fakeOrders(repo, opts);
  const notes = [];
  const svc = createPaymentsService({
    repo, fib, card, orders,
    notify: async (n) => notes.push(n),
    now: opts.now || (() => Date.now()),
    log: { warn() {}, error() {} },
  });
  return { repo, fib, card, orders, notes, svc };
}

const ORDER = { addressId: 5, merchantId: 1, items: [{ productId: 9, quantity: 2 }] };
const start = (svc, key = "key-0000001", extra = {}) =>
  svc.startCheckout(7, { method: "fib", idempotencyKey: key, order: { ...ORDER, ...extra }, callbackBaseUrl: "https://api.test" });

// ---------------------------------------------------------------------------

test("amounts: only whole IQD can be paid; payload loses images and unknown fields", () => {
  assert.equal(wholeIqd(25000), 25000);
  assert.equal(wholeIqd("25000.00"), 25000);
  assert.equal(wholeIqd(187.5), null);
  assert.equal(wholeIqd(0), null);
  assert.equal(wholeIqd(-5), null);
  const p = sanitizeCheckoutPayload({
    ...ORDER,
    imageUrl: "x",
    totalAmount: 1, // the app can never set the price
    storeOrders: [{ merchantId: 1, imageUrl: "y", items: [] }],
  });
  assert.equal(p.totalAmount, undefined);
  assert.equal(p.imageUrl, undefined);
  assert.equal(p.storeOrders[0].imageUrl, undefined);
});

test("start: server-priced FIB payment, idempotent, unknown method refused", async () => {
  const { svc, fib, repo } = setup({ total: 25000 });
  await assert.rejects(svc.startCheckout(7, { method: "crypto", idempotencyKey: "key-0000001", order: ORDER }), /PAYMENT_METHOD_UNAVAILABLE/);
  await assert.rejects(svc.startCheckout(7, { method: "fib", idempotencyKey: "x", order: ORDER }), /IDEMPOTENCY_KEY_REQUIRED/);

  const a = await start(svc, "key-0000001", { totalAmount: 1 });
  assert.equal(a.amount, 25000, "price comes from the server preview");
  assert.equal(a.status, "awaiting_payment");
  assert.equal(a.readableCode, "ABCD-EFGH-IJKL");
  assert.ok(a.qrCode.startsWith("data:image/png"));
  const again = await start(svc, "key-0000001");
  assert.equal(again.id, a.id, "double tap → same payment");
  await assert.rejects(
    start(svc, "key-0000001", { items: [{ productId: 9, quantity: 3 }] }),
    /PAYMENT_IDEMPOTENCY_CONFLICT/
  );
  await assert.rejects(
    svc.startCheckout(7, { method: "card", idempotencyKey: "key-0000001", order: ORDER, callbackBaseUrl: "https://api.test" }),
    /PAYMENT_IDEMPOTENCY_CONFLICT/
  );
  assert.equal(fib.calls.create, 1);
  assert.equal(repo.rows[0].checkout_payload.totalAmount, undefined);
});

test("start: a fractional total is refused instead of charging a wrong amount", async () => {
  const { svc, fib } = setup({ total: 1062.5 });
  await assert.rejects(start(svc), /PAYMENT_AMOUNT_NOT_WHOLE_IQD/);
  assert.equal(fib.calls.create, 0);
});

test("start: an uncertain FIB create failure is escalated and returns a clear 502", async () => {
  const { svc, fib, repo } = setup();
  fib.createPayment = async () => {
    throw Object.assign(new Error("x"), { code: "FIB_UNREACHABLE" });
  };
  await assert.rejects(start(svc), /PAYMENT_PROVIDER_UNAVAILABLE/);
  assert.equal(repo.rows[0].status, "needs_review");
  assert.equal(repo.alerts[0].eventType, "PROVIDER_CREATE_UNCERTAIN");
});

test("start: losing the DB write after provider success never marks the payment declined", async () => {
  const { svc, repo } = setup();
  const updateFields = repo.updateFields;
  repo.updateFields = async (id, fields, options) => {
    if (fields.providerPaymentId) throw Object.assign(new Error("db write failed"), { code: "DB_WRITE_FAILED" });
    return updateFields(id, fields, options);
  };

  await assert.rejects(start(svc), /PAYMENT_PROVIDER_UNAVAILABLE/);
  assert.equal(repo.rows[0].status, "needs_review");
  assert.equal(repo.alerts[0].eventType, "PROVIDER_CREATE_UNCERTAIN");
  assert.equal(repo.alerts[0].details.providerPaymentId, "pay-1");
});

test("a new checkout closes the customer's older open payment", async () => {
  const { svc, fib, repo } = setup();
  await start(svc, "key-0000001");
  await start(svc, "key-0000002");
  assert.equal(repo.rows[0].status, "cancelled");
  assert.equal(repo.rows[0].failure_code, "REPLACED");
  assert.equal(fib.calls.cancel, 1);
});

test("PAID (confirmed by FIB) → exactly one order, even when synced concurrently", async () => {
  const { svc, fib, repo, orders, notes } = setup();
  const c = await start(svc);
  const row = repo.rows[0];

  await svc.syncCheckout(row.id);
  assert.equal(repo.rows[0].status, "awaiting_payment", "UNPAID → keep waiting");
  assert.equal(orders.state.created, 0);

  fib.setStatus(row.provider_payment_id, "PAID");
  await Promise.all([svc.syncCheckout(row.id), svc.syncCheckout(row.id), svc.syncCheckout(row.id)]);
  assert.equal(orders.state.created, 1, "one payment → one order");
  assert.equal(repo.rows[0].status, "order_created");
  assert.equal(repo.groups[0].payment_method, "fib");
  assert.equal(orders.state.expectedAmountIqd, 25000, "the paid amount is enforced inside order creation");
  assert.equal(repo.rows[0].paid_by_iban, "IQ69…0001", "IBAN is masked");
  assert.equal(notes[0].type, "order_payment_confirmed");

  const view = await svc.getCheckout(7, c.id, { sync: false });
  assert.equal(view.status, "order_created");
  assert.deepEqual(view.orderIds, [repo.groups[0].children[0].id]);
  assert.equal(view.qrCode, null, "QR is hidden once paid");
  await assert.rejects(svc.getCheckout(8, c.id), /PAYMENT_NOT_FOUND/, "another user can't see it");
});

test("FIB says a different amount was paid → no order, needs review + alert", async () => {
  const { svc, fib, repo, orders } = setup();
  await start(svc);
  fib.setStatus(repo.rows[0].provider_payment_id, "PAID", { paidAmount: 1000 });
  await svc.syncCheckout(repo.rows[0].id);
  assert.equal(orders.state.created, 0);
  assert.equal(repo.rows[0].status, "needs_review");
  assert.equal(repo.alerts[0].eventType, "AMOUNT_MISMATCH");
});

test("declined / expired at FIB → declined, never an order", async () => {
  const { svc, fib, repo, orders } = setup();
  await start(svc);
  fib.setStatus(repo.rows[0].provider_payment_id, "DECLINED", { decliningReason: "PAYMENT_EXPIRATION" });
  await svc.syncCheckout(repo.rows[0].id);
  assert.equal(repo.rows[0].status, "declined");
  assert.equal(repo.rows[0].failure_code, "PAYMENT_EXPIRATION");
  assert.equal(orders.state.created, 0);
});

test("customer cancels but had just paid → refunded, never an order", async () => {
  const { svc, fib, repo, orders, notes } = setup();
  const c = await start(svc);
  const out = await svc.cancelCheckout(7, c.id);
  assert.equal(out.status, "cancelled");
  assert.equal(fib.calls.cancel, 1);

  fib.setStatus(repo.rows[0].provider_payment_id, "PAID");
  await svc.syncCheckout(repo.rows[0].id);
  assert.equal(repo.rows[0].status, "refund_pending");
  assert.equal(repo.rows[0].refund_reason, "CUSTOMER_CANCELLED");
  assert.equal(fib.calls.refund, 1);
  assert.equal(orders.state.created, 0);

  fib.setStatus(repo.rows[0].provider_payment_id, "REFUNDED");
  await svc.syncCheckout(repo.rows[0].id);
  assert.equal(repo.rows[0].status, "refunded");
  assert.equal(notes.at(-1).type, "order_payment_refunded");
});

test("cancel after the order exists does not touch it", async () => {
  const { svc, fib, repo } = setup();
  const c = await start(svc);
  fib.setStatus(repo.rows[0].provider_payment_id, "PAID");
  await svc.syncCheckout(repo.rows[0].id);
  const out = await svc.cancelCheckout(7, c.id);
  assert.equal(out.status, "order_created");
  assert.equal(fib.calls.cancel, 0);
});

test("paid but the price changed / order can't be made → automatic refund", async () => {
  for (const scenario of ["price", "preview", "create"]) {
    const { svc, fib, repo, orders } = setup();
    await start(svc);
    if (scenario === "price") orders.state.total = 26000;
    if (scenario === "preview") orders.state.previewError = new Error("PRODUCT_OUT_OF_STOCK");
    if (scenario === "create") orders.state.createError = new Error("MERCHANT_CLOSED");
    fib.setStatus(repo.rows[0].provider_payment_id, "PAID");
    await svc.syncCheckout(repo.rows[0].id);
    assert.equal(repo.rows[0].status, "refund_pending", scenario);
    assert.equal(fib.calls.refund, 1, scenario);
    assert.equal(orders.state.created, 0, scenario);
  }
});

test("crash recovery: creating_order with an existing order → order_created; without → created once", async () => {
  const { svc, fib, repo, orders } = setup();
  await start(svc);
  const row = repo.rows[0];
  fib.setStatus(row.provider_payment_id, "PAID");
  // Simulate: order created, then the process died before recording it.
  repo.groups.push({ id: 555, payment_checkout_id: row.id, children: [{ id: 5550, status: "pending", total_amount: 25000 }] });
  Object.assign(row, { status: "creating_order", paid_at: new Date(), updated_at: new Date(Date.now() - 3 * 60_000) });
  await svc.syncCheckout(row.id);
  assert.equal(repo.rows[0].status, "order_created");
  assert.equal(repo.rows[0].order_group_id, 555);
  assert.equal(orders.state.created, 0, "no second order");

  // Same, but the order was NOT created → recreated exactly once.
  const second = setup();
  await start(second.svc);
  const r2 = second.repo.rows[0];
  second.fib.setStatus(r2.provider_payment_id, "PAID");
  Object.assign(r2, { status: "creating_order", paid_at: new Date(), updated_at: new Date(Date.now() - 3 * 60_000) });
  await second.svc.syncCheckout(r2.id);
  assert.equal(second.repo.rows[0].status, "order_created");
  assert.equal(second.orders.state.created, 1);
});

test("a duplicate-order DB error is treated as 'already created'", async () => {
  const { svc, fib, repo, orders } = setup();
  await start(svc);
  const row = repo.rows[0];
  repo.groups.push({ id: 777, payment_checkout_id: row.id, children: [] });
  fib.setStatus(row.provider_payment_id, "PAID");
  await svc.syncCheckout(row.id);
  assert.equal(repo.rows[0].status, "order_created");
  assert.equal(repo.rows[0].order_group_id, 777);
  assert.equal(orders.state.created, 0);
  assert.equal(fib.calls.refund, 0);
});

test("paid order fully cancelled → refund; partly cancelled → human review", async () => {
  const { svc, fib, repo } = setup();
  await start(svc);
  fib.setStatus(repo.rows[0].provider_payment_id, "PAID");
  await svc.syncCheckout(repo.rows[0].id);
  repo.groups[0].children[0].status = "cancelled_by_store";
  await svc.syncCheckout(repo.rows[0].id);
  assert.equal(repo.rows[0].status, "refund_pending");
  assert.equal(repo.rows[0].refund_reason, "ORDER_CANCELLED");
  assert.equal(repo.groups[0].payment_status, "refund_pending");
  fib.setStatus(repo.rows[0].provider_payment_id, "REFUNDED");
  await svc.syncCheckout(repo.rows[0].id);
  assert.equal(repo.rows[0].status, "refunded");
  assert.equal(repo.groups[0].payment_status, "refunded");

  const two = setup();
  await start(two.svc);
  two.fib.setStatus(two.repo.rows[0].provider_payment_id, "PAID");
  await two.svc.syncCheckout(two.repo.rows[0].id);
  two.repo.groups[0].children.push({ id: 9999, status: "pending", total_amount: 0 });
  two.repo.groups[0].children[0].status = "cancelled_by_store";
  await two.svc.syncCheckout(two.repo.rows[0].id);
  assert.equal(two.repo.rows[0].status, "needs_review");
  assert.equal(two.repo.alerts[0].eventType, "PARTIAL_CANCELLATION");
  assert.equal(two.repo.groups[0].payment_status, "paid", "remaining stores stay prepaid");
  assert.equal(two.fib.calls.refund, 0);
});

test("an interrupted provider creation is escalated instead of being called unpaid", async () => {
  let clock = Date.now();
  const { svc, repo } = setup({ now: () => clock });
  await start(svc);
  repo.rows[0].provider_payment_id = null;
  clock += 3 * 60 * 1000;
  await svc.syncCheckout(repo.rows[0].id);
  assert.equal(repo.rows[0].status, "needs_review");
  assert.equal(repo.alerts[0].eventType, "PROVIDER_CREATE_UNCERTAIN");
});

test("an expired payment with an unreachable provider is escalated", async () => {
  let clock = Date.now();
  const { svc, fib, repo } = setup({ now: () => clock });
  await start(svc);
  fib.getStatus = async () => {
    throw Object.assign(new Error("offline"), { code: "FIB_UNREACHABLE" });
  };
  clock += 41 * 60 * 1000;
  await svc.syncCheckout(repo.rows[0].id);
  assert.equal(repo.rows[0].status, "needs_review");
  assert.equal(repo.alerts[0].eventType, "PROVIDER_STATUS_UNAVAILABLE");
});

test("a refund whose final provider status stays unreachable is escalated after 10 minutes", async () => {
  let clock = Date.now();
  const { svc, fib, repo, orders } = setup({ now: () => clock });
  const c = await start(svc);
  const row = repo.rows.find((item) => item.public_id === c.id);
  fib.setStatus(row.provider_payment_id, "PAID");
  orders.state.total += 1000;
  await svc.syncCheckout(row.id);
  assert.equal(repo.rows[0].status, "refund_pending");

  clock += 11 * 60 * 1000;
  fib.getStatus = async () => {
    throw Object.assign(new Error("offline"), { code: "FIB_UNREACHABLE" });
  };
  await svc.syncCheckout(row.id);
  assert.equal(repo.rows[0].status, "needs_review");
  assert.equal(repo.alerts.at(-1).eventType, "REFUND_STATUS_UNAVAILABLE");
});

test("refund window (24h) passed → manual review instead of a failing refund", async () => {
  let t = Date.now();
  const { svc, fib, repo } = setup({ now: () => t });
  await start(svc);
  fib.setStatus(repo.rows[0].provider_payment_id, "PAID");
  await svc.syncCheckout(repo.rows[0].id);
  repo.rows[0].paid_at = new Date(t);
  t += 24 * 60 * 60 * 1000;
  repo.groups[0].children[0].status = "cancelled";
  await svc.syncCheckout(repo.rows[0].id);
  assert.equal(repo.rows[0].status, "needs_review");
  assert.equal(fib.calls.refund, 0);
  assert.equal(repo.alerts[0].eventType, "REFUND_WINDOW_PASSED");
});

test("FIB rejects the refund → needs review (no silent loss)", async () => {
  const { svc, fib, repo } = setup();
  await start(svc);
  fib.refund = async () => {
    throw Object.assign(new (await import("../modules/payments/fib.client.js")).FibError("FIB_REFUND_FAILED", { status: 400 }));
  };
  fib.setStatus(repo.rows[0].provider_payment_id, "PAID");
  repo.rows[0].status = "cancelled";
  await svc.syncCheckout(repo.rows[0].id);
  assert.equal(repo.rows[0].status, "needs_review");
  assert.equal(repo.alerts[0].eventType, "REFUND_REJECTED");
});

test("callback with a wrong token does nothing; the right token re-checks with FIB", async () => {
  const { svc, fib, repo, orders } = setup();
  const c = await start(svc);
  fib.setStatus(repo.rows[0].provider_payment_id, "PAID");
  assert.equal(await svc.handleCallback(c.id, "nope"), false);
  assert.equal(orders.state.created, 0);
  assert.equal(await svc.handleCallback(c.id, repo.rows[0].callback_token), true);
  assert.equal(orders.state.created, 1);
});

test("view never leaks the callback token or the raw cart", () => {
  const v = checkoutView({ public_id: "p", status: "awaiting_payment", amount_iqd: 1000, currency: "IQD", callback_token: "secret", checkout_payload: { a: 1 }, qr_code: "q" });
  assert.equal(JSON.stringify(v).includes("secret"), false);
  assert.equal(v.checkout_payload, undefined);
});

test("courier settlement: prepaid order with 0 cash is not a collection difference", () => {
  const base = { totalAmount: 25000, productSubtotal: 22000, couponDiscountTotal: 0, serviceFee: 0, deliveryFee: 3000, merchantPaidActual: 22000 };
  const cash = calculateCourierOrderReconciliation({ ...base, customerReceivedActual: 0 });
  assert.equal(cash.collectionDifference, -25000, "cash order with nothing collected IS a difference");
  const prepaid = calculateCourierOrderReconciliation({ ...base, customerReceivedActual: 0, customerPrepaid: true });
  assert.equal(prepaid.collectionDifference, 0);
  assert.equal(prepaid.courierDueFromApp, 25000, "app owes the courier the store money + his fee");
  assert.equal(prepaid.appDueFromDelivery, 0);
});

test("FIB client: token cached until 15s before expiry, renewed on 401", async () => {
  let t = 0;
  const seen = [];
  const fetchImpl = async (url, init) => {
    seen.push(`${init.method} ${new URL(url).pathname}`);
    if (url.endsWith("/token")) {
      return { status: 200, text: async () => JSON.stringify({ access_token: `tok${seen.length}`, expires_in: 60 }) };
    }
    if (url.endsWith("/status")) {
      if (init.headers.authorization === "Bearer tok1" && seen.length === 2) return { status: 401, text: async () => "" };
      return { status: 200, text: async () => JSON.stringify({ paymentId: "p1", status: "PAID", amount: { amount: 25000, currency: "IQD" }, paidBy: { name: "x", iban: "IQ00" } }) };
    }
    return { status: 201, text: async () => JSON.stringify({ paymentId: "p1", readableCode: "R", qrCode: "q", validUntil: "2026-10-20T07:10:45.564Z" }) };
  };
  const fib = createFibClient({ enabled: true, baseUrl: "https://fib.test", clientId: "a", clientSecret: "b", environment: "stage" }, { fetchImpl, now: () => t });
  const st = await fib.getStatus("p1");
  assert.equal(st.status, "PAID");
  assert.equal(st.amountIqd, 25000);
  await fib.createPayment({ amountIqd: 25000, callbackUrl: "https://api.test/cb" });
  t += 46_000; // past 60-15s
  await fib.getStatus("p1");
  const tokens = seen.filter((s) => s.endsWith("/token")).length;
  assert.equal(tokens, 3, "initial + after 401 + after expiry");
  await assert.rejects(fib.createPayment({ amountIqd: 10.5 }), /FIB_AMOUNT_INVALID/);
});

test("FIB is off unless fully configured", () => {
  assert.equal(fibConfigFromEnv({ FIB_ENABLED: "true", FIB_BASE_URL: "https://x" }).enabled, false);
  assert.equal(
    fibConfigFromEnv({ FIB_ENABLED: "true", FIB_BASE_URL: "https://fib-stage.fib.iq", FIB_CLIENT_ID: "a", FIB_CLIENT_SECRET: "b" }).environment,
    "stage"
  );
});

// ---------------------------------------------------------------------------
// Card payments (FIB card gateway)
// ---------------------------------------------------------------------------

const startCard = (svc, key = "card-key-001") =>
  svc.startCheckout(7, { method: "card", idempotencyKey: key, order: ORDER, callbackBaseUrl: "https://api.test" });

test("card: start gives the FIB card page, server price, 30-minute window", async () => {
  const { svc, card, repo } = setup();
  assert.equal(svc.availableMethods().methods.find((m) => m.key === "card").available, true);
  const c = await startCard(svc);
  assert.equal(c.method, "card");
  assert.equal(c.amount, 25000);
  assert.ok(c.redirectUrl.startsWith("https://uatswitch.fib.iq/"));
  assert.equal(c.qrCode, null);
  const row = repo.rows[0];
  assert.equal(row.provider, "fib_card");
  assert.ok(row.provider_order_ref.startsWith("MSLK"));
  const window = new Date(row.valid_until).getTime() - Date.now();
  assert.ok(window > 29 * 60_000 && window <= 30 * 60_000);
  assert.equal(card.payments.get(row.provider_payment_id).redirectUrl, `https://api.test/api/payments/card/return/${row.public_id}`);
});

test("card: SUCCESS confirmed by FIB → one prepaid 'card' order with the receipt details", async () => {
  const { svc, card, repo, orders } = setup();
  await startCard(svc);
  const row = repo.rows[0];
  await svc.syncCheckout(row.id);
  assert.equal(repo.rows[0].status, "awaiting_payment", "not paid yet (404 at the gateway)");
  card.payments.get(row.provider_payment_id).status = "PAID";
  await Promise.all([svc.syncCheckout(row.id), svc.syncCheckout(row.id)]);
  assert.equal(orders.state.created, 1);
  assert.equal(repo.groups[0].payment_method, "card");
  assert.equal(repo.rows[0].status, "order_created");
  assert.equal(repo.rows[0].card_masked, "410000******5000");
  assert.equal(repo.rows[0].authorization_code, "667615");
});

test("card: paid but the order can't be made → manual refund review (no refund API), never lost", async () => {
  const { svc, card, repo, orders, notes } = setup();
  await startCard(svc);
  orders.state.total = 26000; // price changed while paying
  card.payments.get(repo.rows[0].provider_payment_id).status = "PAID";
  await svc.syncCheckout(repo.rows[0].id);
  assert.equal(orders.state.created, 0);
  assert.equal(repo.rows[0].status, "needs_review");
  assert.equal(repo.rows[0].refund_reason, "PRICE_CHANGED");
  assert.equal(repo.alerts[0].eventType, "MANUAL_REFUND_REQUIRED");
  assert.equal(notes.at(-1).type, "order_payment_refund_review");
});

test("card: unpaid after 30 minutes → closed; a late success goes to manual refund", async () => {
  let t = Date.now();
  const { svc, card, repo, orders } = setup({ now: () => t });
  await startCard(svc);
  const row = repo.rows[0];
  t += 31 * 60_000;
  await svc.syncCheckout(row.id);
  assert.equal(repo.rows[0].status, "declined");
  assert.equal(repo.rows[0].failure_code, "PAYMENT_EXPIRATION");

  card.payments.get(row.provider_payment_id).status = "PAID";
  repo.rows[0].updated_at = new Date(t);
  t += 5 * 60_000;
  await svc.syncCheckout(row.id);
  assert.equal(repo.rows[0].status, "needs_review");
  assert.equal(repo.alerts[0].eventType, "MANUAL_REFUND_REQUIRED");
  assert.equal(orders.state.created, 0);
});

test("card: customer cancels (nothing to call at FIB); a payment made anyway → manual refund", async () => {
  const { svc, card, repo, orders } = setup();
  const c = await startCard(svc);
  const out = await svc.cancelCheckout(7, c.id);
  assert.equal(out.status, "cancelled");
  card.payments.get(repo.rows[0].provider_payment_id).status = "PAID";
  await svc.syncCheckout(repo.rows[0].id);
  assert.equal(repo.rows[0].status, "needs_review");
  assert.equal(repo.rows[0].refund_reason, "CUSTOMER_CANCELLED");
  assert.equal(orders.state.created, 0);
});

test("card: a failed attempt (ERROR mid 3-D Secure) is NOT final — the retry that succeeds places the order", async () => {
  const { svc, card, repo, orders } = setup();
  await startCard(svc);
  const p = card.payments.get(repo.rows[0].provider_payment_id);
  p.status = "ATTEMPT_FAILED";
  await svc.syncCheckout(repo.rows[0].id);
  assert.equal(repo.rows[0].status, "awaiting_payment", "seen live: ERROR, then SUCCESS on the same paymentId");
  assert.equal(repo.rows[0].provider_status, "ATTEMPT_FAILED");
  assert.equal(repo.rows[0].declining_reason, "Do not honor");
  p.status = "PAID";
  await svc.syncCheckout(repo.rows[0].id);
  assert.equal(repo.rows[0].status, "order_created");
  assert.equal(orders.state.created, 1);
});

test("card: any closed card payment that later turns PAID goes to manual refund review (watch from created_at)", async () => {
  const { svc, card, repo, orders } = setup();
  await startCard(svc);
  const row = repo.rows[0];
  Object.assign(row, { status: "declined", failure_code: "ERROR", updated_at: new Date() });
  card.payments.get(row.provider_payment_id).status = "PAID";
  await svc.syncCheckout(row.id);
  assert.equal(row.status, "needs_review");
  assert.equal(row.refund_reason, "PAID_AFTER_EXPIRY");
  assert.equal(orders.state.created, 0, "never an order from a closed payment");

  // past window + 3h (by created_at) → no longer watched, even if updated_at is fresh
  const { svc: svc2, card: card2, repo: repo2 } = setup();
  await startCard(svc2);
  const old = repo2.rows[0];
  Object.assign(old, { status: "declined", failure_code: "PAYMENT_EXPIRATION", created_at: new Date(Date.now() - 4 * 3600 * 1000), updated_at: new Date() });
  card2.payments.get(old.provider_payment_id).status = "PAID";
  await svc2.syncCheckout(old.id);
  assert.equal(old.status, "declined");
});

test("card: an outage during the final late-payment checks is escalated", async () => {
  let clock = Date.now();
  const { svc, card, repo } = setup({ now: () => clock });
  await startCard(svc);
  clock += 31 * 60 * 1000;
  await svc.syncCheckout(repo.rows[0].id);
  assert.equal(repo.rows[0].status, "declined");

  clock += 2 * 60 * 60 * 1000 + 58 * 60 * 1000;
  card.getStatus = async () => {
    throw Object.assign(new Error("offline"), { code: "FIB_CARD_UNREACHABLE" });
  };
  await svc.syncCheckout(repo.rows[0].id);
  assert.equal(repo.rows[0].status, "needs_review");
  assert.equal(repo.alerts.at(-1).eventType, "CARD_FINAL_STATUS_UNAVAILABLE");
});

test("card client: FIB signing rule, Baghdad date format and status mapping", async () => {
  const { signBody, sortKeysDeep, gatewayDateTime, createFibCardClient } = await import("../modules/payments/fib-card.client.js");
  assert.deepEqual(Object.keys(sortKeysDeep({ orderId: 1, amount: 2, Currency: 3, clientInfo: { z: 1, A: 2 } })), ["amount", "clientInfo", "Currency", "orderId"]);
  assert.deepEqual(Object.keys(sortKeysDeep({ clientInfo: { z: 1, A: 2 } }).clientInfo), ["A", "z"]);
  assert.equal(signBody({ b: 1, a: 2 }, "k"), signBody({ a: 2, b: 1 }, "k"), "same signature regardless of key order");
  assert.match(gatewayDateTime(new Date("2026-10-20T11:49:30Z")), /^20\/10\/2026 14:49:30$/);

  const seen = [];
  const responses = {
    "/api/v1/auth/token": { status: 200, body: { accessToken: "tok", expiresIn: 600 } },
    "/api/v1/payment/initiate": { status: 200, body: { paymentId: "pay_1", redirectUrl: "https://uat/x" } },
  };
  let statusReply = { status: 404, body: { errorCode: "404", description: "No transaction found" } };
  const fetchImpl = async (url, init) => {
    const path = new URL(url).pathname.replace("/ACS24", "");
    seen.push({ path, hmac: init.headers["X-HMAC"], body: init.body });
    const r = path === "/api/v1/payments/status" ? statusReply : responses[path];
    return { status: r.status, text: async () => JSON.stringify(r.body) };
  };
  const client = createFibCardClient(
    { enabled: true, baseUrl: "https://uat/ACS24", terminalNumber: "t", institution: "i", merchantId: "m", acquirer: "a", hmacSecret: "s" },
    { fetchImpl }
  );
  const init = await client.initiate({ orderId: "MSLK1", amountIqd: 6500, redirectUrl: "https://r", callbackUrl: "https://c" });
  assert.equal(init.paymentId, "pay_1");
  const sent = JSON.parse(seen[1].body);
  assert.equal(sent.amount, "6500", "amount is a string of whole IQD");
  assert.equal(seen[1].hmac, signBody(sent, "s"));
  assert.equal((await client.getStatus({ orderId: "MSLK1", paymentId: "pay_1" })).status, "UNPAID");
  statusReply = { status: 200, body: { errorCode: "000", paymentData: { status: "SUCCESS", returnCode: "000", amount: "6500", currency: "IQD", hiddenCardNumber: "410000******5000" } } };
  const paid = await client.getStatus({ orderId: "MSLK1", paymentId: "pay_1" });
  assert.equal(paid.status, "PAID");
  assert.equal(paid.amountIqd, 6500);
  statusReply = { status: 200, body: { errorCode: "000", paymentData: { status: "SUCCESS", returnCode: "051", amount: "6500" } } };
  const notMoney = await client.getStatus({ orderId: "MSLK1", paymentId: "pay_1" });
  assert.equal(notMoney.status, "UNPAID", "SUCCESS without returnCode 000 is not money");
  assert.ok(notMoney.attemptFailed);
  statusReply = { status: 200, body: { errorCode: "000", paymentData: { status: "ERROR", codeDescription: "Insufficient funds" } } };
  const bad = await client.getStatus({ orderId: "MSLK1", paymentId: "pay_1" });
  assert.equal(bad.status, "UNPAID", "a failed attempt is retryable on FIB's page — never final");
  assert.equal(bad.attemptFailed, "Insufficient funds");
  await assert.rejects(client.initiate({ orderId: "x", amountIqd: 10.5 }), /FIB_AMOUNT_INVALID/);
});
