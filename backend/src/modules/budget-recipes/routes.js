import { Router } from "express";
import { env } from "../../config/env.js";
import { AppError } from "../../shared/utils/errors.js";
import { requireAuth } from "../../shared/middleware/auth.middleware.js";
import { requireCustomer } from "../../shared/middleware/customer.middleware.js";
import { requireSuperAdmin } from "../../shared/middleware/super-admin.middleware.js";
import { createRateLimiter } from "../../shared/middleware/rate-limit.middleware.js";
import { recordAudit, auditContextFromReq } from "../security/audit.service.js";
import {
  imageUpload,
  buildUploadedFileUrl,
} from "../../shared/utils/upload.js";
import * as repo from "./repo.js";
import {
  bad,
  budgetInput,
  expenseInput,
  month,
  id,
  integer,
  str,
  recipeInput,
} from "./logic.js";

export const budgetRouter = Router(),
  recipesRouter = Router(),
  budgetRecipesAdminRouter = Router();
const handle = (fn) => async (req, res, next) => {
  try {
    await fn(req, res);
  } catch (e) {
    next(e);
  }
};
const noStore = (req, res, next) => {
  res.set("Cache-Control", "private, no-store");
  next();
};
const writeLimiter = createRateLimiter({
  windowMs: 60_000,
  maxRequests: 30,
  keyPrefix: "budget-recipes-write",
});
const customer = [requireAuth, requireCustomer];
function validatedRecipe(req) {
  const input = recipeInput(req.body);
  if (input.imageUrl) {
    let u;
    try {
      u = new URL(input.imageUrl);
    } catch {
      bad("imageUrl");
    }
    const configured = [
      env.cfR2PublicBaseUrl,
      process.env.PUBLIC_API_BASE_URL,
    ].filter(Boolean);
    const trustedR2 = configured.some((base) => {
      try {
        const b = new URL(base);
        return (
          u.origin === b.origin &&
          u.pathname.startsWith(b.pathname.replace(/\/$/, "") + "/")
        );
      } catch {
        return false;
      }
    });
    const localUpload =
      u.host === req.get("host") &&
      u.pathname.startsWith("/uploads/") &&
      (u.protocol === "https:" ||
        (!env.isProduction && ["localhost", "127.0.0.1"].includes(u.hostname)));
    if (
      u.username ||
      u.password ||
      (!trustedR2 && !localUpload) ||
      (env.isProduction && u.protocol !== "https:")
    )
      bad("imageUrl");
  }
  return input;
}
function page(req) {
  return {
    limit: integer(req.query.limit ?? 25, 1, 50, "limit"),
    offset: integer(req.query.offset ?? 0, 0, 100000, "offset"),
  };
}
budgetRouter.use(noStore, ...customer);
budgetRouter.get(
  "/me",
  handle(async (req, res) =>
    res.json(await repo.getBudget(req.userId, month(req.query.month))),
  ),
);
budgetRouter.put(
  "/me",
  writeLimiter,
  handle(async (req, res) =>
    res.json(
      await repo.saveBudget(
        req.userId,
        month(req.body?.month),
        budgetInput(req.body),
      ),
    ),
  ),
);
budgetRouter.delete(
  "/me",
  writeLimiter,
  handle(async (req, res) => {
    await repo.deleteBudget(req.userId, month(req.query.month));
    res.status(204).end();
  }),
);
budgetRouter.post(
  "/expenses",
  writeLimiter,
  handle(async (req, res) =>
    res
      .status(201)
      .json(await repo.addExpense(req.userId, expenseInput(req.body))),
  ),
);
budgetRouter.delete(
  "/expenses/:id",
  writeLimiter,
  handle(async (req, res) => {
    await repo.deleteExpense(req.userId, id(req.params.id));
    res.status(204).end();
  }),
);
budgetRouter.patch(
  "/recommendations",
  writeLimiter,
  handle(async (req, res) => {
    if (typeof req.body?.enabled !== "boolean") bad("enabled");
    await repo.setRecommendations(
      req.userId,
      month(req.body.month),
      req.body.enabled,
    );
    res.status(204).end();
  }),
);
budgetRouter.get(
  "/recommendations",
  handle(async (req, res) =>
    res.json(
      await repo.budgetRecommendations(req.userId, month(req.query.month)),
    ),
  ),
);

