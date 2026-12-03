import assert from "node:assert/strict";
import test from "node:test";

import { pool, q } from "../config/db.js";
import { createUser } from "../modules/auth/auth.repo.js";
import * as repo from "../modules/live-carts/live-carts.repo.js";
import { deleteMyAccountData } from "../modules/users/users.repo.js";
import * as service from "../modules/live-carts/live-carts.service.js";

const MARK = `lc_${Date.now().toString(36)}_`;
let n = 0;
let customer;
let staff;
let outsider;
let superAdmin;
let owner;
let merchantA;
let merchantB;
let burger;
let cola;
let foreign;
let seq = 0;

async function user(role, { roleKey = null, superAdminFlag = false } = {}) {
  n += 1;
  const row = await createUser({
    fullName: `${MARK}${role}${n}`,
    username: `${MARK}${n}`,
    phone: `07${String(Date.now() + n * 13).slice(-9)}`,
    pinHash: "x",
    block: "A1",
    buildingNumber: "12",
    apartment: "3",
    role,
    analyticsConsentGranted: true,
    analyticsConsentVersion: "t",
    analyticsConsentGrantedAt: new Date().toISOString(),
    chatQualityReviewConsent: true,
  });
  await q(`UPDATE app_user SET admin_role_key=$2, is_super_admin=$3 WHERE id=$1`, [
    row.id,
    roleKey,
    superAdminFlag,
  ]);
  return Number(row.id);
}

async function merchant(name, ownerId) {
  const r = await q(
    `INSERT INTO merchant (name, type, owner_user_id, is_approved)
     VALUES ($1,'restaurant',$2,TRUE) RETURNING id`,
    [`${MARK}${name}`, ownerId]
  );
  return Number(r.rows[0].id);
}

async function product(merchantId, name) {
  const r = await q(
    `INSERT INTO product (merchant_id, name, price) VALUES ($1,$2,5000) RETURNING id`,
    [merchantId, name]
  );
  return Number(r.rows[0].id);
}

const item = (productId, quantity = 1, merchantId = merchantA) => ({
  key: `${merchantId}-${productId}`,
  merchantId,
  productId,
  quantity,
  unitPrice: 5000,
});

function sync(lines, signal = "cart", extra = {}) {
  seq += 1;
  return repo.syncCart({
    userId: customer,
    clientId: "device-1",
    seq,
    signal,
    lines,
    ...extra,
  });
}

async function eventually(check) {
  for (let i = 0; i < 60; i += 1) {
    const value = await check();
    if (value) return value;
    await new Promise((r) => setTimeout(r, 50));
  }
  return null;
}

const alertsFor = async (userId) =>
  (
    await q(
      `SELECT type, body, payload FROM app_notification
        WHERE user_id=$1 AND type LIKE 'admin_live_cart_%' ORDER BY id`,
      [userId]
    )
  ).rows;

test.before(async () => {
  customer = await user("user");
  staff = await user("staff", { roleKey: "orders_support" });
  outsider = await user("staff", { roleKey: "ads_manager" });
  superAdmin = await user("admin", { superAdminFlag: true });
  owner = await user("owner");
  const owner2 = await user("owner");
  merchantA = await merchant("روزا", owner);
  merchantB = await merchant("بقالة", owner2);
  burger = await product(merchantA, "برجر");
  cola = await product(merchantA, "كولا");
  foreign = await product(merchantB, "خبز");
});

test.beforeEach(async () => {
  await q(`DELETE FROM live_cart WHERE customer_user_id=$1`, [customer]);
  await q(`DELETE FROM app_notification WHERE user_id = ANY($1::bigint[])`, [
    [staff, outsider, superAdmin, owner],
  ]);
  seq = 0;
});

test.after(async () => {
  await q(`DELETE FROM live_cart WHERE customer_user_id=$1`, [customer]);
  await pool.end().catch(() => {});
});

test("records a customer's edits, including an item put back", async () => {
  await sync([item(burger, 1)]);
  await sync([item(burger, 2), item(cola, 1)]);
  await sync([item(burger, 2)]);
  const { cart } = await sync([item(burger, 2), item(cola, 1)]);
  assert.equal(cart.items_count, 3);
  assert.equal(Number(cart.estimated_subtotal), 15000);
  const events = (await repo.listEvents(cart.id)).reverse();
  assert.deepEqual(
    events.map((e) => `${e.action}:${e.product_name}`),
    ["added:برجر", "increased:برجر", "added:كولا", "removed:كولا", "restored:كولا"]
  );
  const open = await q(
    `SELECT COUNT(*)::int AS c FROM live_cart WHERE customer_user_id=$1`,
    [customer]
  );
  assert.equal(open.rows[0].c, 1);
});

