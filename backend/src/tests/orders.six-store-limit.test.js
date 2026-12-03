import assert from "node:assert/strict";
import test from "node:test";

import { validateCreateOrder } from "../modules/orders/orders.validators.js";

const storeOrder = (merchantId) => ({
  merchantId,
  items: [{ productId: merchantId, quantity: 1 }],
});

test("checkout accepts up to six stores", () => {
  const result = validateCreateOrder({
    storeOrders: Array.from({ length: 6 }, (_, index) => storeOrder(index + 1)),
  });
  assert.equal(result.ok, true);
});

test("checkout rejects a seventh store", () => {
  const result = validateCreateOrder({
    storeOrders: Array.from({ length: 7 }, (_, index) => storeOrder(index + 1)),
  });
  assert.equal(result.ok, false);
  assert.ok(result.errors.includes("storeOrders"));
});
