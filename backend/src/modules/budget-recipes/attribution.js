import { q } from "../../config/db.js";
import {
  fillRecipeVariants,
  normalizeSelectionIds,
  selectMatchingOrders,
} from "./logic.js";

// Applies the option (نص كيلو, كيلو) each of the customer's live recipe
// selections picked to order lines that carry none; see fillRecipeVariants.
// Any failure returns the order unchanged, so checkout behaves as before.
export async function applyRecipeSelectionVariants(userId, dto) {
  const selectionIds = normalizeSelectionIds(dto?.recipeSelectionIds);
  if (!selectionIds.length) return dto;
  try {
    const rows = (
      await q(
        `SELECT s.lines FROM cooking_recipe_selection s JOIN cooking_recipe r ON r.id=s.recipe_id
   WHERE s.id=ANY($1::uuid[]) AND s.customer_user_id=$2 AND s.consumed_at IS NULL
   AND s.expires_at>NOW() AND r.status='published' ORDER BY s.created_at,s.id`,
        [selectionIds, userId],
      )
    ).rows;
    const variantByLine = new Map();
    for (const { lines } of rows)
      for (const line of Array.isArray(lines) ? lines : []) {
        const variantId = Number(line?.variantId);
        if (!Number.isInteger(variantId) || variantId < 1) continue;
        const key = `${Number(line.merchantId)}:${Number(line.productId)}`;
        if (!variantByLine.has(key)) variantByLine.set(key, variantId);
      }
    return fillRecipeVariants(dto, variantByLine);
  } catch {
    console.warn("[recipe] option lookup skipped; order unchanged");
    return dto;
  }
}

// Optional attribution only: keep all checkout money/stock/payment rules intact.
// The savepoint makes an unavailable analytics table or invalid/expired
// selection unable to abort a normal order. No failure or selection modifies prices.
export async function linkRecipeSelectionsTx(client, userId, orderIds, rawIds) {
  const selectionIds = normalizeSelectionIds(rawIds);
  if (!selectionIds.length || !orderIds.length) return;
  await client.query("SAVEPOINT recipe_attribution");
  try {
    const records = (
      await client.query(
        `SELECT s.id,s.lines FROM cooking_recipe_selection s
   JOIN cooking_recipe r ON r.id=s.recipe_id WHERE s.id=ANY($1::uuid[]) AND s.customer_user_id=$2
   AND s.consumed_at IS NULL AND s.expires_at>NOW() AND r.status='published' ORDER BY s.id FOR UPDATE OF s`,
        [selectionIds, userId],
      )
    ).rows;
    const orderLines = (
      await client.query(
        `SELECT oi.id AS item_id,oi.order_id,oi.product_id,o.merchant_id,oi.quantity
    FROM order_item oi JOIN customer_order o ON o.id=oi.order_id WHERE o.id=ANY($1::bigint[]) AND o.customer_user_id=$2 ORDER BY oi.id`,
        [orderIds, userId],
      )
    ).rows;
    const used = new Map();
    for (const selection of records) {
      const matched = selectMatchingOrders(selection.lines, orderLines, used);
      if (!matched) continue;
      await client.query(
        "UPDATE cooking_recipe_selection SET consumed_at=NOW() WHERE id=$1",
        [selection.id],
      );
      for (const orderId of matched)
        await client.query(
          "INSERT INTO cooking_recipe_selection_order(selection_id,order_id) VALUES($1,$2) ON CONFLICT DO NOTHING",
          [selection.id, orderId],
        );
    }
    await client.query("RELEASE SAVEPOINT recipe_attribution");
  } catch {
    await client.query("ROLLBACK TO SAVEPOINT recipe_attribution");
    await client.query("RELEASE SAVEPOINT recipe_attribution");
    console.warn("[recipe] attribution skipped; order unchanged");
  }
}
