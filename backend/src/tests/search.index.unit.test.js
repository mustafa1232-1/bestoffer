import test from "node:test";
import assert from "node:assert/strict";

import {
  buildIndex,
  buildIndexFromRows,
  createSearchIndexManager,
  searchFromIndex,
  suggest,
  suggestFromIndex,
} from "../modules/search/search.index.js";

const MERCHANTS = {
  265: { merchant_name: "أسواق مسلكي", merchant_type: "market", merchant_activity_type: "supermarket", merchant_is_open: true, merchant_display_priority: 1 },
  300: { merchant_name: "ماركت النور", merchant_type: "market", merchant_activity_type: "supermarket", merchant_is_open: false, merchant_display_priority: null },
  400: { merchant_name: "صيدلية الشفاء", merchant_type: "market", merchant_activity_type: "pharmacy", merchant_is_open: true, merchant_supports_pharmacy_workflow: true },
  500: { merchant_name: "مطعم الجبن", merchant_type: "restaurant", merchant_activity_type: "restaurant", merchant_is_open: true },
};

let nextId = 1;
function row(merchantId, name, extra = {}) {
  return {
    id: nextId++,
    merchant_id: merchantId,
    category_id: extra.category_id ?? 10,
    name,
    description: extra.description ?? null,
    image_url: extra.image_url ?? `https://img.test/${nextId}.jpg`,
    price: extra.price ?? "1000.00",
    discounted_price: extra.discounted_price ?? null,
    free_delivery: false,
    offer_label: null,
    requires_prescription: extra.requires_prescription ?? false,
    requires_review: false,
    has_variants: extra.has_variants ?? false,
    track_stock: false,
    stock_mode: "untracked",
    inventory_quantity: null,
    category_name: extra.category_name ?? "أجبان",
    merchant_image_url: null,
    merchant_logo_url: null,
    merchant_next_open_at: null,
    merchant_supports_pharmacy_workflow: false,
    orders_count: extra.orders_count ?? 0,
    active_offer: extra.active_offer ?? null,
    ...MERCHANTS[merchantId],
  };
}

function fixtureRows() {
  nextId = 1;
  return [
    row(265, "جبن موزريلا", { price: "3000", orders_count: 40 }),
    row(300, "جبن موزريلا", { price: "2750", orders_count: 2 }),
    row(300, "جبنة موزريلا", { price: "2900" }),
    row(265, "جبن حلوم", { price: "4000", orders_count: 12 }),
    row(265, "حليب كامل الدسم", { price: "1500", category_name: "ألبان", orders_count: 90 }),
    row(265, "موز", { price: "1250", category_name: "فواكه", orders_count: 5 }),
    row(265, "تمن عنبر", { price: "6000", category_name: "رز وبقوليات", orders_count: 7 }),
    row(400, "جبيرة طبية", { price: "5000", category_name: "مستلزمات", requires_prescription: false }),
    row(400, "مضاد حيوي", { price: "9000", category_name: "أدوية", requires_prescription: true }),
    row(500, "سندويش جبن", { price: "2000", category_name: "سندويشات", orders_count: 1 }),
    row(265, "بيبسي 250 مل", {
      price: "1000",
      category_name: "مشروبات",
      orders_count: 30,
      active_offer: { id: 77, product_id: 0, offer_type: "percentage", discount_value: 10, title: "خصم" },
    }),
  ];
}

test("suggest 'جب' returns distinct cheese suggestions with store counts", () => {
  const index = buildIndexFromRows(fixtureRows());
  const { suggestions } = suggestFromIndex(index, "جب", { limit: 8 });
  const products = suggestions.filter((s) => s.kind === "product");
  const texts = products.map((s) => s.text);
  assert.ok(texts.includes("جبن موزريلا"));
  assert.ok(texts.includes("جبن حلوم"));
  // Deduped by normalized name: one row for the two stores.
  assert.equal(texts.filter((t) => t === "جبن موزريلا").length, 1);
  const mozz = products.find((s) => s.text === "جبن موزريلا");
  assert.equal(mozz.storesCount, 2);
  assert.equal(mozz.minPrice, 2750);
  assert.equal(mozz.merchantName, null);
  const halloumi = products.find((s) => s.text === "جبن حلوم");
  assert.equal(halloumi.storesCount, 1);
  assert.equal(halloumi.merchantName, "أسواق مسلكي");
  assert.ok(!texts.includes("حليب كامل الدسم"));
  assert.ok(!texts.includes("موز"));
  // Popular, open-store mozzarella ranks above the less ordered halloumi.
  assert.ok(texts.indexOf("جبن موزريلا") < texts.indexOf("جبن حلوم"));
});

