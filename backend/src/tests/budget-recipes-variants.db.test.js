import assert from "node:assert/strict";
import test from "node:test";
import { randomInt, randomUUID } from "node:crypto";
import { app } from "../app.js";
import { pool, q } from "../config/db.js";
import { createUser } from "../modules/auth/auth.repo.js";
import { hashPin } from "../shared/utils/hash.js";
import * as feature from "../modules/budget-recipes/repo.js";
import { __ordersRepoTestables } from "../modules/orders/orders.repo.js";
import {
  startLocalServer,
  stopLocalServer,
  createActor,
  request,
} from "../scripts/e2eTestUtils.js";

async function seedCustomer(baseUrl) {
  const tag = randomUUID().slice(0, 8);
  const user = await createUser({
    fullName: "Synthetic variant recipe " + tag,
    username: "recipevar_" + tag,
    phone: "077" + String(randomInt(0, 10000000)).padStart(7, "0"),
    pinHash: await hashPin("1234"),
    block: "A1",
    buildingNumber: "1",
    apartment: "1",
    role: "user",
    analyticsConsentGranted: true,
    analyticsConsentVersion: "test",
    analyticsConsentGrantedAt: new Date().toISOString(),
  });
  const actor = createActor("user", tag);
  actor.appFlavor = "user";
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
  assert.equal(r.status, status, `${method} ${path}: ${JSON.stringify(r.data)}`);
  return r.data;
}

test("recipe adds a weighed product as its first option, priced and accepted like checkout", async () => {
  const { server, baseUrl } = await startLocalServer(app);
  try {
    const customer = await seedCustomer(baseUrl);
    const anon = createActor("user", "anon-variant");
    anon.appFlavor = "user";
    const merchant = Number(
      (
        await q(
          "INSERT INTO merchant(name,type,is_open,is_disabled,is_approved,activity_type) VALUES($1,'market',TRUE,FALSE,TRUE,'supermarket') RETURNING id",
          ["علوة وصفات " + randomUUID().slice(0, 6)],
        )
      ).rows[0].id,
    );
    const product = async (name, price) =>
      Number(
        (
          await q(
            "INSERT INTO product(merchant_id,name,price,is_available) VALUES($1,$2,$3,TRUE) RETURNING id",
            [merchant, name, price],
          )
        ).rows[0].id,
      );
    const onion = await product("بصل اختبار", 1750);
    const salt = await product("ملح اختبار", 500);
    const group = Number(
      (
        await q(
          "INSERT INTO product_variant_group(product_id,group_code,label_ar,required,sort_order) VALUES($1,'size','المقاس',TRUE,0) RETURNING id",
          [onion],
        )
      ).rows[0].id,
    );
    await q(
      `INSERT INTO product_variant_option(group_id,option_code,label_ar,sort_order,is_available)
       VALUES($1,'نص_كيلو','نص كيلو',0,TRUE),($1,'كيلو','كيلو',1,TRUE)`,
      [group],
    );
    const variant = async (code, price, stock, sort, available = true) =>
      Number(
        (
          await q(
            `INSERT INTO product_variant(product_id,signature,selections_json,price_override,stock_quantity,is_available,sort_order)
             VALUES($1,$2,$3::jsonb,$4,$5,$6,$7) RETURNING id`,
            [
              onion,
              "size:" + code,
              JSON.stringify([{ groupCode: "size", optionCode: code }]),
              price,
              stock,
              available,
              sort,
            ],
          )
        ).rows[0].id,
      );
    const half = await variant("نص_كيلو", 1000, 0, 0); // preferred, but sold out for now
    const kilo = await variant("كيلو", 1500, 20, 1);
    const recipe = await feature.createRecipe(
      customer.id,
      {
        title: "مرقة بصل اختبار " + randomUUID().slice(0, 6),
        description: "اختبار محلي",
        servings: 2,
        minutes: 20,
        steps: ["اطبخ"],
        animation: "none",
        imageUrl: null,
        ingredients: [
          { ingredientText: "بصل", amountText: "كيلوين", productId: onion, packageQuantity: 2 },
          { ingredientText: "ملح", amountText: "رشة", productId: salt, packageQuantity: 1 },
        ],
      },
      true,
    );
    const rid = Number(recipe.id);

    // Older apps (no flag) keep today's behaviour: the weighed item is missing.
    const old = await check(baseUrl, anon, "GET", `/api/recipes/${rid}`);
    assert.deepEqual(
      old.quote.missing.map((m) => m.reason),
      ["NOT_ORDERABLE"],
    );
    assert.equal(old.quote.lines.length, 1);

    const fresh = await check(baseUrl, anon, "GET", `/api/recipes/${rid}?variants=1`);
    assert.equal(fresh.quote.complete, true);
    const line = fresh.quote.lines.find((l) => l.productId === onion);
    assert.equal(line.variantId, kilo, "sold-out half kilo falls back to kilo");
    assert.notEqual(line.variantId, half);
    assert.equal(line.variantLabel, "كيلو");
    assert.equal(line.estimatedLineTotal, 3000);
    assert.equal(line.product.price, 1500);
    assert.equal(line.product.stockQuantity, 20);
    assert.equal(fresh.quote.estimatedSubtotal, 3500);

    const prepared = await check(
      baseUrl,
      customer.actor,
      "POST",
      `/api/recipes/${rid}/prepare`,
      { excludedIngredientIds: [], variants: true },
    );
    assert.ok(prepared.selectionId);
    const stored = (
      await q("SELECT lines FROM cooking_recipe_selection WHERE id=$1", [
        prepared.selectionId,
      ])
    ).rows[0].lines;
    assert.equal(stored.find((l) => l.productId === onion).variantId, kilo);

    // The cart line the app builds from the quote is accepted by checkout at
    // the same price.
    const address = Number(
      (
        await q(
          "INSERT INTO customer_address(customer_user_id,label,block,building_number,apartment,is_default) VALUES($1,'بيت','A1','1','1',TRUE) RETURNING id",
          [customer.id],
        )
      ).rows[0].id,
    );
    const preparedLine = prepared.lines.find((l) => l.productId === onion);
    const preview = await check(baseUrl, customer.actor, "POST", "/api/orders/preview", {
      addressId: address,
      storeOrders: [
        {
          merchantId: merchant,
          items: prepared.lines.map((l) => ({
            productId: l.productId,
            quantity: l.quantity,
            ...(l.variantId == null
              ? {}
              : {
                  selectedVariant: {
                    variantId: l.variantId,
                    selections: l.variantSelections,
                  },
                }),
          })),
        },
      ],
      recipeSelectionIds: [prepared.selectionId],
    });
    assert.ok(preparedLine.variantSelections.length === 1);
    const subtotal = Number(
      preview.totals.grossSubtotal,
    );
    assert.equal(subtotal, prepared.estimatedSubtotal, JSON.stringify(preview.totals));

    // Once half a kilo is back in stock the recipe takes half a kilo again.
    await q("UPDATE product_variant SET stock_quantity=30 WHERE id=$1", [half]);
    const halfQuote = await check(baseUrl, anon, "GET", `/api/recipes/${rid}?variants=1`);
    const halfLine = halfQuote.quote.lines.find((l) => l.productId === onion);
    assert.equal(halfLine.variantId, half);
    assert.equal(halfLine.variantLabel, "نص كيلو");
    assert.equal(halfLine.estimatedLineTotal, 2000);
  } finally {
    await __ordersRepoTestables.drainOrderSideEffectsForTests();
    await stopLocalServer(server);
    await pool.end();
  }
});
