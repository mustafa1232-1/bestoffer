import * as service from "./search.service.js";
import { MAX_QUERY_LENGTH } from "./search.normalize.js";

const CATALOG_SEARCH_CACHE_CONTROL = "private, max-age=10";
const ALLOWED_MERCHANT_TYPES = new Set(["market", "restaurant"]);

function sendValidation(res, errors) {
  return res.status(400).json({ message: "VALIDATION_ERROR", fields: errors });
}

function readQuery(req) {
  const raw = req.query?.q;
  const value = Array.isArray(raw) ? raw[0] : raw;
  return String(value ?? "").trim().slice(0, MAX_QUERY_LENGTH);
}

function readOptionalInt(value) {
  if (value === undefined || value === null || value === "") return undefined;
  const n = Number(Array.isArray(value) ? value[0] : value);
  if (!Number.isInteger(n) || n < 0) return null;
  return n;
}

function readExclusions(req) {
  const raw = req.query?.exclude;
  const list = Array.isArray(raw) ? raw : String(raw ?? "").split(",");
  return list
    .map((value) => String(value || "").trim().toLowerCase())
    .filter((value) => /^[a-z0-9_-]{1,40}$/.test(value))
    .slice(0, 10);
}

function readMerchantType(req) {
  const raw = String(req.query?.merchantType ?? "").trim().toLowerCase();
  if (!raw) return undefined;
  return ALLOWED_MERCHANT_TYPES.has(raw) ? raw : null;
}

export async function suggest(req, res, next) {
  try {
    const q = readQuery(req);
    const limit = readOptionalInt(req.query?.limit);
    const merchantType = readMerchantType(req);
    const errors = [];
    if (limit === null) errors.push("limit");
    if (merchantType === null) errors.push("merchantType");
    if (errors.length) return sendValidation(res, errors);

    const out = await service.suggestCatalog(q, {
      limit,
      merchantType,
      excludeActivityTypes: readExclusions(req),
    });
    res.set("Cache-Control", CATALOG_SEARCH_CACHE_CONTROL);
    return res.json(out);
  } catch (e) {
    return next(e);
  }
}

export async function searchProducts(req, res, next) {
  try {
    const q = readQuery(req);
    const limit = readOptionalInt(req.query?.limit);
    const offset = readOptionalInt(req.query?.offset);
    const merchantType = readMerchantType(req);
    const errors = [];
    if (!q) errors.push("q");
    if (limit === null) errors.push("limit");
    if (offset === null) errors.push("offset");
    if (merchantType === null) errors.push("merchantType");
    if (errors.length) return sendValidation(res, errors);

    const out = await service.searchCatalogProducts(q, {
      limit,
      offset,
      merchantType,
      excludeActivityTypes: readExclusions(req),
    });
    res.set("Cache-Control", CATALOG_SEARCH_CACHE_CONTROL);
    return res.json(out);
  } catch (e) {
    return next(e);
  }
}

export async function lookup(req, res, next) {
  try {
    const raw = req.query?.ids;
    const list = (Array.isArray(raw) ? raw.join(",") : String(raw ?? ""))
      .split(",")
      .map((v) => v.trim())
      .filter(Boolean);
    if (!list.length || list.length > service.LOOKUP_MAX_IDS || list.some((v) => !/^\d{1,12}$/.test(v))) {
      return sendValidation(res, ["ids"]);
    }
    const out = await service.lookupCatalogProducts(list.map(Number));
    res.set("Cache-Control", "private, no-store");
    return res.json(out);
  } catch (e) {
    return next(e);
  }
}
