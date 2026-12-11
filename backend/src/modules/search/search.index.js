/**
 * In-memory catalog search index (customer product search before entering a
 * store).
 *
 * One SQL query loads every orderable product (same availability rules as the
 * store catalog), the text fields are pre-normalized once, and every
 * keystroke is scored in memory (~4.5k products → a few milliseconds).
 *
 * Refresh policy:
 *   - lazily on request; rebuild when older than 45s or when the Redis key
 *     merchant:browse:ver changed (checked at most every 3s);
 *   - single-flight rebuilds; the previous index keeps serving meanwhile;
 *   - a failed refresh never throws to the caller while an index exists.
 *
 * DB / Redis modules are imported lazily so unit tests can inject rows
 * (buildIndex({ rows })) without a database.
 */
import { buildCatalogOfferOverlay } from "../owner/merchant-offers.logic.js";
import {
  clampQuery,
  damerauLevenshtein,
  normalizeArabic,
  prepareDoc,
  prepareQuery,
  scoreMatch,
} from "./search.normalize.js";

export const INDEX_MAX_AGE_MS = 45_000;
export const VERSION_CHECK_INTERVAL_MS = 3_000;
const FAILED_REBUILD_BACKOFF_MS = 10_000;
const QUERY_CACHE_MAX = 400;
const MAX_CACHED_HITS = 600;
const MIN_REBUILD_INTERVAL_MS = 15000;
const VERSION_READ_TIMEOUT_MS = 400;

function withTimeout(promise, ms) {
  let timer;
  return Promise.race([
    promise,
    new Promise((resolve) => {
      timer = setTimeout(() => resolve(null), ms);
      timer.unref?.();
    }),
  ]).finally(() => clearTimeout(timer));
}

export const SUGGEST_DEFAULT_LIMIT = 8;
export const SUGGEST_MAX_LIMIT = 15;
export const SEARCH_DEFAULT_LIMIT = 24;
export const SEARCH_MAX_LIMIT = 60;
const MAX_CATEGORY_SUGGESTIONS = 3;
const MAX_STORE_SUGGESTIONS = 2;
const MAX_SEARCH_STORES = 6;
// Fuzzy/partial matches far below the best hit are noise in the dropdown.
const SUGGEST_RELATIVE_CUTOFF = 0.45;
const SEARCH_RELATIVE_CUTOFF = 0.25;
// When real (exact/prefix) matches exist, typo-only matches are noise.
const STRONG_MATCH_RELEVANCE = 90;
const WEAK_MATCH_FLOOR = 50;

function cutoffFor(top, ratio) {
  const relative = top * ratio;
  return top >= STRONG_MATCH_RELEVANCE ? Math.max(relative, WEAK_MATCH_FLOOR) : relative;
}

// ---------------------------------------------------------------------------
// SQL
// ---------------------------------------------------------------------------