test("emptying and refilling continues the same cart without a new alert", async () => {
  const first = (await sync([item(burger)])).cart;
  const emptied = (await sync([])).cart;
  assert.equal(emptied.status, "emptied");
  assert.equal((await sync([])).cart, null);
  const again = (await sync([item(burger)])).cart;
  assert.equal(again.id, first.id);
  assert.equal(again.status, "active");
  assert.equal(again.closed_at, null);
});

test("ignores late packets and products of another store", async () => {
  await sync([item(burger, 3)]);
  const late = await repo.syncCart({
    userId: customer,
    clientId: "device-1",
    seq: 1,
    signal: "cart",
    lines: [item(burger, 1)],
  });
  assert.equal(late.stale, true);
  const { cart } = await sync([item(burger, 3), item(foreign, 1, merchantA)]);
  assert.equal(cart.items.length, 1);
});

test("dwell cannot jump the queue and cannot open a cart", async () => {
  assert.equal((await sync([item(burger)], "dwell")).cart, null);
  await sync([item(burger)]);
  assert.equal((await sync([item(burger)], "dwell")).cart.stage, "browsing");
  await q(
    `UPDATE live_cart SET started_at = NOW() - INTERVAL '2 minutes' WHERE customer_user_id=$1`,
    [customer]
  );
  assert.equal((await sync([item(burger)], "dwell")).cart.stage, "serious");
});

test("staff get one alert per stage; others get none; browsing is silent", async () => {
  const dto = (signal) => {
    seq += 1;
    return { clientId: "device-1", seq, signal, lines: [item(burger)] };
  };
  await service.syncCustomerCart(customer, dto("cart"));
  await new Promise((r) => setTimeout(r, 200));
  assert.equal((await alertsFor(staff)).length, 0);

  await service.syncCustomerCart(customer, dto("cart_opened"));
  assert.ok(await eventually(async () => (await alertsFor(staff)).length === 1));
  await service.syncCustomerCart(customer, dto("cart_opened"));
  await service.syncCustomerCart(customer, dto("checkout"));
  assert.ok(await eventually(async () => (await alertsFor(staff)).length === 2));
  await service.syncCustomerCart(customer, dto("checkout"));
  await new Promise((r) => setTimeout(r, 200));

  for (const id of [staff, superAdmin]) {
    const rows = await alertsFor(id);
    assert.deepEqual(
      rows.map((r) => r.type),
      ["admin_live_cart_started", "admin_live_cart_checkout"]
    );
    assert.equal(rows[0].payload.appSurface, "company");
    assert.equal(rows[0].payload.target, "admin_live_carts");
  }
  assert.equal((await alertsFor(outsider)).length, 0);
});

test("staying a minute turns the cart serious but alerts nobody; opening it does", async () => {
  const dto = (signal) => {
    seq += 1;
    return { clientId: "device-1", seq, signal, lines: [item(burger)] };
  };
  await service.syncCustomerCart(customer, dto("cart"));
  await q(`UPDATE live_cart SET started_at = NOW() - INTERVAL '2 minutes' WHERE customer_user_id=$1`, [customer]);
  await service.syncCustomerCart(customer, dto("dwell"));
  await new Promise((r) => setTimeout(r, 200));
  const row = (await q(`SELECT * FROM live_cart WHERE customer_user_id=$1`, [customer])).rows[0];
  assert.equal(row.stage, "serious");
  assert.ok(row.dwelled_at);
  assert.equal(row.opened_at, null);
  assert.equal((await alertsFor(staff)).length, 0);
  await service.syncCustomerCart(customer, dto("cart_opened"));
  assert.ok(await eventually(async () => (await alertsFor(staff)).length === 1));
});

