import assert from "node:assert/strict";
import test from "node:test";
import {
  budgetInput,
  budgetSummary,
  expenseInput,
  month,
  orderBudgetKind,
  quoteRecipe,
  selectMatchingOrders,
  normalizeSelectionIds,
  categorizeOrder,
  recipeInput,
  pickRecipeVariant,
  fillRecipeVariants,
} from "../modules/budget-recipes/logic.js";
import { sanitizeCheckoutPayload } from "../modules/payments/payments.service.js";
const p = {
  id: 1,
  merchant_id: 10,
  merchant_name: "سوق",
  name: "رز",
  price: 2500,
  discounted_price: 2000,
  is_available: true,
  is_approved: true,
  is_open: true,
  inventory_enabled: true,
  stock_quantity: 3,
};
const ingredient = (id, product_id, package_quantity) => ({
  id,
  product_id,
  package_quantity,
  ingredient_text: "رز",
  amount_text: "كيلو",
});
const token = "00000000-0000-4000-8000-000000000001";
test("Baghdad month rollover and input validation", () => {
  assert.equal(month(null, new Date("2026-12-31T21:00:00Z")), "2027-01-01");
  assert.throws(() => month("2026-13"));
  assert.throws(() => budgetInput({ monthlyIncomeIqd: -1, allocations: {} }));
  assert.throws(() =>
    budgetInput({
      monthlyIncomeIqd: 100,
      allocations: { __proto__: 1, fictional: 0 },
    }),
  );
  assert.throws(() =>
    expenseInput({
      expenseDate: "2026-02-30",
      category: "food",
      amountIqd: 1,
      description: "x",
      clientKey: "abcd1234",
    }),
  );
});
test("budget separates planned, confirmed reserve, actual and projected savings", () => {
  const summary = budgetSummary(
    {
      monthly_income_iqd: 1000,
      savings_goal_iqd: 200,
      allocations: { food: 500, rent: 600 },
    },
    [
      { category: "food", kind: "spent", amountIqd: 300 },
      { category: "food", kind: "reserved", amountIqd: 100 },
    ],
  );
  assert.equal(summary.remaining, 400);
  assert.equal(summary.unallocated, -300);
  assert.equal(summary.lines.find((x) => x.key === "food").alert, "near");
  assert.equal(summary.spent, 300);
  assert.equal(summary.reserved, 100);
});
test("cash cancellation releases reserve; electronic cancellation remains reserved until actual refund", () => {
  assert.equal(orderBudgetKind({ status: "pending" }), "reserved");
  assert.equal(orderBudgetKind({ status: "completed" }), "spent");
  assert.equal(orderBudgetKind({ status: "cancelled_by_customer" }), null);
  assert.equal(
    orderBudgetKind({
      status: "cancelled_by_customer",
      payment_checkout_id: 7,
      payment_checkout_status: "refund_pending",
    }),
    "reserved",
  );
  assert.equal(
    orderBudgetKind({
      status: "completed",
      payment_checkout_id: 7,
      payment_checkout_status: "refunded",
    }),
    null,
  );
});
test("recipe products split final paid child total proportionally, no double count", () => {
  const entries = categorizeOrder(
    { merchant_type: "market", recipe_ratio: 0.25 },
    1234.56,
  );
  assert.equal(entries[0].amountIqd, 308.64);
  assert.equal(entries[1].amountIqd, 925.92);
});
test("same product ingredient rows aggregate quantity and never exceed stock", () => {
  const quote = quoteRecipe(
    [ingredient(1, 1, 2), ingredient(2, 1, 2), ingredient(3, null, 1)],
    new Map([[1, p]]),
  );
  assert.equal(quote.lines.length, 0);
  assert.equal(quote.missing.length, 3);
  const next = quoteRecipe(
    [ingredient(1, 1, 2), ingredient(2, 1, 2), ingredient(3, null, 1)],
    new Map([[1, p]]),
    [2, 3],
  );
  assert.equal(next.lines[0].quantity, 2);
  assert.equal(next.estimatedSubtotal, 4000);
  assert.equal(next.missing.length, 0);
});
test("closed stores, required variants, deleted items and disabled inventory produce missing", () => {
  for (const override of [
    { is_open: false },
    { has_variants: true },
    { deleted_at: "2026-12-01" },
    { auto_disabled: true },
  ]) {
    assert.equal(
      quoteRecipe([ingredient(1, 1, 1)], new Map([[1, { ...p, ...override }]]))
        .lines.length,
      0,
    );
  }
});
test("attribution checks merchant, actual quantities and cannot reuse matched order-item quantities", () => {
  const rows = [
    { item_id: 11, order_id: 2, product_id: 1, merchant_id: 10, quantity: 2 },
  ];
  const used = new Map();
  assert.equal(
    selectMatchingOrders(
      [{ productId: 1, merchantId: 99, quantity: 1 }],
      rows,
      used,
    ),
    null,
  );
  assert.deepEqual(
    selectMatchingOrders(
      [{ productId: 1, merchantId: 10, quantity: 2 }],
      rows,
      used,
    ),
    [2],
  );
  assert.equal(
    selectMatchingOrders(
      [{ productId: 1, merchantId: 10, quantity: 1 }],
      rows,
      used,
    ),
    null,
  );
});
test("checkout only retains valid bounded recipe IDs and existing monetary fields unchanged", () => {
  assert.deepEqual(normalizeSelectionIds([token, token, "bad"]), [token]);
  assert.deepEqual(
    sanitizeCheckoutPayload({
      merchantId: 1,
      items: [{ productId: 1, quantity: 1 }],
      recipeSelectionIds: [token, "x"],
      total: 1,
    }),
    {
      merchantId: 1,
      items: [{ productId: 1, quantity: 1 }],
      recipeSelectionIds: [token],
    },
  );
  assert.deepEqual(
    sanitizeCheckoutPayload({ merchantId: 1, items: [], total: 1 }),
    { merchantId: 1, items: [] },
  );
});
test("manual ingredients preserved and image schemes rejected", () => {
  const body = {
    title: "رز",
    servings: 4,
    minutes: 30,
    ingredients: [
      { ingredientText: "ملح", amountText: "رشة", productId: null },
    ],
    steps: ["طبخ"],
  };
  assert.equal(recipeInput(body).ingredients[0].productId, null);
  assert.throws(() =>
    recipeInput({ ...body, imageUrl: "javascript:alert(1)" }),
  );
});
test("untracked product in an inventory-enabled store stays orderable, like checkout", () => {
  const untracked = { ...p, stock_quantity: null };
  const quote = quoteRecipe(
    [ingredient(1, 1, 2)],
    new Map([[1, untracked]]),
  );
  assert.equal(quote.missing.length, 0);
  assert.equal(quote.lines[0].quantity, 2);
  const empty = quoteRecipe(
    [ingredient(1, 1, 1)],
    new Map([[1, { ...p, stock_quantity: 0 }]]),
  );
  assert.equal(empty.missing.length, 1);
});