export const SEARCH_INDEX_SQL = `
  SELECT
    p.id,
    p.merchant_id,
    p.category_id,
    p.name,
    p.description,
    p.image_url,
    p.price,
    p.discounted_price,
    p.free_delivery,
    p.offer_label,
    COALESCE(p.requires_prescription, FALSE) AS requires_prescription,
    COALESCE(p.requires_review, FALSE) AS requires_review,
    COALESCE(p.metadata_json->>'brand', p.metadata_json->>'brand_name') AS brand,
    EXISTS (SELECT 1 FROM product_variant pv0 WHERE pv0.product_id = p.id) AS has_variants,
    COALESCE(s.inventory_enabled, FALSE) AS track_stock,
    CASE WHEN COALESCE(s.inventory_enabled, FALSE) = TRUE THEN 'tracked' ELSE 'untracked' END AS stock_mode,
    si.quantity AS inventory_quantity,
    c.name AS category_name,
    m.name AS merchant_name,
    m.type::text AS merchant_type,
    m.activity_type AS merchant_activity_type,
    m.image_url AS merchant_image_url,
    m.logo_url AS merchant_logo_url,
    COALESCE(m.is_open, FALSE) AS merchant_is_open,
    m.next_open_at AS merchant_next_open_at,
    m.display_priority AS merchant_display_priority,
    COALESCE(m.supports_pharmacy_workflow, FALSE) AS merchant_supports_pharmacy_workflow,
    COALESCE(pop.orders_count, 0)::int AS orders_count
  FROM product p
  JOIN merchant m ON m.id = p.merchant_id
  LEFT JOIN merchant_category c ON c.id = p.category_id
  LEFT JOIN inventory_settings s ON s.merchant_id = p.merchant_id
  LEFT JOIN store_inventory_item si
    ON si.merchant_id = p.merchant_id
   AND si.product_id = p.id
  LEFT JOIN (
    SELECT oi.product_id, COUNT(*)::int AS orders_count
    FROM order_item oi
    JOIN customer_order o ON o.id = oi.order_id
    WHERE oi.product_id IS NOT NULL
      AND o.status IN ('delivered', 'delivered_by_courier', 'completed', 'received_by_customer')
      AND o.created_at >= NOW() - INTERVAL '120 days'
    GROUP BY oi.product_id
  ) pop ON pop.product_id = p.id
  WHERE p.deleted_at IS NULL
    AND m.is_approved = TRUE
    AND COALESCE(m.is_disabled, FALSE) = FALSE
    AND p.is_available = TRUE
    AND (p.category_id IS NULL OR COALESCE(c.is_active, TRUE) = TRUE)
    AND (CASE
      WHEN s.inventory_enabled = TRUE AND s.daily_update_mode <> 'manual_override'
        AND s.show_all_without_auto_disable = FALSE
      THEN CASE WHEN COALESCE(si.manual_disabled, FALSE) OR COALESCE(si.auto_disabled, FALSE)
        OR COALESCE(si.stock_status, '') = 'manual_disabled'
        OR (si.stock_status = 'out_of_stock' AND s.auto_disable_out_of_stock = TRUE)
        THEN FALSE ELSE TRUE END
      ELSE TRUE END)
    AND (
      EXISTS (
        SELECT 1 FROM product_variant pv
        WHERE pv.product_id = p.id
          AND pv.is_available = TRUE
          AND (COALESCE(s.inventory_enabled, FALSE) = FALSE OR pv.stock_quantity > 0)
      )
      OR (
        NOT EXISTS (SELECT 1 FROM product_variant pv WHERE pv.product_id = p.id)
        AND (
          COALESCE(s.inventory_enabled, FALSE) = FALSE
          OR si.quantity IS NULL
          OR si.quantity > 0
        )
      )
    )
`;

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

function toNumberOrNull(value) {
  if (value === null || value === undefined || value === "") return null;
  const n = Number(value);
  return Number.isFinite(n) ? n : null;
}

function toIntOrNull(value) {
  const n = toNumberOrNull(value);
  return n === null ? null : Math.trunc(n);
}

function toIso(value) {
  if (!value) return null;
  if (value instanceof Date) return value.toISOString();
  return String(value);
}

function clampInt(value, { min, max, fallback }) {
  const n = Number(value);
  if (!Number.isFinite(n)) return fallback;
  return Math.max(min, Math.min(max, Math.trunc(n)));
}

function cleanDisplayName(name) {
  return String(name || "").replace(/\s+/g, " ").trim();
}

/** Display prices for one index row, with the active merchant offer applied. */
export function resolveDocPricing(row) {
  const price = toNumberOrNull(row.price) ?? 0;
  const overlay = row.active_offer
    ? buildCatalogOfferOverlay({ price }, row.active_offer)
    : null;
  const discountedRaw = overlay
    ? overlay.discounted_price
    : toNumberOrNull(row.discounted_price);
  const discountedPrice =
    discountedRaw != null && discountedRaw >= 0 ? Number(discountedRaw) : null;
  const finalPrice =
    discountedPrice != null && discountedPrice < price ? discountedPrice : price;
  return {
    price,
    discountedPrice,
    finalPrice,
    discounted: finalPrice < price,
    offerLabel: overlay ? overlay.offer_label : row.offer_label || null,
  };
}

