import { AppError } from "../../shared/utils/errors.js";

export const CATEGORIES = Object.freeze({
  rent: "الإيجار",
  electricity: "الكهرباء",
  water: "المي",
  internet: "الإنترنت",
  gas: "الغاز",
  food: "الطعام",
  shopping: "الأسواق والتسوق",
  transport: "النقل والتكسي",
  health: "الصحة",
  education: "التعليم",
  other: "مصروفات أخرى",
});
export const DISCLOSURE = "budget-2026-12-v1";
export const COMPLETE = new Set([
  "delivered",
  "delivered_by_courier",
  "received_by_customer",
  "completed",
]);
export const CANCELLED = new Set([
  "cancelled",
  "cancelled_by_customer",
  "cancelled_by_store",
  "cancelled_by_admin",
  "rejected",
  "failed_delivery",
  "returned_if_needed",
  "expired",
]);
export const OPEN_ORDER = new Set([
  "pending",
  "approved",
  "accepted_by_store",
  "preparing",
  "ready_for_pickup",
  "ready_for_delivery",
  "courier_requested",
  "courier_assigned",
  "picked_up",
  "on_the_way",
  "arrived",
]);
const MAX_IQD = 100000000000;
export const round = (value) => Math.round(Number(value) * 100) / 100;
export function bad(field) {
  throw new AppError("VALIDATION_ERROR", { status: 400, details: { field } });
}
export function id(value, field = "id") {
  const n = Number(value);
  if (!Number.isSafeInteger(n) || n < 1) bad(field);
  return n;
}
export function money(value, field, positive = false) {
  if (
    typeof value !== "number" &&
    (typeof value !== "string" || !/^\d+(\.\d{1,2})?$/.test(value))
  )
    bad(field);
  const n = Number(value);
  if (
    !Number.isFinite(n) ||
    n < 0 ||
    (positive && n <= 0) ||
    n > MAX_IQD ||
    Math.abs(n * 100 - Math.round(n * 100)) > 0.0001
  )
    bad(field);
  return round(n);
}
export function integer(value, min, max, field) {
  const n = Number(value);
  if (
    (typeof value !== "number" && typeof value !== "string") ||
    value === "" ||
    !Number.isInteger(n) ||
    n < min ||
    n > max
  )
    bad(field);
  return n;
}
export function str(value, max, field, allowEmpty = false) {
  if (
    typeof value !== "string" ||
    value.trim().length > max ||
    (!allowEmpty && !value.trim())
  )
    bad(field);
  return value.trim();
}
export function month(value, now = new Date()) {
  const local = new Intl.DateTimeFormat("en-CA", {
    timeZone: "Asia/Baghdad",
    year: "numeric",
    month: "2-digit",
  }).format(now);
  const result = value == null || value === "" ? local : String(value);
  if (!/^20\d{2}-(0[1-9]|1[0-2])$/.test(result)) bad("month");
  return result + "-01";
}
export function category(value) {
  if (!Object.hasOwn(CATEGORIES, value)) bad("category");
  return value;
}
export function budgetInput(body = {}) {
  if (!body || typeof body !== "object" || Array.isArray(body)) bad("body");
  if (
    !body.allocations ||
    typeof body.allocations !== "object" ||
    Array.isArray(body.allocations)
  )
    bad("allocations");
  const values = {};
  for (const [key, value] of Object.entries(body.allocations))
    values[category(key)] = money(value, key);
  return {
    income: money(body.monthlyIncomeIqd, "monthlyIncomeIqd"),
    savings: money(body.savingsGoalIqd ?? 0, "savingsGoalIqd"),
    allocations: values,
  };
}
export function expenseInput(body = {}) {
  if (!body || typeof body !== "object" || Array.isArray(body)) bad("body");
  const expenseDate = str(body.expenseDate, 10, "expenseDate");
  if (
    !/^20\d{2}-\d{2}-\d{2}$/.test(expenseDate) ||
    Number.isNaN(Date.parse(expenseDate)) ||
    new Date(expenseDate + "T00:00:00Z").toISOString().slice(0, 10) !==
      expenseDate
  )
    bad("expenseDate");
  const clientKey = str(body.clientKey, 80, "clientKey");
  if (!/^[A-Za-z0-9_-]{8,80}$/.test(clientKey)) bad("clientKey");
  return {
    category: category(body.category),
    amount: money(body.amountIqd, "amountIqd", true),
    description: str(body.description, 160, "description"),
    expenseDate,
    clientKey,
  };
}
export function budgetSummary(plan, entries) {
  const lines = Object.entries(CATEGORIES).map(([key, label]) => {
    const planned = Number(plan.allocations?.[key] ?? 0);
    const spent = round(
      entries
        .filter((e) => e.category === key && e.kind === "spent")
        .reduce((s, e) => s + Number(e.amountIqd), 0),
    );
    const reserved = round(
      entries
        .filter((e) => e.category === key && e.kind === "reserved")
        .reduce((s, e) => s + Number(e.amountIqd), 0),
    );
    const used = round(spent + reserved);
    const ratio = planned > 0 ? used / planned : null;
    return {
      key,
      label,
      planned,
      spent,
      reserved,
      remaining: round(planned - used),
      alert:
        ratio >= 1 || (planned === 0 && used > 0)
          ? "limit"
          : ratio >= 0.8
            ? "near"
            : null,
    };
  });
  const planned = round(lines.reduce((s, e) => s + e.planned, 0));
  const spent = round(lines.reduce((s, e) => s + e.spent, 0));
  const reserved = round(lines.reduce((s, e) => s + e.reserved, 0));
  const income = Number(plan.monthly_income_iqd),
    savings = Number(plan.savings_goal_iqd);
  return {
    income,
    savings,
    planned,
    spent,
    reserved,
    remaining: round(income - savings - spent - reserved),
    unallocated: round(income - savings - planned),
    lines,
  };
}
// Source of truth is the current persisted order, not client-created expense events.
export function orderBudgetKind(row) {
  const s = String(row.status);
  const electronic = row.payment_checkout_id != null;
  if (electronic && row.payment_checkout_status === "refunded") return null;
  if (COMPLETE.has(s)) return "spent";
  if (OPEN_ORDER.has(s)) return "reserved";
  // Do not release captured electronic funds until refund confirmed.
  if (electronic && CANCELLED.has(s)) return "reserved";
  return null;
}
export function categorizeOrder(row, amount) {
  if (row.merchant_type === "restaurant")
    return [{ category: "food", amountIqd: round(amount) }];
  const food = round(
    amount * Math.max(0, Math.min(1, Number(row.recipe_ratio || 0))),
  );
  const other = round(amount - food);
  return [
    { category: "food", amountIqd: food },
    {
      category: row.activity_type === "pharmacy" ? "health" : "shopping",
      amountIqd: other,
    },
  ].filter((e) => e.amountIqd > 0);
}
export function recipeInput(body = {}) {
  if (!body || typeof body !== "object" || Array.isArray(body)) bad("body");
  if (
    !Array.isArray(body.ingredients) ||
    body.ingredients.length < 1 ||
    body.ingredients.length > 30
  )
    bad("ingredients");
  if (
    !Array.isArray(body.steps) ||
    body.steps.length < 1 ||
    body.steps.length > 30
  )
    bad("steps");
  const animation = body.animation ?? "none";
  if (!["none", "fire", "ice", "steam"].includes(animation)) bad("animation");
  const imageUrl =
    body.imageUrl == null || body.imageUrl === ""
      ? null
      : str(body.imageUrl, 500, "imageUrl");
  // Remote images are rendered only by clients; avoid arbitrary schemes.
  if (imageUrl && !/^https?:\/\/[^\s]+$/i.test(imageUrl)) bad("imageUrl");
  return {
    title: str(body.title, 120, "title"),
    description: str(body.description ?? "", 1000, "description", true),
    servings: integer(body.servings, 1, 50, "servings"),
    minutes: integer(body.minutes, 1, 1440, "minutes"),
    animation,
    imageUrl,
    steps: body.steps.map((s) => str(s, 1000, "step")),
    ingredients: body.ingredients.map((i) => ({
      ingredientText: str(i.ingredientText, 180, "ingredientText"),
      amountText: str(i.amountText, 100, "amountText"),
      productId: i.productId == null ? null : id(i.productId, "productId"),
      packageQuantity: integer(
        i.packageQuantity ?? 1,
        1,
        100,
        "packageQuantity",
      ),
    })),
  };
}

