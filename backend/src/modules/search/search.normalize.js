/**
 * Pure text helpers for the customer catalog search (no DB / no IO).
 *
 * - normalizeArabic: folds Arabic letter variants, strips tashkeel/tatweel,
 *   converts Arabic-Indic/Persian digits, lowercases Latin and removes
 *   punctuation so "جبنة"/"جبنه" and "أرز"/"ارز" compare equal.
 * - tokenize / expandQueryToken / buildDocTokens: token lists with the
 *   definite-article ("ال", "وال", "بال", "لل") and feminine "ه" variants.
 * - damerauLevenshtein: bounded edit distance with early exit.
 * - SYNONYM_GROUPS: small English/Arabic/Iraqi transliteration map applied on
 *   the query side only.
 * - scoreMatch: per-document relevance used by search.index.js.
 */

export const MAX_QUERY_LENGTH = 80;

const TASHKEEL_RE = /[ً-ٰٟۖ-ۭ]/g;
const TATWEEL_RE = /ـ/g;
const ALEF_RE = /[أإآٱ]/g; // أ إ آ ٱ
const NON_WORD_RE = /[^\p{L}\p{N}]+/gu;
const DIGIT_LETTER_BOUNDARY_RE = /(\d)(?=[^\d\s])|([^\d\s])(?=\d)/g;

function foldDigits(text) {
  let out = "";
  for (const ch of text) {
    const code = ch.charCodeAt(0);
    if (code >= 0x0660 && code <= 0x0669) {
      out += String.fromCharCode(48 + (code - 0x0660));
    } else if (code >= 0x06f0 && code <= 0x06f9) {
      out += String.fromCharCode(48 + (code - 0x06f0));
    } else {
      out += ch;
    }
  }
  return out;
}

export function normalizeArabic(text) {
  if (text === null || text === undefined) return "";
  let out = String(text);
  if (!out) return "";
  try {
    out = out.normalize("NFKC");
  } catch (_) {
    // keep raw text
  }
  out = out
    .replace(TASHKEEL_RE, "")
    .replace(TATWEEL_RE, "")
    .replace(ALEF_RE, "ا") // ا
    .replace(/ى/g, "ي") // ى → ي
    .replace(/ی/g, "ي") // Persian ی → ي
    .replace(/ک/g, "ك") // Persian ک → ك
    .replace(/ؤ/g, "و") // ؤ → و
    .replace(/ئ/g, "ي") // ئ → ي
    .replace(/ة/g, "ه") // ة → ه
    // Iraqi / Persian / Kurdish keyboard letters.
    .replace(/چ/g, "ج")
    .replace(/پ/g, "ب")
    .replace(/[ڤڨ]/g, "ف")
    .replace(/گ/g, "ك")
    .replace(/ژ/g, "ز")
    .replace(/[ھہەۃ]/g, "ه")
    .replace(/ۆ/g, "و")
    .replace(/ێ/g, "ي");
  out = foldDigits(out).toLowerCase();
  out = out.replace(NON_WORD_RE, " ");
  out = out.replace(DIGIT_LETTER_BOUNDARY_RE, (m, d, l) => `${d || l} `);
  return out.replace(/\s+/g, " ").trim();
}

export function tokenize(text) {
  const normalized = normalizeArabic(text);
  if (!normalized) return [];
  return normalized.split(" ").filter(Boolean);
}

const ARTICLE_PREFIXES = ["وال", "بال", "لل", "ال"]; // وال بال لل ال

/** Removes a leading definite article from tokens of length >= 4. */
export function stripArticle(token) {
  const t = String(token || "");
  if (t.length < 4) return null;
  for (const prefix of ARTICLE_PREFIXES) {
    if (t.startsWith(prefix) && t.length - prefix.length >= 2) {
      return t.slice(prefix.length);
    }
  }
  return null;
}

/** "جبنه" → "جبن", "تفاحه" → "تفاح" (feminine/singulative ending). */
export function stripFeminine(token) {
  const t = String(token || "");
  if (t.length >= 4 && t.endsWith("ه") && /[؀-ۿ]/.test(t)) {
    return t.slice(0, -1);
  }
  return null;
}

/** Token variants (original first) used on both doc and query sides. */
export function tokenVariants(token) {
  const out = [token];
  const noArticle = stripArticle(token);
  if (noArticle && !out.includes(noArticle)) out.push(noArticle);
  for (const base of [...out]) {
    const noFem = stripFeminine(base);
    if (noFem && !out.includes(noFem)) out.push(noFem);
  }
  return out;
}

