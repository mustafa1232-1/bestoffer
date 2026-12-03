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

const COMPLETION_CLAIM = /(?:\b(?:done|completed|cancelled|canceled|added|changed|updated|sent)\b|(?:تم|صار|نجح(?:ت)?)\s+(?:الغاء|إلغاء|حذف|اضاف|إضاف|تغيير|تحديث|ارسال|إرسال|تنفيذ|تأكيد)|(?:الغيت|ألغيت|حذفت|اضفت|أضفت|غيرت|حدثت|ارسلت|أرسلت)(?:ه|ها|هم|لك)?)/iu;
const COMPLETION_EVIDENCE = /(?:"(?:ok|success|cancelled|canceled|completed|updated|deleted|sent)"\s*:\s*true|"status"\s*:\s*"(?:cancelled|canceled|completed|updated|deleted|sent|success)"|\b(?:successfully|completed successfully)\b)/iu;

export function hasUngroundedActionCompletion({ answer, evidence = "" }) {
  return COMPLETION_CLAIM.test(String(answer || "")) && !COMPLETION_EVIDENCE.test(String(evidence || ""));
}

export function groundMimoVisibleAnswer({ question, answer, evidence = "", intent, lang = "ar" }) {
  const violations = ungroundedLiveNumbers({ question, answer, evidence, intent });
  const actionViolation = LIVE_INTENTS.has(intent) && hasUngroundedActionCompletion({ answer, evidence });
  if (!violations.length && !actionViolation) return { text: String(answer || "").trim(), violations, actionViolation };
  if (actionViolation) {
    const text = lang === "en"
      ? "I can’t confirm that action was completed because I did not receive a successful result. Please use the confirmation button or open the relevant section and check its current status."
      : "ما أگدر أأكد إن العملية تمت لأن ما وصلتني نتيجة نجاح فعلية. استخدم زر التأكيد أو افتح القسم المطلوب وتأكد من حالتها الحالية.";
    return { text, violations, actionViolation };
  }
  const text = lang === "en"
    ? "I don't have a verified live number for that yet. Open the relevant screen to see the current price, fee, or timing."
    : "ما عندي رقم مباشر ومؤكد لهذا الشي هسه. افتح القسم المطلوب حتى تشوف السعر أو الأجرة أو الوقت الحالي بدون تخمين.";
  return { text, violations, actionViolation };
}
