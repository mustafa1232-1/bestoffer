import crypto from "node:crypto";
import { pool, q } from "../../config/db.js";
import { AppError } from "../../shared/utils/errors.js";
import {
  loadProductVariantCatalogTx,
  resolveVariantSelectionForItem,
} from "../orders/orders.repo.js";
import {
  budgetSummary,
  categorizeOrder,
  orderBudgetKind,
  quoteRecipe,
  round,
  DISCLOSURE,
  isOrderable,
  ingredientSearchTerms,
  pickRecipeVariant,
} from "./logic.js";

const fail = (message, status = 400) => {
  throw new AppError(message, { status });
};
async function tx(run, readOnly = false) {
  const c = await pool.connect();
  try {
    await c.query(
      readOnly ? "BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY" : "BEGIN",
    );
    const out = await run(c);
    await c.query("COMMIT");
    return out;
  } catch (e) {
    await c.query("ROLLBACK").catch(() => {});
    throw e;
  } finally {
    c.release();
  }
}
export async function saveBudget(userId, month, plan) {
  await q(
    `INSERT INTO customer_budget(customer_user_id,month_start,monthly_income_iqd,savings_goal_iqd,allocations,disclosure_version)
 VALUES($1,$2,$3,$4,$5::jsonb,$6) ON CONFLICT(customer_user_id,month_start) DO UPDATE SET monthly_income_iqd=EXCLUDED.monthly_income_iqd,
 savings_goal_iqd=EXCLUDED.savings_goal_iqd,allocations=EXCLUDED.allocations,disclosure_version=EXCLUDED.disclosure_version,
 disclosure_seen_at=CASE WHEN customer_budget.disclosure_version=EXCLUDED.disclosure_version THEN customer_budget.disclosure_seen_at ELSE NOW() END,updated_at=NOW()`,
    [
      userId,
      month,
      plan.income,
      plan.savings,
      JSON.stringify(plan.allocations),
      DISCLOSURE,
    ],
  );
  return getBudget(userId, month);
}
export async function addExpense(userId, input) {
  const start = input.expenseDate.slice(0, 7) + "-01";
  const r = await q(
    `INSERT INTO customer_budget_expense(customer_user_id,month_start,category,amount_iqd,description,expense_date,client_key)
 SELECT $1,$2,$3,$4,$5,$6,$7 WHERE EXISTS(SELECT 1 FROM customer_budget WHERE customer_user_id=$1 AND month_start=$2)
 ON CONFLICT(customer_user_id,client_key) DO NOTHING RETURNING id`,
    [
      userId,
      start,
      input.category,
      input.amount,
      input.description,
      input.expenseDate,
      input.clientKey,
    ],
  );
  if (r.rows.length) return { id: Number(r.rows[0].id) };
  const prior = (
    await q(
      `SELECT id,category,amount_iqd,description,to_char(expense_date,'YYYY-MM-DD') AS date FROM customer_budget_expense WHERE customer_user_id=$1 AND client_key=$2`,
      [userId, input.clientKey],
    )
  ).rows[0];
  if (!prior) fail("BUDGET_NOT_CREATED", 409);
  if (
    prior.category !== input.category ||
    Number(prior.amount_iqd) !== input.amount ||
    prior.description !== input.description ||
    prior.date !== input.expenseDate
  )
    fail("BUDGET_EXPENSE_KEY_CONFLICT", 409);
  return { id: Number(prior.id) };
}
export async function deleteExpense(userId, expenseId) {
  const r = await q(
    "DELETE FROM customer_budget_expense WHERE customer_user_id=$1 AND id=$2 RETURNING id",
    [userId, expenseId],
  );
  if (!r.rows.length) fail("EXPENSE_NOT_FOUND", 404);
}
export async function deleteBudget(userId, month) {
  await q(
    "DELETE FROM customer_budget WHERE customer_user_id=$1 AND month_start=$2",
    [userId, month],
  );
}

