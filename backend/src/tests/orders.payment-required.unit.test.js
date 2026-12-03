import assert from "node:assert/strict";
import test from "node:test";

import { createOrderGroupWithItems } from "../modules/orders/orders.repo.js";
import { cashOnlyPaymentMethod } from "../modules/orders/orders.service.js";

// Rule: no order reaches the store / tracking unless it is cash on delivery or
// an electronic payment the provider has CONFIRMED. These checks run before any
// database work, so they need no database.

const STORE = [{ merchantId: 1, normalizedItems: [{ productId: 1, quantity: 1 }] }];
const CUSTOMER = { id: 7, block: "A1" };

test("regular checkout accepts only cash on delivery", () => {
  assert.equal(cashOnlyPaymentMethod(undefined), "cash_on_delivery");
  assert.equal(cashOnlyPaymentMethod(""), "cash_on_delivery");
  assert.equal(cashOnlyPaymentMethod("cash_on_delivery"), "cash_on_delivery");
  assert.equal(cashOnlyPaymentMethod(" Cash_On_Delivery "), "cash_on_delivery");
  for (const method of ["zaincash", "fib", "card", "ZainCash", "wallet", "paid", "online"]) {
    assert.throws(() => cashOnlyPaymentMethod(method), /ONLINE_PAYMENT_REQUIRES_CHECKOUT/, method);
  }
});

test("an electronic order can't be created unless it is paid through a confirmed checkout", async () => {
  const attempt = (extra) =>
    createOrderGroupWithItems({ customer: CUSTOMER, deliveryAddress: {}, storeOrders: STORE, ...extra });
  const rejected = /ORDER_PAYMENT_NOT_CONFIRMED/;
  // Electronic method, not paid.
  await assert.rejects(attempt({ paymentMethod: "zaincash" }), rejected);
  await assert.rejects(attempt({ paymentMethod: "fib", paymentStatus: "pending_acceptance" }), rejected);
  // Claims to be paid but no payment behind it.
  await assert.rejects(attempt({ paymentMethod: "zaincash", paymentStatus: "paid" }), rejected);
  await assert.rejects(attempt({ paymentMethod: "zaincash", paymentStatus: "paid", paymentCheckoutId: 5 }), rejected);
  // "paid" on a cash order, or a checkout id on a cash order.
  await assert.rejects(attempt({ paymentMethod: "cash_on_delivery", paymentStatus: "paid", paymentCheckoutId: 5, expectedTotalAmountIqd: 1000 }), rejected);
  await assert.rejects(attempt({ paymentMethod: "cash_on_delivery", paymentCheckoutId: 5 }), rejected);
  // Any non-cash label (the courier would collect nothing) is refused too.
  await assert.rejects(attempt({ paymentMethod: "card" }), rejected);
});
