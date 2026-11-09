import assert from "node:assert/strict";
import crypto from "node:crypto";
import test from "node:test";

import { pool } from "../config/db.js";
import { __ordersRepoTestables } from "../modules/orders/orders.repo.js";
import * as ordersService from "../modules/orders/orders.service.js";
import { isOrderGroupPrepaidTx } from "../modules/payments/prepaid.js";
import * as repo from "../modules/payments/payments.repo.js";
import { createPaymentsService } from "../modules/payments/payments.service.js";
import { cleanupCheckoutFixture } from "./fixtures/multistore-checkout.fixture.js";

// Real database + real order service; only FIB is faked (paying needs the FIB
// test app on a phone). Own fixture namespace (tests run in parallel).
const MARK = "fixt_payfib_";
const { drainOrderSideEffectsForTests } = __ordersRepoTestables;

function phone(suffix) {
  const digest = crypto.createHash("sha1").update(`${MARK}${suffix}`).digest("hex");
  return `07${BigInt(`0x${digest.slice(0, 10)}`)}`.slice(0, 15);
}

async function cleanup(client) {
  await client.query(
    `DELETE FROM payment_checkout WHERE customer_user_id IN (SELECT id FROM app_user WHERE username LIKE '${MARK}%')`
  );
  await cleanupCheckoutFixture(client, MARK);
}

async function seed(client) {
  await cleanup(client);
  const user = async (role, suffix) =>
    Number(
      (
        await client.query(
          `INSERT INTO app_user (full_name, phone, pin_hash, block, building_number, apartment, username, role)
           VALUES ($1,$2,'x','A101','1','1',$3,$4) RETURNING id`,
          [`${MARK}${suffix}`, phone(suffix), `${MARK}${suffix}`, role]
        )
      ).rows[0].id
    );
  const customerId = await user("user", "cust");
  const store = async (suffix) => {
    const owner = await user("owner", `own_${suffix}`);
    const merchantId = Number(
      (
        await client.query(
          `INSERT INTO merchant (name, type, owner_user_id, is_open, is_disabled)
           VALUES ($1,'market',$2,TRUE,FALSE) RETURNING id`,
          [`${MARK}store_${suffix}`, owner]
        )
      ).rows[0].id
    );
    const productId = Number(
      (
        await client.query(
          `INSERT INTO product (merchant_id, name, price, is_available) VALUES ($1,$2,5000,TRUE) RETURNING id`,
          [merchantId, `${MARK}product_${suffix}`]
        )
      ).rows[0].id
    );
    return { merchantId, productId };
  };
  const s1 = await store("a");
  const s2 = await store("b");
  const addressId = Number(
    (
      await client.query(
        `INSERT INTO customer_address (customer_user_id, label, block, building_number, apartment, is_default)
         VALUES ($1,'البيت','A101','1','1',TRUE) RETURNING id`,
        [customerId]
      )
    ).rows[0].id
  );
  return { customerId, s1, s2, addressId };
}

function fakeFib() {
  const status = new Map();
  let n = 0;
  return {
    enabled: true,
    environment: "stage",
    refunds: 0,
    status,
    async createPayment({ amountIqd }) {
      const paymentId = `db-test-${Date.now()}-${++n}`;
      status.set(paymentId, { status: "UNPAID", amountIqd });
      return { paymentId, readableCode: "AAAA-BBBB-CCCC", qrCode: "data:image/png;base64,AA", validUntil: new Date(Date.now() + 900_000) };
    },
    async getStatus(id) {
      const s = status.get(id);
      return { paymentId: id, status: s.status, amountIqd: s.amountIqd, currency: "IQD", paidAt: new Date(), paidBy: null };
    },
    async cancel() {},
    async refund(id) {
      this.refunds += 1;
      status.set(id, { ...status.get(id), status: "REFUND_REQUESTED" });
    },
  };
}

