import { getCatalogNode, OPEN_MARKET_CATEGORY_CODES } from "./open-market.catalog.js";

const CATEGORIES = OPEN_MARKET_CATEGORY_CODES;
const CHANNELS = new Set([
  "message_app", "message_whatsapp", "call_app", "call_phone", "call_whatsapp",
]);

function text(value, max) {
  const out = String(value ?? "").trim();
  return out ? out.slice(0, max) : null;
}
function int(value, fallback = null) {
  const out = Number(value);
  return Number.isInteger(out) ? out : fallback;
}

function attributes(value) {
  let raw = value;
  if (typeof raw === "string") {
    try { raw = JSON.parse(raw); } catch { return null; }
  }
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) return {};
  return Object.fromEntries(Object.entries(raw).slice(0, 30).map(([key, item]) => [
    String(key).slice(0, 60), String(item ?? "").trim().slice(0, 180),
  ]).filter(([, item]) => item));
}

export function validateList(query = {}) {
  const category = text(query.category, 40);
  const sort = text(query.sort, 20) || "recommended";
  const limit = int(query.limit, 20);
  const offset = int(query.offset, 0);
  const subcategory = text(query.subcategory, 60);
  const brand = text(query.brand, 60);
  const errors = [];
  if (category && !CATEGORIES.has(category)) errors.push("category");
  if (subcategory && (!category || !getCatalogNode(category, subcategory))) errors.push("subcategory");
  if (brand && (!subcategory || !getCatalogNode(category, subcategory)?.brands.includes(brand))) errors.push("brand");
  if (!["recommended", "latest", "price_low", "price_high"].includes(sort)) errors.push("sort");
  if (limit < 1 || limit > 50) errors.push("limit");
  if (offset < 0 || offset > 10000) errors.push("offset");
  return { ok: !errors.length, errors, value: { category, subcategory, brand, sort, limit, offset, search: text(query.search, 120) } };
}

export function validateCreate(body = {}) {
  const value = {
    category: text(body.category, 40), subcategory: text(body.subcategory, 60), brand: text(body.brand, 60),
    attributes: attributes(body.attributes), listingKind: text(body.listingKind, 16) || "sale", title: text(body.title, 180),
    description: text(body.description, 4000) || "",
    condition: text(body.condition, 16) || "used",
    priceIqd: int(body.priceIqd, -1), negotiable: body.negotiable === true || body.negotiable === "true",
    locationLabel: text(body.locationLabel, 180), phone: text(body.phone, 32),
    whatsappPhone: text(body.whatsappPhone, 32),
    usageDuration: text(body.usageDuration, 80),
  };
  const errors = [];
  if (!value.category || !CATEGORIES.has(value.category)) errors.push("category");
  const catalogNode = getCatalogNode(value.category, value.subcategory);
  if (OPEN_MARKET_CATALOG_REQUIRED.has(value.category) && !catalogNode) errors.push("subcategory");
  if (value.brand && (!catalogNode || !catalogNode.brands.includes(value.brand))) errors.push("brand");
  if (value.attributes === null) errors.push("attributes");
  if (catalogNode) {
    const allowed = new Set(catalogNode.fields);
    if (Object.keys(value.attributes || {}).some((key) => !allowed.has(key))) errors.push("attributes");
  }
  if (!["sale", "wanted"].includes(value.listingKind)) errors.push("listingKind");
  if (!value.title || value.title.length < 3) errors.push("title");
  if (!["new", "used", "like_new"].includes(value.condition)) errors.push("condition");
  if (value.priceIqd < 0 || value.priceIqd > 2_000_000_000) errors.push("priceIqd");
  if (!value.phone) errors.push("phone");
  return { ok: !errors.length, errors, value };
}

export const validateUpdate = validateCreate;

export function validateContact(body = {}) {
  const channel = text(body.channel, 24);
  return { ok: CHANNELS.has(channel), errors: CHANNELS.has(channel) ? [] : ["channel"], value: { channel } };
}

export function validateStatus(body = {}) {
  const status = text(body.status, 20);
  const ok = ["active", "sold", "paused", "removed"].includes(status);
  return { ok, errors: ok ? [] : ["status"], value: { status } };
}

export function validatePromotion(body = {}) {
  const requestedDays = int(body.requestedDays, 7);
  const note = text(body.note, 500);
  const ok = requestedDays >= 1 && requestedDays <= 30;
  return { ok, errors: ok ? [] : ["requestedDays"], value: { requestedDays, note } };
}

export function validateAdminPromotion(body = {}) {
  const action = text(body.action, 20);
  const days = int(body.days, 7);
  const ok = ["approve", "reject"].includes(action) && days >= 1 && days <= 30;
  return { ok, errors: ok ? [] : ["action"], value: { action, days } };
}

export const openMarketCategories = [...CATEGORIES];

const OPEN_MARKET_CATALOG_REQUIRED = new Set([...CATEGORIES].filter((code) => code !== "other"));
