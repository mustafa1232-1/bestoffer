/**
 * Local-only demo data for trying FIB checkout on an emulator:
 * a customer (phone/PIN written to the gitignored .env.test as
 * QA_FIB_DEMO_PHONE / QA_FIB_DEMO_PIN), an open restaurant with one product,
 * and a default delivery address.
 *
 *   node --env-file=.env.test src/scripts/seedFibDemo.js
 */
import crypto from "node:crypto";
import fs from "node:fs";

import { pool } from "../config/db.js";
import { hashPin } from "../shared/utils/hash.js";

const host = (() => {
  try {
    return new URL(String(process.env.DATABASE_URL || "")).hostname;
  } catch {
    return "";
  }
})();
if (!["127.0.0.1", "localhost", "::1"].includes(host)) {
  throw new Error("Refusing to seed a non-local database.");
}

const MARK = "fibdemo_";
const envFile = new URL("../../.env.test", import.meta.url);
const envText = fs.readFileSync(envFile, "utf8");
let phone = /^QA_FIB_DEMO_PHONE=(.+)$/m.exec(envText)?.[1]?.trim();
let pin = /^QA_FIB_DEMO_PIN=(.+)$/m.exec(envText)?.[1]?.trim();
if (!phone || !pin) {
  phone = `0770${crypto.randomInt(1000000, 9999999)}`;
  pin = String(crypto.randomInt(100000, 999999));
  fs.appendFileSync(
    envFile,
    `\n# Local FIB demo customer (emulator testing only). Never commit.\nQA_FIB_DEMO_PHONE=${phone}\nQA_FIB_DEMO_PIN=${pin}\n`
  );
}

const c = await pool.connect();
try {
  await c.query("BEGIN");
  const upsertUser = async (username, fullName, userPhone, role, pinValue) => {
    const existing = await c.query(`SELECT id FROM app_user WHERE username = $1`, [username]);
    if (existing.rows[0]) {
      await c.query(`UPDATE app_user SET pin_hash = $2, phone = $3 WHERE id = $1`, [existing.rows[0].id, await hashPin(pinValue), userPhone]);
      return Number(existing.rows[0].id);
    }
    const r = await c.query(
      `INSERT INTO app_user (full_name, phone, pin_hash, block, building_number, apartment, username, role)
       VALUES ($1,$2,$3,'A5','12','3',$4,$5) RETURNING id`,
      [fullName, userPhone, await hashPin(pinValue), username, role]
    );
    return Number(r.rows[0].id);
  };
  const customerId = await upsertUser(`${MARK}customer`, "زبون تجربة الدفع", phone, "user", pin);
  const ownerId = await upsertUser(`${MARK}owner`, "صاحب مطعم التجربة", `0771${crypto.randomInt(1000000, 9999999)}`, "owner", String(crypto.randomInt(100000, 999999)));

  let merchantId = Number((await c.query(`SELECT id FROM merchant WHERE name = 'مطعم تجربة الدفع FIB'`)).rows[0]?.id || 0);
  if (!merchantId) {
    merchantId = Number(
      (
        await c.query(
          `INSERT INTO merchant (name, type, owner_user_id, is_open, is_disabled, is_approved, activity_type)
           VALUES ('مطعم تجربة الدفع FIB','restaurant',$1,TRUE,FALSE,TRUE,'restaurant') RETURNING id`,
          [ownerId]
        )
      ).rows[0].id
    );
  }
  await c.query(`UPDATE merchant SET is_open = TRUE, is_disabled = FALSE, is_approved = TRUE WHERE id = $1`, [merchantId]);
  const hasProduct = await c.query(`SELECT id FROM product WHERE merchant_id = $1`, [merchantId]);
  if (!hasProduct.rows[0]) {
    await c.query(
      `INSERT INTO product (merchant_id, name, price, is_available) VALUES ($1,'شاورما تجربة',5000,TRUE)`,
      [merchantId]
    );
  }
  const hasAddress = await c.query(`SELECT id FROM customer_address WHERE customer_user_id = $1`, [customerId]);
  if (!hasAddress.rows[0]) {
    await c.query(
      `INSERT INTO customer_address (customer_user_id, label, block, building_number, apartment, is_default)
       VALUES ($1,'البيت','A5','12','3',TRUE)`,
      [customerId]
    );
  }
  await c.query("COMMIT");
  console.log(`seeded: customer #${customerId}, merchant #${merchantId} (credentials in .env.test)`);
} catch (e) {
  await c.query("ROLLBACK");
  throw e;
} finally {
  c.release();
  await pool.end();
}
