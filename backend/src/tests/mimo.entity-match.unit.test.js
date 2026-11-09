import assert from "node:assert/strict";
import test from "node:test";

import { mimoEntitySimilarity, mimoWordSimilarity, rankMimoEntities } from "../modules/mimo/mimo.entity-match.js";

test("adjacent-letter mobile typos stay close without accepting unrelated words", () => {
  assert.equal(mimoWordSimilarity("كليو", "كيلو"), 0.9);
  assert.ok(mimoWordSimilarity("هاتف", "سيارة") < 0.5);
});

test("generic entity matching repairs Arabic product typos", () => {
  const names = ["ماء معدني", "حليب كامل الدسم", "شاحن سامسونج", "حفاضات أطفال"];
  assert.equal(rankMimoEntities("مااء معدني", names)[0]?.value, "ماء معدني");
  assert.equal(rankMimoEntities("حلييب", names)[0]?.value, "حليب كامل الدسم");
  assert.equal(rankMimoEntities("شحن سامسونك", names)[0]?.value, "شاحن سامسونج");
});

test("generic entity matching works for areas, services and jobs", () => {
  assert.equal(rankMimoEntities("بسمايه A7", ["بسماية A7", "بغداد الكرادة"])[0]?.value, "بسماية A7");
  assert.equal(rankMimoEntities("كهربائيي", ["كهربائي منازل", "تنظيف منازل"])[0]?.value, "كهربائي منازل");
  assert.equal(rankMimoEntities("محاسب قنون", ["محاسب قانوني", "سائق توصيل"])[0]?.value, "محاسب قانوني");
  assert.ok(mimoEntitySimilarity("سباك", "سباك صحي") > mimoEntitySimilarity("سباك", "نجار أثاث"));
});
