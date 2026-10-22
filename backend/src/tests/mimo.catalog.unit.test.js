import assert from "node:assert/strict";
import test from "node:test";

import {
  isCatalogAddRequest,
  mimoCatalogSearchTerms,
  resolveMimoCatalogLocally,
} from "../modules/mimo/mimo.catalog.js";

test("water requests expand Iraqi, formal Arabic and English catalog aliases", () => {
  const terms = mimoCatalogSearchTerms("ميمو اريد ماي بارد");
  for (const expected of ["ماء", "مياه", "مي", "ماي", "water"]) {
    assert.ok(terms.includes(expected), expected);
  }
});

test("catalog add intent requires an explicit cart action", () => {
  assert.equal(isCatalogAddRequest("اريد ماء"), false);
  assert.equal(isCatalogAddRequest("ضيف ماء للسلة"), true);
  assert.equal(isCatalogAddRequest("add water to cart"), true);
});

test("local catalog resolves live products and prepares a confirmed cart proposal without an LLM", async () => {
  const searches = [];
  const deps = {
    async candidates() {
      return ["ماء 500 مل", "مياه معدنية", "مشروبات غازية"];
    },
    async search(_userId, term) {
      searches.push(term);
      if (!new Set(["ماء", "مياه", "مي", "ماي", "water"]).has(term)) return [];
      return [{
        productId: 91,
        name: "ماء 500 مل",
        description: "ماء شرب",
        finalPrice: 250,
        price: 250,
        isAvailable: true,
        merchant: { id: 7, name: "سوبرماركت النور", rating: 4.8, type: "market" },
        stats: { ordersCount: 20 },
      }];
    },
    async productForCart(storeId, productId) {
      assert.equal(storeId, 7);
      assert.equal(productId, 91);
      return { id: 91, merchant_id: 7, name: "ماء 500 مل", price: 250, is_available: true };
    },
  };
  const out = await resolveMimoCatalogLocally({
    question: "ضيف 2 ماي للسلة",
    userId: 12,
    deps,
  });
  assert.ok(searches.includes("ماء"));
  assert.equal(out?.products, 1);
  assert.equal(out?.addRequested, true);
  assert.equal(out?.ui[0].type, "products");
  assert.equal(out?.ui[1].type, "cart_proposal");
  assert.equal(out?.ui[1].quantity, 2);
});

test("live catalog names repair a product typo before authoritative search", async () => {
  const searches = [];
  const out = await resolveMimoCatalogLocally({
    question: "ابحث عن مااء معدني",
    userId: 12,
    deps: {
      async candidates() { return ["ماء معدني", "حليب كامل الدسم"]; },
      async search(_userId, term) {
        searches.push(term);
        return term === "ماء معدني"
          ? [{ productId: 3, name: term, price: 500, finalPrice: 500, merchant: { id: 2, name: "المتجر" } }]
          : [];
      },
      async productForCart() { return null; },
    },
  });
  assert.ok(searches.includes("ماء معدني"));
  assert.equal(out?.products, 1);
});

test("non-catalog questions and empty live results stay available for the normal Mimo path", async () => {
  assert.equal(
    await resolveMimoCatalogLocally({ question: "وين صار طلبي", userId: 1, deps: {} }),
    null
  );
  const out = await resolveMimoCatalogLocally({
    question: "اريد ماء",
    userId: 1,
    deps: { search: async () => [], productForCart: async () => null },
  });
  assert.equal(out, null);
});