/** Normalized tokens plus their article/feminine variants (flat, unique). */
export function tokenizeWithVariants(text) {
  const out = [];
  const seen = new Set();
  for (const token of tokenize(text)) {
    for (const v of tokenVariants(token)) {
      if (!seen.has(v)) {
        seen.add(v);
        out.push(v);
      }
    }
  }
  return out;
}

// ---------------------------------------------------------------------------
// Synonyms / transliterations (query side only)
// ---------------------------------------------------------------------------

export const SYNONYM_GROUPS = Object.freeze([
  ["pepsi", "بيبسي", "ببسي"],
  ["cola", "كولا", "coca", "كوكا"],
  ["nescafe", "نسكافيه", "نسكافي"],
  ["coffee", "قهوه", "كوفي"],
  ["cheese", "جبن", "جبنه"],
  ["milk", "حليب"],
  ["rice", "رز", "ارز", "تمن"],
  ["mozzarella", "موزريلا", "موزاريلا", "موتزاريلا"],
  ["chips", "شيبس", "جبس"],
  ["water", "ماء", "مي", "مياه", "ماي"],
  ["juice", "عصير"],
  ["chicken", "دجاج", "جاج"],
  ["tuna", "تونه", "تونا"],
  ["oil", "زيت"],
  ["sugar", "سكر"],
  ["tea", "شاي", "جاي"],
  ["bread", "خبز", "صمون"],
  ["yogurt", "yoghurt", "لبن", "روب", "زبادي"],
  ["egg", "eggs", "بيض"],
  ["tissue", "tissues", "كلينكس", "مناديل", "محارم"],
]);

const SYNONYM_INDEX = (() => {
  const map = new Map();
  for (const group of SYNONYM_GROUPS) {
    const normalized = [...new Set(group.map((w) => normalizeArabic(w)).filter(Boolean))];
    for (const word of normalized) {
      const set = map.get(word) || new Set();
      for (const other of normalized) if (other !== word) set.add(other);
      map.set(word, set);
    }
  }
  return map;
})();

export function synonymsFor(token) {
  const hit = SYNONYM_INDEX.get(String(token || ""));
  return hit ? [...hit] : [];
}

// ---------------------------------------------------------------------------
// Edit distance
// ---------------------------------------------------------------------------

/**
 * Optimal-string-alignment Damerau-Levenshtein distance. Returns max + 1 as
 * soon as the distance is known to exceed `max`.
 */
export function damerauLevenshtein(a, b, max = 2) {
  const s = String(a || "");
  const t = String(b || "");
  if (s === t) return 0;
  const limit = Number.isFinite(max) ? Math.max(0, max) : Infinity;
  const n = s.length;
  const m = t.length;
  if (Math.abs(n - m) > limit) return limit + 1;
  if (n === 0) return m <= limit ? m : limit + 1;
  if (m === 0) return n <= limit ? n : limit + 1;

  let prevPrev = new Array(m + 1).fill(0);
  let prev = new Array(m + 1);
  let curr = new Array(m + 1);
  for (let j = 0; j <= m; j += 1) prev[j] = j;

  for (let i = 1; i <= n; i += 1) {
    curr[0] = i;
    let rowMin = curr[0];
    const si = s.charCodeAt(i - 1);
    for (let j = 1; j <= m; j += 1) {
      const tj = t.charCodeAt(j - 1);
      const cost = si === tj ? 0 : 1;
      let v = Math.min(prev[j] + 1, curr[j - 1] + 1, prev[j - 1] + cost);
      if (
        i > 1 &&
        j > 1 &&
        si === t.charCodeAt(j - 2) &&
        s.charCodeAt(i - 2) === tj
      ) {
        v = Math.min(v, prevPrev[j - 2] + 1);
      }
      curr[j] = v;
      if (v < rowMin) rowMin = v;
    }
    if (rowMin > limit) return limit + 1;
    const tmp = prevPrev;
    prevPrev = prev;
    prev = curr;
    curr = tmp;
  }
  const d = prev[m];
  return d <= limit ? d : limit + 1;
}

// ---------------------------------------------------------------------------
// Query / document preparation
// ---------------------------------------------------------------------------

const VARIANT_WEIGHT = Object.freeze({
  original: 1,
  article: 0.95,
  feminine: 0.92,
  synonym: 0.85,
});

const MAX_QUERY_TOKENS = 8;

export function clampQuery(query) {
  return String(query ?? "").trim().slice(0, MAX_QUERY_LENGTH);
}

