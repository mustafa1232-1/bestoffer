import assert from "node:assert/strict";
import test from "node:test";
import { randomInt, randomUUID } from "node:crypto";
import { app } from "../app.js";
import { pool, q } from "../config/db.js";
import { createUser } from "../modules/auth/auth.repo.js";
import { hashPin } from "../shared/utils/hash.js";
import { month } from "../modules/budget-recipes/logic.js";
import * as feature from "../modules/budget-recipes/repo.js";
import { createPaymentsService } from "../modules/payments/payments.service.js";
import * as paymentRepo from "../modules/payments/payments.repo.js";
import * as orderService from "../modules/orders/orders.service.js";
import { __ordersRepoTestables } from "../modules/orders/orders.repo.js";
import {
  startLocalServer,
  stopLocalServer,
  createActor,
  request,
} from "../scripts/e2eTestUtils.js";

const currentMonth = month(null).slice(0, 7);
const samplePlan = {
  month: currentMonth,
  monthlyIncomeIqd: 600000,
  savingsGoalIqd: 50000,
  allocations: {
    rent: 150000,
    food: 200000,
    shopping: 100000,
    transport: 30000,
  },
};
async function seedUser(baseUrl, role, superAdmin = false) {
  const tag = randomUUID().slice(0, 8);
  const user = await createUser({
    fullName: "Synthetic " + role + " " + tag,
    username: "budget_" + tag,
    phone: "077" + String(randomInt(0, 10000000)).padStart(7, "0"),
    pinHash: await hashPin("1234"),
    block: "A1",
    buildingNumber: "1",
    apartment: "1",
    role,
    analyticsConsentGranted: true,
    analyticsConsentVersion: "test",
    analyticsConsentGrantedAt: new Date().toISOString(),
  });
  if (superAdmin)
    await q("UPDATE app_user SET is_super_admin=TRUE WHERE id=$1", [user.id]);
  const actor = createActor(role, tag);
  actor.appFlavor = role === "user" ? "user" : "admin";
  const login = await request(baseUrl, actor, "POST", "/api/auth/login", {
    phone: user.phone,
    pin: "1234",
  });
  assert.equal(login.status, 200, JSON.stringify(login.data));
  actor.token = login.data.token;
  return { actor, id: Number(user.id) };
}
async function check(base, actor, method, path, body, status = 200) {
  const r = await request(base, actor, method, path, body);
  assert.equal(
    r.status,
    status,
    `${method} ${path}: ${JSON.stringify(r.data)}`,
  );
  return r.data;
}
test("budget + recipe: real authenticated HTTP, moderated publication, product lookup, multi-store cart attribution, cancellation and privacy", async () => {
  const { server, baseUrl } = await startLocalServer(app);
  try {
    const a = await seedUser(baseUrl, "user"),
      b = await seedUser(baseUrl, "user"),
      admin = await seedUser(baseUrl, "admin"),
      superAdmin = await seedUser(baseUrl, "admin", true);
    const anon = createActor("guest", "recipe");
    await check(baseUrl, anon, "GET", "/api/budget/me", undefined, 401);
    await check(baseUrl, a.actor, "PUT", "/api/budget/me", samplePlan);
    const own = await check(baseUrl, a.actor, "GET", "/api/budget/me");
    assert.equal(own.budget.income, 600000);
    const other = await check(baseUrl, b.actor, "GET", "/api/budget/me");
    assert.equal(other.budget, null);
    await check(
      baseUrl,
      a.actor,
      "GET",
      "/api/admin/budget-recipes/budgets",
      undefined,
      403,
    );
    await check(
      baseUrl,
      admin.actor,
      "GET",
      "/api/admin/budget-recipes/budgets",
      undefined,
      403,
    );
    const customers = await check(
      baseUrl,
      superAdmin.actor,
      "GET",
      "/api/admin/budget-recipes/budgets",
    );
    assert.ok(customers.customers.some((x) => x.customerUserId === a.id));
    assert.ok(!("income" in customers.customers[0]));
    const detail = await check(
      baseUrl,
      superAdmin.actor,
      "GET",
      `/api/admin/budget-recipes/budgets/${a.id}`,
    );
    assert.equal(detail.budget.income, 600000);
    const expense = {
      expenseDate: month(null).slice(0, 10),
      category: "gas",
      amountIqd: 5000,
      description: "غاز",
      clientKey: "synthetic-expense-" + randomUUID(),
    };
    const ex1 = await check(
      baseUrl,
      a.actor,
      "POST",
      "/api/budget/expenses",
      expense,
      201,
    );
    const ex2 = await check(
      baseUrl,
      a.actor,
      "POST",
      "/api/budget/expenses",
      expense,
      201,
    );
    assert.equal(ex1.id, ex2.id);
    await check(
      baseUrl,
      b.actor,
      "DELETE",
      `/api/budget/expenses/${ex1.id}`,
      undefined,
      404,
    );
    const createMerchant = async (name, type = "market") =>
      Number(
        (
          await q(
            "INSERT INTO merchant(name,type,is_open,is_disabled,is_approved,activity_type) VALUES($1,$2,TRUE,FALSE,TRUE,$3) RETURNING id",
            [name, type, type === "market" ? "supermarket" : "restaurant"],
          )
        ).rows[0].id,
      );
    const m1 = await createMerchant("سوق وصفات أول"),
      m2 = await createMerchant("سوق وصفات ثاني");
    const product = async (m, name, price) =>
      Number(
        (
          await q(
            "INSERT INTO product(merchant_id,name,price,is_available) VALUES($1,$2,$3,TRUE) RETURNING id",
            [m, name, price],
          )
        ).rows[0].id,
      );
    const p1 = await product(m1, "رز اختبار", 3000),
      p2 = await product(m2, "دجاج اختبار", 5000);
    const cherry = await product(m1, "بسكويت بالكرز", 250);
    const address = Number(
      (
        await q(
          "INSERT INTO customer_address(customer_user_id,label,block,building_number,apartment,is_default) VALUES($1,'بيت','A1','1','1',TRUE) RETURNING id",
          [a.id],
        )
      ).rows[0].id,
    );
    const recipe = {
      title: "دجاج كاري",
      description: "اختبار محلي",
      servings: 4,
      minutes: 40,
      steps: ["اطبخ الرز", "اطبخ الدجاج"],
      animation: "fire",
      ingredients: [
        {
          ingredientText: "تمن",
          amountText: "كيلو",
          productId: p1,
          packageQuantity: 1,
        },
        {
          ingredientText: "دجاج",
          amountText: "كيلو",
          productId: p2,
          packageQuantity: 1,
        },
        {
          ingredientText: "ملح",
          amountText: "رشة",
          productId: null,
          packageQuantity: 1,
        },
      ],
    };
    const made = await check(
      baseUrl,
      a.actor,
      "POST",
      "/api/recipes",
      recipe,
      201,
    );
    assert.equal(made.status, "pending");
    const rid = made.id;
    await check(baseUrl, anon, "GET", `/api/recipes/${rid}`, undefined, 404);
    await check(
      baseUrl,
      superAdmin.actor,
      "PATCH",
      `/api/admin/budget-recipes/recipes/${rid}`,
      { status: "published" },
      204,
    );
    const publicRecipe = await check(
      baseUrl,
      anon,
      "GET",
      `/api/recipes/${rid}`,
    );
    assert.equal(publicRecipe.quote.estimatedSubtotal, 8000);
    assert.equal(publicRecipe.quote.missing.length, 1);
    const riceSearch = await check(
      baseUrl,
      a.actor,
      "GET",
      "/api/recipes/products/search?q=" + encodeURIComponent("كيلو تمن"),
    );
    assert.ok(riceSearch.products.some((x) => x.productId === p1));
    assert.ok(!riceSearch.products.some((x) => x.productId === cherry));
    const no = await check(
      baseUrl,
      a.actor,
      "POST",
      `/api/recipes/${rid}/prepare`,
      { excludedIngredientIds: [] },
    );
    assert.equal(no.selectionId, null);
    await q("UPDATE product SET is_available=FALSE WHERE id=$1", [p2]);
    const unavailable = await check(
      baseUrl,
      a.actor,
      "POST",
      `/api/recipes/${rid}/prepare`,
      { excludedIngredientIds: [] },
    );
    assert.equal(unavailable.missing.length, 2);
    await q("UPDATE product SET is_available=TRUE WHERE id=$1", [p2]);
    const selection = await check(
      baseUrl,
      a.actor,
      "POST",
      `/api/recipes/${rid}/prepare`,
      { excludedIngredientIds: [], acceptMissing: true },
    );
    assert.ok(selection.selectionId);
    assert.equal(
      (await check(baseUrl, a.actor, "GET", "/api/budget/me")).budget.reserved,
      0,
      "adding ingredients is not an order",
    );
    const orderDto = {
      addressId: address,
      storeOrders: [
        { merchantId: m1, items: [{ productId: p1, quantity: 1 }] },
        { merchantId: m2, items: [{ productId: p2, quantity: 1 }] },
      ],
      recipeSelectionIds: [selection.selectionId],
    };
    const preview = await check(
      baseUrl,
      a.actor,
      "POST",
      "/api/orders/preview",
      orderDto,
    );
    const created = await check(
      baseUrl,
      a.actor,
      "POST",
      "/api/orders",
      orderDto,
      201,
    );
    const total = Number(created.totals.totalAmount);
    assert.equal(total, Number(preview.totals.totalAmount));
    const childIds = created.children.map((x) => Number(x.id));
    assert.equal(childIds.length, 2);
    const reserved = await check(baseUrl, a.actor, "GET", "/api/budget/me");
    assert.equal(reserved.budget.reserved, total);
    assert.equal(reserved.budget.spent, 5000);
    assert.equal(
      reserved.budget.lines.find((x) => x.key === "food").reserved,
      total,
    );
    const links = (
      await q(
        "SELECT order_id FROM cooking_recipe_selection_order WHERE selection_id=$1",
        [selection.selectionId],
      )
    ).rows;
    assert.equal(links.length, 2);
    assert.equal((await feature.recipeDetails(rid)).completedCount, 0);
    await q(
      "UPDATE customer_order SET status='completed' WHERE id=ANY($1::bigint[])",
      [childIds],
    );
    const complete = await check(baseUrl, a.actor, "GET", "/api/budget/me");
    assert.equal(complete.budget.spent, 5000 + total);
    assert.equal(complete.budget.reserved, 0);
    assert.equal((await feature.recipeDetails(rid)).completedCount, 1);
    const cancelledId = childIds[1];
    await q(
      "UPDATE customer_order SET status='cancelled_by_customer' WHERE id=$1",
      [cancelledId],
    );
    assert.equal(
      (await feature.recipeDetails(rid)).completedCount,
      0,
      "incomplete recipe not counted",
    );
    const cancelled = await check(baseUrl, a.actor, "GET", "/api/budget/me");
    assert.equal(
      cancelled.budget.spent,
      5000 + Number(created.children[0].total_amount),
    );
    assert.equal(cancelled.budget.reserved, 0);
    await check(
      baseUrl,
      a.actor,
      "PUT",
      `/api/recipes/${rid}/review`,
      { rating: 5, comment: "جيدة" },
      204,
    );
    await check(
      baseUrl,
      a.actor,
      "PUT",
      `/api/recipes/${rid}/reaction`,
      { liked: true, saved: true },
      204,
    );
    assert.equal(
      (await check(baseUrl, a.actor, "GET", `/api/recipes/${rid}/me`)).rating,
      5,
    );
    assert.equal(
      (await check(baseUrl, a.actor, "GET", "/api/recipes/saved")).recipes[0]
        .id,
      rid,
    );
    const result = await check(
      baseUrl,
      a.actor,
      "GET",
      "/api/budget/recommendations",
    );
    assert.ok(Number.isFinite(result.remaining));
    await check(
      baseUrl,
      a.actor,
      "PATCH",
      "/api/budget/recommendations",
      { month: currentMonth, enabled: false },
      204,
    );
    await check(
      baseUrl,
      superAdmin.actor,
      "PATCH",
      `/api/admin/budget-recipes/budgets/${a.id}/recommendations`,
      { month: currentMonth, enabled: true },
      204,
    );
    assert.deepEqual(
      (await check(baseUrl, a.actor, "GET", "/api/budget/recommendations"))
        .recipes,
      [],
      "admin cannot override customer opt-out",
    );
    await check(
      baseUrl,
      a.actor,
      "PATCH",
      "/api/budget/recommendations",
      { month: currentMonth, enabled: true },
      204,
    );
    // A real prepaid checkout through the existing payment service. Only the bank
    // is simulated; receipt, order creation and recipe attribution use the DB.
    const paidSelection = await check(
      baseUrl,
      a.actor,
      "POST",
      `/api/recipes/${rid}/prepare`,
      { acceptMissing: true },
    );
    let remoteStatus = "UNPAID",
      remoteAmount;
    const fib = {
      enabled: true,
      environment: "stage",
      async createPayment({ amountIqd }) {
        remoteAmount = amountIqd;
        return {
          paymentId: "budget-fake-" + randomUUID(),
          readableCode: "XXXX",
          qrCode: "data:image/png;base64,AA",
          validUntil: new Date(Date.now() + 900000),
        };
      },
      async getStatus(paymentId) {
        return {
          paymentId,
          status: remoteStatus,
          amountIqd: remoteAmount,
          currency: "IQD",
          paidAt: new Date(),
        };
      },
      async refund() {
        remoteStatus = "REFUND_REQUESTED";
      },
    };
    const svc = createPaymentsService({
      repo: paymentRepo,
      fib,
      orders: {
        previewOrder: orderService.previewOrder,
        createPrepaidOrderGroup: orderService.createPrepaidOrderGroup,
      },
      notify: async () => {},
      log: { warn() {}, error() {} },
    });
    const electronic = await svc.startCheckout(a.id, {
      method: "fib",
      idempotencyKey: "budgetrecipeprepaid01",
      order: { ...orderDto, recipeSelectionIds: [paidSelection.selectionId] },
      callbackBaseUrl: "https://api.test",
    });
    const pc = await paymentRepo.getByPublicId(electronic.id);
    remoteStatus = "PAID";
    await svc.syncCheckout(pc.id);
    const done = await paymentRepo.getById(pc.id);
    assert.equal(done.status, "order_created");
    assert.equal(Number(done.amount_iqd), electronic.amount);
    const linked = (
      await q(
        "SELECT order_id FROM cooking_recipe_selection_order WHERE selection_id=$1",
        [paidSelection.selectionId],
      )
    ).rows;
    assert.equal(linked.length, 2);
    const withPaid = await check(baseUrl, a.actor, "GET", "/api/budget/me");
    assert.equal(withPaid.budget.reserved, electronic.amount);
    await q(
      "UPDATE customer_order SET status='cancelled_by_customer' WHERE order_group_id=$1",
      [done.order_group_id],
    );
    await q("UPDATE payment_checkout SET status='refund_pending' WHERE id=$1", [
      pc.id,
    ]);
    assert.equal(
      (await check(baseUrl, a.actor, "GET", "/api/budget/me")).budget.reserved,
      electronic.amount,
      "refund pending retains funds",
    );
    await q(
      "UPDATE payment_checkout SET status='refunded',refunded_at=NOW() WHERE id=$1",
      [pc.id],
    );
    assert.equal(
      (await check(baseUrl, a.actor, "GET", "/api/budget/me")).budget.reserved,
      0,
      "provider-confirmed refund releases funds",
    );
    await check(
      baseUrl,
      a.actor,
      "DELETE",
      `/api/budget/expenses/${ex1.id}`,
      undefined,
      204,
    );
  } finally {
    await __ordersRepoTestables.drainOrderSideEffectsForTests();
    await stopLocalServer(server);
    await pool.end();
  }
});
