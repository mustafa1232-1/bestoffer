// Seeds official Maslaki recipes linked to أسواق مسلكي (265), علوة (52), مجزرة (53), افران (54) products.
// Run inside the bestoffer container: node seed.mjs <recipes.json url> [--apply]
// Dry run by default. Idempotent: skips titles that already exist as official recipes.
import { pool } from "/app/src/config/db.js";
import { createRecipe } from "/app/src/modules/budget-recipes/repo.js";
import { recipeInput } from "/app/src/modules/budget-recipes/logic.js";

const [url, flag] = process.argv.slice(2);
const apply = flag === "--apply";
const AUTHOR = Number(process.env.SEED_AUTHOR_ID || 1);
const recipes = await (await fetch(url)).json();
const existing = new Set(
  (await pool.query("SELECT title FROM cooking_recipe WHERE official AND status<>'archived'")).rows.map((r) => r.title),
);
const ids = [...new Set(recipes.flatMap((r) => r.ingredients.map((i) => i.productId).filter(Boolean)))];
const prods = (
  await pool.query(
    "SELECT p.id,p.name,p.is_available,p.deleted_at,p.merchant_id FROM product p WHERE p.id=ANY($1::bigint[])",
    [ids],
  )
).rows;
const bad = ids.filter((id) => {
  const p = prods.find((x) => Number(x.id) === id);
  return !p || p.deleted_at || ![265, 52, 53, 54].includes(Number(p.merchant_id));
});
console.log(JSON.stringify({ recipes: recipes.length, linkedProducts: ids.length, badProducts: bad, existing: [...existing] }));
if (bad.length) process.exit(2);
const created = [];
for (const r of recipes) {
  const input = recipeInput(r); // same validation as the admin API
  if (existing.has(input.title)) { console.log("skip", input.title); continue; }
  if (!apply) { console.log("would create", input.title, input.ingredients.length); continue; }
  const res = await createRecipe(AUTHOR, input, true);
  created.push(res.id);
  console.log("created", res.id, input.title);
}
if (apply && created.length) {
  // Feature this week's collection and today's recipe (Baghdad time).
  await pool.query(
    "UPDATE cooking_recipe SET featured_week=date_trunc('week',NOW() AT TIME ZONE 'Asia/Baghdad')::date,moderated_by=$2,moderated_at=NOW() WHERE id=ANY($1::bigint[])",
    [created, AUTHOR],
  );
  await pool.query(
    "UPDATE cooking_recipe SET featured_day=(NOW() AT TIME ZONE 'Asia/Baghdad')::date WHERE id=$1",
    [created[0]],
  );
}
console.log(JSON.stringify({ apply, created }));
await pool.end();