function buildDoc(row) {
  const merchantActivity = String(
    row.merchant_activity_type || row.merchant_type || ""
  )
    .trim()
    .toLowerCase();
  const pricing = resolveDocPricing(row);
  const name = cleanDisplayName(row.name);
  const merchantName = cleanDisplayName(row.merchant_name);
  const prepared = prepareDoc({
    name,
    categoryName: row.category_name || "",
    description: row.description || "",
    brand: row.brand || "",
    merchantName,
  });
  return {
    id: Number(row.id),
    merchantId: Number(row.merchant_id),
    categoryId: toIntOrNull(row.category_id),
    name,
    nameKey: prepared.nameNorm,
    description: row.description || null,
    imageUrl: row.image_url || null,
    price: pricing.price,
    discountedPrice: pricing.discountedPrice,
    finalPrice: pricing.finalPrice,
    discounted: pricing.discounted,
    offerLabel: pricing.offerLabel,
    // Product's own values before any merchant offer (for re-pricing).
    baseDiscountedPrice: toNumberOrNull(row.discounted_price),
    baseOfferLabel: row.offer_label || null,
    freeDelivery: row.free_delivery === true,
    requiresPrescription: row.requires_prescription === true,
    requiresReview: row.requires_review === true,
    hasVariants: row.has_variants === true,
    trackStock: row.track_stock === true,
    stockMode: row.stock_mode || (row.track_stock === true ? "tracked" : "untracked"),
    stockQuantity: toIntOrNull(row.inventory_quantity),
    categoryName: row.category_name || null,
    popularity: Math.max(0, Number(row.orders_count) || 0),
    merchant: {
      id: Number(row.merchant_id),
      name: merchantName,
      type: row.merchant_type || null,
      activityType: merchantActivity || null,
      imageUrl: row.merchant_image_url || null,
      logoUrl: row.merchant_logo_url || null,
      isOpen: row.merchant_is_open === true,
      nextOpenAt: toIso(row.merchant_next_open_at),
      displayPriority: toIntOrNull(row.merchant_display_priority),
      supportsPharmacyWorkflow: row.merchant_supports_pharmacy_workflow === true,
    },
    activeOffer: row.active_offer || null,
    prepared,
  };
}

function compareDisplayPriority(a, b) {
  if (a === b) return 0;
  if (a == null) return 1;
  if (b == null) return -1;
  return a - b;
}

function displayPriorityBonus(priority) {
  if (priority == null || !Number.isFinite(priority)) return 0;
  return (6 - Math.min(Math.max(priority, 0), 5)) * 2;
}

function addVocab(vocab, key, display, weight) {
  if (!key) return;
  const hit = vocab.get(key);
  if (hit) {
    hit.weight += weight;
    return;
  }
  vocab.set(key, { key, display, weight });
}

/**
 * Builds an index object from already-loaded rows (pure; used by tests).
 */
export function buildIndexFromRows(rows = [], { version = null, builtAt = Date.now() } = {}) {
  const docs = [];
  const seenIds = new Set();
  for (const row of rows || []) {
    if (!row || row.id == null) continue;
    const id = Number(row.id);
    if (!Number.isFinite(id) || seenIds.has(id)) continue;
    seenIds.add(id);
    const doc = buildDoc(row);
    if (!doc.nameKey) continue;
    docs.push(doc);
  }

  const merchants = new Map();
  const nameVocab = new Map();
  const tokenVocab = new Map();
  for (const doc of docs) {
    const m = merchants.get(doc.merchantId);
    if (m) {
      m.productsCount += 1;
      m.popularity += doc.popularity;
    } else {
      merchants.set(doc.merchantId, {
        ...doc.merchant,
        productsCount: 1,
        popularity: doc.popularity,
        requiresPharmacy: false,
        prepared: prepareDoc({ name: doc.merchant.name }),
      });
    }
    addVocab(nameVocab, doc.nameKey, doc.name, 1 + doc.popularity);
    for (const word of doc.name.split(/\s+/)) {
      const key = normalizeArabic(word);
      if (!key || key.includes(" ") || key.length < 2 || /^\d+$/.test(key)) continue;
      addVocab(tokenVocab, key, word, 1 + doc.popularity);
    }
  }

  return {
    buildId: `${builtAt}:${Math.random().toString(36).slice(2, 8)}`,
    version: version == null ? null : String(version),
    builtAt,
    docs,
    merchants,
    nameVocab,
    tokenVocab,
    cache: new Map(),
  };
}

// ---------------------------------------------------------------------------
// Filtering / scoring
// ---------------------------------------------------------------------------

function normalizeExclusions(list) {
  if (!list) return [];
  const raw = Array.isArray(list) ? list : String(list).split(",");
  return [
    ...new Set(
      raw.map((v) => String(v || "").trim().toLowerCase()).filter(Boolean)
    ),
  ].sort();
}

