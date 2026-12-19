import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import test from "node:test";

import { pool, q } from "../config/db.js";
import { getDeliveryEarningsBreakdown } from "../modules/analytics/analytics.repo.js";
import { ownerSalesInsights } from "../modules/owner/owner.service.js";

const users = [];
const merchants = [];

async function user(role) {
  const key = randomUUID().replaceAll("-", "").slice(0, 18);
  const r = await q(
    `INSERT INTO app_user(full_name,phone,pin_hash,block,building_number,apartment,username,role,phone_verified_at)
     VALUES($2,$1,'x','A','1','1',$1,$3,NOW()) RETURNING id`,
    [key, `Insights QA ${users.length + 1}`, role],
  );
  users.push(Number(r.rows[0].id));
  return users.at(-1);
}

async function store(ownerId) {
  const r = await q(
    `INSERT INTO merchant(name,type,owner_user_id,is_open,is_approved)
     VALUES($1,'market',$2,TRUE,TRUE) RETURNING id`,
    [`Insights Store ${randomUUID().slice(0, 8)}`, ownerId],
  );
  merchants.push(Number(r.rows[0].id));
  return merchants.at(-1);
}

async function product(merchantId, name, { available = true } = {}) {
  const r = await q(
    `INSERT INTO product(merchant_id,name,price,is_available) VALUES($1,$2,1000,$3) RETURNING id`,
    [merchantId, name, available],
  );
  return Number(r.rows[0].id);
}

async function order({
  merchantId,
  customerId,
  courierId = null,
  status = "delivered",
  items = [],
  serviceFee = 0,
  deliveryFee = 0,
  ago = "0 seconds",
  money = {},
}) {
  const subtotal = items.reduce((sum, [, , quantity]) => sum + quantity * 1000, 0);
  const r = await q(
    `INSERT INTO customer_order
       (merchant_id,customer_user_id,delivery_user_id,status,customer_full_name,customer_phone,
        customer_block,customer_building_number,customer_apartment,subtotal,service_fee,delivery_fee,
        total_amount,created_at,delivered_at,merchant_paid_actual,purchase_difference_amount,
        coupon_discount_total,collection_difference_amount,app_due_from_delivery,courier_due_from_app,
        merchant_payment_without_receipt)
     VALUES($1,$2,$3,$4::order_status,'QA','1','A','1','1',$5::numeric,$6::numeric,$7::numeric,
        $5::numeric+$6::numeric+$7::numeric,
        NOW()-$8::interval,NOW()-$8::interval,$9::numeric,$10,$11,$12,$13,$14,$9::numeric IS NOT NULL)
     RETURNING id`,
    [
      merchantId, customerId, courierId, status, subtotal, serviceFee, deliveryFee, ago,
      money.paid ?? null, money.difference ?? 0, money.coupon ?? 0, money.collection ?? 0,
      money.appDue ?? 0, money.courierDue ?? 0,
    ],
  );
  const id = Number(r.rows[0].id);
  for (const [productId, name, quantity] of items) {
    await q(
      `INSERT INTO order_item(order_id,product_id,product_name,unit_price,quantity,line_total)
       VALUES($1,$2,$3,1000,$4::int,$4::int*1000)`,
      [id, productId, name, quantity],
    );
  }
  return id;
}

test.after(async () => {
  await q(`DELETE FROM customer_order WHERE merchant_id=ANY($1::bigint[])`, [merchants]);
  await q(`DELETE FROM merchant WHERE id=ANY($1::bigint[])`, [merchants]);
  await q(`DELETE FROM app_user WHERE id=ANY($1::bigint[])`, [users]);
  await pool.end();
});