// Child totals are the authoritative customer charges with allocated group delivery
// and coupon discounts already included. Do not add order_group total again.
export const ORDER_BUDGET_SQL = `
SELECT o.id,o.status::text AS status,o.total_amount,o.created_at,m.type::text AS merchant_type,m.activity_type,
 g.payment_checkout_id,pc.status AS payment_checkout_status,COALESCE(rr.recipe_ratio,0) AS recipe_ratio,
 o.order_group_id
FROM customer_order o
LEFT JOIN merchant m ON m.id=o.merchant_id
LEFT JOIN order_group g ON g.id=o.order_group_id
LEFT JOIN payment_checkout pc ON pc.id=g.payment_checkout_id
LEFT JOIN LATERAL (
 SELECT CASE WHEN SUM(oi.line_total)>0 THEN
 SUM(oi.line_total*LEAST(oi.quantity,COALESCE(s.qty,0))/NULLIF(oi.quantity,0))/SUM(oi.line_total) ELSE 0 END AS recipe_ratio
 FROM (SELECT product_id,SUM(quantity) AS quantity,SUM(line_total) AS line_total FROM order_item WHERE order_id=o.id GROUP BY product_id) oi
 LEFT JOIN LATERAL (
  SELECT SUM((line->>'quantity')::numeric) AS qty
  FROM cooking_recipe_selection_order so JOIN cooking_recipe_selection rs ON rs.id=so.selection_id
  CROSS JOIN LATERAL jsonb_array_elements(rs.lines) line
  WHERE so.order_id=o.id AND (line->>'productId')::bigint=oi.product_id AND (line->>'merchantId')::bigint=o.merchant_id
 ) s ON TRUE
) rr ON TRUE
WHERE o.customer_user_id=$1 AND o.created_at>=($2::date::timestamp AT TIME ZONE 'Asia/Baghdad')
 AND o.created_at<(($2::date+interval '1 month') AT TIME ZONE 'Asia/Baghdad')
ORDER BY o.created_at DESC,o.id DESC`;
export async function loadBudgetWith(client, userId, month) {
  const plan = (
    await client.query(
      `SELECT monthly_income_iqd,savings_goal_iqd,allocations,recommendations_enabled,recommendations_admin_enabled,
 to_char(month_start,'YYYY-MM') AS month,updated_at FROM customer_budget WHERE customer_user_id=$1 AND month_start=$2`,
      [userId, month],
    )
  ).rows[0];
  if (!plan) return { budget: null, month: month.slice(0, 7) };
  const manual = (
    await client.query(
      `SELECT id,category,amount_iqd,description,to_char(expense_date,'YYYY-MM-DD') AS expense_date
 FROM customer_budget_expense WHERE customer_user_id=$1 AND month_start=$2 ORDER BY expense_date DESC,id DESC`,
      [userId, month],
    )
  ).rows;
  const orders = (await client.query(ORDER_BUDGET_SQL, [userId, month])).rows;
  const rides = (
    await client.query(
      `SELECT id,status,created_at,
 CASE WHEN coupon_settlement_state='settled' THEN COALESCE(fare_after_discount_iqd,agreed_fare_iqd,proposed_fare_iqd)
      ELSE COALESCE(agreed_fare_iqd,proposed_fare_iqd) END AS amount
 FROM taxi_ride_request WHERE customer_user_id=$1 AND created_at>=($2::date::timestamp AT TIME ZONE 'Asia/Baghdad')
 AND created_at<(($2::date+interval '1 month') AT TIME ZONE 'Asia/Baghdad')
 AND status IN('captain_assigned','captain_arriving','ride_started','completed')`,
      [userId, month],
    )
  ).rows;
  const entries = manual.map((r) => ({
    id: Number(r.id),
    source: "manual",
    category: r.category,
    amountIqd: Number(r.amount_iqd),
    description: r.description,
    date: r.expense_date,
    kind: "spent",
  }));
  for (const r of orders) {
    const kind = orderBudgetKind(r);
    if (!kind) continue;
    for (const e of categorizeOrder(r, Math.max(0, Number(r.total_amount))))
      entries.push({
        ...e,
        id: Number(r.id),
        source: "order",
        kind,
        date: r.created_at,
        description: `طلب #${r.id}`,
      });
  }
  for (const r of rides)
    entries.push({
      id: Number(r.id),
      source: "taxi",
      category: "transport",
      amountIqd: Number(r.amount),
      kind: r.status === "completed" ? "spent" : "reserved",
      date: r.created_at,
      description: `رحلة #${r.id}`,
    });
  // Electronic paid checkout with no order yet (incl refund pending) remains
  // committed. Also keep any captured excess over the surviving child totals
  // reserved until the provider confirms the full refund or reconciliation.
  const pendingPayments = (
    await client.query(
      `SELECT pc.id,pc.amount_iqd,pc.created_at,
 COALESCE((SELECT SUM(o.total_amount) FROM customer_order o JOIN order_group g ON g.id=o.order_group_id
 WHERE g.payment_checkout_id=pc.id AND o.customer_user_id=$1),0) AS child_total
 FROM payment_checkout pc WHERE pc.customer_user_id=$1
 AND pc.created_at>=($2::date::timestamp AT TIME ZONE 'Asia/Baghdad')
 AND pc.created_at<(($2::date+interval '1 month') AT TIME ZONE 'Asia/Baghdad')
 AND pc.status IN ('paid','creating_order','order_created','refund_pending','needs_review')
 AND (pc.paid_at IS NOT NULL OR upper(COALESCE(pc.provider_status,''))='PAID')`,
      [userId, month],
    )
  ).rows;
  for (const r of pendingPayments) {
    const amount = round(
      Math.max(0, Number(r.amount_iqd) - Number(r.child_total)),
    );
    if (amount > 0)
      entries.push({
        id: Number(r.id),
        source: "payment",
        category: "shopping",
        amountIqd: amount,
        kind: "reserved",
        date: r.created_at,
        description: "دفع إلكتروني قيد التسوية",
      });
  }
  entries.sort((a, b) => new Date(b.date) - new Date(a.date));
  return {
    budget: {
      month: plan.month,
      ...budgetSummary(plan, entries),
      allocations: plan.allocations,
      recommendationsEnabled: plan.recommendations_enabled,
      recommendationsAdminEnabled: plan.recommendations_admin_enabled,
    },
    entries,
  };
}
export async function setRecommendations(
  userId,
  month,
  enabled,
  admin = false,
) {
  const column = admin
    ? "recommendations_admin_enabled"
    : "recommendations_enabled";
  const r = await q(
    `UPDATE customer_budget SET ${column}=$3,updated_at=NOW() WHERE customer_user_id=$1 AND month_start=$2 RETURNING customer_user_id`,
    [userId, month, enabled],
  );
  if (!r.rows.length) fail("BUDGET_NOT_CREATED", 404);
}
export function getBudget(userId, month) {
  return tx((c) => loadBudgetWith(c, userId, month), true);
}
export async function adminBudgets(month, limit, offset) {
  const r = await q(
    `SELECT b.customer_user_id,u.full_name,to_char(b.month_start,'YYYY-MM') AS month,b.updated_at
 FROM customer_budget b JOIN app_user u ON u.id=b.customer_user_id
 WHERE b.month_start=$1 ORDER BY b.updated_at DESC,b.customer_user_id DESC LIMIT $2 OFFSET $3`,
    [month, limit, offset],
  );
  return r.rows.map((x) => ({
    customerUserId: Number(x.customer_user_id),
    name: x.full_name,
    month: x.month,
    updatedAt: x.updated_at,
  }));
}
const PRODUCT_COLUMNS = `p.id,p.merchant_id,p.name,p.price,p.discounted_price,p.image_url,p.free_delivery,p.is_available,p.deleted_at,p.requires_review,p.requires_prescription,
 m.name AS merchant_name,m.is_approved,m.is_open,m.is_disabled,m.type::text AS merchant_type,m.activity_type,
 COALESCE(s.inventory_enabled,FALSE) AS inventory_enabled,si.quantity AS stock_quantity,si.manual_disabled,si.auto_disabled,si.stock_status,
 (EXISTS(SELECT 1 FROM product_variant pv WHERE pv.product_id=p.id) OR EXISTS(SELECT 1 FROM product_variant_group vg WHERE vg.product_id=p.id AND vg.required)) AS has_variants`;