function isDocExcluded(doc, exclusions, merchantType) {
  if (merchantType && String(doc.merchant.type || "").toLowerCase() !== merchantType) {
    return true;
  }
  if (!exclusions.length) return false;
  const activity = String(doc.merchant.activityType || "").toLowerCase();
  if (activity && exclusions.includes(activity)) return true;
  if (
    exclusions.includes("pharmacy") &&
    (doc.requiresPrescription || doc.merchant.supportsPharmacyWorkflow)
  ) {
    return true;
  }
  return false;
}

function isMerchantExcluded(merchant, exclusions, merchantType) {
  if (merchantType && String(merchant.type || "").toLowerCase() !== merchantType) {
    return true;
  }
  if (!exclusions.length) return false;
  const activity = String(merchant.activityType || "").toLowerCase();
  if (activity && exclusions.includes(activity)) return true;
  return exclusions.includes("pharmacy") && merchant.supportsPharmacyWorkflow === true;
}

function rankScore(doc, relevance) {
  return (
    relevance +
    Math.log(1 + doc.popularity) * 4 +
    (doc.merchant.isOpen ? 12 : 0) +
    displayPriorityBonus(doc.merchant.displayPriority) +
    (doc.imageUrl ? 3 : 0) +
    (doc.discounted ? 2 : 0)
  );
}

function scoreDocs(index, prepared, exclusions, merchantType) {
  const hits = [];
  let top = 0;
  for (const doc of index.docs) {
    if (isDocExcluded(doc, exclusions, merchantType)) continue;
    const relevance = scoreMatch(prepared, doc.prepared);
    if (relevance <= 0) continue;
    if (relevance > top) top = relevance;
    hits.push({ doc, relevance });
  }
  return { hits, top };
}

function cacheGet(index, key) {
  const hit = index.cache.get(key);
  if (hit === undefined) return undefined;
  index.cache.delete(key);
  index.cache.set(key, hit);
  return hit;
}

function cacheSet(index, key, value) {
  index.cache.set(key, value);
  if (index.cache.size > QUERY_CACHE_MAX) {
    const oldest = index.cache.keys().next().value;
    index.cache.delete(oldest);
  }
}

// ---------------------------------------------------------------------------
// Suggest
// ---------------------------------------------------------------------------

function groupProducts(entries) {
  const groups = new Map();
  for (const { doc, relevance } of entries) {
    let g = groups.get(doc.nameKey);
    if (!g) {
      g = {
        key: doc.nameKey,
        relevance: 0,
        popularity: 0,
        anyOpen: false,
        displayPriority: null,
        merchants: new Map(),
        spellings: new Map(),
        minPrice: null,
        imageUrl: null,
        imageRank: -Infinity,
        firstDoc: doc,
      };
      groups.set(doc.nameKey, g);
    }
    if (relevance > g.relevance) g.relevance = relevance;
    g.popularity += doc.popularity;
    if (doc.merchant.isOpen) g.anyOpen = true;
    if (compareDisplayPriority(doc.merchant.displayPriority, g.displayPriority) < 0) {
      g.displayPriority = doc.merchant.displayPriority;
    }
    if (!g.merchants.has(doc.merchantId)) g.merchants.set(doc.merchantId, doc);
    g.spellings.set(doc.name, (g.spellings.get(doc.name) || 0) + 1);
    if (g.minPrice == null || doc.finalPrice < g.minPrice) g.minPrice = doc.finalPrice;
    if (doc.imageUrl) {
      const imageRank = doc.popularity + (doc.merchant.isOpen ? 1000000 : 0);
      if (imageRank > g.imageRank) {
        g.imageRank = imageRank;
        g.imageUrl = doc.imageUrl;
      }
    }
  }
  return [...groups.values()];
}

function groupRank(g) {
  const dp = Number(g.displayPriority);
  const pinned = Number.isFinite(dp) && dp > 0 ? (6 - Math.min(dp, 5)) * 2 : 0;
  return (
    g.relevance +
    Math.log1p(Math.max(0, Number(g.popularity) || 0)) * 6 +
    (g.anyOpen ? 8 : 0) +
    pinned
  );
}

function compareGroups(a, b) {
  // Blend relevance with popularity so the most ordered "جبن موزريلا" beats a
  // rarely ordered shorter name with the same prefix match.
  const ra = groupRank(a);
  const rb = groupRank(b);
  if (rb !== ra) return rb - ra;
  if (b.relevance !== a.relevance) return b.relevance - a.relevance;
  if (b.popularity !== a.popularity) return b.popularity - a.popularity;
  if (a.anyOpen !== b.anyOpen) return a.anyOpen ? -1 : 1;
  const dp = compareDisplayPriority(a.displayPriority, b.displayPriority);
  if (dp !== 0) return dp;
  return a.key.localeCompare(b.key);
}

