/* eslint-disable no-console */
// Seed a merchant's catalog (categories + products + images) from a manifest.
//
// Usage (dry run by default; nothing is written or uploaded):
//   node src/scripts/seedMerchantCatalogFromManifest.js --manifest <path/to/manifest.json>
//   node src/scripts/seedMerchantCatalogFromManifest.js --manifest <path> --apply
//
// Manifest shape:
//   {
//     "merchantId": 123,                // or "merchantNameLike": "%name%" (must match exactly one)
//     "catalogType": "generic",         // merchant_category.catalog_type for new categories
//     "imagesDir": "out",               // relative to the manifest file
//     "categories": [{ "key": "pens", "name": "أقلام" }],
//     "products": [{ "img": "P1", "cat": "pens", "name": "...", "price": 500, "description": "..." }]
//   }
//
// Behaviour:
//   - Existing categories (same merchant + name) are reused; missing ones are created.
//   - A product whose name already exists (not deleted) in the merchant is skipped,
//     so re-running the same manifest is safe.
//   - Images of new products are uploaded to R2 first; the DB inserts then run in
//     one transaction. If the transaction fails, the uploaded objects are deleted.
import "dotenv/config";
import { createReadStream } from "node:fs";
import { readFile, stat } from "node:fs/promises";
import path from "node:path";
import { pool } from "../config/db.js";
import { closeRedisClient } from "../config/redis.js";
import { invalidateMerchantCatalogCache } from "../modules/merchants/merchants.repo.js";
import {
  deleteR2Object,
  isR2Configured,
  uploadStreamToR2,
} from "../shared/utils/cloudflare-r2.js";

function argValue(name) {
  const i = process.argv.indexOf(name);
  return i >= 0 ? process.argv[i + 1] : undefined;
}

const apply = process.argv.includes("--apply");
const manifestPath = argValue("--manifest");
if (!manifestPath) {
  console.error("Missing --manifest <path>");
  process.exit(1);
}

const manifestFile = path.resolve(manifestPath);
const manifest = JSON.parse(await readFile(manifestFile, "utf8"));
const imagesDir = path.resolve(path.dirname(manifestFile), manifest.imagesDir || ".");
const catalogType = manifest.catalogType || "generic";

function validateManifest() {
  const catKeys = new Set();
  for (const c of manifest.categories || []) {
    if (!c.key || !String(c.name || "").trim()) throw new Error(`BAD_CATEGORY ${JSON.stringify(c)}`);
    catKeys.add(c.key);
  }
  const names = new Set();
  for (const p of manifest.products || []) {
    if (!catKeys.has(p.cat)) throw new Error(`UNKNOWN_CATEGORY ${p.cat} for ${p.name}`);
    if (!String(p.name || "").trim()) throw new Error(`EMPTY_NAME ${JSON.stringify(p)}`);
    if (!Number.isFinite(Number(p.price)) || Number(p.price) < 0) throw new Error(`BAD_PRICE ${p.name}`);
    if (names.has(p.name)) throw new Error(`DUPLICATE_NAME ${p.name}`);
    names.add(p.name);
  }
}

async function findMerchant(client) {
  if (manifest.merchantId) {
    const r = await client.query(
      "SELECT id, name, owner_user_id FROM merchant WHERE id=$1",
      [manifest.merchantId]
    );
    return r.rows;
  }
  const r = await client.query(
    "SELECT id, name, owner_user_id FROM merchant WHERE name ILIKE $1 ORDER BY id",
    [manifest.merchantNameLike]
  );
  return r.rows;
}