test("one staff member follows a cart; others see who and cannot take it", async () => {
  const cartId = Number((await sync([item(burger)], "cart_opened")).cart.id);
  const set = (actorUserId, handled, isSuperAdmin = false) =>
    service.setHandling({ cartId, actorUserId, handled, isSuperAdmin });

  assert.equal((await set(outsider, false)).handledByName, null);
  const mine = await set(staff, true);
  assert.equal(mine.handledByMe, true);
  assert.equal((await set(staff, true)).handledByMe, true);
  const seen = (
    await service.listForStaff({ scope: "active", stage: null, limit: 50 }, superAdmin)
  ).carts.find((c) => c.id === cartId);
  assert.equal(seen.handledByMe, false);
  assert.ok(seen.handledByName.startsWith(MARK));
  await assert.rejects(set(outsider, true), /HANDLED_BY_OTHER/);
  await assert.rejects(set(outsider, false), /HANDLED_BY_OTHER/);
  assert.equal((await set(superAdmin, false, true)).handledByName, null);

  const race = await Promise.allSettled([set(staff, true), set(superAdmin, true, true)]);
  assert.equal(race.filter((r) => r.status === "fulfilled").length, 1);
  await service.linkOrderToLiveCart(customer, { id: 9, merchant_id: merchantA });
  await assert.rejects(set(outsider, true), /NOT_ACTIVE/);
  await assert.rejects(
    service.setHandling({ cartId: 999999999, actorUserId: staff, handled: true }),
    /NOT_FOUND/
  );
});

test("parallel claims alert once", async () => {
  const { cart } = await sync([item(burger)], "checkout");
  const claims = await Promise.all([1, 2, 3, 4].map(() => repo.claimAlert(cart.id)));
  assert.equal(claims.filter(Boolean).length, 1);
});

test("staff view shows name and place, never the phone", async () => {
  await sync([item(burger, 2)], "cart_opened");
  const out = await service.listForStaff({ scope: "active", stage: null, limit: 50 });
  const cart = out.carts.find((c) => c.customerName?.startsWith(MARK));
  assert.equal(cart.customerBlock, "A1");
  assert.equal(cart.stores[0].items[0].productName, "برجر");
  assert.equal(cart.events[0].action, "added");
  assert.equal(out.counters.seriousCarts >= 1, true);
  assert.equal(/phone/i.test(JSON.stringify(out)), false);
  assert.equal((await service.getForStaff(cart.id)).id, cart.id);
  await assert.rejects(service.getForStaff(999999999), /LIVE_CART_NOT_FOUND/);
});

test("a placed order closes the cart, even just after it was emptied", async () => {
  const first = (await sync([item(burger)], "checkout")).cart;
  await service.linkOrderToLiveCart(customer, { id: 501, merchant_id: merchantA });
  let row = (await q(`SELECT * FROM live_cart WHERE id=$1`, [first.id])).rows[0];
  assert.equal(row.status, "converted");
  assert.deepEqual(row.converted_order_ids.map(Number), [501]);
  await sync([]);

  const second = (await sync([item(burger)])).cart;
  assert.notEqual(second.id, first.id);
  await sync([]);
  await service.linkOrderToLiveCart(customer, {
    orderGroup: { id: 1 },
    children: [{ id: 502, merchant_id: merchantA }],
  });
  row = (await q(`SELECT * FROM live_cart WHERE id=$1`, [second.id])).rows[0];
  assert.equal(row.status, "converted");
});

test("the basket already ordered is not a new cart until the app clears it", async () => {
  await sync([item(burger, 2)], "checkout");
  await service.linkOrderToLiveCart(customer, { id: 90, merchant_id: merchantA });
  const relaunch = { clientId: "device-2" };
  assert.equal((await sync([item(burger, 2)], "cart_opened", relaunch)).cart, null);
  assert.equal((await sync([item(burger, 2)], "checkout", relaunch)).cart, null);
  assert.equal((await sync([], "cart", relaunch)).cart, null);
  // Cleared: ordering the very same thing again is a real new cart.
  const again = (await sync([item(burger, 2)], "cart", relaunch)).cart;
  assert.equal(again.status, "active");
});

test("deleting an account removes its carts and the alerts naming it", async () => {
  const leaving = await user("user");
  const { cart } = await repo.syncCart({
    userId: leaving, clientId: "x", seq: 1, signal: "checkout", lines: [item(burger)],
  });
  await q(
    `INSERT INTO app_notification (user_id, type, title, body, payload)
     VALUES ($1,'admin_live_cart_checkout','t','name',$2::jsonb)`,
    [staff, JSON.stringify({ liveCartId: Number(cart.id) })]
  );
  await deleteMyAccountData({ userId: leaving, anonymizedPinHash: "x" });
  assert.equal((await alertsFor(staff)).length, 0);
  assert.equal((await q(`SELECT 1 FROM live_cart WHERE id=$1`, [cart.id])).rows.length, 0);
});