function mostCommonSpelling(spellings) {
  let best = null;
  let bestCount = -1;
  for (const [text, count] of spellings) {
    if (count > bestCount) {
      best = text;
      bestCount = count;
    }
  }
  return best;
}

function groupToSuggestion(g, kind) {
  const storesCount = g.merchants.size;
  const out = {
    kind,
    text: mostCommonSpelling(g.spellings),
    storesCount,
    minPrice: g.minPrice,
    imageUrl: g.imageUrl,
    merchantName: null,
  };
  if (storesCount === 1) {
    const doc = [...g.merchants.values()][0];
    out.merchantName = doc.merchant.name;
    out.merchantId = doc.merchantId;
    out.productId = doc.id;
    out.categoryId = doc.categoryId;
  }
  return out;
}

function popularSuggestions(index, limit, exclusions, merchantType) {
  const entries = [];
  for (const doc of index.docs) {
    if (isDocExcluded(doc, exclusions, merchantType)) continue;
    entries.push({ doc, relevance: 0 });
  }
  const groups = groupProducts(entries);
  groups.sort((a, b) => {
    if (b.popularity !== a.popularity) return b.popularity - a.popularity;
    if (a.anyOpen !== b.anyOpen) return a.anyOpen ? -1 : 1;
    if (Boolean(b.imageUrl) !== Boolean(a.imageUrl)) return b.imageUrl ? 1 : -1;
    const dp = compareDisplayPriority(a.displayPriority, b.displayPriority);
    if (dp !== 0) return dp;
    return b.merchants.size - a.merchants.size || a.key.localeCompare(b.key);
  });
  return groups.slice(0, limit).map((g) => groupToSuggestion(g, "popular"));
}

function categorySuggestions(index, prepared, exclusions, merchantType) {
  const groups = new Map();
  for (const doc of index.docs) {
    if (!doc.categoryName || isDocExcluded(doc, exclusions, merchantType)) continue;
    const key = doc.prepared.categoryNorm;
    if (!key) continue;
    let g = groups.get(key);
    if (!g) {
      g = { key, spellings: new Map(), merchants: new Set(), popularity: 0, relevance: null };
      groups.set(key, g);
    }
    g.spellings.set(doc.categoryName, (g.spellings.get(doc.categoryName) || 0) + 1);
    g.merchants.add(doc.merchantId);
    g.popularity += doc.popularity;
  }
  const minRelevance = 60 * prepared.tokens.length;
  const out = [];
  for (const g of groups.values()) {
    const relevance = scoreMatch(prepared, prepareDoc({ name: mostCommonSpelling(g.spellings) }));
    if (relevance < minRelevance) continue;
    out.push({ ...g, relevance });
  }
  out.sort(
    (a, b) =>
      b.relevance - a.relevance ||
      b.merchants.size - a.merchants.size ||
      b.popularity - a.popularity
  );
  return out.slice(0, MAX_CATEGORY_SUGGESTIONS).map((g) => ({
    kind: "category",
    text: mostCommonSpelling(g.spellings),
    storesCount: g.merchants.size,
  }));
}

function matchingMerchants(index, prepared, exclusions, merchantType, { minRelevancePerToken = 60 } = {}) {
  const minRelevance = minRelevancePerToken * prepared.tokens.length;
  const out = [];
  for (const merchant of index.merchants.values()) {
    if (isMerchantExcluded(merchant, exclusions, merchantType)) continue;
    const relevance = scoreMatch(prepared, merchant.prepared);
    if (relevance < minRelevance) continue;
    out.push({ merchant, relevance });
  }
  out.sort(
    (a, b) =>
      b.relevance - a.relevance ||
      (a.merchant.isOpen === b.merchant.isOpen ? 0 : a.merchant.isOpen ? -1 : 1) ||
      compareDisplayPriority(a.merchant.displayPriority, b.merchant.displayPriority) ||
      b.merchant.popularity - a.merchant.popularity
  );
  return out;
}

