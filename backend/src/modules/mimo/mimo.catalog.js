import { classifyMimoIntent, MIMO_INTENTS } from "./mimo.intent.js";
import { normalizeMimoText } from "./mimo.normalize.js";
import { compactProduct } from "./mimo.tools.js";
import { rankMimoEntities } from "./mimo.entity-match.js";

const GROUPS = [
  ["ماء", "مياه", "مي", "ماي", "قنينة ماء", "عبوة ماء", "water"],
  ["خبز", "صمون", "عيش", "رغيف", "bread"],
  ["رز", "ارز", "تمن", "rice"],
  ["حليب", "لبن", "milk"],
  ["روب", "زبادي", "لبن رائب", "yogurt"],
  ["مشروب غازي", "غازيات", "بيبسي", "كولا", "صودا", "cola", "soda"],
  ["عصير", "شراب", "juice"],
  ["دجاج", "جاج", "فروج", "chicken"],
  ["لحم", "لحمة", "گوشت", "meat"],
  ["سمك", "مسكوف", "fish"],
  ["بيض", "egg", "eggs"],
  ["سكر", "sugar"],
  ["شاي", "جاي", "tea"],
  ["قهوة", "كهوة", "coffee"],
  ["حفاض", "حفاضات", "بامبرز", "diaper", "diapers"],
  ["مناديل", "كلينكس", "محارم", "tissue"],
  ["مسحوق غسيل", "تايد", "صابون ملابس", "detergent"],
  ["شامبو", "غسول شعر", "shampoo"],
  ["شاحن", "جارجر", "كيبل شحن", "charger", "charging cable"],
  ["دواء", "علاج", "حبوب", "medicine", "medication"],
  ["برغر", "بركر", "همبرغر", "burger"],
  ["بيتزا", "pizza"],
  ["زيت", "دهن", "زيت طبخ", "زيت قلي", "oil", "cooking oil"],
  ["طحين", "دقيق", "طحين صفر", "flour"],
  ["ملح", "salt"],
  ["طماطة", "طماطم", "بندورة", "تماته", "tomato"],
  ["بطاطا", "بطاطس", "بطاطه", "potato"],
  ["بصل", "بصلة", "onion"],
  ["جبن", "جبنة", "جبينه", "چبن", "cheese"],
  ["زبدة", "زبده", "butter"],
  ["تمر", "تمور", "خستاوي", "زهدي", "dates"],
  ["عدس", "lentil", "lentils"],
  ["معجون طماطة", "معجون طماطم", "رب طماطم", "tomato paste"],
  ["چبس", "جبس", "شبس", "بطاطا مقلية", "chips"],
  ["بسكويت", "بسكوت", "بزكيت", "biscuit", "cookies"],
  ["شوكولاتة", "جكليت", "چكليت", "شكوﻻ", "chocolate"],
  ["ايس كريم", "آيس كريم", "بوظة", "مثلجات", "ice cream"],
  ["فوط صحية", "حفاض نسائي", "فوط نسائية", "sanitary pads"],
  ["معجون اسنان", "معجون أسنان", "سنسوداين", "toothpaste"],
  ["صابون", "صابونة", "صابون ايدين", "soap"],
  ["قاصر", "مبيض", "كلور", "bleach"],
  ["بطارية", "بطاريات", "حجر بطارية", "battery", "batteries"],
  ["كيبل", "كابل", "وصلة شحن", "واير شحن", "charging cable", "usb cable"],
  ["تونة", "تونا", "سمك معلب", "tuna"],
  ["فاصوليا", "فاصوليه", "لوبيا", "beans"],
  ["ماء صحة", "مي صحة", "قنينة مي", "مياه شرب", "drinking water"],
];

const FILLER = new Set([
  "اريد", "أريد", "ابحث", "دور", "دورلي", "القي", "جيب", "جيبلي", "ممكن", "ميمو",
  "اضف", "ضيف", "حط", "خلي", "الى", "إلى", "في", "بالسله", "بالسلة", "السله", "السلة",
  "لي", "من", "عند", "منتج", "شي", "شيء", "please", "find", "search", "add", "cart", "to",
]);

const normalizedGroups = GROUPS.map((group) => group.map(normalizeMimoText));
let candidateCache = { expiresAt: 0, values: [] };

function oneEditApart(a, b) {
  if (a === b) return true;
  if (Math.abs(a.length - b.length) > 1 || Math.min(a.length, b.length) < 3) return false;
  let i = 0;
  let j = 0;
  let edits = 0;
  while (i < a.length && j < b.length) {
    if (a[i] === b[j]) {
      i += 1;
      j += 1;
      continue;
    }
    edits += 1;
    if (edits > 1) return false;
    if (a.length > b.length) i += 1;
    else if (b.length > a.length) j += 1;
    else {
      i += 1;
      j += 1;
    }
  }
  return edits + Number(i < a.length || j < b.length) <= 1;
}

