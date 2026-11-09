import assert from "node:assert/strict";
import test from "node:test";

import {
  applyCouponIqd,
  calculateMimoIqd,
  cartSubtotalIqd,
  compareIqd,
  groupedDeliveryIqd,
  parseMimoNumber,
  resolveMimoMathLocally,
  splitIqd,
} from "../modules/mimo/mimo.math.js";

test("localized Iraqi/Arabic/Persian digits parse without model arithmetic", () => {
  assert.equal(parseMimoNumber("١٢٬٥٠٠".replace("٬", ",")), 12500);
  assert.equal(parseMimoNumber("۱۲۵۰۰"), 12500);
  assert.equal(parseMimoNumber("12_500"), 12500);
  assert.equal(parseMimoNumber("١٢ ألف"), null);
});

test("Mimo solves standalone Iraqi arithmetic locally but leaves commerce to quotes", () => {
  const percentage = resolveMimoMathLocally("شكد ١٧% من ٢,٣٥٠,٠٠٠؟");
  assert.equal(percentage?.result, 399500);
  assert.match(percentage?.text || "", /399,500/);

  assert.equal(resolveMimoMathLocally("احسب (25 + 5) * 3")?.result, 90);
  assert.equal(resolveMimoMathLocally("شكد 10 / 0"), null);
  assert.equal(resolveMimoMathLocally("شكد يطلع طلبي ويا التوصيل؟"), null);
  assert.equal(resolveMimoMathLocally("احسب process.exit()"), null);
});

test("cart subtotal is exact and handles an empty cart", () => {
  assert.equal(cartSubtotalIqd([]), 0);
  assert.equal(cartSubtotalIqd([{ unit_price: "١٢٥٠", quantity: "٢" }, { unitPrice: 500, quantity: 3 }]), 4000);
  assert.throws(() => cartSubtotalIqd([{ unit_price: 1000, quantity: 0 }]), /positive whole IQD integer/);
  assert.throws(() => cartSubtotalIqd([{ unit_price: 10.5, quantity: 1 }]), /whole IQD integer/);
});

test("grouped delivery follows live-fee multipliers and the 2000 IQD cap", () => {
  assert.deepEqual(groupedDeliveryIqd([1000]).allocations.map((x) => x.allocated), [1000]);
  assert.equal(groupedDeliveryIqd([1000, 1000]).total, 1500);
  assert.equal(groupedDeliveryIqd([1000, 1000, 1000]).total, 2000);
  assert.equal(groupedDeliveryIqd([1800, 1800, 1800]).total, 2000);
  assert.throws(() => groupedDeliveryIqd([]), /one to three/);
  assert.throws(() => groupedDeliveryIqd([1, 2, 3, 4]), /one to three/);
});

test("coupon math caps discounts at subtotal and rejects invalid percentages", () => {
  assert.deepEqual(applyCouponIqd({ subtotal: 10000, type: "percent", value: 10 }), { subtotal: 10000, discount: 1000, total: 9000 });
  assert.deepEqual(applyCouponIqd({ subtotal: 1000, type: "fixed", value: 5000 }), { subtotal: 1000, discount: 1000, total: 0 });
  assert.deepEqual(applyCouponIqd({ subtotal: 10000, type: "percent", value: 50, maximum: 2000 }), { subtotal: 10000, discount: 2000, total: 8000 });
  assert.throws(() => applyCouponIqd({ subtotal: 1000, type: "percent", value: 110 }), /exceeds 100/);
});

test("whole-IQD splitting preserves every dinar", () => {
  assert.deepEqual(splitIqd("١٠٠٠", "٣").shares, [334, 333, 333]);
  assert.equal(splitIqd(0, 4).shares.reduce((a, b) => a + b, 0), 0);
  assert.throws(() => splitIqd(1000, 0), /positive whole IQD integer/);
});

test("comparison and dispatcher return deterministic structured results", () => {
  assert.deepEqual(compareIqd([3000, "٢٥٠٠", 2500]).cheapestIndexes, [1, 2]);
  assert.equal(calculateMimoIqd({ operation: "cart_subtotal", items: [{ unit_price: 1000, quantity: 2 }] }).subtotal, 2000);
  assert.throws(() => calculateMimoIqd({ operation: "unknown" }), /unknown IQD/);
});