const PRODUCT_FROM = `FROM product p JOIN merchant m ON m.id=p.merchant_id LEFT JOIN inventory_settings s ON s.merchant_id=p.merchant_id
 LEFT JOIN store_inventory_item si ON si.product_id=p.id AND si.merchant_id=p.merchant_id`;
const normalizedSearchText = (column) =>
  `trim(regexp_replace(regexp_replace(lower(translate(COALESCE(${column},''),'أإآى','اااي')),
    '[ً-ٰٟـ]', '', 'g'), '[^[:alnum:]]+', ' ', 'g'))`;
async function productsByIds(ids, client = { query: q }) {
  if (!ids.length) return new Map();
  const r = await client.query(
    `SELECT ${PRODUCT_COLUMNS} ${PRODUCT_FROM} WHERE p.id=ANY($1::bigint[])`,
    [ids],
  );
  return new Map(r.rows.map((p) => [Number(p.id), p]));
}
export async function productSearch(
  term,
  { restaurant = false, maxPrice = null } = {},
) {
  const terms = ingredientSearchTerms(term);
  if (term.trim() && !terms.length) return [];
  const r = await q(
    `SELECT ${PRODUCT_COLUMNS} ${PRODUCT_FROM}
 CROSS JOIN LATERAL (
   SELECT ${normalizedSearchText("p.name")} AS name,
          ${normalizedSearchText("p.description")} AS description
 ) search_text
 CROSS JOIN LATERAL (
   SELECT CASE
     WHEN cardinality($1::text[])=0 THEN 0
     WHEN search_text.name=($1::text[])[1] THEN 0
     WHEN search_text.name=ANY($1::text[]) THEN 1
     WHEN starts_with(search_text.name, ($1::text[])[1]||' ') THEN 2
     WHEN EXISTS (SELECT 1 FROM unnest($1::text[]) AS term(value)
       WHERE starts_with(search_text.name,term.value||' ')) THEN 3
     WHEN strpos(' '||search_text.name||' ', ' '||($1::text[])[1]||' ')>0 THEN 4
     WHEN EXISTS (SELECT 1 FROM unnest($1::text[]) AS term(value)
       WHERE strpos(' '||search_text.name||' ', ' '||term.value||' ')>0) THEN 5
     WHEN EXISTS (SELECT 1 FROM unnest($1::text[]) AS term(value)
       WHERE strpos(term.value,' ')>0 AND NOT EXISTS (
         SELECT 1 FROM unnest(string_to_array(term.value,' ')) AS word(value)
         WHERE strpos(' '||search_text.name||' ', ' '||word.value||' ')=0
       )) THEN 6
     WHEN EXISTS (SELECT 1 FROM unnest($1::text[]) AS term(value)
       WHERE strpos(' '||search_text.description||' ', ' '||term.value||' ')>0) THEN 7
   END AS score
 ) relevance
 WHERE p.deleted_at IS NULL AND m.is_approved AND NOT m.is_disabled AND m.is_open AND p.is_available
 AND ($2::boolean IS FALSE OR m.type::text='restaurant')
 AND ($3::numeric IS NULL OR COALESCE(p.discounted_price,p.price)<=$3)
 AND relevance.score IS NOT NULL
 AND NOT COALESCE(p.requires_prescription,FALSE)
 AND NOT COALESCE(p.requires_review,FALSE)
 AND NOT EXISTS (SELECT 1 FROM product_variant pv WHERE pv.product_id=p.id)
 AND NOT EXISTS (SELECT 1 FROM product_variant_group vg WHERE vg.product_id=p.id AND vg.required)
 AND (NOT COALESCE(s.inventory_enabled,FALSE) OR si.quantity IS NULL OR (
   NOT COALESCE(si.manual_disabled,FALSE) AND NOT COALESCE(si.auto_disabled,FALSE)
   AND si.stock_status IS DISTINCT FROM 'manual_disabled' AND si.quantity >= 1
 ))
 ORDER BY relevance.score,COALESCE(p.discounted_price,p.price),p.id LIMIT 25`,
    [terms, restaurant, maxPrice],
  );
  return r.rows
    .filter((p) => isOrderable(p, 1))
    .slice(0, 25)
    .map((p) => ({
      productId: Number(p.id),
      merchantId: Number(p.merchant_id),
      name: p.name,
      merchantName: p.merchant_name,
      price: Number(p.price),
      discountedPrice:
        p.discounted_price == null ? null : Number(p.discounted_price),
      stockQuantity: p.stock_quantity == null ? null : Number(p.stock_quantity),
      imageUrl: p.image_url,
    }));
}
const recipeStats = `
 LEFT JOIN LATERAL (
 SELECT COUNT(*)::int AS review_count,COALESCE(AVG(rating),0)::numeric(3,2) AS rating FROM cooking_recipe_review v WHERE v.recipe_id=r.id
 ) v ON TRUE
 LEFT JOIN LATERAL (SELECT COUNT(*) FILTER(WHERE liked)::int AS like_count FROM cooking_recipe_reaction a WHERE a.recipe_id=r.id) a ON TRUE
 LEFT JOIN LATERAL (
 SELECT COUNT(DISTINCT purchase_key)::int AS completed_count FROM (
  SELECT COALESCE('g:'||MIN(o.order_group_id)::text,'o:'||MIN(o.id)::text) purchase_key
  FROM cooking_recipe_selection s JOIN cooking_recipe_selection_order so ON so.selection_id=s.id
  JOIN customer_order o ON o.id=so.order_id LEFT JOIN order_group g ON g.id=o.order_group_id LEFT JOIN payment_checkout pc ON pc.id=g.payment_checkout_id
  WHERE s.recipe_id=r.id AND s.consumed_at IS NOT NULL
  GROUP BY s.id HAVING BOOL_AND(o.status::text IN ('delivered','delivered_by_courier','received_by_customer','completed') AND COALESCE(pc.status,'')<>'refunded')
  AND NOT EXISTS (
    SELECT 1 FROM jsonb_array_elements(s.lines) required
    WHERE (SELECT COALESCE(SUM(oi.quantity),0)
      FROM cooking_recipe_selection_order so2 JOIN customer_order co ON co.id=so2.order_id
      JOIN order_item oi ON oi.order_id=co.id
      WHERE so2.selection_id=s.id AND co.merchant_id=(required->>'merchantId')::bigint AND oi.product_id=(required->>'productId')::bigint)
      < (required->>'quantity')::int
  )
 ) purchased
 ) purchased ON TRUE`;
