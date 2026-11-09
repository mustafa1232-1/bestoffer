import { classifyMimoIntent } from "./mimo.intent.js";
import { keywords, normalizeText } from "./mimo.knowledge.js";

const QUESTION_FILLERS = new Set([
  "شنو", "شني", "اشنو", "ماهو", "ماهي", "هو", "هي", "شلون", "كيف",
  "ليش", "لماذا", "وين", "اين", "يمته", "متى", "ممكن", "اريد", "اريدك",
  "عمو", "حبيبي", "ميمو", "لو", "سمحت", "رجاء", "please", "what", "how",
  "why", "where", "when", "is", "are", "the",
]);

const IRAQI_CANONICAL_ALIASES = new Map([
  ["اكو", "يوجد"],
  ["اگـو", "يوجد"],
  ["ماكو", "غير موجود"],
  ["هسه", "الان"],
  ["هسا", "الان"],
  ["باجر", "غدا"],
  ["باچر", "غدا"],
  ["شكد", "كم"],
  ["موبايل", "هاتف"],
  ["تلفون", "هاتف"],
  ["دلفري", "توصيل"],
  ["دليفري", "توصيل"],
  ["لوكيشن", "موقع"],
  ["باسورد", "كلمه سر"],
  ["زركه", "ازرق"],
  ["زرقه", "ازرق"],
  ["زين", "جيد"],
  ["عاصمته", "عاصمه"],
  ["يشتغل", "يعمل"],
  ["تشتغل", "تعمل"],
  ["الگه", "اجد"],
  ["الكى", "اجد"],
  ["يمته", "متى"],
  ["وكتاش", "متى"],
  ["انطيني", "اعطني"],
  ["هاتلي", "اعطني"],
  ["دزلي", "ارسل"],
  ["هوايه", "كثير"],
  ["هواية", "كثير"],
  ["هواي", "كثير"],
  ["كلش", "جدا"],
  ["گبل", "قبل"],
  ["توه", "للتو"],
]);

const canonicalIraqiWord = (word) => {
  const direct = IRAQI_CANONICAL_ALIASES.get(word);
  if (direct) return direct;
  if (word.startsWith("ال") && word.length > 4) {
    return IRAQI_CANONICAL_ALIASES.get(word.slice(2)) || word;
  }
  return word;
};