test("'جبنه' groups جبنة/جبنه spellings and matches جبن", () => {
  const index = buildIndexFromRows(fixtureRows());
  const { suggestions } = suggestFromIndex(index, "جبنه");
  const texts = suggestions.filter((s) => s.kind === "product").map((s) => s.text);
  assert.ok(texts.includes("جبنة موزريلا"));
  assert.ok(texts.includes("جبن موزريلا"));
});

test("pharmacy exclusion removes pharmacy stores and prescription items", () => {
  const index = buildIndexFromRows(fixtureRows());
  const withPharmacy = suggestFromIndex(index, "جبير").suggestions.map((s) => s.text);
  assert.ok(withPharmacy.includes("جبيرة طبية"));
  const excluded = suggestFromIndex(index, "جبير", { excludeActivityTypes: ["pharmacy"] })
    .suggestions.map((s) => s.text);
  assert.ok(!excluded.includes("جبيرة طبية"));
  const searchExcluded = searchFromIndex(index, "مضاد", { excludeActivityTypes: ["pharmacy"] });
  assert.equal(searchExcluded.hits.length, 0);
  const popular = suggestFromIndex(index, "", { excludeActivityTypes: ["pharmacy"] });
  assert.ok(popular.suggestions.every((s) => s.text !== "مضاد حيوي" && s.text !== "جبيرة طبية"));
});

test("empty or 1-char query returns popular suggestions", () => {
  const index = buildIndexFromRows(fixtureRows());
  for (const q of ["", " ", "ج"]) {
    const { suggestions } = suggestFromIndex(index, q, { limit: 3 });
    assert.equal(suggestions.length, 3);
    assert.ok(suggestions.every((s) => s.kind === "popular"));
    assert.equal(suggestions[0].text, "حليب كامل الدسم");
  }
});

test("suggest adds category and store suggestions", () => {
  const index = buildIndexFromRows(fixtureRows());
  const cat = suggestFromIndex(index, "اجبان").suggestions.find((s) => s.kind === "category");
  assert.ok(cat);
  assert.equal(cat.text, "أجبان");
  assert.equal(cat.storesCount, 2);
  const store = suggestFromIndex(index, "مسلكي").suggestions.find((s) => s.kind === "store");
  assert.deepEqual(
    { text: store.text, merchantId: store.merchantId },
    { text: "أسواق مسلكي", merchantId: 265 }
  );
});

test("suggest limit is clamped and query capped", () => {
  const index = buildIndexFromRows(fixtureRows());
  const out = suggestFromIndex(index, "جب".repeat(100), { limit: 999 });
  assert.equal(out.query.length, 80);
  const many = suggestFromIndex(index, "", { limit: 999 });
  assert.ok(many.suggestions.length <= 15);
});

test("search ranks open, popular stores first and paginates", () => {
  const index = buildIndexFromRows(fixtureRows());
  const first = searchFromIndex(index, "جبن موزريلا", { limit: 2 });
  assert.equal(first.pagination.total, 3);
  assert.equal(first.pagination.nextOffset, 2);
  assert.equal(first.hits[0].doc.merchantId, 265);
  assert.ok(first.hits[0].score >= first.hits[1].score);
  const second = searchFromIndex(index, "جبن موزريلا", { limit: 2, offset: 2 });
  assert.equal(second.hits.length, 1);
  assert.equal(second.pagination.nextOffset, null);
  assert.deepEqual(second.stores, []);
});

test("search returns matching stores on the first page", () => {
  const index = buildIndexFromRows(fixtureRows());
  const out = searchFromIndex(index, "مسلكي");
  assert.equal(out.stores[0].id, 265);
  assert.equal(out.stores[0].name, "أسواق مسلكي");
  assert.equal(out.stores[0].isOpen, true);
  // A store-only query lists the store, not its whole catalog.
  assert.equal(out.hits.length, 0);
});

