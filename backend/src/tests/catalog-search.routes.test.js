import test from "node:test";
import assert from "node:assert/strict";
import { randomInt } from "node:crypto";

import { app } from "../app.js";
import { q } from "../config/db.js";
import { startLocalServer, stopLocalServer } from "../scripts/e2eTestUtils.js";

function letterTag(length = 8) {
  const letters = "abcdefghijklmnopqrstuvwxyz";
  let out = "zq";
  for (let i = 0; i < length; i += 1) out += letters[randomInt(0, letters.length)];
  return out;
}

async function getJson(baseUrl, path) {
  const response = await fetch(`${baseUrl}${path}`);
  const text = await response.text();
  return {
    status: response.status,
    headers: response.headers,
    data: text ? JSON.parse(text) : null,
  };
}

test("public catalog search: suggest + products over orderable items only", async () => {
  const tag = letterTag();
  const market = Number(
    (
      await q(
        `INSERT INTO merchant (name, type, is_approved, is_disabled, is_open, activity_type)
         VALUES ($1, 'market', TRUE, FALSE, TRUE, 'supermarket') RETURNING id`,
        [`سوق ${tag}`]
      )
    ).rows[0].id
  );
  const pharmacy = Number(
    (
      await q(
        `INSERT INTO merchant (name, type, is_approved, is_disabled, is_open, activity_type, supports_pharmacy_workflow)
         VALUES ($1, 'market', TRUE, FALSE, TRUE, 'pharmacy', TRUE) RETURNING id`,
        [`صيدلية ${tag}`]
      )
    ).rows[0].id
  );
  const insertProduct = (merchantId, name, extra = {}) =>
    q(
      `INSERT INTO product (merchant_id, name, price, is_available, deleted_at, requires_prescription)
       VALUES ($1, $2, $3, $4, $5, $6) RETURNING id`,
      [
        merchantId,
        name,
        extra.price ?? 1000,
        extra.isAvailable ?? true,
        extra.deletedAt ?? null,
        extra.requiresPrescription ?? false,
      ]
    );
  await insertProduct(market, `جبن موزريلا ${tag}`, { price: 3000 });
  await insertProduct(market, `جبنة حلوم ${tag}`, { price: 4000 });
  await insertProduct(market, `جبن رومي ${tag}`, { isAvailable: false });
  await insertProduct(market, `جبن شيدر ${tag}`, { deletedAt: new Date() });
  await insertProduct(pharmacy, `مرهم ${tag}`, { requiresPrescription: true });

  const { server, baseUrl } = await startLocalServer(app);
  try {
    const sug = await getJson(
      baseUrl,
      `/api/catalog-search/suggest?q=${encodeURIComponent(`جب ${tag}`)}`
    );
    assert.equal(sug.status, 200, JSON.stringify(sug.data));
    assert.equal(sug.headers.get("cache-control"), "private, max-age=10");
    const texts = sug.data.suggestions.filter((s) => s.kind === "product").map((s) => s.text);
    assert.ok(texts.includes(`جبن موزريلا ${tag}`), JSON.stringify(texts));
    assert.ok(texts.includes(`جبنة حلوم ${tag}`), JSON.stringify(texts));
    assert.ok(!texts.includes(`جبن رومي ${tag}`), "unavailable product suggested");
    assert.ok(!texts.includes(`جبن شيدر ${tag}`), "deleted product suggested");

    const missing = await getJson(baseUrl, "/api/catalog-search/products");
    assert.equal(missing.status, 400);
    assert.deepEqual(missing.data, { message: "VALIDATION_ERROR", fields: ["q"] });

    const products = await getJson(
      baseUrl,
      `/api/v1/catalog-search/products?q=${encodeURIComponent(`جبن ${tag}`)}&limit=10`
    );
    assert.equal(products.status, 200, JSON.stringify(products.data));
    assert.equal(products.data.items.length, 2);
    const first = products.data.items[0];
    assert.equal(first.merchantId, market);
    assert.equal(first.merchantName, `سوق ${tag}`);
    assert.equal(first.activityType, "supermarket");
    assert.equal(first.isAvailable, true);
    assert.equal(first.isOpen, true);
    assert.equal(first.merchant.id, market);
    assert.equal(typeof first.finalPrice, "number");
    assert.ok(Array.isArray(first.variants));
    assert.equal(products.data.pagination.total, 2);
    assert.equal(products.data.pagination.nextOffset, null);
    assert.equal(products.data.correctedQuery, null);

    const withPharmacy = await getJson(
      baseUrl,
      `/api/catalog-search/products?q=${encodeURIComponent(`مرهم ${tag}`)}`
    );
    assert.equal(withPharmacy.data.items.length, 1);
    assert.equal(withPharmacy.data.items[0].requiresPrescription, true);
    const excluded = await getJson(
      baseUrl,
      `/api/catalog-search/products?q=${encodeURIComponent(`مرهم ${tag}`)}&exclude=pharmacy`
    );
    assert.equal(excluded.data.items.length, 0);

    const stores = await getJson(
      baseUrl,
      `/api/catalog-search/products?q=${encodeURIComponent(`سوق ${tag}`)}`
    );
    assert.equal(stores.data.stores[0]?.id, market);
  } finally {
    await stopLocalServer(server);
    await q(`DELETE FROM product WHERE merchant_id = ANY($1::bigint[])`, [[market, pharmacy]]).catch(() => {});
    await q(`DELETE FROM merchant WHERE id = ANY($1::bigint[])`, [[market, pharmacy]]).catch(() => {});
  }
});
