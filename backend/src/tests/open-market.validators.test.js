import assert from "node:assert/strict";
import test from "node:test";

import { validateContact, validateCreate, validateList, validatePromotion } from "../modules/open-market/open-market.validators.js";
import { buildOpenMarketSearchQuery } from "../modules/open-market/open-market.catalog.js";

test("open market validates a safe sale listing", () => {
  const result = validateCreate({
    category: "furniture", subcategory: "sofas", brand: "local",
    attributes: { seatCount: "3", color: "beige" }, listingKind: "sale",
    title: "Three-seat sofa", description: "Good condition", condition: "used",
    priceIqd: 175000, phone: "07701234567",
  });
  assert.equal(result.ok, true);
  assert.equal(result.value.priceIqd, 175000);
});

test("open market supports wanted posts and rejects unknown categories", () => {
  assert.equal(validateCreate({
    category: "electronics", subcategory: "laptops", brand: "dell",
    listingKind: "wanted", title: "Wanted laptop", priceIqd: 100000, phone: "07701234567",
  }).ok, true);
  assert.equal(validateCreate({ category: "unsafe", title: "Unsafe", priceIqd: 1, phone: "07701234567" }).ok, false);
});

test("open market enforces taxonomy and product-specific attributes", () => {
  assert.equal(validateCreate({
    category: "electronics", subcategory: "phones", brand: "apple",
    attributes: JSON.stringify({ storage: "256 GB", batteryHealth: "91" }),
    title: "iPhone 15", priceIqd: 900000, phone: "07701234567",
  }).ok, true);
  assert.equal(validateCreate({
    category: "electronics", subcategory: "phones", brand: "apple",
    attributes: { burnerCount: "5" }, title: "iPhone", priceIqd: 1, phone: "07701234567",
  }).ok, false);
});

test("open market contact permits only supported app, WhatsApp and phone actions", () => {
  for (const channel of ["message_app", "message_whatsapp", "call_app", "call_phone", "call_whatsapp"]) {
    assert.equal(validateContact({ channel }).ok, true);
  }
  assert.equal(validateContact({ channel: "email" }).ok, false);
});

test("open market feed and promotion limits are bounded", () => {
  assert.equal(validateList({ limit: 20, offset: 0, sort: "recommended" }).ok, true);
  assert.equal(validateList({ category: "electronics", subcategory: "phones", brand: "apple" }).ok, true);
  assert.equal(validateList({ category: "electronics", subcategory: "phones", brand: "invalid" }).ok, false);
  assert.equal(validateList({ limit: 5000 }).ok, false);
  assert.equal(validatePromotion({ requestedDays: 7 }).ok, true);
  assert.equal(validatePromotion({ requestedDays: 365 }).ok, false);
});

test("open market search understands Arabic product specifications", () => {
  assert.equal(buildOpenMarketSearchQuery("ايفون 256 رام 8"), "apple 256 ram 8");
  assert.equal(buildOpenMarketSearchQuery("طباخ 5 عيون"), "cookers 5 burnerCount");
  assert.equal(buildOpenMarketSearchQuery("سيارة موديل 2024"), "cars modelYear 2024");
});