test("merchantType filter", () => {
  const index = buildIndexFromRows(fixtureRows());
  const markets = searchFromIndex(index, "جبن", { merchantType: "market" });
  assert.ok(markets.hits.every((h) => h.doc.merchant.type === "market"));
  const restaurants = searchFromIndex(index, "جبن", { merchantType: "restaurant" });
  assert.ok(restaurants.hits.length >= 1);
  assert.ok(restaurants.hits.every((h) => h.doc.merchant.type === "restaurant"));
});

test("zero results → didYouMean and corrected search", () => {
  const index = buildIndexFromRows(fixtureRows());
  const out = searchFromIndex(index, "حاليبب");
  assert.ok(out.didYouMean);
  assert.equal(out.correctedQuery, out.didYouMean);
  assert.ok(out.hits.some((h) => h.doc.name === "حليب كامل الدسم"));
  const none = searchFromIndex(index, "zzzzqqq");
  assert.equal(none.hits.length, 0);
  assert.equal(none.didYouMean, null);
  assert.equal(none.correctedQuery, null);
});

test("active merchant offer is applied to index prices", () => {
  const index = buildIndexFromRows(fixtureRows());
  const pepsi = index.docs.find((d) => d.name === "بيبسي 250 مل");
  assert.equal(pepsi.finalPrice, 900);
  assert.equal(pepsi.discounted, true);
  assert.equal(pepsi.baseDiscountedPrice, null);
  const sug = suggestFromIndex(index, "pepsi").suggestions.find((s) => s.kind === "product");
  assert.equal(sug.text, "بيبسي 250 مل");
  assert.equal(sug.minPrice, 900);
});

test("buildIndex({ rows }) injects rows into the live index", async () => {
  await buildIndex({ rows: fixtureRows(), version: "1" });
  const out = await suggest("جب");
  assert.ok(out.suggestions.some((s) => s.text === "جبن موزريلا"));
});

test("manager: single-flight build, stale serve, version bump, failure tolerance", async () => {
  let clock = 1_000_000;
  let loads = 0;
  let version = "1";
  let failNext = false;
  let rows = fixtureRows();
  const manager = createSearchIndexManager({
    now: () => clock,
    getVersion: async () => version,
    loadRows: async () => {
      loads += 1;
      await new Promise((r) => setTimeout(r, 5));
      if (failNext) throw new Error("db down");
      return rows;
    },
    logger: null,
  });

  // Concurrent first requests share one build.
  const [a, b] = await Promise.all([manager.suggest("جب"), manager.suggest("حل")]);
  assert.equal(loads, 1);
  assert.ok(a.suggestions.length > 0 && b.suggestions.length > 0);

  // Fresh: no rebuild.
  clock += 1_000;
  await manager.search("جبن");
  assert.equal(loads, 1);

  // Version bump inside the 15s rebuild floor is deferred.
  version = "2";
  rows = [...fixtureRows(), { ...fixtureRows()[0], id: 999, name: "جبن شيدر" }];
  clock += 3_500;
  await manager.suggest("شيدر");
  await new Promise((r) => setTimeout(r, 30));
  assert.equal(loads, 1);

  // After the floor, the next version check (every 3s) rebuilds in background.
  clock += 12_000;
  const stale = await manager.suggest("شيدر");
  assert.ok(!stale.suggestions.some((s) => s.text === "جبن شيدر"), "stale index served");
  await new Promise((r) => setTimeout(r, 30));
  assert.equal(loads, 2);
  const fresh = await manager.suggest("شيدر");
  assert.ok(fresh.suggestions.some((s) => s.text === "جبن شيدر"));

  // Age-based rebuild failure keeps serving the previous index.
  failNext = true;
  clock += 46_000;
  const during = await manager.suggest("شيدر");
  assert.ok(during.suggestions.some((s) => s.text === "جبن شيدر"));
  await new Promise((r) => setTimeout(r, 30));
  assert.equal(loads, 3);
  const after = await manager.suggest("شيدر");
  assert.ok(after.suggestions.some((s) => s.text === "جبن شيدر"));
});

test("manager: first build failure propagates when no index exists", async () => {
  const manager = createSearchIndexManager({
    getVersion: async () => null,
    loadRows: async () => {
      throw new Error("db down");
    },
    logger: null,
  });
  await assert.rejects(() => manager.suggest("جب"), /db down/);
});