const uploaded = [];
let client;
try {
  validateManifest();
  client = await pool.connect();

  const merchants = await findMerchant(client);
  if (merchants.length !== 1) {
    console.error("MERCHANT_MATCH_COUNT", merchants.length, JSON.stringify(merchants));
    throw new Error("MERCHANT_NOT_UNIQUE");
  }
  const merchant = merchants[0];

  const existingCats = (
    await client.query(
      "SELECT id, name, sort_order, catalog_type FROM merchant_category WHERE merchant_id=$1 ORDER BY sort_order, id",
      [merchant.id]
    )
  ).rows;
  const existingProducts = (
    await client.query(
      "SELECT id, name FROM product WHERE merchant_id=$1 AND deleted_at IS NULL",
      [merchant.id]
    )
  ).rows;
  const existingNames = new Set(existingProducts.map((p) => p.name.trim()));
  const catByName = new Map(existingCats.map((c) => [c.name.trim(), c]));
  const maxCatSort = existingCats.reduce((m, c) => Math.max(m, Number(c.sort_order) || 0), 0);

  const toInsert = manifest.products.filter((p) => !existingNames.has(p.name.trim()));
  const skipped = manifest.products.filter((p) => existingNames.has(p.name.trim()));
  const newCats = manifest.categories.filter((c) => !catByName.has(c.name.trim()));

  for (const p of toInsert) {
    const file = path.join(imagesDir, `${p.img}.jpg`);
    await stat(file); // throws if missing
  }

  console.log(
    JSON.stringify(
      {
        apply,
        merchant: { id: Number(merchant.id), name: merchant.name },
        existingCategories: existingCats.length,
        existingProducts: existingProducts.length,
        categoriesToCreate: newCats.map((c) => c.name),
        productsToInsert: toInsert.length,
        productsSkippedAsExisting: skipped.map((p) => p.name),
      },
      null,
      2
    )
  );

  if (!apply) {
    console.log("Dry run only. Re-run with --apply to upload images and write to the database.");
  } else {
    if (!isR2Configured()) throw new Error("R2_NOT_CONFIGURED");

    // 1) Upload images (outside the DB transaction).
    const imageUrlByImg = new Map();
    for (const p of toInsert) {
      const file = path.join(imagesDir, `${p.img}.jpg`);
      const { size } = await stat(file);
      const res = await uploadStreamToR2({
        inputStream: createReadStream(file),
        originalName: `product-${merchant.id}-${p.img}.jpg`,
        mimeType: "image/jpeg",
        contentLength: size,
      });
      uploaded.push(res.key);
      imageUrlByImg.set(p.img, res.publicUrl);
      console.log("uploaded", p.img, res.publicUrl);
    }

    // 2) Categories + products in one transaction.
    await client.query("BEGIN");
    const catIdByKey = new Map();
    let sort = maxCatSort;
    for (const c of manifest.categories) {
      const existing = catByName.get(c.name.trim());
      if (existing) {
        catIdByKey.set(c.key, Number(existing.id));
        continue;
      }
      sort += 1;
      const r = await client.query(
        `INSERT INTO merchant_category (merchant_id, name, sort_order, catalog_type)
         VALUES ($1,$2,$3,$4) RETURNING id`,
        [merchant.id, c.name.trim(), sort, catalogType]
      );
      catIdByKey.set(c.key, Number(r.rows[0].id));
    }

    const sortInCat = new Map();
    const inserted = [];
    for (const p of toInsert) {
      const n = (sortInCat.get(p.cat) || 0) + 1;
      sortInCat.set(p.cat, n);
      const r = await client.query(
        `INSERT INTO product
           (merchant_id, category_id, name, description, price, discounted_price,
            image_url, free_delivery, offer_label, is_available, unavailable_reason,
            unavailable_until, requires_prescription, requires_review, sort_order)
         VALUES ($1,$2,$3,$4,$5,NULL,$6,FALSE,NULL,TRUE,NULL,NULL,FALSE,FALSE,$7)
         RETURNING id`,
        [
          merchant.id,
          catIdByKey.get(p.cat),
          p.name.trim(),
          p.description || null,
          Number(p.price),
          imageUrlByImg.get(p.img),
          n,
        ]
      );
      inserted.push({ id: Number(r.rows[0].id), name: p.name, price: Number(p.price) });
    }
    await client.query("COMMIT");
    uploaded.length = 0; // committed: keep the objects
    await invalidateMerchantCatalogCache(merchant.id);
    console.log(
      JSON.stringify(
        { merchantId: Number(merchant.id), categories: Object.fromEntries(catIdByKey), inserted },
        null,
        2
      )
    );
  }
} catch (error) {
  if (client) await client.query("ROLLBACK").catch(() => {});
  for (const key of uploaded) await deleteR2Object(key);
  console.error(error.code || "SEED_FAILED", error.message);
  process.exitCode = 1;
} finally {
  client?.release();
  await closeRedisClient().catch(() => {});
  await pool.end();
}