/**
 * Prepares a raw query (or an array of tokens) for scoring.
 * Returns { normalized, compact, tokens: [{ text, isLast, variants: [{form, weight}] }] }.
 */
export function prepareQuery(input) {
  const raw = Array.isArray(input) ? input.join(" ") : clampQuery(input);
  const normalized = normalizeArabic(raw);
  const baseTokens = normalized
    ? normalized.split(" ").filter(Boolean).slice(0, MAX_QUERY_TOKENS)
    : [];
  const tokens = baseTokens.map((text, idx) => {
    const variants = [];
    const seen = new Set();
    const add = (form, weight, exactOnly = false) => {
      if (!form || seen.has(form)) return;
      seen.add(form);
      variants.push({ form, weight, exactOnly });
    };
    add(text, VARIANT_WEIGHT.original);
    const noArticle = stripArticle(text);
    if (noArticle) add(noArticle, VARIANT_WEIGHT.article);
    for (const base of [text, noArticle].filter(Boolean)) {
      const noFem = stripFeminine(base);
      if (noFem) add(noFem, VARIANT_WEIGHT.feminine);
    }
    for (const v of [...variants]) {
      // Synonyms only match whole words: "ماء"→"ماي" must not prefix-match
      // "مايونيز".
      for (const syn of synonymsFor(v.form)) add(syn, VARIANT_WEIGHT.synonym, true);
    }
    return { text, isLast: idx === baseTokens.length - 1, variants };
  });
  return {
    normalized,
    compact: normalized.replace(/ /g, ""),
    tokens,
  };
}

function uniqueTokens(text, { withVariants = true, maxChars = 0 } = {}) {
  let value = text == null ? "" : String(text);
  if (maxChars > 0 && value.length > maxChars) value = value.slice(0, maxChars);
  return withVariants ? tokenizeWithVariants(value) : tokenize(value);
}

/**
 * Pre-normalizes the searchable fields of one product.
 * Input: { name, categoryName, description, brand, merchantName }.
 */
export function prepareDoc({
  name = "",
  categoryName = "",
  description = "",
  brand = "",
  merchantName = "",
} = {}) {
  const nameNorm = normalizeArabic(name);
  const nameBase = nameNorm ? nameNorm.split(" ") : [];
  // Variants for every name token keep the token's position for the
  // "match starts at the first word" bonus.
  const nameTokens = [];
  nameBase.forEach((token, position) => {
    for (const form of tokenVariants(token)) nameTokens.push({ form, position });
  });
  const extra = `${brand || ""} ${description || ""}`;
  return {
    nameNorm,
    nameCompact: nameNorm.replace(/ /g, ""),
    nameWordCount: nameBase.length,
    nameTokens,
    categoryNorm: normalizeArabic(categoryName),
    categoryTokens: uniqueTokens(categoryName),
    extraTokens: uniqueTokens(extra, { maxChars: 240 }),
    merchantNorm: normalizeArabic(merchantName),
    merchantTokens: uniqueTokens(merchantName),
  };
}

// ---------------------------------------------------------------------------
// Scoring
// ---------------------------------------------------------------------------

export const FIELD_FACTOR = Object.freeze({
  name: 1,
  category: 0.5,
  extra: 0.3,
  merchant: 0.4,
});

function fuzzyLimitFor(len) {
  if (len >= 7) return 2;
  if (len >= 4) return 1;
  return 0;
}

/**
 * Best score of one query form against one doc token.
 * full=false disables fuzzy matching (cheap fields such as descriptions).
 */
export function scoreTokenPair(q, d, isLast, { fuzzy = true } = {}) {
  if (!q || !d) return 0;
  if (d === q) return 100;
  if (d.startsWith(q)) return isLast ? 80 : 70;
  const digitsOnly = /^\d+$/.test(q);
  // A 3-letter infix is usually another word in Arabic ("بيض" in "ابيض").
  if (!digitsOnly && q.length >= 4 && d.includes(q)) return 45;
  if (!fuzzy || digitsOnly) return 0;
  // Short Arabic words are dense: one substitution lands on another real
  // word (شيبس/بيبسي, حليب/حبيب). Require the first letter for short words.
  if (q.length < 6 && q[0] !== d[0]) return 0;
  const limit = fuzzyLimitFor(q.length);
  if (limit > 0) {
    if (damerauLevenshtein(q, d, limit) <= limit) return 35;
    if (isLast && q.length >= 5 && d.length > q.length) {
      // Prefix-fuzzy for the word being typed: "موزرل" ~ "موزري|لا".
      for (let len = q.length; len <= q.length + 1; len += 1) {
        if (len >= d.length) continue;
        if (damerauLevenshtein(q, d.slice(0, len), 1) <= 1) return 35;
      }
    }
  }
  return 0;
}

