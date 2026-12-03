import "dotenv/config";
import { mkdir, writeFile } from "node:fs/promises";
import path from "node:path";

import { pool } from "../config/db.js";
import { closeRedisClient } from "../config/redis.js";
import { invalidateMerchantCatalogCache } from "../modules/merchants/merchants.repo.js";

const merchantId = 52;
const expectedMerchantName = "علوة مسلكي";
const apply = process.argv.includes("--apply");

// Several supplier rows are grades/origins of one catalog product. Keep the
// highest supplier price for the matching catalog name, then add IQD 250 only
// when the current full-unit price is lower than or equal to that maximum.
const changes = [
  { id: 2138, name: "طماطم", supplierPrice: 1000 },
  { id: 2137, name: "خيار", supplierPrice: 1000 },
  { id: 2139, name: "بطاطا", supplierPrice: 1500 },
  { id: 2140, name: "باذنجان", supplierPrice: 1000 },
  { id: 2166, name: "بصل", supplierPrice: 1250 },
  { id: 3999, name: "لوبيا", supplierPrice: 1500 },
  { id: 4000, name: "فاصوليا خضراء", supplierPrice: 2000 },
  { id: 2157, name: "باميا عراقية", supplierPrice: 4000 },
  { id: 2147, name: "شجر", supplierPrice: 2000 },
  { id: 2141, name: "فلفل اخضر", supplierPrice: 1000 },
  { id: 2152, name: "فلفل حار", supplierPrice: 1500 },
  { id: 4010, name: "علبة فطر", supplierPrice: 2000 },
  { id: 2151, name: "جزر", supplierPrice: 1250 },
  { id: 2150, name: "ليمون", supplierPrice: 3000 },
  { id: 4002, name: "شوندر", supplierPrice: 1000 },
  { id: 2155, name: "شلغم", supplierPrice: 1000 },
  { id: 4013, name: "باقة خس", supplierPrice: 1000 },
  { id: 2240, name: "لهانة", supplierPrice: 1000 },
  { id: 2198, name: "موز", supplierPrice: 2000 },
  { id: 2210, name: "رمان", supplierPrice: 3000 },
  { id: 2184, name: "عنب عراقي", supplierPrice: 3000 },
  { id: 4004, name: "عرموط عراقي", supplierPrice: 2500 },
  { id: 2176, name: "تفاح اخضر", supplierPrice: 2000 },
  { id: 2177, name: "تفاح", supplierPrice: 1500 },
  { id: 4005, name: "آلو احمر", supplierPrice: 1500 },
  { id: 2191, name: "خوخ", supplierPrice: 1750 },
  { id: 2174, name: "برتقال", supplierPrice: 1500 },
  { id: 2175, name: "لالنكي", supplierPrice: 1250 },
  { id: 4009, name: "سندي", supplierPrice: 1500 },
  { id: 2181, name: "رقي", supplierPrice: 750 },
  { id: 2185, name: "بطيخ", supplierPrice: 750 },
  { id: 2253, name: "باقة ريحان", supplierPrice: 1000 },
  { id: 2252, name: "باقة نعناع", supplierPrice: 1000 },
  { id: 2213, name: "باقة معدنوس", supplierPrice: 1000 },
  { id: 2212, name: "باقة كرفس", supplierPrice: 1000 },
  { id: 2250, name: "باقة سلك كبيرة", supplierPrice: 1000 },
  { id: 4011, name: "باقة شبنت", supplierPrice: 500 },
  { id: 2160, name: "باقة سبانغ", supplierPrice: 3000 },
];

const sizeDivisors = new Map([
  ["كيلو", 1],
  ["نصف كيلو", 2],
  ["نصف_كيلو", 2],
  ["نص كيلو", 2],
  ["نص_كيلو", 2],
  ["ربع كيلو", 4],
  ["ربع_كيلو", 4],
]);

function priceForSize(fullPrice, value) {
  const divisor = sizeDivisors.get(String(value || "").trim());
  return divisor ? fullPrice / divisor : null;
}

