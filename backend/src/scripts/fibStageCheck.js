/**
 * Live check against the FIB STAGE environment + the local QA database.
 *
 *   node --env-file=.env.test src/scripts/fibStageCheck.js   (local QA DB only)
 *
 * Seeds a throwaway customer/store, starts a real FIB stage payment through the
 * payments service, reads its real status, cancels it and waits for FIB to
 * decline it, then cleans up. Refuses to run against a production FIB host.
 * (Paying itself needs the FIB Personal Staging app on an Android phone.)
 */
import crypto from "node:crypto";

import { pool } from "../config/db.js";
import * as ordersService from "../modules/orders/orders.service.js";
import { createFibClient, fibConfigFromEnv } from "../modules/payments/fib.client.js";
import * as repo from "../modules/payments/payments.repo.js";
import { createPaymentsService } from "../modules/payments/payments.service.js";

const MARK = "fixt_fibstage_";
// Never seed test rows anywhere but a local QA database.
const dbHost = (() => {
  try {
    return new URL(String(process.env.DATABASE_URL || "")).hostname;
  } catch {
    return "";
  }
})();
if (!["127.0.0.1", "localhost", "::1"].includes(dbHost)) {
  throw new Error(`Refusing to run: DATABASE_URL is not local (${dbHost || "unset"}). Use --env-file=.env.test only.`);
}

const config = fibConfigFromEnv();
if (!config.enabled) throw new Error("FIB is not configured (FIB_ENABLED/FIB_BASE_URL/FIB_CLIENT_ID/FIB_CLIENT_SECRET)");
if (config.environment !== "stage") throw new Error(`Refusing to run against a non-stage FIB host: ${config.baseUrl}`);

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const client = await pool.connect();

async function cleanup() {
  await client.query(`DELETE FROM payment_checkout WHERE customer_user_id IN (SELECT id FROM app_user WHERE username LIKE '${MARK}%')`);
  await client.query(`DELETE FROM customer_address WHERE customer_user_id IN (SELECT id FROM app_user WHERE username LIKE '${MARK}%')`);
  await client.query(`DELETE FROM product WHERE merchant_id IN (SELECT id FROM merchant WHERE name LIKE '${MARK}%')`);
  await client.query(`DELETE FROM merchant WHERE name LIKE '${MARK}%'`);
  await client.query(`DELETE FROM app_user WHERE username LIKE '${MARK}%'`);
}

try {
  await cleanup();
  const phone = (s) => `07${BigInt(`0x${crypto.createHash("sha1").update(MARK + s).digest("hex").slice(0, 10)}`)}`.slice(0, 15);
  const user = async (role, s) =>
    Number((await client.query(
      `INSERT INTO app_user (full_name, phone, pin_hash, block, building_number, apartment, username, role)
       VALUES ($1,$2,'x','A101','1','1',$3,$4) RETURNING id`,
      [`${MARK}${s}`, phone(s), `${MARK}${s}`, role]
    )).rows[0].id);
  const customerId = await user("user", "cust");
  const owner = await user("owner", "own");
  const merchantId = Number((await client.query(
    `INSERT INTO merchant (name, type, owner_user_id, is_open, is_disabled) VALUES ($1,'market',$2,TRUE,FALSE) RETURNING id`,
    [`${MARK}store`, owner]
  )).rows[0].id);
  const productId = Number((await client.query(
    `INSERT INTO product (merchant_id, name, price, is_available) VALUES ($1,$2,2500,TRUE) RETURNING id`,
    [merchantId, `${MARK}product`]
  )).rows[0].id);
  const addressId = Number((await client.query(
    `INSERT INTO customer_address (customer_user_id, label, block, building_number, apartment, is_default)
     VALUES ($1,'البيت','A101','1','1',TRUE) RETURNING id`,
    [customerId]
  )).rows[0].id);

  const svc = createPaymentsService({
    repo,
    fib: createFibClient(config),
    orders: { previewOrder: ordersService.previewOrder, createPrepaidOrderGroup: ordersService.createPrepaidOrderGroup },
    notify: async () => {},
  });

  const order = { addressId, merchantId, items: [{ productId, quantity: 2 }] };
  const c = await svc.startCheckout(customerId, {
    method: "fib",
    idempotencyKey: `fibstage${Date.now()}`,
    order,
    callbackBaseUrl: "https://example.invalid",
  });
  console.log(`1) started: ${c.amount} IQD, code ${c.readableCode}, qr ${c.qrCode ? "yes" : "no"}, app link ${c.appLinks.personal ? "yes" : "no"}, valid until ${c.validUntil}`);

  const live = await svc.getCheckout(customerId, c.id);
  const row = await repo.getByPublicId(c.id);
  console.log(`2) synced with FIB: local=${live.status} fib=${row.provider_status} amount ok=${live.amount === c.amount}`);

  const cancelled = await svc.cancelCheckout(customerId, c.id);
  console.log(`3) cancelled locally: ${cancelled.status}`);

  let final = null;
  for (let i = 0; i < 8; i += 1) {
    await sleep(2000);
    final = await svc.syncCheckout(row.id);
    if (final?.provider_status === "DECLINED") break;
  }
  console.log(`4) FIB after cancel: provider=${final?.provider_status} reason=${final?.declining_reason} local=${final?.status}`);
  const groups = (await client.query(`SELECT COUNT(*)::int AS n FROM order_group WHERE payment_checkout_id = $1`, [row.id])).rows[0].n;
  console.log(`5) orders created for this unpaid payment: ${groups}`);
  const ok = live.status === "awaiting_payment" && final?.provider_status === "DECLINED" && final?.status === "cancelled" && groups === 0;
  console.log(ok ? "FIB STAGE CHECK: PASS" : "FIB STAGE CHECK: FAIL");
  process.exitCode = ok ? 0 : 1;
} finally {
  await cleanup().catch(() => {});
  client.release();
  await pool.end();
}