function bestInTokenList(token, list, { fuzzy = true } = {}) {
  let best = 0;
  for (const variant of token.variants) {
    for (const d of list) {
      const raw = variant.exactOnly
        ? (d === variant.form ? 100 : 0)
        : scoreTokenPair(variant.form, d, token.isLast, { fuzzy });
      const s = raw * variant.weight;
      if (s > best) best = s;
      if (best >= 100) return best;
    }
  }
  return best;
}

function bestInName(token, doc) {
  let best = 0;
  let position = -1;
  for (const variant of token.variants) {
    for (const nt of doc.nameTokens) {
      const raw = variant.exactOnly
        ? (nt.form === variant.form ? 100 : 0)
        : scoreTokenPair(variant.form, nt.form, token.isLast);
      const s = raw * variant.weight;
      if (s > best || (s === best && s > 0 && nt.position < position)) {
        best = s;
        position = nt.position;
      }
    }
  }
  // Compact name ("كوكاكولا" vs "كوكا كولا").
  if (best < 40) {
    for (const variant of token.variants) {
      if (
        !variant.exactOnly &&
        variant.form.length >= 4 &&
        !/^\d+$/.test(variant.form) &&
        doc.nameCompact.includes(variant.form)
      ) {
        const s = 40 * variant.weight;
        if (s > best) {
          best = s;
          position = doc.nameCompact.startsWith(variant.form) ? 0 : 1;
        }
      }
    }
  }
  return { score: best, position };
}

/**
 * Relevance of a document for a query; 0 means "not a match".
 * queryTokens: a prepared query (prepareQuery), a raw string or an array of
 * strings. doc: prepareDoc() output.
 */
export function scoreMatch(queryTokens, doc) {
  const query =
    queryTokens && Array.isArray(queryTokens.tokens)
      ? queryTokens
      : prepareQuery(queryTokens);
  if (!doc || !query.tokens.length) return 0;

  let total = 0;
  let allInName = true;
  let productFieldMatches = 0;
  let firstTokenPosition = -1;
  let firstTokenScore = 0;

  for (let i = 0; i < query.tokens.length; i += 1) {
    const token = query.tokens[i];
    const name = bestInName(token, doc);
    if (name.score > 0) {
      productFieldMatches += 1;
      total += name.score * FIELD_FACTOR.name;
      if (i === 0) {
        firstTokenPosition = name.position;
        firstTokenScore = name.score;
      }
      continue;
    }
    allInName = false;
    const category = bestInTokenList(token, doc.categoryTokens);
    if (category > 0) {
      productFieldMatches += 1;
      total += category * FIELD_FACTOR.category;
      continue;
    }
    const extra = bestInTokenList(token, doc.extraTokens, { fuzzy: false });
    if (extra > 0) {
      productFieldMatches += 1;
      total += extra * FIELD_FACTOR.extra;
      continue;
    }
    const merchant = bestInTokenList(token, doc.merchantTokens, { fuzzy: false });
    if (merchant > 0) {
      total += merchant * FIELD_FACTOR.merchant;
      continue;
    }
    return 0;
  }

  // A query that only names the store ("مسلكي") lists stores, not the
  // store's whole catalog.
  if (productFieldMatches === 0) return 0;
  // Whole-word matches beat prefixes: "سكر" should rank "مكعبات سكر" above
  // "سكراب". The word being typed (last token) still gets prefix credit.
  if (firstTokenPosition === 0) {
    if (firstTokenScore >= 100) total += 15;
    else if (firstTokenScore >= 70) total += 6;
  }
  const q = query.normalized;
  if (q && (doc.nameNorm === q || doc.nameNorm.startsWith(`${q} `))) total += 25;
  else if (q && doc.nameNorm.startsWith(q)) total += 8;
  else if (query.compact.length >= 3 && doc.nameCompact.startsWith(query.compact)) total += 8;
  if (allInName) total += 10;
  // Shorter names are slightly preferred ("جبن موزريلا" over a long title).
  total -= Math.min(6, Math.max(0, doc.nameWordCount - 1) * 1.5);
  return Math.max(0.01, Math.round(total * 100) / 100);
}

/** Whole-query fuzzy closeness used by didYouMean (lower = closer). */
export function queryDistance(a, b, max = 2) {
  return damerauLevenshtein(normalizeArabic(a), normalizeArabic(b), max);
}