const UNCERTAIN = /(?:ما\s*ادري|ما\s*اعرف|مو\s*(?:متأكد|واثق)|يمكن|احتمال|اتوقع|اظن|أظن|اعتقد|أعتقد|قد\s*يكون|على\s*الاغلب|على\s*الأغلب|حسب\s*(?:ظني|علمي)|I\s*(?:do not|don't)\s*know|not sure|maybe|probably|I\s*(?:think|guess))/iu;
const REFUSAL = /(?:ما\s*اكدر\s*اساعد|ما\s*أكدر\s*أساعد|لا\s*استطيع\s*المساعدة|can't\s*help|cannot\s*help)/iu;
const APPROXIMATE = /(?:تقريبا|تقريباً|حوالي|بحدود|نحو|approximately|around|roughly)/iu;
const EXPLICIT_CURRENT = /(?:هسه|الان|الآن|اليوم|باچر|باجر|امس|أمس|حاليا|حالياً|احدث|أحدث|آخر\s*خبر|هذه\s*الساعة|هذا\s*الأسبوع|now|today|tomorrow|yesterday|currently|current|latest|this\s*(?:hour|week|month))/iu;
const LIVE_LOOKUP = /(?:طقس|درجة\s*الحرارة|نتيجة\s*(?:المباراة|الانتخاب)|موعد\s*(?:المباراة|الرحلة)|متوفر|مفتوح|مغلق|حالة\s*الطلب|تتبع\s*الطلب|وين\s*طلبي|الرئيس\s*(?:الحالي)?|رئيس\s*الوزراء|weather|score|schedule|available|in\s*stock|open\s*now|order\s*status|track\s*(?:my\s*)?order)/iu;
const PRICE_LOOKUP = /(?:(?:شكد|كم|بكم|شنو)\s+(?:هو\s+)?سعر|سعر\s+\S+\s*(?:شكد|كم|هسه|اليوم|الحالي)|how\s*much|(?:current|today'?s?)\s+price|price\s+of)/iu;
const SENSITIVE = /(?:كلمة\s*(?:ال)?سر|رمز\s*(?:ال)?(?:دخول|تحقق)|otp|password|passcode|pin|cvv|رقم\s*(?:ال)?بطاق)/iu;

const clean = (value, max = 600) => String(value ?? "").replace(/\s+/g, " ").trim().slice(0, max);

export function isMimoTimeSensitive(question, answer = "") {
  const q = String(question || "");
  const visibleAnswer = String(answer || "");
  return EXPLICIT_CURRENT.test(`${q} ${visibleAnswer}`)
    || LIVE_LOOKUP.test(q)
    || PRICE_LOOKUP.test(q);
}

const evidenceOrganization = (hostname) => {
  const parts = String(hostname || "").toLowerCase().replace(/^www\./, "").split(".").filter(Boolean);
  if (parts.length <= 2) return parts.join(".");
  const secondLevel = parts.at(-2);
  const countrySuffix = parts.at(-1)?.length === 2;
  if (countrySuffix && ["ac", "co", "com", "edu", "gov", "net", "org"].includes(secondLevel)) {
    return parts.slice(-3).join(".");
  }
  return parts.slice(-2).join(".");
};

export function canonicalizeMimoQuestion(question) {
  const words = normalizeText(question).split(" ").filter(Boolean);
  const meaningful = [];
  for (let index = 0; index < words.length; index += 1) {
    const word = words[index];
    // In formal questions "ما هو/هي" is scaffolding. A standalone Iraqi
    // "ما" is negation and must survive, otherwise opposite meanings merge.
    if (word === "ما" && (words[index + 1] === "هو" || words[index + 1] === "هي")) {
      index += 1;
      continue;
    }
    if (QUESTION_FILLERS.has(word)) continue;
    meaningful.push(word === "ما" ? "لا" : canonicalIraqiWord(word));
  }
  return (meaningful.length ? meaningful : words).join(" ").slice(0, 600);
}

export function mimoQuestionPolarity(question) {
  const canonical = canonicalizeMimoQuestion(question);
  return /(?:^|\s)(?:لا|ليس|مو|غير|بدون)(?:\s|$)/u.test(canonical)
    ? "negative"
    : "positive";
}

export function splitMimoAnswer(answer) {
  return String(answer || "")
    .split(/(?<=[.!؟!?])\s+|\n+/u)
    .map((part) => clean(part, 500))
    .filter((part) => part.length >= 2)
    .slice(0, 12);
}

const ACTION_PART = /^(?:جر[ّ]?ب|افتح|استخدم|راجع|تأكد|تاكد|تحقق|ابدأ|ابدا|اضغط|اختَر|اختر|قارن|احسب|اتصل|تواصل|احتفظ|لا|try|open|use|check|review|compare|calculate|contact|keep)(?:\s|$)/iu;
const SUPPORT_PART = /(?:^|\s)(?:لأن|لان|بسبب|لذلك|ولهذا|يعني|حيث|الدليل|المصدر|because|therefore|evidence|source)(?:\s|$)/iu;
const CAVEAT_PART = /^(?:لكن|بس|إذا|اذا|لو|قد|يعتمد|ملاحظة|تنبيه|however|if|unless|note)(?:\s|$)/iu;

/**
 * Store the visible structure of an answer without ever asking for or keeping
 * hidden model deliberation. These roles help review and reuse the useful
 * conclusion, its short support and the practical next step independently.
 */
export function structureMimoAnswer(answer) {
  return splitMimoAnswer(answer).map((text, index) => {
    const role = ACTION_PART.test(text)
      ? "action"
      : CAVEAT_PART.test(text)
        ? "caveat"
        : index === 0
          ? "conclusion"
          : SUPPORT_PART.test(text)
            ? "support"
            : "detail";
    return { role, text };
  });
}

/**
 * Builds a compact, explainable memory record. This is deliberately
 * deterministic: learning must still work when every external AI provider is
 * unavailable, and hidden chain-of-thought is never requested or persisted.
 */
export function analyzeMimoLearning({
  question,
  answer,
  lang = "ar",
  source = "live",
  tools = [],
  sources = [],
} = {}) {
  const classification = classifyMimoIntent(question);
  const canonicalQuestion = canonicalizeMimoQuestion(question);
  const concepts = [...new Set([
    ...keywords(canonicalQuestion),
    ...keywords(answer),
  ])].slice(0, 24);
  const answerParts = splitMimoAnswer(answer);
  const answerStructure = structureMimoAnswer(answer);
  const timeSensitive = isMimoTimeSensitive(question, answer);
  const containsSensitiveData = SENSITIVE.test(`${question} ${answer}`);
  const uncertain = UNCERTAIN.test(answer);
  const refusal = REFUSAL.test(answer);
  const approximate = APPROXIMATE.test(answer);
  const evidence = (Array.isArray(sources) ? sources : []).flatMap((item) => {
    try {
      const url = new URL(String(item?.url || ""));
      if (!['http:', 'https:'].includes(url.protocol)) return [];
      return [{ title: clean(item?.title, 160), url: url.toString().slice(0, 1000) }];
    } catch {
      return [];
    }
  }).slice(0, 6);
  const evidenceDomains = [...new Set(evidence.flatMap((item) => {
    try { return [evidenceOrganization(new URL(item.url).hostname)]; }
    catch { return []; }
  }))];
  const hasAuthoritativeDomain = evidenceDomains.some((host) =>
    /(?:^|\.)(?:gov|edu)(?:\.[a-z]{2})?$/iu.test(host) ||
    /(?:^|\.)(?:who\.int|un\.org|worldbank\.org)$/iu.test(host));
  const evidenceVerified = evidenceDomains.length >= 2 || hasAuthoritativeDomain;
  const sourceKind = (tools.includes("web_search") || source === "web_grounded") && evidence.length > 0
    ? "web_grounded"
    : tools.includes("recall_knowledge") || source === "learned_knowledge"
      ? "learned_knowledge"
      : source === "local_catalog" || source === "app_database"
        ? "app_database"
        : source === "cache"
          ? "learned_cache"
          : "model_reasoning";
  const reusable = Boolean(
    canonicalQuestion.length >= 3
    && clean(answer).length >= 3
    && !containsSensitiveData
    && !refusal
    && !uncertain
    && !timeSensitive
  );
  const baseConfidence = reusable
    ? sourceKind === "web_grounded"
      ? evidenceVerified ? 0.96 : 0.84
      : sourceKind === "app_database" ? 0.96 : 0.9
    : 0.55;
  const confidence = Math.max(0.4, baseConfidence - (approximate ? 0.06 : 0));
  const qualityFlags = [
    ...(containsSensitiveData ? ["sensitive_data"] : []),
    ...(timeSensitive ? ["time_sensitive"] : []),
    ...(uncertain ? ["uncertain"] : []),
    ...(refusal ? ["refusal"] : []),
    ...(approximate ? ["approximate"] : []),
    ...(sourceKind === "web_grounded" && !evidenceVerified ? ["single_source"] : []),
  ];
  const rationale = containsSensitiveData
    ? "لم تُعتمد الإجابة لأنها تتضمن بيانات حساسة أو رموزاً شخصية"
    : timeSensitive
      ? "لم تُعتمد كمعرفة ثابتة لأن الإجابة تتغير مع الوقت وتحتاج مصدراً حياً"
      : uncertain
        ? "لم تُعتمد الإجابة لأن صياغتها مترددة أو غير واثقة"
        : refusal
          ? "لم تُعتمد الإجابة لأنها رفض للمساعدة وليست معلومة قابلة لإعادة الاستخدام"
          : sourceKind === "web_grounded"
    ? "اعتمدت الإجابة على بحث خارجي حديث"
    : sourceKind === "learned_knowledge"
      ? "اعتمدت الإجابة على معرفة سبق التحقق منها أو تعليمها لميمو"
      : sourceKind === "app_database"
        ? "اعتمدت الإجابة على بيانات التطبيق المباشرة"
        : "اعتمدت الإجابة على فهم السؤال والمعرفة العامة للنموذج";

  return {
    version: 4,
    lang,
    intent: classification.intent,
    intentConfidence: Number(classification.confidence || 0),
    variant: classification.variant,
    canonicalQuestion,
    polarity: mimoQuestionPolarity(question),
    concepts,
    answerParts,
    answerStructure,
    sourceKind,
    rationale,
    evidence,
    evidenceDomains,
    evidenceVerified,
    toolsUsed: [...new Set((Array.isArray(tools) ? tools : [])
      .map((tool) => clean(tool, 48)).filter(Boolean))].slice(0, 12),
    timeSensitive,
    containsSensitiveData,
    uncertain,
    refusal,
    approximate,
    qualityFlags,
    reusable,
    globallyShareable: sourceKind === "web_grounded"
      ? evidenceVerified
      : ["curated_foundation", "learned_knowledge", "app_database", "admin_reviewed"]
        .includes(sourceKind),
    confidence,
  };
}

export function mimoIntentCompatible(queryIntent, storedIntent) {
  if (!queryIntent || !storedIntent) return true;
  if (queryIntent === storedIntent) return true;
  const general = new Set(["general_question", "greeting_chat"]);
  return general.has(queryIntent) && general.has(storedIntent);
}

const GLOBALLY_SHAREABLE_SOURCES = new Set([
  "curated_foundation",
  "web_grounded",
  "learned_knowledge",
  "app_database",
  "admin_reviewed",
]);

/** Unverified model prose may be remembered for its asker, never everybody. */
export function mimoLearningScope(learning, { personalized = false } = {}) {
  if (personalized) return "user";
  const source = String(learning?.sourceKind || "");
  if (source === "web_grounded") {
    return learning?.evidenceVerified === true ? "global" : "user";
  }
  return GLOBALLY_SHAREABLE_SOURCES.has(source) ? "global" : "user";
}

/** Cache lifetime follows freshness and evidence quality, not one blanket TTL. */
export function mimoLearningTtlDays(learning, { fallback = 14, maximum = null } = {}) {
  if (!learning || learning.reusable !== true || learning.timeSensitive === true) return 0;
  const source = String(learning.sourceKind || "");
  let days = source === "curated_foundation" || source === "admin_reviewed"
    ? 365
    : source === "learned_knowledge"
      ? 180
      : source === "web_grounded"
        ? learning.evidenceVerified === true ? 30 : 7
        : source === "app_database"
          ? 1
          : source === "learned_cache"
            ? 14
            : Math.max(1, Math.min(30, Number(fallback) || 14));
  if (Number.isFinite(Number(maximum)) && Number(maximum) > 0) {
    days = Math.min(days, Number(maximum));
  }
  return Math.max(1, Math.min(365, Math.round(days)));
}
