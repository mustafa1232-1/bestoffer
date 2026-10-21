import { MIMO_INTENTS } from "./mimo.intent.js";

const LIVE_INTENTS = new Set([
  MIMO_INTENTS.APP_HELP,
  MIMO_INTENTS.CATALOG_SEARCH,
  MIMO_INTENTS.CART_DELIVERY_MATH,
  MIMO_INTENTS.ORDER_STATUS_ETA,
  MIMO_INTENTS.COMPLAINT_ESCALATION,
]);

const digitMap = new Map([
  ..."٠١٢٣٤٥٦٧٨٩".split("").map((digit, index) => [digit, String(index)]),
  ..."۰۱۲۳۴۵۶۷۸۹".split("").map((digit, index) => [digit, String(index)]),
]);

function asciiDigits(value) {
  return String(value || "").replace(/[٠-٩۰-۹]/g, (digit) => digitMap.get(digit) || digit);
}

function numberKey(value) {
  const raw = asciiDigits(value).replace(/[٬،\s]/g, "");
  if (/^\d{1,3}(?:,\d{3})+$/.test(raw)) return raw.replaceAll(",", "");
  if (/^\d{1,3}(?:\.\d{3})+$/.test(raw)) return raw.replaceAll(".", "");
  return raw.replace(/,+/g, ".");
}

function numbers(value) {
  const normalized = asciiDigits(value);
  return [...normalized.matchAll(/\d+(?:[.,٬،]\d+)*/g)].map((match) => ({
    raw: match[0],
    key: numberKey(match[0]),
    index: match.index || 0,
  }));
}

const FACT_MARKER = /(?:تكلفه|تكلفة|سعر|رسوم|اجره|أجرة|fare|cost|price|fee|د\.(?:\s*ع)?|د\s*ع|دينار|الف|ألف|%|بالمئ|دقيق|ساع|يوم|اسبوع|أسبوع|تقييم|نجمه|نجمة|كيلو|كم\b|متر|طلب|زبون|دولار|iqd|minute|hour|day|rating|kilometer|\bkm\b|orders?)/iu;

export function ungroundedLiveNumbers({ question, answer, evidence = "", intent }) {
  if (!LIVE_INTENTS.has(intent)) return [];
  const sourceKeys = new Set(numbers(`${question || ""}\n${evidence || ""}`).map((item) => item.key));
  const text = String(answer || "");
  return numbers(text)
    .filter((item) => {
      const context = text.slice(Math.max(0, item.index - 24), Math.min(text.length, item.index + item.raw.length + 24));
      return FACT_MARKER.test(context) && !sourceKeys.has(item.key);
    })
    .map((item) => item.raw);
}

export function groundMimoVisibleAnswer({ question, answer, evidence = "", intent, lang = "ar" }) {
  const violations = ungroundedLiveNumbers({ question, answer, evidence, intent });
  if (!violations.length) return { text: String(answer || "").trim(), violations };
  const text = lang === "en"
    ? "I don't have a verified live number for that yet. Open the relevant screen to see the current price, fee, or timing."
    : "ما عندي رقم مباشر ومؤكد لهذا الشي هسه. افتح القسم المطلوب حتى تشوف السعر أو الأجرة أو الوقت الحالي بدون تخمين.";
  return { text, violations };
}
