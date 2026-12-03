const ARABIC_DIACRITICS = /[\u0610-\u061a\u064b-\u065f\u0670\u06d6-\u06ed]/gu;
const ARABIC_DIGITS = "٠١٢٣٤٥٦٧٨٩";
const PERSIAN_DIGITS = "۰۱۲۳۴۵۶۷۸۹";

const PHRASES = Object.freeze([
  [/(?<![\p{L}\p{N}])(?:شلون|شلونش|شلونك)(?![\p{L}\p{N}])/gu, "كيف"],
  [/(?<![\p{L}\p{N}])(?:وين|وينه|وينها|وينهم)(?![\p{L}\p{N}])/gu, "اين"],
  [/(?<![\p{L}\p{N}])(?:ليش|لويش)(?![\p{L}\p{N}])/gu, "لماذا"],
  [/(?<![\p{L}\p{N}])(?:هسه|هسة|هسا)(?![\p{L}\p{N}])/gu, "الان"],
  [/(?<![\p{L}\p{N}])(?:شكد|شگد|چكد|گدّيش|قديش)(?![\p{L}\p{N}])/gu, "كم"],
  [/(?<![\p{L}\p{N}])(?:يمته|وكتاش)(?![\p{L}\p{N}])/gu, "متي"],
  [/(?<![\p{L}\p{N}])(?:اكو|أكو)(?![\p{L}\p{N}])/gu, "يوجد"],
  [/(?<![\p{L}\p{N}])(?:ماكو|مأكو)(?![\p{L}\p{N}])/gu, "لا يوجد"],
  [/(?<![\p{L}\p{N}])(?:اريد|أريد|أريدن|أريدلي|اريدلي)(?![\p{L}\p{N}])/gu, "اريد"],
  [/(?<![\p{L}\p{N}])(?:انطيني|أنطيني|هاتلي|جيبلي)(?![\p{L}\p{N}])/gu, "جيبلي"],
  [/(?<![\p{L}\p{N}])(?:دزلي|دز|دزّ)(?![\p{L}\p{N}])/gu, "ارسل"],
  [/(?<![\p{L}\p{N}])(?:هوايه|هواية|هواي)(?![\p{L}\p{N}])/gu, "كثيرا"],
  [/(?<![\p{L}\p{N}])(?:كلش|كلّش)(?![\p{L}\p{N}])/gu, "جدا"],
  [/(?<![\p{L}\p{N}])(?:گبل|قبلات)(?![\p{L}\p{N}])/gu, "قبل"],
  [/(?<![\p{L}\p{N}])(?:توه|توهه|توهه)(?![\p{L}\p{N}])/gu, "للتو"],
  [/(?<![\p{L}\p{N}])(?:نفظ|نغس)(?![\p{L}\p{N}])/gu, "نفس"],
  [/(?<![\p{L}\p{N}])السابك(?![\p{L}\p{N}])/gu, "السابق"],
  [/(?<![\p{L}\p{N}])كبل(?![\p{L}\p{N}])/gu, "قبل"],
  [/(?<![\p{L}\p{N}])(?:اوردر|أوردر|order|orders)(?![\p{L}\p{N}])/giu, "طلب"],
  [/(?<![\p{L}\p{N}])(?:دليفري|ديلفري|ديليفري|delivery)(?![\p{L}\p{N}])/giu, "توصيل"],
  [/(?<![\p{L}\p{N}])(?:ستور|store|shop)(?![\p{L}\p{N}])/giu, "متجر"],
  [/(?<![\p{L}\p{N}])(?:برودكت|product|item)(?![\p{L}\p{N}])/giu, "منتج"],
  [/(?<![\p{L}\p{N}])(?:برايس|price)(?![\p{L}\p{N}])/giu, "سعر"],
  [/(?<![\p{L}\p{N}])(?:كارت|cart|basket)(?![\p{L}\p{N}])/giu, "سله"],
  [/(?<![\p{L}\p{N}])(?:كوبون|coupon|promo)(?![\p{L}\p{N}])/giu, "قسيمه"],
  // Speech-to-text mistakes for "coupon". Bare "كاربون" stays untouched
  // because it may be an actual product/material search.
  [/(?<![\p{L}\p{N}])((?:رمز|كود))\s+(?:الكاربون|كاربون|الكاربوت|كاربوت|الكربون)(?![\p{L}\p{N}])/giu, "$1 قسيمه"],
  [/(?<![\p{L}\p{N}])رمز\s+الخص(?![\p{L}\p{N}])/giu, "رمز الخصم"],
  [/(?<![\p{L}\p{N}])(?:كاش|cash)(?![\p{L}\p{N}])/giu, "نقد"],
  [/(?<![\p{L}\p{N}])(?:كونسل|cancel)(?![\p{L}\p{N}])/giu, "الغاء"],
  [/(?<![\p{L}\p{N}])(?:ريفند|refund)(?![\p{L}\p{N}])/giu, "استرجاع"],
  [/(?<![\p{L}\p{N}])(?:تراك|track|tracking)(?![\p{L}\p{N}])/giu, "تتبع"],
  [/(?<![\p{L}\p{N}])(?:سبورت|support)(?![\p{L}\p{N}])/giu, "دعم"],
  [/(?<![\p{L}\p{N}])(?:كمبير|compare)(?![\p{L}\p{N}])/giu, "مقارنه"],
  [/(?<![\p{L}\p{N}])(?:شيك\s*out|checkout)(?![\p{L}\p{N}])/giu, "دفع"],
]);