// Half a kilo (نص كيلو / نصف كيلو / 500 غرام), whether written as the option
// code or its label.
const HALF_KILO = /^(نصف?كيلو|نصفكغم|نصكغم|500(غم|غرام|جرام|g|gm|gram)?)$/;
function isHalfKilo(option) {
  return [option?.optionCode, option?.labelAr, option?.labelEn].some((x) =>
    HALF_KILO.test(
      String(x || "")
        .toLowerCase()
        .replace(/[\s_\-.]+/g, ""),
    ),
  );
}

// A product sold in options (كيلو / نص كيلو, colours) is added by a recipe as
// half a kilo when the store sells it that way, so the smallest weighed pack
// goes in the basket. When half a kilo is not offered or has run out, the
// store's first orderable combination (its own sort order) is used instead, so
// the ingredient never shows as unavailable while any option can be ordered.
// Returns { variantId } for a product with combination rows, { selections }
// for one with option groups only, or null when nothing can be ordered.
export function pickRecipeVariant(catalog, qty) {
  const groups = catalog?.groups || [];
  if (!groups.length) return null;
  const optionOf = (s) =>
    catalog.groupByCode
      ?.get(String(s.groupCode || s.group_code || "").toLowerCase())
      ?.optionByCode?.get(
        String(s.optionCode || s.option_code || "").toLowerCase(),
      );
  const variants = catalog.variants || [];
  if (variants.length) {
    const orderable = variants.filter((v) => {
      if (v.isAvailable === false || Number(v.stockQuantity || 0) < qty)
        return false;
      const selections = Array.isArray(v.selections) ? v.selections : [];
      return (
        selections.length > 0 &&
        selections.every((x) => {
          const option = optionOf(x);
          return option != null && option.isAvailable !== false;
        })
      );
    });
    const pick =
      orderable.find((v) => v.selections.some((x) => isHalfKilo(optionOf(x)))) ??
      orderable[0];
    return pick ? { variantId: Number(pick.variantId) } : null;
  }
  const selections = [];
  for (const group of groups) {
    if (group.required !== true) continue;
    const available = (group.options || []).filter(
      (o) => o.isAvailable !== false,
    );
    const option = available.find(isHalfKilo) ?? available[0];
    if (!option) return null;
    selections.push({
      groupCode: group.groupCode,
      optionCode: option.optionCode,
    });
  }
  return selections.length ? { selections } : null;
}