export function mimoCatalogSearchTerms(question) {
  const normalized = normalizeMimoText(question);
  const tokens = normalized
    .split(" ")
    .filter((token) => token.length >= 2 && !FILLER.has(token));
  const meaningful = [...new Set(tokens)].slice(0, 6);
  const expanded = new Set();
  for (const token of meaningful) {
    for (let index = 0; index < normalizedGroups.length; index += 1) {
      const aliases = normalizedGroups[index];
      if (aliases.some((alias) => alias.includes(token) || token.includes(alias) || oneEditApart(token, alias))) {
        for (const alias of GROUPS[index]) expanded.add(alias);
      }
    }
    expanded.add(token);
  }
  if (meaningful.length) expanded.add(meaningful.join(" "));
  return [...expanded].filter(Boolean).slice(0, 12);
}

export function isCatalogAddRequest(question) {
  const normalized = normalizeMimoText(question);
  return /(?:اضف|ضيف|ضيفه|حط|خلي|add|put).{0,32}(?:للسله|بالسله|السله|سله|cart|basket)/iu.test(normalized);
}

function quantityFrom(question) {
  const normalized = normalizeMimoText(question);
  const match = normalized.match(/(?:^|\s)(\d{1,2})(?:\s|$)/u);
  return Math.max(1, Math.min(20, Number(match?.[1]) || 1));
}

export function createDefaultMimoCatalogDeps() {
  return {
    async candidates() {
      if (candidateCache.expiresAt > Date.now()) return candidateCache.values;
      const { q } = await import("../../config/db.js");
      const result = await q(
        `SELECT p.name AS product_name, c.name AS category_name
           FROM product p
           JOIN merchant m ON m.id = p.merchant_id
           LEFT JOIN merchant_category c ON c.id = p.category_id
          WHERE p.deleted_at IS NULL
            AND p.is_available = TRUE
            AND m.is_approved = TRUE
            AND m.is_disabled = FALSE
          ORDER BY p.id DESC`,
      );
      const values = result.rows.flatMap((row) => [row.product_name, row.category_name]).filter(Boolean);
      candidateCache = { expiresAt: Date.now() + 30_000, values };
      return values;
    },
    async search(userId, term) {
      const service = await import("../commerce/commerce.service.js");
      const result = await service.searchProductsGlobal(userId, {
        q: term,
        onlyAvailable: true,
        sort: "best_offers",
        limit: 16,
      });
      return result?.items || [];
    },
    async productForCart(storeId, productId) {
      const repo = await import("../merchants/merchants.repo.js");
      const rows = await repo.getPublicMerchantProducts(storeId, {
        productIds: [productId],
        onlyAvailable: true,
        limit: 1,
      });
      return rows[0] || null;
    },
  };
}

export function invalidateMimoCatalogCandidates() {
  candidateCache = { expiresAt: 0, values: [] };
}

export async function resolveMimoCatalogLocally({
  question,
  userId,
  lang = "ar",
  deps = createDefaultMimoCatalogDeps(),
} = {}) {
  const terms = mimoCatalogSearchTerms(question);
  if (!terms.length) return null;
  const classification = classifyMimoIntent(question);
  const intent = classification.intent;
  const addRequested = isCatalogAddRequest(question);
  if (intent !== MIMO_INTENTS.CATALOG_SEARCH && !addRequested) return null;
  // Availability and delivery of a store require store facts, not product cards.
  if (!addRequested && classification.suggestedTools.length === 1 && classification.suggestedTools[0] === "find_stores") return null;
  if (typeof deps.candidates === "function") {
    const candidates = await deps.candidates().catch(() => []);
    for (const term of [...terms]) {
      for (const match of rankMimoEntities(term, candidates, { limit: 4, threshold: 0.68 })) {
        if (!terms.includes(match.value)) terms.unshift(match.value);
      }
    }
  }
  const merged = new Map();
  const searches = await Promise.allSettled(
    terms.slice(0, 8).map((term) => deps.search(userId, term)),
  );
  for (const search of searches) {
    const rows = search.status === "fulfilled" ? search.value : [];
    for (const item of rows || []) {
      const id = Number(item?.productId);
      if (id > 0 && !merged.has(id)) merged.set(id, item);
    }
    if (merged.size >= 12) break;
  }
  const products = [...merged.values()].slice(0, 10);
  if (!products.length) return null;

  const ui = [{
    type: "products",
    title: lang === "en" ? "Products I found" : "المنتجات التي وجدتها",
    items: products.map(compactProduct),
  }];
  if (addRequested) {
    const first = products[0];
    const storeId = Number(first?.merchant?.id);
    const productId = Number(first?.productId);
    const raw = storeId > 0 && productId > 0
      ? await deps.productForCart(storeId, productId).catch(() => null)
      : null;
    if (raw) {
      ui.push({
        type: "cart_proposal",
        quantity: quantityFrom(question),
        product: raw,
        store: { id: storeId, name: String(first?.merchant?.name || "") },
        hasOptions: first?.hasVariants === true || raw?.hasVariants === true,
      });
    }
  }
  ui.push({ type: "mood", mood: "happy" });
  const firstName = String(products[0]?.name || "").trim();
  return {
    text: lang === "en"
      ? `I found ${products.length} matching products${firstName ? `, starting with ${firstName}` : ""}.`
      : `لگيتلك ${products.length} منتج مطابق${firstName ? `، أولها «${firstName}»` : ""}.${addRequested ? " جهزت الأول حتى تضيفه للسلة." : ""}`,
    ui,
    products: products.length,
    terms,
    addRequested,
  };
}