recipesRouter.use(noStore);
// The published recipe book is also visible to guest users; creating, buying,
// reacting and saving always require an authenticated customer.
// Apps that can put a product option (كيلو / نص كيلو) into the cart ask for
// it; older apps refuse a whole recipe if one line carries an option.
const wantsVariants = (req) =>
  req.query?.variants === "1" || req.body?.variants === true;
recipesRouter.get(
  "/",
  handle(async (req, res) => {
    const mode = req.query.mode === "week" ? "week" : "all";
    res.json({ recipes: await repo.listRecipes({ ...page(req), mode }) });
  }),
);
recipesRouter.get(
  "/saved",
  ...customer,
  handle(async (req, res) =>
    res.json({
      recipes: await repo.listRecipes({
        ...page(req),
        mode: "saved",
        userId: req.userId,
      }),
    }),
  ),
);
recipesRouter.get(
  "/products/search",
  ...customer,
  handle(async (req, res) =>
    res.json({
      products: await repo.productSearch(str(req.query.q, 100, "q")),
    }),
  ),
);
recipesRouter.post(
  "/image",
  ...customer,
  writeLimiter,
  imageUpload.single("imageFile"),
  handle(async (req, res) => {
    const url = buildUploadedFileUrl(req, req.file);
    if (!url) bad("imageFile");
    res.json({ url });
  }),
);
recipesRouter.post(
  "/",
  ...customer,
  writeLimiter,
  handle(async (req, res) =>
    res
      .status(201)
      .json(await repo.createRecipe(req.userId, validatedRecipe(req))),
  ),
);
recipesRouter.get(
  "/:id",
  handle(async (req, res) =>
    res.json(
      await repo.recipeDetails(id(req.params.id), null, false, {
        variants: wantsVariants(req),
      }),
    ),
  ),
);
recipesRouter.get(
  "/:id/me",
  ...customer,
  handle(async (req, res) =>
    res.json(
      await repo.recipeDetails(id(req.params.id), req.userId, false, {
        variants: wantsVariants(req),
      }),
    ),
  ),
);
recipesRouter.post(
  "/:id/prepare",
  ...customer,
  writeLimiter,
  handle(async (req, res) => {
    const excluded = req.body?.excludedIngredientIds ?? [];
    if (!Array.isArray(excluded) || excluded.length > 30)
      bad("excludedIngredientIds");
    if (
      req.body?.acceptMissing != null &&
      typeof req.body.acceptMissing !== "boolean"
    )
      bad("acceptMissing");
    res.json(
      await repo.prepareRecipe(
        id(req.params.id),
        req.userId,
        excluded.map((x) => id(x)),
        req.body?.acceptMissing === true,
        { variants: wantsVariants(req) },
      ),
    );
  }),
);
recipesRouter.put(
  "/:id/reaction",
  ...customer,
  writeLimiter,
  handle(async (req, res) => {
    if (
      typeof req.body?.liked !== "boolean" ||
      typeof req.body?.saved !== "boolean"
    )
      bad("reaction");
    await repo.reaction(
      id(req.params.id),
      req.userId,
      req.body.liked,
      req.body.saved,
    );
    res.status(204).end();
  }),
);
recipesRouter.put(
  "/:id/review",
  ...customer,
  writeLimiter,
  handle(async (req, res) => {
    await repo.review(
      id(req.params.id),
      req.userId,
      integer(req.body?.rating, 1, 5, "rating"),
      str(req.body?.comment ?? "", 500, "comment", true),
    );
    res.status(204).end();
  }),
);