export function isOrderable(p, qty, variant = null) {
  return Boolean(
    p &&
    p.is_available &&
    p.is_approved &&
    p.is_open &&
    !p.is_disabled &&
    !p.deleted_at &&
    !p.requires_prescription &&
    !p.requires_review &&
    (!p.has_variants || variant != null) &&
    // Same gate as checkout (shouldApplyProductInventoryGate): a product with
    // no inventory row in an inventory-enabled store is not stock-tracked, and
    // a concrete variant is gated by its own stock instead of the product row.
    (variant?.variantId != null ||
      !p.inventory_enabled ||
      p.stock_quantity == null ||
      (!p.manual_disabled &&
        !p.auto_disabled &&
        p.stock_status !== "manual_disabled" &&
        Number(p.stock_quantity) >= qty)),
  );
}
// resolveVariant(product, quantity) picks and prices the option a recipe adds
// for a product sold in options; without it (older apps that cannot put an
// option into the cart) such products stay NOT_ORDERABLE.
export function quoteRecipe(
  ingredients,
  products,
  excludedIds = [],
  { resolveVariant = null, weightInName = false } = {},
) {
  const excluded = new Set(excludedIds);
  const totals = new Map();
  for (const i of ingredients) {
    if (excluded.has(Number(i.id)) || i.product_id == null) continue;
    const key = Number(i.product_id);
    totals.set(key, (totals.get(key) || 0) + Number(i.package_quantity));
  }
  const variants = new Map();
  for (const [productId, quantity] of totals) {
    const p = products.get(productId);
    if (p?.has_variants && resolveVariant)
      variants.set(productId, resolveVariant(p, quantity) ?? null);
  }
  const lines = [],
    missing = [],
    included = [];
  for (const i of ingredients) {
    const ingredientId = Number(i.id);
    if (excluded.has(ingredientId)) continue;
    const p = products.get(Number(i.product_id));
    const variant = variants.get(Number(i.product_id)) ?? null;
    if (!isOrderable(p, totals.get(Number(i.product_id)) || 1, variant)) {
      missing.push({
        ingredientId,
        ingredientText: i.ingredient_text,
        amountText: i.amount_text,
        reason: p ? "NOT_ORDERABLE" : "NOT_LINKED",
      });
      continue;
    }
    included.push(ingredientId);
  }
  for (const [productId, quantity] of totals) {
    const p = products.get(productId);
    const variant = variants.get(productId) ?? null;
    if (!isOrderable(p, quantity, variant)) continue;
    // Same base price as checkout: combination price, then option price, then
    // the product price plus option deltas.
    const delta = Number(variant?.priceDeltaTotal || 0);
    const price = variant
        ? (variant.priceOverride ??
          variant.optionPriceOverride ??
          Number(p.price) + delta)
        : Number(p.price),
      discounted = variant
        ? (variant.discountedPriceOverride ??
          (p.discounted_price == null
            ? null
            : Number(p.discounted_price) + delta))
        : p.discounted_price == null
          ? null
          : Number(p.discounted_price);
    const unit = discounted == null ? price : Math.min(price, discounted);
    const variantSelections = (variant?.selections || []).map((s) => ({
      groupCode: s.groupCode,
      groupLabel: s.groupLabel ?? s.groupCode,
      optionCode: s.optionCode,
      optionLabel: s.optionLabel ?? s.optionCode,
      ...(s.optionId == null ? {} : { optionId: Number(s.optionId) }),
    }));
    const variantStock =
      variant?.stockQuantity == null ? null : Number(variant.stockQuantity);
    // Older app builds show the recipe line as a plain product, so the weight
    // the recipe picked is written into the name: «بصل (نصف كيلو)».
    const weight = (
      variantSelections.find(
        (s) => String(s.groupCode || "").toLowerCase() === "size",
      ) ?? null
    )?.optionLabel;
    const shownName =
      weightInName && variantSelections.length
        ? `${p.name} (${weight || variantSelections.map((s) => s.optionLabel).join(" · ")})`
        : p.name;
    lines.push({
      productId,
      merchantId: Number(p.merchant_id),
      merchantName: p.merchant_name,
      quantity,
      estimatedLineTotal: round(unit * quantity),
      variantId: variant?.variantId ?? null,
      variantSelections,
      variantLabel: variantSelections.length
        ? variantSelections.map((s) => s.optionLabel).join(" · ")
        : null,
      product: {
        id: productId,
        merchantId: Number(p.merchant_id),
        name: shownName,
        price,
        discountedPrice: discounted,
        imageUrl: p.image_url,
        freeDelivery: p.free_delivery === true,
        isAvailable: true,
        trackStock: variant ? variantStock != null : p.inventory_enabled === true,
        stockQuantity: variant
          ? variantStock
          : p.stock_quantity == null
            ? null
            : Number(p.stock_quantity),
      },
    });
  }
  return {
    lines,
    missing,
    included,
    estimatedSubtotal: round(
      lines.reduce((s, l) => s + l.estimatedLineTotal, 0),
    ),
    complete: missing.length === 0,
  };
}
export function normalizeSelectionIds(raw) {
  if (typeof raw === "string") {
    try {
      raw = JSON.parse(raw);
    } catch {
      return [];
    }
  }
  if (!Array.isArray(raw)) return [];
  return [
    ...new Set(
      raw.filter(
        (x) =>
          typeof x === "string" &&
          /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(
            x,
          ),
      ),
    ),
  ].slice(0, 12);
}
export function selectMatchingOrders(
  selectionLines,
  orderLines,
  alreadyUsed = new Map(),
) {
  const consumed = new Map(),
    ids = new Set();
  for (const required of selectionLines) {
    let remaining = Number(required.quantity);
    if (!Number.isInteger(remaining) || remaining < 1) return null;
    for (const item of orderLines) {
      if (
        Number(item.product_id) !== Number(required.productId) ||
        Number(item.merchant_id) !== Number(required.merchantId)
      )
        continue;
      const key = String(item.item_id);
      const free =
        Number(item.quantity) -
        (alreadyUsed.get(key) || 0) -
        (consumed.get(key) || 0);
      const take = Math.min(remaining, Math.max(0, free));
      if (take <= 0) continue;
      consumed.set(key, (consumed.get(key) || 0) + take);
      ids.add(Number(item.order_id));
      remaining -= take;
      if (remaining === 0) break;
    }
    if (remaining > 0) return null;
  }
  if (!ids.size) return null;
  for (const [key, value] of consumed)
    alreadyUsed.set(key, (alreadyUsed.get(key) || 0) + value);
  return [...ids];
}