let client;
try {
  client = await pool.connect();
  await client.query("BEGIN");

  const merchant = (
    await client.query(
      "SELECT id,name FROM merchant WHERE id=$1 FOR UPDATE",
      [merchantId],
    )
  ).rows[0];
  if (merchant?.name !== expectedMerchantName) {
    throw new Error("ALWA_MERCHANT_IDENTITY_MISMATCH");
  }

  const ids = changes.map((entry) => entry.id);
  const products = (
    await client.query(
      `SELECT id,name,price,discounted_price,is_available,updated_at
       FROM product
       WHERE merchant_id=$1 AND id=ANY($2::bigint[])
       ORDER BY id
       FOR UPDATE`,
      [merchantId, ids],
    )
  ).rows;
  if (products.length !== changes.length) {
    throw new Error("ALWA_PRODUCT_SET_CHANGED");
  }

  const productsById = new Map(products.map((row) => [Number(row.id), row]));
  const plan = changes.map((entry) => {
    const product = productsById.get(entry.id);
    if (!product || product.name !== entry.name) {
      throw new Error(`ALWA_PRODUCT_IDENTITY_MISMATCH:${entry.id}`);
    }
    const before = Number(product.price);
    const proposed = entry.supplierPrice + 250;
    return {
      ...entry,
      before,
      after: before <= entry.supplierPrice ? proposed : before,
      changed: before <= entry.supplierPrice,
      availabilityChanged: product.is_available !== true,
    };
  });

  const optionRows = (
    await client.query(
      `SELECT o.id,o.price_override,o.label_ar,o.option_code,g.product_id,g.group_code
       FROM product_variant_option o
       JOIN product_variant_group g ON g.id=o.group_id
       WHERE g.product_id=ANY($1::bigint[])
       ORDER BY g.product_id,o.id
       FOR UPDATE OF o`,
      [ids],
    )
  ).rows;
  const variantRows = (
    await client.query(
      `SELECT id,product_id,price_override,selections_json
       FROM product_variant
       WHERE product_id=ANY($1::bigint[])
       ORDER BY product_id,id
       FOR UPDATE`,
      [ids],
    )
  ).rows;

  console.log(JSON.stringify({ apply, merchant, plan }, null, 2));

  if (!apply) {
    await client.query("ROLLBACK");
  } else {
    const backupRoot = process.env.UPLOADS_DIR || "/data/uploads";
    const backupDirectory = path.join(backupRoot, "ops-backups");
    await mkdir(backupDirectory, { recursive: true });
    const backupPath = path.join(
      backupDirectory,
      `alwa-prices-before-20261125-${Date.now()}.json`,
    );
    await writeFile(
      backupPath,
      JSON.stringify({ merchant, products, optionRows, variantRows }, null, 2),
      { flag: "wx" },
    );

    for (const item of plan) {
      await client.query(
        `UPDATE product
         SET price=$3,is_available=TRUE,unavailable_reason=NULL,
             unavailable_until=NULL,updated_at=NOW()
         WHERE id=$1 AND merchant_id=$2`,
        [item.id, merchantId, item.after],
      );

      for (const option of optionRows.filter(
        (row) => Number(row.product_id) === item.id,
      )) {
        const sizePrice = option.group_code === "size"
          ? priceForSize(item.after, option.label_ar || option.option_code)
          : null;
        const next = sizePrice ?? item.after;
        await client.query(
          `UPDATE product_variant_option
           SET price_override=$2,is_available=TRUE,updated_at=NOW()
           WHERE id=$1`,
          [option.id, next],
        );
      }

      for (const variant of variantRows.filter(
        (row) => Number(row.product_id) === item.id,
      )) {
        const selections = Array.isArray(variant.selections_json)
          ? variant.selections_json
          : [];
        const size = selections.find(
          (selection) => selection?.groupCode === "size",
        );
        const next = priceForSize(item.after, size?.optionCode) ?? item.after;
        await client.query(
          `UPDATE product_variant
           SET price_override=$2,is_available=TRUE,unavailable_reason=NULL,
               unavailable_until=NULL,updated_at=NOW()
           WHERE id=$1`,
          [variant.id, next],
        );
      }
    }

    await client.query("COMMIT");
    await invalidateMerchantCatalogCache(merchantId);
    console.log(
      JSON.stringify({
        applied: true,
        backupPath,
        changed: plan.filter(
          (entry) => entry.changed || entry.availabilityChanged,
        ),
      }),
    );
  }
} catch (error) {
  if (client) await client.query("ROLLBACK").catch(() => {});
  console.error(error.code || "ALWA_PRICE_UPDATE_FAILED", error.message);
  process.exitCode = 1;
} finally {
  client?.release();
  await closeRedisClient().catch(() => {});
  await pool.end();
}