export function suggestFromIndex(index, query, opts = {}) {
  const limit = clampInt(opts.limit, {
    min: 1,
    max: SUGGEST_MAX_LIMIT,
    fallback: SUGGEST_DEFAULT_LIMIT,
  });
  const exclusions = normalizeExclusions(opts.excludeActivityTypes);
  const merchantType = opts.merchantType ? String(opts.merchantType).trim().toLowerCase() : null;
  const text = clampQuery(query);
  const prepared = prepareQuery(text);
  const cacheKey = `s|${prepared.normalized}|${limit}|${exclusions.join(",")}|${merchantType || ""}`;
  const cached = cacheGet(index, cacheKey);
  if (cached) return cached;

  let suggestions;
  if (prepared.normalized.replace(/ /g, "").length < 2) {
    suggestions = popularSuggestions(index, limit, exclusions, merchantType);
  } else {
    const { hits, top } = scoreDocs(index, prepared, exclusions, merchantType);
    const cutoff = cutoffFor(top, SUGGEST_RELATIVE_CUTOFF);
    const groups = groupProducts(hits.filter((h) => h.relevance >= cutoff));
    groups.sort(compareGroups);
    const products = groups.slice(0, limit).map((g) => groupToSuggestion(g, "product"));
    const stores = matchingMerchants(index, prepared, exclusions, merchantType)
        .slice(0, MAX_STORE_SUGGESTIONS)
        .map(({ merchant }) => ({
          kind: "store",
          text: merchant.name,
          merchantId: merchant.id,
          imageUrl: merchant.logoUrl || merchant.imageUrl || null,
          isOpen: merchant.isOpen,
          activityType: merchant.activityType,
        }));
    // "مسلكي" names a store: show the store first when products only match
    // weakly (typos).
    const storesFirst = stores.length > 0 && top < STRONG_MATCH_RELEVANCE;
    suggestions = storesFirst ? [...stores, ...products] : [...products];
    suggestions.push(...categorySuggestions(index, prepared, exclusions, merchantType));
    if (!storesFirst) suggestions.push(...stores);
  }
  const result = { query: text, suggestions };
  cacheSet(index, cacheKey, result);
  return result;
}

// ---------------------------------------------------------------------------
// Search
// ---------------------------------------------------------------------------

function closestVocab(vocab, key, maxDistance) {
  let best = null;
  for (const entry of vocab.values()) {
    if (Math.abs(entry.key.length - key.length) > maxDistance) continue;
    const d = damerauLevenshtein(key, entry.key, maxDistance);
    if (d > maxDistance || d === 0) continue;
    if (!best || d < best.distance || (d === best.distance && entry.weight > best.entry.weight)) {
      best = { entry, distance: d };
    }
  }
  return best;
}

function maxDistanceFor(len) {
  if (len >= 6) return 2;
  if (len >= 3) return 1;
  return 0;
}

/** Closest indexed name / per-token correction for a query with no results. */
export function findDidYouMean(index, query) {
  const normalized = normalizeArabic(clampQuery(query));
  if (!normalized || normalized.length < 3) return null;
  const whole = closestVocab(index.nameVocab, normalized, maxDistanceFor(normalized.length));
  if (whole) return whole.entry.display;
  const tokens = normalized.split(" ");
  let changed = false;
  const corrected = tokens.map((token) => {
    if (index.tokenVocab.has(token)) return index.tokenVocab.get(token).display;
    const limit = maxDistanceFor(token.length);
    if (!limit) return token;
    const hit = closestVocab(index.tokenVocab, token, limit);
    if (!hit) return token;
    changed = true;
    return hit.entry.display;
  });
  return changed ? corrected.join(" ") : null;
}

function rankedSearch(index, text, exclusions, merchantType) {
  const prepared = prepareQuery(text);
  if (!prepared.tokens.length) return { prepared, ranked: [] };
  const { hits, top } = scoreDocs(index, prepared, exclusions, merchantType);
  const cutoff = cutoffFor(top, SEARCH_RELATIVE_CUTOFF);
  const ranked = hits
    .filter((h) => h.relevance >= cutoff)
    .map((h) => ({ ...h, score: Math.round(rankScore(h.doc, h.relevance) * 100) / 100 }))
    .sort((a, b) => b.score - a.score || b.relevance - a.relevance || b.doc.id - a.doc.id);
  return { prepared, ranked };
}

function storeEntry(merchant) {
  return {
    id: merchant.id,
    name: merchant.name,
    imageUrl: merchant.imageUrl,
    logoUrl: merchant.logoUrl,
    isOpen: merchant.isOpen,
    activityType: merchant.activityType,
  };
}

