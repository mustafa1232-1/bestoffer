import assert from "node:assert/strict";
import test from "node:test";
import jwt from "jsonwebtoken";

import { createPaymentsService } from "../modules/payments/payments.service.js";
import {
  createZaincashClient,
  normalizeZaincashStatus,
  transactionIdFromPayload,
  transactionIdFromJwt,
  verifyZaincashJwt,
  zaincashConfigFromEnv,
} from "../modules/payments/zaincash.client.js";

// In-memory repo with the same atomic transition semantics as the SQL repo.
function fakeRepo() {
  const rows = [];
  const groups = [];
  const alerts = [];
  let seq = 0;
  const col = {
    status: "status", providerPaymentId: "provider_payment_id", providerStatus: "provider_status",
    validUntil: "valid_until", decliningReason: "declining_reason", paidAt: "paid_at", paidByName: "paid_by_name",
    paidByIban: "paid_by_iban", orderGroupId: "order_group_id", failureCode: "failure_code", refundReason: "refund_reason",
    refundRequestedAt: "refund_requested_at", refundedAt: "refunded_at", reviewNote: "review_note",
    lastCheckedAt: "last_checked_at", providerOrderRef: "provider_order_ref", redirectUrl: "redirect_url",
    providerReference: "provider_reference",
  };
  const apply = (row, fields) => {
    for (const [k, v] of Object.entries(fields)) if (col[k] && v !== undefined) row[col[k]] = v;
    row.updated_at = new Date();
  };
  return {
    rows, groups, alerts,
    async insertCheckout(r) {
      const row = {
        id: ++seq, public_id: r.publicId, customer_user_id: r.customerUserId, provider: r.provider,
        status: "awaiting_payment", amount_iqd: r.amountIqd, currency: "IQD", checkout_payload: r.payload,
        idempotency_key: r.idempotencyKey, callback_token: r.callbackToken,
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
    async getByProviderPaymentId(p) {
      const r = rows.find((x) => x.provider_payment_id === p);
      return r ? { ...r } : null;
    },
    async transition(id, from, to, fields = {}) {
      const r = rows.find((x) => x.id === id);
      if (!r || !from.includes(r.status)) return null;
      apply(r, { ...fields, status: to });
      return { ...r };
    },
    async updateFields(id, fields = {}) {
      const r = rows.find((x) => x.id === id);
      apply(r, fields);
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
      const g = groups.find((x) => x.id === Number(groupId));
      if (g) g.payment_status = status;
      return g || null;
    },
    async listForSweep() {
      return rows.map((x) => ({ ...x }));
    },
    async raiseAlert(a) {
      alerts.push(a);
    },
  };
}

function fakeZaincash() {
  const payments = new Map();
  const calls = { initiate: 0, refund: 0 };
  return {
    enabled: true,
    environment: "uat",
    supportsRefund: true,
    calls,
    payments,
    async initiate({ orderId, amountIqd, successUrl, failureUrl, externalReferenceId }) {
      calls.initiate += 1;
      const paymentId = `00000000-0000-4000-8000-00000000000${calls.initiate}`;
      payments.set(paymentId, { orderId, status: "UNPAID", amountIqd, successUrl, failureUrl, externalReferenceId });
      return {
        paymentId,
        externalReferenceId,
        redirectUrl: `https://pg-uat.zaincash.iq/transaction/pay?id=${paymentId}`,
        validUntil: new Date(Date.now() + 15 * 60_000),
      };
    },
    async getStatus(id) {
      const p = payments.get(id);
      return {
        paymentId: id, status: p.status, amountIqd: p.paidAmount ?? p.amountIqd, currency: "IQD",
        paidAt: p.status === "PAID" ? new Date() : null,
        decliningReason: p.status === "DECLINED" ? "PAYMENT_EXPIRATION" : null,
        paidBy: p.status === "PAID" ? { name: null, iban: "9647802999569" } : null,
        reference: p.status === "PAID" ? "op-1" : null,
        externalReferenceId: p.externalReferenceId,
        orderId: p.orderId,
      };
    },
    async refund(id) {
      calls.refund += 1;
      payments.set(id, { ...payments.get(id), status: "REFUND_REQUESTED" });
    },
  };
}

function setup({ total = 25000 } = {}) {
  const repo = fakeRepo();
  const zaincash = fakeZaincash();
  const fib = { enabled: false, async cancel() { throw new Error("FIB must not be called"); }, async refund() { throw new Error("FIB must not be called"); } };
  const state = { total, previewError: null, created: 0 };
  let gid = 100;
  const orders = {
    async previewOrder() {
      if (state.previewError) throw state.previewError;
      return { totals: { totalAmount: state.total } };
    },
    async createPrepaidOrderGroup(_u, _p, { paymentMethod, paymentCheckoutId }) {
      state.created += 1;
      const group = {
        id: ++gid, payment_checkout_id: paymentCheckoutId, payment_method: paymentMethod, total_amount: state.total,
        children: [{ id: gid * 10, status: "pending", total_amount: state.total }],
      };
      repo.groups.push(group);
      return { orderGroup: group, children: group.children };
    },
  };
  const notes = [];
  const svc = createPaymentsService({
    repo, fib, card: null, zaincash, orders,
    notify: async (n) => notes.push(n),
    log: { warn() {}, error() {} },
  });
  return { repo, zaincash, orders: state, notes, svc };
}

const ORDER = { addressId: 5, merchantId: 1, items: [{ productId: 9, quantity: 2 }] };
const startZc = (svc, key = "zc-key-0001") =>
  svc.startCheckout(7, { method: "zaincash", idempotencyKey: key, order: ORDER, callbackBaseUrl: "https://api.test" });

test("zaincash: listed only when enabled; start gives ZainCash's page at the server price", async () => {
  const { svc, zaincash, repo } = setup();
  assert.equal(svc.availableMethods().methods.find((m) => m.key === "zaincash").available, true);
  const c = await startZc(svc);
  assert.equal(c.method, "zaincash");
  assert.equal(c.provider, "zaincash");
  assert.equal(c.amount, 25000);
  assert.ok(c.redirectUrl.startsWith("https://pg-uat.zaincash.iq/"));
  const row = repo.rows[0];
  const p = zaincash.payments.get(row.provider_payment_id);
  assert.equal(p.orderId, row.public_id);
  assert.equal(p.externalReferenceId, row.provider_order_ref);
  assert.equal(p.successUrl, `https://api.test/api/payments/zaincash/return/${row.public_id}?result=success`);
  assert.equal(p.failureUrl, `https://api.test/api/payments/zaincash/return/${row.public_id}?result=failure`);
});

test("zaincash: SUCCESS confirmed by inquiry → exactly one 'zaincash' prepaid order", async () => {
  const { svc, zaincash, repo, orders, notes } = setup();
  await startZc(svc);
  const row = repo.rows[0];
  await svc.syncCheckout(row.id);
  assert.equal(repo.rows[0].status, "awaiting_payment");
  zaincash.payments.get(row.provider_payment_id).status = "PAID";
  await Promise.all([svc.syncCheckout(row.id), svc.handleZaincashHint({ publicId: row.public_id })]);
  assert.equal(orders.created, 1);
  assert.equal(repo.groups[0].payment_method, "zaincash");
  assert.equal(repo.rows[0].status, "order_created");
  assert.equal(repo.rows[0].paid_by_iban, "9647…9569", "wallet number stored masked");
  assert.match(notes.at(-1).body, /زين كاش/);
});

test("zaincash: expired / failed → declined, never an order", async () => {
  const { svc, zaincash, repo, orders } = setup();
  await startZc(svc);
  const row = repo.rows[0];
  zaincash.payments.get(row.provider_payment_id).status = "DECLINED";
  await svc.syncCheckout(row.id);
  assert.equal(repo.rows[0].status, "declined");
  assert.equal(repo.rows[0].failure_code, "PAYMENT_EXPIRATION");
  assert.equal(orders.created, 0);
});

test("zaincash: cancel is local (no cancel API); paying anyway → automatic reversal", async () => {
  const { svc, zaincash, repo, orders } = setup();
  await startZc(svc);
  const row = repo.rows[0];
  const out = await svc.cancelCheckout(7, row.public_id);
  assert.equal(out.status, "cancelled");
  zaincash.payments.get(row.provider_payment_id).status = "PAID";
  await svc.syncCheckout(row.id);
  assert.equal(orders.created, 0);
  assert.equal(repo.rows[0].status, "refund_pending");
  assert.equal(zaincash.calls.refund, 1);
  zaincash.payments.get(row.provider_payment_id).status = "REFUNDED";
  await svc.syncCheckout(row.id);
  assert.equal(repo.rows[0].status, "refunded");
});

test("zaincash: paid but the order can't be made → reversal through ZainCash, not FIB", async () => {
  const { svc, zaincash, repo, orders, notes } = setup();
  await startZc(svc);
  const row = repo.rows[0];
  orders.total = 26000; // price changed while paying
  zaincash.payments.get(row.provider_payment_id).status = "PAID";
  await svc.syncCheckout(row.id);
  assert.equal(repo.rows[0].status, "refund_pending");
  assert.equal(repo.rows[0].refund_reason, "PRICE_CHANGED");
  assert.equal(zaincash.calls.refund, 1);
  zaincash.payments.get(row.provider_payment_id).status = "REFUNDED";
  await svc.syncCheckout(row.id);
  assert.equal(repo.rows[0].status, "refunded");
  assert.match(notes.at(-1).body, /زين كاش/);
});

test("zaincash: a paid amount different from the order → needs review, no order", async () => {
  const { svc, zaincash, repo, orders } = setup();
  await startZc(svc);
  const row = repo.rows[0];
  Object.assign(zaincash.payments.get(row.provider_payment_id), { status: "PAID", paidAmount: 1000 });
  await svc.syncCheckout(row.id);
  assert.equal(repo.rows[0].status, "needs_review");
  assert.equal(orders.created, 0);
  assert.equal(repo.alerts[0].eventType, "AMOUNT_MISMATCH");
});

test("zaincash: SUCCESS missing amount or currency fails closed", async () => {
  for (const field of ["amount", "currency"]) {
    const { svc, zaincash, repo, orders } = setup();
    await startZc(svc, `missing-${field}-key`);
    const row = repo.rows[0];
    const payment = zaincash.payments.get(row.provider_payment_id);
    payment.status = "PAID";
    if (field === "amount") payment.paidAmount = Number.NaN;
    const original = zaincash.getStatus;
    zaincash.getStatus = async (id) => {
      const out = await original(id);
      if (field === "currency") out.currency = null;
      return out;
    };
    await svc.syncCheckout(row.id);
    assert.equal(repo.rows[0].status, "needs_review");
    assert.equal(orders.created, 0);
    assert.equal(repo.alerts[0].eventType, field === "amount" ? "AMOUNT_MISMATCH" : "CURRENCY_MISMATCH");
  }
});

test("zaincash: SUCCESS with mismatched provider identity never creates an order", async () => {
  for (const field of ["paymentId", "externalReferenceId", "orderId"]) {
    const { svc, zaincash, repo, orders } = setup();
    await startZc(svc, `mismatch-${field}-key`);
    const row = repo.rows[0];
    zaincash.payments.get(row.provider_payment_id).status = "PAID";
    const original = zaincash.getStatus;
    zaincash.getStatus = async (id) => ({ ...await original(id), [field]: `wrong-${field}` });
    await svc.syncCheckout(row.id);
    assert.equal(repo.rows[0].status, "needs_review");
    assert.equal(orders.created, 0);
  }
});

test("zaincash: webhook/redirect hint only re-checks; unknown ids do nothing", async () => {
  const { svc, zaincash, repo, orders } = setup();
  await startZc(svc);
  const row = repo.rows[0];
  assert.equal(await svc.handleZaincashHint({ transactionId: "11111111-1111-4111-8111-111111111111" }), null);
  // A hint while still unpaid creates nothing.
  await svc.handleZaincashHint({ transactionId: row.provider_payment_id });
  assert.equal(orders.created, 0);
  zaincash.payments.get(row.provider_payment_id).status = "PAID";
  await svc.handleZaincashHint({ transactionId: row.provider_payment_id });
  assert.equal(orders.created, 1);
});

test("zaincash client: config, status mapping, JWT transaction id, init + inquiry + reverse wire format", async () => {
  assert.equal(zaincashConfigFromEnv({ ZAINCASH_ENABLED: "true", ZAINCASH_BASE_URL: "https://x" }).enabled, false);
  const defaults = zaincashConfigFromEnv({
    ZAINCASH_ENABLED: "true", ZAINCASH_BASE_URL: "https://pg-api.zaincash.iq", ZAINCASH_CLIENT_ID: "id", ZAINCASH_CLIENT_SECRET: "s", ZAINCASH_API_KEY: "api-key",
  });
  assert.equal(defaults.enabled, true);
  assert.equal(defaults.serviceType, "Delivery");
  assert.equal(defaults.environment, "production");
  assert.equal(zaincashConfigFromEnv({
    ZAINCASH_ENABLED: "true", ZAINCASH_BASE_URL: "https://evil.example", ZAINCASH_CLIENT_ID: "id",
    ZAINCASH_CLIENT_SECRET: "s", ZAINCASH_API_KEY: "api-key",
  }).enabled, false, "untrusted API hosts cannot be enabled");
  const cfg = zaincashConfigFromEnv({
    ZAINCASH_ENABLED: "true", ZAINCASH_BASE_URL: "https://pg-api-uat.zaincash.iq/", ZAINCASH_CLIENT_ID: "id",
    ZAINCASH_CLIENT_SECRET: "secret", ZAINCASH_API_KEY: "api-key", ZAINCASH_SERVICE_TYPE: "JAWS", ZAINCASH_LANGUAGE: "Ar",
  });
  assert.equal(cfg.enabled, true);
  assert.equal(cfg.environment, "uat");
  assert.equal(cfg.language, "ar");
  assert.equal(cfg.baseUrl, "https://pg-api-uat.zaincash.iq");

  assert.equal(normalizeZaincashStatus("SUCCESS"), "PAID");
  assert.equal(normalizeZaincashStatus("EXPIRED"), "DECLINED");
  assert.equal(normalizeZaincashStatus("FAILED"), "DECLINED");
  assert.equal(normalizeZaincashStatus("REFUNDED"), "REFUNDED");
  assert.equal(normalizeZaincashStatus("OTP_SENT"), "UNPAID");
  assert.equal(normalizeZaincashStatus("CUSTOMER_AUTHENTICATION_REQUIRED"), "UNPAID");

  const tid = "9632850b-f356-4cf5-8b64-a0a4e13e5bcd";
  const unsignedJwt = (claims) => `h.${Buffer.from(JSON.stringify(claims)).toString("base64url")}.s`;
  assert.equal(transactionIdFromJwt(unsignedJwt({ data: { transactionDetails: { transactionId: tid } } })), tid);
  assert.equal(transactionIdFromJwt(unsignedJwt({ transactionId: "not-a-uuid" })), null);
  assert.equal(transactionIdFromJwt("garbage"), null);
  const signed = jwt.sign({ data: { transactionId: tid } }, "api-key", { algorithm: "HS256", expiresIn: "5m" });
  const verified = verifyZaincashJwt(signed, "api-key");
  assert.equal(transactionIdFromPayload(verified), tid);
  assert.equal(verifyZaincashJwt(signed, "wrong-key"), null);
  assert.equal(verifyZaincashJwt(unsignedJwt({ data: { transactionId: tid } }), "api-key"), null);

  const seen = [];
  const fetchImpl = async (url, init) => {
    seen.push({ url, init });
    const body = (o) => ({ status: 200, text: async () => JSON.stringify(o) });
    if (url.endsWith("/oauth2/token")) return body({ access_token: "tok", expires_in: 3600 });
    if (url.endsWith("/transaction/init")) {
      return body({ status: "SUCCESS", transactionDetails: { transactionId: tid }, redirectUrl: "https://pg-uat.zaincash.iq/transaction/pay?id=1", expiryTime: "2026-12-01T13:15:28.970+03:00" });
    }
    if (url.includes("/transaction/inquiry/")) {
      return body({ status: "SUCCESS", transactionDetails: { transactionId: tid, externalReferenceId: "ext-1", orderId: "pub-1", operationId: "op9", amount: { currency: "IQD", value: 1000 } }, customer: { phone: "9647802999569" }, timeStamps: { completedAt: "2026-12-01T13:05:00+03:00" } });
    }
    if (url.endsWith("/transaction/reverse")) return body({ status: "SUCCESS" });
    return { status: 404, text: async () => "" };
  };
  const client = createZaincashClient(cfg, { fetchImpl });
  const init = await client.initiate({ orderId: "pub-1", amountIqd: 1000, successUrl: "https://a/s", failureUrl: "https://a/f", externalReferenceId: "ext-1" });
  assert.equal(init.paymentId, tid);
  const initBody = JSON.parse(seen[1].init.body);
  assert.deepEqual(initBody, {
    language: "ar", externalReferenceId: "ext-1", orderId: "pub-1", serviceType: "JAWS",
    amount: { value: 1000, currency: "IQD" }, redirectUrls: { successUrl: "https://a/s", failureUrl: "https://a/f" },
  });
  assert.match(seen[0].init.body, /scope=payment%3Aread\+payment%3Awrite/);
  const st = await client.getStatus(tid);
  assert.equal(st.status, "PAID");
  assert.equal(st.amountIqd, 1000);
  assert.equal(st.paidBy.iban, "9647802999569");
  assert.equal(st.externalReferenceId, "ext-1");
  assert.equal(st.orderId, "pub-1");
  assert.equal(seen.filter((s) => s.url.endsWith("/oauth2/token")).length, 1, "payment token reused");
  await client.refund(tid, "PRICE_CHANGED");
  assert.match(seen.at(-2).init.body, /scope=reverse%3Awrite/, "reverse uses its own scope");
  assert.deepEqual(JSON.parse(seen.at(-1).init.body), { transactionId: tid, reason: "PRICE_CHANGED" });

  await client.refund(tid, "a".repeat(100) + "+,");
  assert.equal(JSON.parse(seen.at(-1).init.body).reason.length, 44);

  // An error that ZainCash returns with HTTP 200 is a definitive rejection.
  const errClient = createZaincashClient(cfg, {
    fetchImpl: async (url) => ({
      status: 200,
      text: async () => JSON.stringify(url.endsWith("/oauth2/token") ? { access_token: "t", expires_in: 60 } : { err: { msg: "Invalid Language Code" }, redirectUrl: null }),
    }),
  });
  await assert.rejects(
    errClient.initiate({ orderId: "x", amountIqd: 1000, successUrl: "s", failureUrl: "f" }),
    (e) => e.code === "ZAINCASH_INIT_FAILED" && e.httpStatus === 400 && e.providerCode === "Invalid Language Code"
  );

  const evilRedirectClient = createZaincashClient(cfg, {
    fetchImpl: async (url) => ({
      status: 200,
      text: async () => JSON.stringify(url.endsWith("/oauth2/token")
        ? { access_token: "t", expires_in: 60 }
        : { status: "SUCCESS", transactionDetails: { transactionId: tid }, redirectUrl: "https://evil.example/pay" }),
    }),
  });
  await assert.rejects(
    evilRedirectClient.initiate({ orderId: "x", amountIqd: 1000, successUrl: "https://a/s", failureUrl: "https://a/f" }),
    (e) => e.code === "ZAINCASH_INIT_FAILED"
  );
});