// Search is deliberately a candidate list, not autonomous substitution.
// Remove quantity/unit words and recognize common Iraqi ingredient spellings.
export function ingredientSearchTerms(text) {
  const normalize = (value) =>
    String(value || "")
      .replace(/[أإآ]/g, "ا")
      .replace(/ى/g, "ي")
      .toLowerCase()
      .replace(/[ً-ٰٟـ]/g, "")
      .replace(/[٠-٩۰-۹0-9]+/g, " ")
      .replace(/[^\p{L}\p{N}\s]/gu, " ")
      .trim();
  const words = normalize(text)
    .split(/\s+/)
    .filter(
      (x) =>
        x &&
        ![
          "كيلو",
          "كيلوغرام",
          "كغم",
          "غرام",
          "جرام",
          "غم",
          "غ",
          "لتر",
          "مل",
          "كوب",
          "ملعقة",
          "رشة",
          "حبة",
          "حبات",
          "علبة",
          "عبوة",
          "نصف",
          "ربع",
        ].includes(x),
    );
  const base = words.join(" ");
  const synonyms = [
    ["تمن", "رز", "ارز", "الرز", "الارز", "التمن"],
    ["دجاج", "جاج"],
    ["طماطة", "طماطم", "بندورة"],
    ["بطاطا", "بطاطس"],
    ["بصل", "البصل"],
    ["ليمون", "ليمونة", "حامض"],
    ["بيذنجان", "باذنجان"],
  ];
  const group = synonyms.find((g) => g.includes(base));
  const alternatives = group || words.flatMap((word, index) => {
    const aliases = synonyms.find((items) => items.includes(word)) || [];
    return aliases.map((alias) =>
      words.map((part, position) => position === index ? alias : part).join(" ")
    );
  });
  return [...new Set([base, ...alternatives].filter(Boolean))].slice(0, 8);
}