function service(fib) {
  return createPaymentsService({
    repo,
    fib,
    orders: {
      previewOrder: ordersService.previewOrder,
      createPrepaidOrderGroup: ordersService.createPrepaidOrderGroup,
    },
    notify: async () => {},
    log: { warn() {}, error() {} },
  });
}

test("FIB checkout on the real DB: server price → paid → one prepaid order the courier won't collect cash for", async (t) => {
  const client = await pool.connect();
  t.after(async () => {
    await drainOrderSideEffectsForTests();
    await cleanup(client).catch(() => {});
    client.release();
  });
  const fx = await seed(client);
  const fib = fakeFib();
  const svc = service(fib);

  const order = { addressId: fx.addressId, merchantId: fx.s1.merchantId, items: [{ productId: fx.s1.productId, quantity: 2 }] };
  const preview = await ordersService.previewOrder(fx.customerId, order);
  const c = await svc.startCheckout(fx.customerId, {
    method: "fib",
    idempotencyKey: `${MARK}key1`.replace(/[^A-Za-z0-9_-]/g, ""),
    order: { ...order, totalAmount: 1 },
    callbackBaseUrl: "https://api.test",
  });
  assert.equal(c.amount, Math.round(Number(preview.totals.totalAmount)), "amount = server price");
  assert.ok(c.amount >= 10000);

  const row = await repo.getByPublicId(c.id);
  fib.status.set(row.provider_payment_id, { status: "PAID", amountIqd: c.amount });
  await Promise.all([svc.syncCheckout(row.id), svc.syncCheckout(row.id)]);
  await drainOrderSideEffectsForTests();

  const done = await repo.getById(row.id);
  assert.equal(done.status, "order_created");
  const groups = (
    await client.query(`SELECT * FROM order_group WHERE payment_checkout_id = $1`, [row.id])
  ).rows;
  assert.equal(groups.length, 1, "exactly one order");
  const g = groups[0];
  assert.equal(g.payment_method, "fib");
  assert.equal(g.payment_status, "paid");
  assert.equal(Number(g.total_amount), c.amount, "order total = amount paid");
  assert.equal(Number(done.order_group_id), Number(g.id));
  assert.equal(await isOrderGroupPrepaidTx(client, g.id), true);

  const job = (await client.query(`SELECT payment_method FROM delivery_job WHERE order_group_id = $1`, [g.id])).rows[0];
  assert.equal(job.payment_method, "fib", "courier job knows it's prepaid (amount to collect = 0)");

  // The database itself refuses a second order for the same payment.
  await assert.rejects(
    ordersService.createPrepaidOrderGroup(fx.customerId, order, { paymentMethod: "fib", paymentCheckoutId: row.id }),
    (e) => String(e.code) === "23505"
  );

  // The app sees the order ids to open.
  const view = await svc.getCheckout(fx.customerId, c.id, { sync: false });
  assert.equal(view.status, "order_created");
  assert.equal(view.orderIds.length, 1);

  // Store cancels the whole paid order → automatic refund request.
  await client.query(`UPDATE customer_order SET status = 'cancelled_by_store' WHERE order_group_id = $1`, [g.id]);
  // Cancellation discovery must not stop at the provider's 24h automatic
  // refund window; an older payment still needs a manual-review decision.
  await client.query(
    `UPDATE payment_checkout SET paid_at = NOW() - INTERVAL '25 hours', last_checked_at = NULL WHERE id = $1`,
    [row.id]
  );
  const lateCancellationWork = await repo.listForSweep();
  assert.ok(lateCancellationWork.some((item) => Number(item.id) === Number(row.id)));
  await client.query(`UPDATE payment_checkout SET paid_at = NOW() WHERE id = $1`, [row.id]);
  await svc.syncCheckout(row.id);
  const refunding = await repo.getById(row.id);
  assert.equal(refunding.status, "refund_pending");
  assert.equal(refunding.refund_reason, "ORDER_CANCELLED");
  assert.equal(fib.refunds, 1);
});