budgetRecipesAdminRouter.use(noStore, requireAuth, requireSuperAdmin);
budgetRecipesAdminRouter.get(
  "/budgets",
  handle(async (req, res) => {
    const { limit, offset } = page(req);
    const m = month(req.query.month);
    res.json({
      customers: await repo.adminBudgets(m, limit, offset),
      month: m.slice(0, 7),
    });
  }),
);
budgetRecipesAdminRouter.get(
  "/budgets/:customerId",
  handle(async (req, res) => {
    const customerId = id(req.params.customerId);
    const result = await repo.getBudget(customerId, month(req.query.month));
    // Log the access, never the customer's income/expenses or body.
    const audit = await recordAudit({
      ...auditContextFromReq(req),
      actionKey: "customer_budget.read",
      summary: "عرض ميزانية عميل",
      targetType: "customer_budget",
      targetId: customerId,
    });
    if (!audit.ok)
      throw new AppError("BUDGET_AUDIT_UNAVAILABLE", { status: 503 });
    res.json(result);
  }),
);
budgetRecipesAdminRouter.patch(
  "/budgets/:customerId/recommendations",
  writeLimiter,
  handle(async (req, res) => {
    const customerId = id(req.params.customerId);
    if (typeof req.body?.enabled !== "boolean") bad("enabled");
    const audit = await recordAudit({
      ...auditContextFromReq(req),
      actionKey: "customer_budget.recommendations",
      summary: "تغيير حالة الاقتراحات",
      targetType: "customer_budget",
      targetId: customerId,
    });
    if (!audit.ok)
      throw new AppError("BUDGET_AUDIT_UNAVAILABLE", { status: 503 });
    await repo.setRecommendations(
      customerId,
      month(req.body.month),
      req.body.enabled,
      true,
    );
    res.status(204).end();
  }),
);
budgetRecipesAdminRouter.get(
  "/recipes",
  handle(async (req, res) => {
    const status = req.query.status ?? null;
    if (
      status != null &&
      !["pending", "published", "rejected", "archived"].includes(status)
    )
      bad("status");
    res.json({
      recipes: await repo.listRecipes({ ...page(req), admin: true, status }),
    });
  }),
);
budgetRecipesAdminRouter.get(
  "/recipes/products/search",
  handle(async (req, res) =>
    res.json({
      products: await repo.productSearch(str(req.query.q, 100, "q")),
    }),
  ),
);
budgetRecipesAdminRouter.post(
  "/recipes/image",
  writeLimiter,
  imageUpload.single("imageFile"),
  handle(async (req, res) => {
    const url = buildUploadedFileUrl(req, req.file);
    if (!url) bad("imageFile");
    res.json({ url });
  }),
);
budgetRecipesAdminRouter.post(
  "/recipes",
  writeLimiter,
  handle(async (req, res) => {
    const result = await repo.createRecipe(
      req.userId,
      validatedRecipe(req),
      true,
    );
    await recordAudit({
      ...auditContextFromReq(req),
      actionKey: "cooking_recipe.create",
      summary: "نشر وصفة مسلكي",
      targetType: "cooking_recipe",
      targetId: result.id,
    });
    res.status(201).json(result);
  }),
);
budgetRecipesAdminRouter.get(
  "/recipes/:id",
  handle(async (req, res) =>
    res.json(await repo.recipeDetails(id(req.params.id), req.userId, true)),
  ),
);
function dateOrNull(value, field) {
  if (value == null || value === "") return null;
  if (
    typeof value !== "string" ||
    !/^20\d{2}-\d{2}-\d{2}$/.test(value) ||
    Number.isNaN(Date.parse(value)) ||
    new Date(value + "T00:00:00Z").toISOString().slice(0, 10) !== value
  )
    bad(field);
  if (
    field === "featuredWeek" &&
    new Date(value + "T00:00:00Z").getUTCDay() !== 1
  )
    bad(field);
  return value;
}
budgetRecipesAdminRouter.patch(
  "/recipes/:id",
  writeLimiter,
  handle(async (req, res) => {
    const recipeId = id(req.params.id),
      status = req.body?.status;
    if (!["pending", "published", "rejected", "archived"].includes(status))
      bad("status");
    await repo.moderateRecipe(recipeId, req.userId, {
      status,
      featuredDay: dateOrNull(req.body.featuredDay, "featuredDay"),
      featuredWeek: dateOrNull(req.body.featuredWeek, "featuredWeek"),
      note: str(req.body.note ?? "", 500, "note", true),
    });
    await recordAudit({
      ...auditContextFromReq(req),
      actionKey: "cooking_recipe.moderate",
      summary: "مراجعة وصفة مسلكي",
      targetType: "cooking_recipe",
      targetId: recipeId,
    });
    res.status(204).end();
  }),
);