// Mirrors the catalog shape checkout's loadProductVariantCatalogTx returns.
function catalogOf(groups, variants = []) {
  const built = groups.map((g) => ({
    ...g,
    options: g.options,
    optionByCode: new Map(g.options.map((o) => [o.optionCode.toLowerCase(), o])),
  }));
  return {
    groups: built,
    groupByCode: new Map(built.map((g) => [g.groupCode.toLowerCase(), g])),
    variants,
  };
}
const sizeGroup = {
  groupCode: "size",
  required: true,
  options: [
    { optionCode: "نص_كيلو", optionId: 1, isAvailable: true },
    { optionCode: "كيلو", optionId: 2, isAvailable: true },
  ],
};
test("recipe picks the first orderable option combination in store order", () => {
  const catalog = catalogOf(
    [sizeGroup],
    [
      { variantId: 11, selections: [{ groupCode: "size", optionCode: "نص_كيلو" }], isAvailable: false, stockQuantity: 9 },
      { variantId: 12, selections: [{ groupCode: "size", optionCode: "كيلو" }], isAvailable: true, stockQuantity: 1 },
      { variantId: 13, selections: [{ groupCode: "size", optionCode: "كيلو" }], isAvailable: true, stockQuantity: 5 },
    ],
  );
  assert.deepEqual(pickRecipeVariant(catalog, 1), { variantId: 12 });
  assert.deepEqual(pickRecipeVariant(catalog, 2), { variantId: 13 });
  assert.equal(pickRecipeVariant(catalog, 6), null);
  assert.equal(pickRecipeVariant(null, 1), null);
  const optionsOnly = catalogOf([
    { ...sizeGroup, options: [{ ...sizeGroup.options[0], isAvailable: false }, sizeGroup.options[1]] },
    { groupCode: "extra", required: false, options: [{ optionCode: "x", isAvailable: true }] },
  ]);
  assert.deepEqual(pickRecipeVariant(optionsOnly, 1), {
    selections: [{ groupCode: "size", optionCode: "كيلو" }],
  });
});
test("variant products quote only for apps that can add an option, priced like checkout", () => {
  const onion = { ...p, id: 5, price: 1750, discounted_price: null, has_variants: true, inventory_enabled: true, stock_quantity: 0 };
  const products = new Map([[5, onion]]);
  const rows = [ingredient(1, 5, 2)];
  const old = quoteRecipe(rows, products);
  assert.equal(old.missing[0].reason, "NOT_ORDERABLE");
  assert.equal(old.lines.length, 0);
  const seen = [];
  const resolveVariant = (product, quantity) => {
    seen.push([product.id, quantity]);
    return {
      variantId: 12504,
      selections: [
        { groupCode: "color", groupLabel: "اللون", optionCode: "بصل_كرستال", optionLabel: "بصل كرستال", optionId: 7 },
        { groupCode: "size", groupLabel: "المقاس", optionCode: "كيلو", optionLabel: "كيلو", optionId: 8 },
      ],
      stockQuantity: 40,
      priceOverride: 1500,
      optionPriceOverride: 1750,
      discountedPriceOverride: null,
      priceDeltaTotal: 0,
    };
  };
  const quote = quoteRecipe(rows, products, [], { resolveVariant });
  assert.deepEqual(seen, [[5, 2]]);
  assert.equal(quote.complete, true);
  const [line] = quote.lines;
  assert.equal(line.variantId, 12504);
  assert.equal(line.variantLabel, "بصل كرستال · كيلو");
  assert.equal(line.estimatedLineTotal, 3000);
  assert.equal(line.product.price, 1500);
  assert.equal(line.product.trackStock, true);
  assert.equal(line.product.stockQuantity, 40);
  assert.equal(line.variantSelections[1].optionCode, "كيلو");
  // Variant stock is the gate (checkout skips the product row), and an option
  // price applies when the combination has none; deltas add to the base price.
  const optionPriced = quoteRecipe(rows, products, [], {
    resolveVariant: () => ({ variantId: 1, selections: [], stockQuantity: 9, priceOverride: null, optionPriceOverride: 1000, discountedPriceOverride: null, priceDeltaTotal: 0 }),
  });
  assert.equal(optionPriced.lines[0].estimatedLineTotal, 2000);
  // Without a combination row the product stock row still gates, as at checkout.
  const delta = quoteRecipe(rows, new Map([[5, { ...onion, stock_quantity: null }]]), [], {
    resolveVariant: () => ({ variantId: null, selections: [{ groupCode: "size", optionCode: "كيلو" }], stockQuantity: null, priceOverride: null, optionPriceOverride: null, discountedPriceOverride: null, priceDeltaTotal: 250 }),
  });
  assert.equal(delta.lines[0].estimatedLineTotal, 4000);
  const none = quoteRecipe(rows, products, [], { resolveVariant: () => null });
  assert.equal(none.missing[0].reason, "NOT_ORDERABLE");
});
test("weighed products go in as half a kilo, falling back to another weight", () => {
  const colour = {
    groupCode: "color",
    required: true,
    options: [
      { optionCode: "بصل_كرستال", isAvailable: true },
      { optionCode: "بصل_أصفر", isAvailable: true },
    ],
  };
  const size = {
    groupCode: "size",
    required: true,
    options: [
      { optionCode: "كيلو", labelAr: "كيلو", isAvailable: true },
      { optionCode: "نصف_كيلو", labelAr: "نصف كيلو", isAvailable: true },
    ],
  };
  const v = (variantId, c, s, stockQuantity) => ({
    variantId,
    isAvailable: true,
    stockQuantity,
    selections: [
      { groupCode: "color", optionCode: c },
      { groupCode: "size", optionCode: s },
    ],
  });
  // Store order lists kilo first; the recipe still takes half a kilo and keeps
  // the first colour.
  const onion = catalogOf(
    [colour, size],
    [
      v(1, "بصل_كرستال", "كيلو", 50),
      v(2, "بصل_أصفر", "كيلو", 50),
      v(3, "بصل_كرستال", "نصف_كيلو", 50),
      v(4, "بصل_أصفر", "نصف_كيلو", 50),
    ],
  );
  assert.deepEqual(pickRecipeVariant(onion, 1), { variantId: 3 });
  // Half a kilo sold out (or short for the recipe's quantity) → kilo, never missing.
  const short = catalogOf(
    [colour, size],
    [v(1, "بصل_كرستال", "كيلو", 50), v(3, "بصل_كرستال", "نصف_كيلو", 1), v(4, "بصل_أصفر", "نصف_كيلو", 0)],
  );
  assert.deepEqual(pickRecipeVariant(short, 2), { variantId: 1 });
  assert.deepEqual(pickRecipeVariant(short, 1), { variantId: 3 });
  // Matched by label too (code "500g"), and for option groups without combinations.
  const grams = catalogOf([
    {
      groupCode: "size",
      required: true,
      options: [
        { optionCode: "kg", labelAr: "كيلو", isAvailable: true },
        { optionCode: "500g", labelAr: "500 غرام", isAvailable: true },
      ],
    },
  ]);
  assert.deepEqual(pickRecipeVariant(grams, 1), {
    selections: [{ groupCode: "size", optionCode: "500g" }],
  });
});
test("older apps see the recipe's weight in the name; checkout fills it from the selection", () => {
  const onion = { ...p, id: 5, name: "بصل", price: 1750, discounted_price: null, has_variants: true };
  const resolveVariant = () => ({
    variantId: 3,
    selections: [
      { groupCode: "color", optionCode: "c", optionLabel: "بصل كرستال" },
      { groupCode: "size", optionCode: "نصف_كيلو", optionLabel: "نصف كيلو" },
    ],
    stockQuantity: 9,
    priceOverride: 750,
  });
  const rows = [ingredient(1, 5, 1)];
  const products = new Map([[5, onion]]);
  assert.equal(
    quoteRecipe(rows, products, [], { resolveVariant, weightInName: true }).lines[0].product.name,
    "بصل (نصف كيلو)",
  );
  assert.equal(quoteRecipe(rows, products, [], { resolveVariant }).lines[0].product.name, "بصل");
  assert.equal(
    quoteRecipe([ingredient(1, 1, 1)], new Map([[1, p]]), [], { resolveVariant, weightInName: true }).lines[0].product.name,
    "رز",
    "plain products keep their name",
  );

  const byLine = new Map([["10:5", 3]]);
  const dto = {
    merchantId: 10,
    items: [
      { productId: 5, quantity: 1 },
      { productId: 5, quantity: 1, selectedVariant: { variantId: 4 } },
      { productId: 6, quantity: 1 },
    ],
    storeOrders: [
      { merchantId: 10, items: [{ productId: 5, quantity: 2 }] },
      { merchantId: 11, items: [{ productId: 5, quantity: 2 }] },
    ],
    recipeSelectionIds: [token],
  };
  const out = fillRecipeVariants(dto, byLine);
  assert.deepEqual(out.items[0].selectedVariant, { variantId: 3 });
  assert.deepEqual(out.items[1].selectedVariant, { variantId: 4 }, "an option the app sent wins");
  assert.equal(out.items[2].selectedVariant, undefined);
  assert.deepEqual(out.storeOrders[0].items[0].selectedVariant, { variantId: 3 });
  assert.equal(out.storeOrders[1].items[0].selectedVariant, undefined, "other store's product untouched");
  assert.equal(dto.items[0].selectedVariant, undefined, "input not mutated");
  assert.equal(fillRecipeVariants(dto, new Map()), dto);
});
