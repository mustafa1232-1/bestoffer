import assert from "node:assert/strict";
import test from "node:test";

import { pool } from "../config/db.js";
import {
  adminInteractions,
  adminListings,
  adminRequests,
} from "../modules/open-market/open-market.controller.js";

const cases = [
  {
    name: "listings",
    handler: adminListings,
    key: "listings",
    row: { id: "42", sellerUserId: "701", title: "هاتف", priceIqd: "250000", sellerPhone: "07701234567" },
    expected: { id: 42, sellerUserId: 701, title: "هاتف", priceIqd: "250000", sellerPhone: "07701234567" },
  },
  {
    name: "interactions",
    handler: adminInteractions,
    key: "interactions",
    row: { id: "81", listingId: "42", sellerUserId: "701", buyerUserId: "702", buyerPhone: "07707654321", createdAt: "2026-11-24T12:00:00.000Z" },
    expected: { id: 81, listingId: 42, sellerUserId: 701, buyerUserId: 702, buyerPhone: "07707654321", createdAt: "2026-11-24T12:00:00.000Z" },
  },
  {
    name: "promotion requests",
    handler: adminRequests,
    key: "requests",
    row: { id: "91", listingId: "42", requesterUserId: "701", requestedDays: 7, status: "pending", phone: "07701234567" },
    expected: { id: 91, listingId: 42, requesterUserId: 701, requestedDays: 7, status: "pending", phone: "07701234567" },
  },
];

for (const scenario of cases) {
  test(`admin open-market ${scenario.name} returns numeric IDs for installed clients`, async (t) => {
    const original = Object.freeze({ ...scenario.row });
    const query = t.mock.method(pool, "query", async () => ({ rows: [original] }));
    let body;
    await scenario.handler(
      { query: {} },
      { json(value) { body = JSON.parse(JSON.stringify(value)); } },
      (error) => { throw error; },
    );
    assert.equal(query.mock.callCount(), 1);
    assert.deepEqual(body, { [scenario.key]: [scenario.expected] });
    assert.deepEqual(original, scenario.row, "serialization must not mutate repository rows");
  });
}

test("admin serialization preserves absent IDs, anonymous users and non-ID data", async (t) => {
  const row = Object.freeze({
    id: 10,
    listingId: null,
    buyerUserId: null,
    buyerPhone: null,
    searchText: "هاتف 256",
    attributes: { storage: "256", batteryHealth: "91" },
  });
  t.mock.method(pool, "query", async () => ({ rows: [row] }));
  let body;
  await adminInteractions({ query: {} }, { json(value) { body = value; } }, (error) => { throw error; });
  assert.deepEqual(body, { interactions: [row] });
  assert.equal(Object.hasOwn(body.interactions[0], "sellerUserId"), false);
});

test("admin serialization never rounds IDs beyond the JSON safe integer range", async (t) => {
  const rows = [
    { id: "9007199254740991", sellerUserId: "9007199254740993" },
    { id: "9223372036854775807", sellerUserId: "701" },
    { id: "invalid", sellerUserId: "1.5" },
    { id: "0", sellerUserId: "-1" },
    { id: "1e3", sellerUserId: "" },
  ];
  t.mock.method(pool, "query", async () => ({ rows }));
  let body;
  await adminListings({ query: {} }, { json(value) { body = value; } }, (error) => { throw error; });
  assert.deepEqual(body.listings, [
    { id: Number.MAX_SAFE_INTEGER, sellerUserId: "9007199254740993" },
    { id: "9223372036854775807", sellerUserId: 701 },
    ...rows.slice(2),
  ]);
});