test("a courier sees price differences, service fees and their total, with the orders behind them", async () => {
  const merchantId = await store(await user("owner"));
  const customerId = await user("user");
  const courierId = await user("delivery");
  const otherCourier = await user("delivery");
  const base = { merchantId, customerId, courierId, serviceFee: 500, deliveryFee: 1000 };
  // Product value 10,000, store took 9,000: 1,000 for the app.
  const saved = await order({ ...base, items: [[null, "a", 10]], money: { paid: 9000, difference: 1000, appDue: 1500 } });
  // Product value 5,000, store took 7,000: the courier advanced 2,000.
  const advanced = await order({ ...base, items: [[null, "b", 5]], money: { paid: 7000, difference: -2000, courierDue: 1500 } });
  // A coupon lowers what is owed without touching the two headline figures.
  await order({ ...base, items: [[null, "c", 3]], money: { paid: 3000, coupon: 250, appDue: 250 } });
  await order({ ...base, items: [[null, "old", 2]], ago: "70 days", money: { paid: 1000, difference: 1000, appDue: 1500 } });
  await order({ ...base, status: "cancelled", items: [[null, "x", 9]], money: { paid: 1, difference: 999 } });
  await order({ ...base, courierId: otherCourier, items: [[null, "y", 9]], money: { paid: 1, difference: 777 } });

  const day = await getDeliveryEarningsBreakdown(courierId, "day");
  assert.equal(day.ordersCount, 3);
  assert.equal(day.priceDifferenceTotal, -1000);
  assert.equal(day.priceDifferenceForApp, 1000);
  assert.equal(day.priceDifferenceForCourier, 2000);
  assert.equal(day.serviceFeeTotal, 1500);
  assert.equal(day.total, 500);
  assert.equal(day.netDueToApp, 250);
  assert.equal(day.total - day.couponTotal + day.collectionDifferenceTotal, day.netDueToApp);
  assert.equal(day.deliveryFeeTotal, 3000);
  assert.equal(day.unrecordedCount, 0);
  const bySaved = day.rows.find((r) => r.orderId === saved);
  assert.deepEqual(
    [bySaved.productValue, bySaved.paidToStore, bySaved.priceDifference, bySaved.total],
    [10000, 9000, 1000, 1500],
  );
  assert.equal(day.rows.find((r) => r.orderId === advanced).netDueToApp, -1500);

  const all = await getDeliveryEarningsBreakdown(courierId, "all");
  assert.equal(all.ordersCount, 4);
  assert.equal((await getDeliveryEarningsBreakdown(courierId, "nonsense")).period, "day");
});

test("a store sees its best and least sellers, unsold products, customers and the previous period", async () => {
  const ownerId = await user("owner");
  const merchantId = await store(ownerId);
  const regular = await user("user");
  const once = await user("user");
  const hit = await product(merchantId, "Hit");
  const slow = await product(merchantId, "Slow");
  const never = await product(merchantId, "Never");
  const hidden = await product(merchantId, "Hidden", { available: false });
  const removed = await product(merchantId, "Removed");
  await q(`UPDATE product SET deleted_at=NOW() WHERE id=$1`, [removed]);

  await order({ merchantId, customerId: regular, items: [[hit, "Hit", 5], [slow, "Slow", 1]], serviceFee: 500, deliveryFee: 1000 });
  await order({ merchantId, customerId: regular, items: [[hit, "Hit", 3]] });
  await order({ merchantId, customerId: once, items: [[hidden, "Hidden", 4]] });
  await order({ merchantId, customerId: once, status: "cancelled", items: [[never, "Never", 50]] });
  await order({ merchantId, customerId: once, items: [[slow, "Slow", 20]], ago: "400 days" });
  const other = await store(await user("owner"));
  await order({ merchantId: other, customerId: once, items: [[await product(other, "Foreign"), "Foreign", 90]] });

  const day = await ownerSalesInsights(ownerId, "day");
  assert.deepEqual(day.bestSellers.map((p) => [p.name, p.quantity]), [["Hit", 8], ["Hidden", 4], ["Slow", 1]]);
  assert.equal(day.bestSellers[1].isAvailable, false);
  assert.equal(day.bestSellers[0].ordersCount, 2);
  assert.deepEqual(day.leastSellers.map((p) => [p.name, p.quantity]), [["Never", 0], ["Slow", 1], ["Hit", 8]]);
  assert.deepEqual(day.summary, {
    orders: 4, completed: 3, cancelled: 1, sales: 13000, averageOrder: 4333, itemsSold: 13,
  });
  assert.deepEqual(day.catalog, { products: 4, unavailable: 1, unsold: 1 });
  assert.deepEqual(day.customers, { total: 2, returning: 2 });
  assert.equal(day.previous.completed, 0);
  assert.equal(day.hours.reduce((sum, h) => sum + h.orders, 0), 3);
  assert.equal(day.weekdays.length, 1);

  const all = await ownerSalesInsights(ownerId, "all");
  assert.equal(all.previous, null);
  assert.equal(all.bestSellers[0].name, "Slow");
});

test("another user cannot read a store's insights", async () => {
  const stranger = await user("user");
  await assert.rejects(ownerSalesInsights(stranger, "day"));
});