/**
 * Ranked product hits (docs + score) for one page. Enrichment to the public
 * item JSON happens in search.service.js.
 */
export function searchFromIndex(index, query, opts = {}) {
  const limit = clampInt(opts.limit, {
    min: 1,
    max: SEARCH_MAX_LIMIT,
    fallback: SEARCH_DEFAULT_LIMIT,
  });
  const offset = clampInt(opts.offset, { min: 0, max: 100_000, fallback: 0 });
  const exclusions = normalizeExclusions(opts.excludeActivityTypes);
  const merchantType = opts.merchantType ? String(opts.merchantType).trim().toLowerCase() : null;
  const text = clampQuery(query);

  const cacheKey = `p|${normalizeArabic(text)}|${exclusions.join(",")}|${merchantType || ""}`;
  let computed = cacheGet(index, cacheKey);
  if (!computed) {
    let { prepared, ranked } = rankedSearch(index, text, exclusions, merchantType);
    let correctedQuery = null;
    let didYouMean = null;
    let storePrepared = prepared;
    let stores = prepared.tokens.length
      ? matchingMerchants(index, prepared, exclusions, merchantType)
      : [];
    if (!ranked.length && !stores.length) {
      const suggestion = findDidYouMean(index, text);
      if (suggestion && normalizeArabic(suggestion) !== prepared.normalized) {
        const retry = rankedSearch(index, suggestion, exclusions, merchantType);
        if (retry.ranked.length) {
          ranked = retry.ranked;
          correctedQuery = suggestion;
          didYouMean = suggestion;
          storePrepared = retry.prepared;
          stores = matchingMerchants(index, storePrepared, exclusions, merchantType);
        }
      }
    }
    computed = {
      // Cap what is cached: broad queries can match thousands of products.
      ranked: ranked.slice(0, MAX_CACHED_HITS),
      total: ranked.length,
      correctedQuery,
      didYouMean,
      stores: stores.slice(0, MAX_SEARCH_STORES).map(({ merchant }) => storeEntry(merchant)),
    };
    cacheSet(index, cacheKey, computed);
  }

  const total = Math.min(computed.total ?? computed.ranked.length, computed.ranked.length);
  const page = computed.ranked.slice(offset, offset + limit);
  const nextOffset = offset + page.length < total ? offset + page.length : null;
  return {
    query: text,
    correctedQuery: computed.correctedQuery,
    didYouMean: computed.didYouMean,
    stores: offset === 0 ? computed.stores : [],
    hits: page.map(({ doc, relevance, score }) => ({ doc, relevance, score })),
    pagination: { limit, offset, nextOffset, total },
  };
}

// ---------------------------------------------------------------------------
// Live index (lazy refresh, single flight)
// ---------------------------------------------------------------------------

async function defaultLoadRows() {
  const [{ q }, offersRepo] = await Promise.all([
    import("../../config/db.js"),
    import("../owner/merchant-offers.repo.js"),
  ]);
  const result = await q(SEARCH_INDEX_SQL);
  const rows = result.rows || [];
  // Attach the latest eligible merchant offer per product (same rule as the
  // store catalog) so suggestion prices and the "discounted" signal are exact.
  const byMerchant = new Map();
  for (const row of rows) {
    const key = Number(row.merchant_id);
    if (!byMerchant.has(key)) byMerchant.set(key, []);
    byMerchant.get(key).push(Number(row.id));
  }
  const rowById = new Map(rows.map((row) => [Number(row.id), row]));
  const merchantIds = [...byMerchant.keys()];
  const concurrency = 4;
  for (let i = 0; i < merchantIds.length; i += concurrency) {
    const slice = merchantIds.slice(i, i + concurrency);
    const results = await Promise.all(
      slice.map((merchantId) =>
        offersRepo
          .listLatestEligibleOffersByProductIds({
            merchantId,
            productIds: byMerchant.get(merchantId),
          })
          .catch(() => [])
      )
    );
    for (const offers of results) {
      for (const offer of offers || []) {
        const row = rowById.get(Number(offer.product_id));
        if (row) row.active_offer = offer;
      }
    }
  }
  return rows;
}

async function defaultGetVersion() {
  const repo = await import("../merchants/merchants.repo.js");
  return repo.getMerchantBrowseVersionValue();
}