test("an order from another store does not close the cart", async () => {
  const { cart } = await sync([item(burger)]);
  await service.linkOrderToLiveCart(customer, { id: 1, merchant_id: merchantB });
  const row = (await q(`SELECT status FROM live_cart WHERE id=$1`, [cart.id])).rows[0];
  assert.equal(row.status, "active");
  await service.linkOrderToLiveCart(customer, undefined);
});

test("idle carts close; a later visit is a new cart", async () => {
  const { cart } = await sync([item(burger)]);
  await q(`UPDATE live_cart SET last_activity_at = NOW() - INTERVAL '31 minutes' WHERE id=$1`, [cart.id]);
  const fresh = (await sync([item(burger)])).cart;
  assert.notEqual(fresh.id, cart.id);
  assert.equal(
    (await q(`SELECT status FROM live_cart WHERE id=$1`, [cart.id])).rows[0].status,
    "abandoned"
  );
  await q(`UPDATE live_cart SET last_activity_at = NOW() - INTERVAL '31 minutes' WHERE id=$1`, [fresh.id]);
  assert.ok((await repo.closeIdleCarts()) >= 1);
});

test("old carts lose the person, the order link, the history and the alerts", async () => {
  const { cart } = await sync([item(burger)], "checkout");
  await service.linkOrderToLiveCart(customer, { id: 77, merchant_id: merchantA });
  await q(
    `INSERT INTO app_notification (user_id, type, title, body, payload)
     VALUES ($1,'admin_live_cart_checkout','t','b',$2::jsonb)`,
    [staff, JSON.stringify({ liveCartId: Number(cart.id) })]
  );
  await q(`UPDATE live_cart SET closed_at = NOW() - INTERVAL '8 days' WHERE id=$1`, [cart.id]);
  assert.ok((await repo.anonymizeOldCarts()) >= 1);
  const row = (await q(`SELECT * FROM live_cart WHERE id=$1`, [cart.id])).rows[0];
  assert.equal(row.customer_user_id, null);
  assert.deepEqual(row.converted_order_ids, []);
  assert.equal(row.status, "converted");
  assert.equal((await repo.listEvents(cart.id)).length, 0);
  assert.equal((await alertsFor(staff)).length, 0);
  assert.equal(await repo.getCart(cart.id), null);
  await q(`DELETE FROM live_cart WHERE id=$1`, [cart.id]);
});

test("statistics are a funnel of finished carts", async () => {
  await q(`DELETE FROM live_cart`);
  await sync([item(burger)], "checkout");
  await service.linkOrderToLiveCart(customer, { id: 1, merchant_id: merchantA });
  await sync([]);
  await sync([item(burger)], "cart_opened");
  await q(`UPDATE live_cart SET status='abandoned', closed_at=NOW() WHERE status='active'`);
  await sync([item(burger)]);
  await q(`UPDATE live_cart SET started_at = NOW() - INTERVAL '2 minutes' WHERE status='active'`);
  await sync([item(burger)], "dwell");
  await q(`UPDATE live_cart SET status='abandoned', closed_at=NOW() WHERE status='active'`);
  const { stages } = await service.statsForStaff(14);
  assert.deepEqual(
    stages.map((s) => [s.stage, s.total, s.converted, s.conversionRate]),
    [
      ["browsing", 3, 1, 33.3],
      ["stayed", 1, 0, 0],
      ["opened", 2, 1, 50],
      ["checkout", 1, 1, 100],
    ]
  );
});

test("kill switch stops collection", async () => {
  process.env.LIVE_CARTS_ENABLED = "false";
  try {
    const out = await service.syncCustomerCart(customer, {
      clientId: "d",
      seq: 1,
      signal: "cart",
      lines: [item(burger)],
    });
    assert.equal(out.enabled, false);
    const r = await q(`SELECT COUNT(*)::int c FROM live_cart WHERE customer_user_id=$1`, [customer]);
    assert.equal(r.rows[0].c, 0);
  } finally {
    delete process.env.LIVE_CARTS_ENABLED;
  }
});