const recipeFields = `r.*,u.full_name AS author_name,COALESCE(v.review_count,0) review_count,COALESCE(v.rating,0) rating,
 COALESCE(a.like_count,0) like_count,COALESCE(purchased.completed_count,0) completed_count`;
function mapRecipe(r) {
  return {
    id: Number(r.id),
    title: r.title,
    description: r.description,
    servings: Number(r.servings),
    minutes: Number(r.minutes),
    animation: r.animation,
    imageUrl: r.image_url,
    steps: r.steps,
    status: r.status,
    official: r.official,
    authorName: r.official ? "مسلكي" : r.author_name || "عضو مسلكي",
    rating: Number(r.rating || 0),
    reviewCount: Number(r.review_count || 0),
    likeCount: Number(r.like_count || 0),
    completedCount: Number(r.completed_count || 0),
    featuredDay: r.featured_day,
    featuredWeek: r.featured_week,
  };
}
export async function listRecipes({
  userId = null,
  admin = false,
  status = null,
  limit = 25,
  offset = 0,
  mode = "all",
} = {}) {
  const r = await q(
    `SELECT ${recipeFields} FROM cooking_recipe r LEFT JOIN app_user u ON u.id=r.author_user_id ${recipeStats}
 WHERE ($1::boolean AND ($2::text IS NULL OR r.status=$2) OR NOT $1::boolean AND r.status='published')
 AND ($3::text='all' OR ($3='mine' AND r.author_user_id=$4 AND r.status='published') OR ($3='week' AND r.featured_week=date_trunc('week',NOW() AT TIME ZONE 'Asia/Baghdad')::date)
 OR ($3='saved' AND EXISTS(SELECT 1 FROM cooking_recipe_reaction a WHERE a.recipe_id=r.id AND a.customer_user_id=$4 AND a.saved)))
 ORDER BY (r.featured_day=(NOW() AT TIME ZONE 'Asia/Baghdad')::date) DESC NULLS LAST,r.featured_week DESC NULLS LAST,r.created_at DESC,r.id DESC LIMIT $5 OFFSET $6`,
    [admin, status, mode, userId, limit, offset],
  );
  return r.rows.map(mapRecipe);
}
async function getIngredients(recipeId, client = { query: q }) {
  return (
    await client.query(
      "SELECT id,ingredient_text,amount_text,product_id,package_quantity FROM cooking_recipe_ingredient WHERE recipe_id=$1 ORDER BY sort_order",
      [recipeId],
    )
  ).rows;
}
// Picks the option a recipe adds for a product sold in options and prices it
// with checkout's own resolver, so the quote matches what checkout accepts.
async function variantResolver(products, client) {
  const ids = [...products.values()]
    .filter((p) => p.has_variants)
    .map((p) => Number(p.id));
  if (!ids.length) return null;
  const catalogs = await loadProductVariantCatalogTx(client, ids);
  return (p, quantity) => {
    const catalog = catalogs.get(Number(p.id));
    const pick = pickRecipeVariant(catalog, quantity);
    if (!pick) return null;
    try {
      const r = resolveVariantSelectionForItem(
        p,
        {
          quantity,
          selectedVariant: pick.variantId
            ? { variantId: pick.variantId }
            : { selections: pick.selections },
        },
        catalog,
      );
      return {
        variantId: r.variantId ?? null,
        selections: r.selectedVariantSnapshot?.selections || [],
        stockQuantity: r.selectedVariantSnapshot?.stockQuantity ?? null,
        priceOverride: r.priceOverride ?? null,
        optionPriceOverride: r.optionPriceOverride ?? null,
        discountedPriceOverride: r.discountedPriceOverride ?? null,
        priceDeltaTotal: Number(r.variantPriceDeltaTotal || 0),
      };
    } catch {
      return null;
    }
  };
}
async function quoteFor(
  recipeId,
  excluded = [],
  client = { query: q },
  { variants = false } = {},
) {
  const ingredients = await getIngredients(recipeId, client);
  const products = await productsByIds(
    [
      ...new Set(
        ingredients
          .filter((i) => i.product_id != null)
          .map((i) => Number(i.product_id)),
      ),
    ],
    client,
  );
  // Every app gets weighed items with a picked option. Builds that cannot put
  // an option into the cart (no variants flag) see it in the product name, and
  // checkout applies the option from the recipe selection they send.
  const resolveVariant = await variantResolver(products, client);
  return {
    ingredients,
    quote: quoteRecipe(ingredients, products, excluded, {
      resolveVariant,
      weightInName: !variants,
    }),
  };
}
export async function recipeDetails(
  recipeId,
  userId = null,
  admin = false,
  { variants = false } = {},
) {
  const r = (
    await q(
      `SELECT ${recipeFields} FROM cooking_recipe r LEFT JOIN app_user u ON u.id=r.author_user_id ${recipeStats}
 WHERE r.id=$1 AND (r.status='published' OR $2::boolean OR r.author_user_id=$3)`,
      [recipeId, admin, userId],
    )
  ).rows[0];
  if (!r) fail("RECIPE_NOT_FOUND", 404);
  const { ingredients, quote } = await quoteFor(recipeId, [], undefined, {
    variants,
  });
  const reaction = userId
    ? (
        await q(
          "SELECT liked,saved FROM cooking_recipe_reaction WHERE recipe_id=$1 AND customer_user_id=$2",
          [recipeId, userId],
        )
      ).rows[0]
    : null;
  const reviews = (
    await q(
      `SELECT v.rating,v.comment,v.updated_at,u.full_name AS name FROM cooking_recipe_review v JOIN app_user u ON u.id=v.customer_user_id WHERE v.recipe_id=$1 ORDER BY v.updated_at DESC LIMIT 30`,
      [recipeId],
    )
  ).rows;
  return {
    ...mapRecipe(r),
    ingredients: ingredients.map((i) => ({
      id: Number(i.id),
      ingredientText: i.ingredient_text,
      amountText: i.amount_text,
      productId: i.product_id == null ? null : Number(i.product_id),
      packageQuantity: Number(i.package_quantity),
    })),
    quote,
    reaction: reaction ?? { liked: false, saved: false },
    reviews,
  };
}
export async function createRecipe(userId, input, official = false) {
  return tx(async (c) => {
    const ids = [
      ...new Set(
        input.ingredients
          .filter((i) => i.productId != null)
          .map((i) => i.productId),
      ),
    ];
    const products = await productsByIds(ids, c);
    // Linked products must actually exist and belong to an approved merchant.
    // Availability is intentionally recalculated each time the recipe is opened.
    for (const pid of ids) {
      const p = products.get(pid);
      if (!p || p.deleted_at || !p.is_approved || p.is_disabled)
        fail("RECIPE_PRODUCT_INVALID", 409);
    }
    const r = (
      await c.query(
        `INSERT INTO cooking_recipe(author_user_id,title,description,servings,minutes,animation,image_url,steps,status,official)
    VALUES($1,$2,$3,$4,$5,$6,$7,$8::jsonb,$9,$10) RETURNING id`,
        [
          userId,
          input.title,
          input.description,
          input.servings,
          input.minutes,
          input.animation,
          input.imageUrl,
          JSON.stringify(input.steps),
          official ? "published" : "pending",
          official,
        ],
      )
    ).rows[0];
    for (const [i, x] of input.ingredients.entries())
      await c.query(
        `INSERT INTO cooking_recipe_ingredient(recipe_id,sort_order,ingredient_text,amount_text,product_id,package_quantity) VALUES($1,$2,$3,$4,$5,$6)`,
        [
          r.id,
          i,
          x.ingredientText,
          x.amountText,
          x.productId,
          x.packageQuantity,
        ],
      );
    return { id: Number(r.id), status: official ? "published" : "pending" };
  });
}
export async function moderateRecipe(recipeId, userId, input) {
  const r = await q(
    `UPDATE cooking_recipe SET status=$2,featured_day=$3,featured_week=$4,moderated_by=$5,moderated_at=NOW(),
 moderation_note=$6,updated_at=NOW() WHERE id=$1 RETURNING id`,
    [
      recipeId,
      input.status,
      input.featuredDay,
      input.featuredWeek,
      userId,
      input.note,
    ],
  );
  if (!r.rows.length) fail("RECIPE_NOT_FOUND", 404);
}
async function checkPublished(recipeId) {
  if (
    !(
      await q(
        "SELECT id FROM cooking_recipe WHERE id=$1 AND status='published'",
        [recipeId],
      )
    ).rows.length
  )
    fail("RECIPE_NOT_FOUND", 404);
}
export async function reaction(recipeId, userId, liked, saved) {
  await checkPublished(recipeId);
  await q(
    `INSERT INTO cooking_recipe_reaction(recipe_id,customer_user_id,liked,saved) VALUES($1,$2,$3,$4)
 ON CONFLICT(recipe_id,customer_user_id) DO UPDATE SET liked=EXCLUDED.liked,saved=EXCLUDED.saved`,
    [recipeId, userId, liked, saved],
  );
}
export async function review(recipeId, userId, rating, comment) {
  await checkPublished(recipeId);
  await q(
    `INSERT INTO cooking_recipe_review(recipe_id,customer_user_id,rating,comment) VALUES($1,$2,$3,$4)
 ON CONFLICT(recipe_id,customer_user_id) DO UPDATE SET rating=EXCLUDED.rating,comment=EXCLUDED.comment,updated_at=NOW()`,
    [recipeId, userId, rating, comment],
  );
}
export async function prepareRecipe(
  recipeId,
  userId,
  excludedIds,
  acceptMissing,
  { variants = false } = {},
) {
  return tx(async (c) => {
    if (
      !(
        await c.query(
          "SELECT id FROM cooking_recipe WHERE id=$1 AND status='published'",
          [recipeId],
        )
      ).rows.length
    )
      fail("RECIPE_NOT_FOUND", 404);
    const { ingredients, quote } = await quoteFor(recipeId, excludedIds, c, {
      variants,
    });
    const known = new Set(ingredients.map((i) => Number(i.id)));
    if (excludedIds.some((i) => !known.has(i)))
      fail("RECIPE_INGREDIENT_INVALID");
    if ((quote.missing.length && !acceptMissing) || !quote.lines.length)
      return { ...quote, selectionId: null };
    if (new Set(quote.lines.map((l) => l.merchantId)).size > 6)
      fail("MAX_STORES_PER_ORDER_EXCEEDED", 409);
    const selectionId = crypto.randomUUID();
    const snapshot = quote.lines.map(
      ({ productId, merchantId, quantity, variantId }) => ({
        productId,
        merchantId,
        quantity,
        ...(variantId == null ? {} : { variantId }),
      }),
    );
    await c.query(
      "INSERT INTO cooking_recipe_selection(id,recipe_id,customer_user_id,lines,expires_at) VALUES($1,$2,$3,$4::jsonb,NOW()+interval '7 days')",
      [selectionId, recipeId, userId, JSON.stringify(snapshot)],
    );
    return { ...quote, selectionId };
  });
}
export async function budgetRecommendations(userId, month) {
  const result = await getBudget(userId, month);
  if (
    !result.budget ||
    !result.budget.recommendationsEnabled ||
    !result.budget.recommendationsAdminEnabled
  )
    return { recipes: [], restaurantOffers: [] };
  const food = result.budget.lines.find((x) => x.key === "food");
  const remaining = Math.max(
    0,
    Math.min(food.remaining, result.budget.remaining),
  );
  if (remaining <= 0) return { recipes: [], restaurantOffers: [], remaining };
  const listed = await listRecipes({ limit: 20 });
  const recipes = [];
  for (const r of listed) {
    const { quote } = await quoteFor(r.id);
    if (
      quote.complete &&
      quote.lines.length &&
      quote.estimatedSubtotal <= remaining
    )
      recipes.push({ ...r, estimatedSubtotal: quote.estimatedSubtotal });
    if (recipes.length === 5) break;
  }
  const restaurantOffers = (
    await productSearch("", { restaurant: true, maxPrice: remaining })
  ).slice(0, 5);
  return { recipes, restaurantOffers, remaining };
}