export function createSearchIndexManager({
  loadRows = defaultLoadRows,
  getVersion = defaultGetVersion,
  now = () => Date.now(),
  maxAgeMs = INDEX_MAX_AGE_MS,
  versionCheckMs = VERSION_CHECK_INTERVAL_MS,
  logger = console,
} = {}) {
  let current = null;
  let building = null;
  let lastVersionCheckAt = 0;
  let versionCheck = null;
  let nextRebuildAllowedAt = 0;
  let lastError = null;

  function rebuild() {
    if (building) return building;
    building = (async () => {
      const [version, rows] = await Promise.all([
        withTimeout(
          Promise.resolve().then(() => getVersion()),
          VERSION_READ_TIMEOUT_MS
        ).catch(() => null),
        loadRows(),
      ]);
      const builtAt = now();
      current = buildIndexFromRows(rows, { version, builtAt });
      lastVersionCheckAt = builtAt;
      return current;
    })()
      .catch((error) => {
        lastError = error;
        nextRebuildAllowedAt = now() + FAILED_REBUILD_BACKOFF_MS;
        if (current) {
          logger?.warn?.("[catalog-search] index refresh failed; serving previous index", {
            error: error?.message || String(error),
          });
          return current;
        }
        throw error;
      })
      .finally(() => {
        building = null;
      });
    return building;
  }

  function scheduleRebuild() {
    if (building || now() < nextRebuildAllowedAt) return;
    rebuild().catch(() => {});
  }

  function checkVersionInBackground() {
    if (versionCheck || !current) return;
    lastVersionCheckAt = now();
    const builtFor = current;
    versionCheck = Promise.resolve()
      .then(() => getVersion())
      .then((version) => {
        if (version == null || current !== builtFor) return;
        if (String(version) === String(builtFor.version)) return;
        // Orders bump the catalog version constantly; rebuild at most every
        // MIN_REBUILD_INTERVAL_MS. The next check after that picks it up.
        if (now() - builtFor.builtAt < MIN_REBUILD_INTERVAL_MS) return;
        scheduleRebuild();
      })
      .catch(() => {})
      .finally(() => {
        versionCheck = null;
      });
  }

  async function getIndex() {
    if (!current) {
      // Cold process: respect the failure backoff instead of hammering the DB.
      if (!building && lastError && now() < nextRebuildAllowedAt) throw lastError;
      return rebuild();
    }
    const t = now();
    if (t - current.builtAt > maxAgeMs) {
      scheduleRebuild();
    } else if (t - lastVersionCheckAt >= versionCheckMs) {
      checkVersionInBackground();
    }
    return current;
  }

  return {
    getIndex,
    rebuild,
    /** Replaces the live index (tests / warmup). */
    setRows(rows, { version = null } = {}) {
      current = buildIndexFromRows(rows, { version, builtAt: now() });
      lastVersionCheckAt = now();
      return current;
    },
    peek() {
      return current;
    },
    async suggest(query, opts = {}) {
      return suggestFromIndex(await getIndex(), query, opts);
    },
    async search(query, opts = {}) {
      return searchFromIndex(await getIndex(), query, opts);
    },
  };
}

const defaultManager = createSearchIndexManager();

/**
 * Builds the index. With { rows } the rows are injected (no DB) and the
 * resulting index becomes the live one; without, it is loaded from the DB.
 */
export async function buildIndex({ rows, version = null } = {}) {
  if (Array.isArray(rows)) return defaultManager.setRows(rows, { version });
  return defaultManager.rebuild();
}

export function getSearchIndex() {
  return defaultManager.getIndex();
}

const docsByIdCache = new WeakMap();

/** Orderable docs for the given product ids (missing = not orderable now). */
export async function lookupDocs(ids = []) {
  const index = await defaultManager.getIndex();
  let byId = docsByIdCache.get(index);
  if (!byId) {
    byId = new Map(index.docs.map((doc) => [Number(doc.id), doc]));
    docsByIdCache.set(index, byId);
  }
  const found = [];
  const missingIds = [];
  for (const id of ids) {
    const doc = byId.get(Number(id));
    if (doc) found.push(doc);
    else missingIds.push(Number(id));
  }
  return { found, missingIds };
}

export function suggest(query, opts = {}) {
  return defaultManager.suggest(query, opts);
}

export function search(query, opts = {}) {
  return defaultManager.search(query, opts);
}