/**
 * Normalizes Iraqi spelling, mixed-English shopping words and Arabic/Persian
 * digits for intent matching. It deliberately preserves negation (لا/مو/ما)
 * and numbers because both can reverse an intent or change a calculation.
 */
export function normalizeMimoText(value) {
  let text = String(value ?? "")
    .normalize("NFKC")
    .replace(ARABIC_DIACRITICS, "")
    .replace(/ـ/gu, "")
    .replace(/[٠-٩]/gu, (digit) => String(ARABIC_DIGITS.indexOf(digit)))
    .replace(/[۰-۹]/gu, (digit) => String(PERSIAN_DIGITS.indexOf(digit)))
    .replace(/[أإآٱ]/gu, "ا")
    .replace(/ى/gu, "ي")
    .replace(/ؤ/gu, "و")
    .replace(/ئ/gu, "ي")
    .replace(/ة/gu, "ه")
    .replace(/ال(?=[a-z])/giu, "")
    .toLowerCase();

  for (const [pattern, replacement] of PHRASES) {
    text = text.replace(pattern, replacement);
  }
  return text
    .replace(/[^\p{L}\p{N}+#%*/().\-]+/gu, " ")
    .replace(/\s+/gu, " ")
    .trim();
}

export function detectMimoVariant(value) {
  const raw = String(value ?? "");
  const normalized = normalizeMimoText(raw);
  const hasArabic = /[\u0600-\u06ff]/u.test(raw);
  const hasEnglish = /[a-z]{2,}/iu.test(raw);
  if (hasArabic && hasEnglish) return "mixed_en";
  if (/(?<![\p{L}\p{N}])(?:شنو|شلون|شكد|شگد|هسه|اكو|ماكو|يمته|انطيني|دزلي|كلش|يمعود|دخيلك)(?![\p{L}\p{N}])/u.test(raw)) return "iraqi_baghdadi";
  if (/(?<![\p{L}\p{N}])(?:شكو|هواي|يابه|ولك|چا|چان)(?![\p{L}\p{N}])/u.test(raw)) return "iraqi_south";
  if (/(?<![\p{L}\p{N}])(?:اشلون|ويناته|هالقد|دَز)(?![\p{L}\p{N}])/u.test(raw)) return "iraqi_mosuli";
  if (/[٠-٩۰-۹]/u.test(raw) || /\b(?:اريد|شلون|ليش)\b/u.test(raw) && !/[أإآ]/u.test(raw)) return "typo";
  if (normalized.split(" ").length <= 4 && !/[؟?!.,،]/u.test(raw)) return "voice_transcript";
  return "fusha";
}