// Older app builds put a recipe's weighed item into the cart as a plain product
// line (no option). The recipe selections the cart sends remember the option
// each recipe picked, keyed "merchantId:productId" in variantByLine; this fills
// it into order lines that name no option, so checkout prices and records the
// same weight. Lines that carry any option input are left exactly as sent.
const VARIANT_INPUT_KEYS = [
  "selectedVariant",
  "selectedVariantId",
  "selected_variant_id",
  "selectedVariantSelections",
  "selectedVariantOptions",
  "variantSelection",
];
export function fillRecipeVariants(dto, variantByLine) {
  if (!dto || typeof dto !== "object" || !variantByLine?.size) return dto;
  const fill = (merchantId, items) =>
    Array.isArray(items)
      ? items.map((item) => {
          if (
            !item ||
            typeof item !== "object" ||
            VARIANT_INPUT_KEYS.some((k) => item[k] != null)
          )
            return item;
          const variantId = variantByLine.get(
            `${Number(merchantId)}:${Number(item.productId)}`,
          );
          return variantId ? { ...item, selectedVariant: { variantId } } : item;
        })
      : items;
  return {
    ...dto,
    ...(Array.isArray(dto.items)
      ? { items: fill(dto.merchantId, dto.items) }
      : {}),
    ...(Array.isArray(dto.storeOrders)
      ? {
          storeOrders: dto.storeOrders.map((s) =>
            s && typeof s === "object"
              ? { ...s, items: fill(s.merchantId, s.items) }
              : s,
          ),
        }
      : {}),
  };
}
