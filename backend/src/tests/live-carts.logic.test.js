import assert from "node:assert/strict";
import test from "node:test";

import {
  LIVE_CART_LIMITS,
  diffLines,
  keyLines,
  nextStage,
} from "../modules/live-carts/live-carts.logic.js";
import {
  validateAdminList,
  validateSync,
} from "../modules/live-carts/live-carts.validators.js";
import { buildStaffAlerts } from "../modules/live-carts/live-carts.service.js";
import { ROLE_TEMPLATES } from "../modules/security/permissions.catalog.js";

const line = (productId, quantity, extra = {}) => ({
  merchantId: 1,
  productId,
  quantity,
  ...extra,
});

test("diff reports added, removed, quantity changes and put-back items", () => {
  const before = keyLines([line(1, 1), line(2, 3), line(3, 2)]);
  const after = keyLines([line(2, 1), line(3, 5), line(4, 1), line(5, 1)]);
  const putBack = keyLines([line(5, 1)])[0].key;
  const events = diffLines(before, after, new Set([putBack]));
  assert.deepEqual(
    events.map((e) => [e.action, e.line.productId, e.before, e.after]),
    [
      ["removed", 1, 1, 0],
      ["decreased", 2, 3, 1],
      ["increased", 3, 2, 5],
      ["added", 4, 0, 1],
      ["restored", 5, 0, 1],
    ]
  );
  assert.deepEqual(diffLines(after, after), []);
});

test("same product with different options stays on separate lines", () => {
  assert.equal(
    keyLines([line(1, 1, { optionsKey: "a" }), line(1, 1, { optionsKey: "b" })]).length,
    2
  );
  assert.equal(keyLines([line(1, 1), line(1, 2)])[0].quantity, 3);
});

test("stage only moves forward and dwell needs real time", () => {
  assert.equal(nextStage("browsing", "cart"), "browsing");
  assert.equal(nextStage("browsing", "dwell", { ageSeconds: 5 }), "browsing");
  assert.equal(
    nextStage("browsing", "dwell", { ageSeconds: LIVE_CART_LIMITS.dwellSeconds }),
    "serious"
  );
  assert.equal(nextStage("browsing", "cart_opened"), "serious");
  assert.equal(nextStage("serious", "checkout"), "checkout");
  assert.equal(nextStage("checkout", "cart_opened"), "checkout");
});

test("sync validation rejects junk and caps abuse", () => {
  const ok = { clientId: "c", seq: 1, items: [line(1, 5000, { unitPrice: 1e12 })] };
  const v = validateSync(ok);
  assert.equal(v.ok, true);
  assert.equal(v.value.lines[0].quantity, LIVE_CART_LIMITS.maxQuantity);
  assert.equal(v.value.lines[0].unitPrice, LIVE_CART_LIMITS.maxUnitPrice);
  for (const bad of [
    null,
    {},
    { ...ok, seq: 0 },
    { ...ok, signal: "hack" },
    { ...ok, items: "x" },
    { ...ok, items: [null] },
    { ...ok, items: [line(0, 1)] },
    { ...ok, items: [line(1, 1.5)] },
    { ...ok, items: Array.from({ length: 61 }, (_, i) => line(i + 1, 1)) },
    { ...ok, items: Array.from({ length: 7 }, (_, i) => ({ ...line(1, 1), merchantId: i + 1 })) },
  ]) {
    assert.equal(validateSync(bad).ok, false, JSON.stringify(bad));
  }
  assert.deepEqual(validateAdminList({ scope: "x", stage: "y", limit: 9999 }), {
    scope: "active",
    stage: null,
    limit: 100,
  });
});

test("staff alerts open the live cart and never carry a phone", () => {
  const cart = {
    id: "7",
    items: [{ merchantName: "روزا" }],
    items_count: 2,
    estimated_subtotal: "7500.00",
  };
  const [alert] = buildStaffAlerts({
    kind: "checkout",
    cart,
    customerName: "علي",
    recipientUserIds: [3],
  });
  assert.equal(alert.type, "admin_live_cart_checkout");
  assert.equal(alert.payload.target, "admin_live_carts");
  assert.equal(alert.payload.entityId, 7);
  assert.equal(alert.payload.requiresAction, true);
  assert.match(alert.body, /علي · روزا · 2 قطعة · 7,500/);
  assert.equal(/phone|\b07\d{8}/i.test(JSON.stringify(alert)), false);
});

test("order follow-up roles hold the live cart permission; unrelated roles do not", () => {
  for (const role of ["follow_up_manager", "orders_support", "order_monitoring"]) {
    assert.ok(ROLE_TEMPLATES[role].includes("orders.live_carts.read"), role);
  }
  for (const role of ["ads_manager", "taxi_monitoring", "jobs_monitoring", "call_center_agent"]) {
    assert.ok(!ROLE_TEMPLATES[role].includes("orders.live_carts.read"), role);
  }
});