test("FIB checkout on the real DB: multi-store cart is paid as one amount and becomes one group", async (t) => {
  const client = await pool.connect();
  t.after(async () => {
    await drainOrderSideEffectsForTests();
    await cleanup(client).catch(() => {});
    client.release();
  });
  const fx = await seed(client);
  const fib = fakeFib();
  const svc = service(fib);
  const order = {
    addressId: fx.addressId,
    storeOrders: [
      { merchantId: fx.s1.merchantId, items: [{ productId: fx.s1.productId, quantity: 1 }] },
      { merchantId: fx.s2.merchantId, items: [{ productId: fx.s2.productId, quantity: 1 }], imageUrl: "x" },
    ],
  };
  const preview = await ordersService.previewOrder(fx.customerId, order);
  const c = await svc.startCheckout(fx.customerId, {
    method: "fib",
    idempotencyKey: "fixtpayfibmulti01",
    order,
    callbackBaseUrl: "https://api.test",
  });
  assert.equal(c.amount, Math.round(Number(preview.totals.totalAmount)));
  const row = await repo.getByPublicId(c.id);
  fib.status.set(row.provider_payment_id, { status: "PAID", amountIqd: c.amount });
  await svc.syncCheckout(row.id);
  await drainOrderSideEffectsForTests();

  const g = (await client.query(`SELECT * FROM order_group WHERE payment_checkout_id = $1`, [row.id])).rows[0];
  assert.equal(g.stores_count, 2);
  assert.equal(Number(g.total_amount), c.amount);
  const children = (await client.query(`SELECT id FROM customer_order WHERE order_group_id = $1`, [g.id])).rows;
  assert.equal(children.length, 2);
});

test("FIB checkout on the real DB: price changed after paying → refund, no order", async (t) => {
  const client = await pool.connect();
  t.after(async () => {
    await cleanup(client).catch(() => {});
    client.release();
  });
  const fx = await seed(client);
  const fib = fakeFib();
  const svc = service(fib);
  const order = { addressId: fx.addressId, merchantId: fx.s1.merchantId, items: [{ productId: fx.s1.productId, quantity: 1 }] };
  const c = await svc.startCheckout(fx.customerId, {
    method: "fib",
    idempotencyKey: "fixtpayfibprice01",
    order,
    callbackBaseUrl: "https://api.test",
  });
  await client.query(`UPDATE product SET price = 6000 WHERE id = $1`, [fx.s1.productId]);
  const row = await repo.getByPublicId(c.id);
  fib.status.set(row.provider_payment_id, { status: "PAID", amountIqd: c.amount });
  await svc.syncCheckout(row.id);

  const after = await repo.getById(row.id);
  assert.equal(after.status, "refund_pending");
  assert.equal(after.refund_reason, "PRICE_CHANGED");
  const groups = (await client.query(`SELECT id FROM order_group WHERE payment_checkout_id = $1`, [row.id])).rows;
  assert.equal(groups.length, 0);
});

test("prepaid order creation rejects a price that changed after the final preview", async (t) => {
  const client = await pool.connect();
  t.after(async () => {
    await cleanup(client).catch(() => {});
    client.release();
  });
  const fx = await seed(client);
  const order = {
    addressId: fx.addressId,
    merchantId: fx.s1.merchantId,
    items: [{ productId: fx.s1.productId, quantity: 1 }],
  };
  const preview = await ordersService.previewOrder(fx.customerId, order);
  const expected = Math.round(Number(preview.totals.totalAmount));
  await client.query(`UPDATE product SET price = price + 1000 WHERE id = $1`, [fx.s1.productId]);

  await assert.rejects(
    ordersService.createPrepaidOrderGroup(fx.customerId, order, {
      paymentMethod: "fib",
      paymentCheckoutId: null,
      expectedAmountIqd: expected,
    }),
    /PAYMENT_AMOUNT_CHANGED/
  );

  const groups = (
    await client.query(`SELECT id FROM order_group WHERE customer_user_id = $1`, [fx.customerId])
  ).rows;
  assert.equal(groups.length, 0);
});
