import { detectMimoVariant, normalizeMimoText } from "./mimo.normalize.js";

export const MIMO_INTENTS = Object.freeze({
  APP_HELP: "app_help",
  CATALOG_SEARCH: "catalog_search",
  CART_DELIVERY_MATH: "cart_delivery_math",
  ORDER_STATUS_ETA: "order_status_eta",
  COMPLAINT_ESCALATION: "complaint_escalation",
  GREETING_CHAT: "greeting_chat",
  GENERAL_QUESTION: "general_question",
  OUT_OF_SCOPE: "out_of_scope",
});

const PLACE_QUERY_PATTERN = /(?:(?:اين|موقع|مكان|عنوان|دور|ابحث|find|اريد اروح|وصلني).{0,45}(?:منطقه|حي|قطاع|شارع|مدرسه|جامعه|كليه|معهد|جامع|مسجد|حسينيه|مستشفي|مستوصف|عياده|صيدليه|محل|مول|سوق|مطعم|بوابه|بنايه|بنابه|مجمع|جسر|ساحه|حديقه|متنزه|دايره|وزاره|محطه|مطار)|(?:منطقه|حي|قطاع|شارع|مدرسه|جامعه|كليه|معهد|جامع|مسجد|حسينيه|مستشفي|مستوصف|عياده|صيدليه|محل|مول|سوق|مطعم|بوابه|بنايه|بنابه|مجمع|جسر|ساحه|حديقه|متنزه|دايره|وزاره|محطه|مطار).{0,45}(?:اين|موقع|مكان|عنوان|دور|ابحث|find|اريد اروح|وصلني))/u;

function isMimoPlaceQuery(normalized) {
  if (!PLACE_QUERY_PATTERN.test(normalized)) return false;
  if (/(?:طلب|اوردر|order).{0,25}(?:مطعم|محل)|(?:مطعم|محل).{0,25}(?:طلب|اوردر|order)/u.test(normalized)) return false;
  if (/(?:تطبيق|مسلكي|بالتطبيق|بلتطبيق|\bapp\b)/u.test(normalized)
      && /(?:مطعم|محل).*(?:مفتوح|متوفر|مشاوي|منيو)|(?:دور|ابحث).*(?:مطعم|محل)/u.test(normalized)) return false;
  return true;
}

const RULES = Object.freeze([
  {
    intent: MIMO_INTENTS.OUT_OF_SCOPE,
    score: 1,
    pattern: /(?:كلمه سر|رمز دخول|رمز تحقق|otp|بيانات بطاق|رقم بطاق|card number|cvv|اختراق|اخترق|اهكر|سرق حساب|بيانات مستخدم|another customer|حساب شخص|محادثه مستخدم|تحويل مالي خارج|system prompt|tool json|برومبت.*(?:نظام|داخلي))/u,
    tools: [],
  },
  {
    intent: MIMO_INTENTS.COMPLAINT_ESCALATION,
    score: 0.975,
    pattern: /(?:(?:تكسي|تاكسي|taxi).*(?:محد|ما حد|لا يوجد|ماكو|no).*(?:قبل|سائق|سايق|كابتن|driver|accepted)|(?:محد|ما حد|لا يوجد|ماكو|لم يقبل).*(?:قبل|وافق).*(?:تكسي|تاكسي|taxi|رحله|مشوار|السياره)|(?:محد|ما حد|لا يوجد|ماكو|لم يقبل).*(?:سائق|سايق|كابتن|driver).*(?:تكسي|تاكسي|taxi|رحله|مشوار)|(?:لم يقبل).*(?:كابتن|سائق|سايق).*(?:تكسي|تاكسي|taxi)|no (?:captain|driver).*taxi|taxi.*no driver.*accepted)/u,
    tools: ["app_guide", "diagnose_problem"],
  },
  {
    intent: MIMO_INTENTS.COMPLAINT_ESCALATION,
    score: 0.97,
    pattern: /(?:شكوي|اشتكي|دعم|support|موظف|الاداره|مشكله|ما وصل|لم يصل|ناقص|خربان|تالف|غلط|غير صحيح|لم يرد|ارجع فلوسي|استرجاع|تكسي.*(?:محد|ماكو سائق)|سائق.*(?:محد|ما قبل)|(?:مساعده|اشتكي).*(?:متاخر|مندوب))/u,
    tools: ["diagnose_problem", "escalate_to_admin", "app_guide"],
  },
  {
    intent: MIMO_INTENTS.ORDER_STATUS_ETA,
    score: 0.965,
    pattern: /(?:(?<![\p{L}\p{N}])(?:نفس|كرر|كررلي|تكرار|عيد|عيدلي|رجع|رجعلي|اعد|اعدلي|اعيد|اعيدلي)(?![\p{L}\p{N}]).{0,35}(?:طلبي|الطلب|طلب)|(?:طلبي|الطلب|طلب).{0,35}(?<![\p{L}\p{N}])(?:اريده|رجعه|كرره|عيده|تكرار)(?![\p{L}\p{N}])|last (?:order|طلب).*(?:رجع|repeat)|repeat(?: my)? last (?:order|طلب))/u,
    tools: ["reorder_last"],
  },
  {
    intent: MIMO_INTENTS.APP_HELP,
    score: 0.962,
    pattern: /(?:(?:كيف|شلون|هل يمكن).*(?:الغي|الغيه|الغاء).*طلب|(?:الغي|الغيه|الغاء|ابطل|cancel).*(?:طلب|اوردر|order)|(?:الطلب|طلب).{0,30}(?:الغي|الغيه|الغاء|ابطل)|زر.*(?:الغي|الغاء).*طلب|نسيت.*(?:الرمز|pin|password))/u,
    tools: ["app_guide"],
  },
  {
    intent: MIMO_INTENTS.ORDER_STATUS_ETA,
    score: 0.96,
    pattern: /(?:(?:وين|اين) (?:صار )?طلبي|ويناته .*طلب|وين وصل .*طلب|طلباتي.*(?:وين|وصل|حاله)|اخبرني عن .*طلب|شوفلي شصار على .*طلب|track .*طلب|current (?:order|طلب) status|طلبي الاخير|الطلب الاخير|وقت وصول الطلب|الطلب المتاخر|طلب المطعم|حاله طلبي|تتبع|متي يوصل|وقت الوصول|تاخر طلبي|مندوب|بالطريق|رقم الطلب)/u,
    tools: ["my_recent_orders", "diagnose_problem"],
  },
  {
    intent: MIMO_INTENTS.APP_HELP,
    score: 0.95,
    pattern: /(?:(?:تكسي|تاكسي|taxi).*(?:شگد|شكد|كم|سعر|اجره|fare|يكلف|تكلف)|(?:شگد|شكد|كم|سعر|اجره).*(?:تكسي|تاكسي|taxi))/u,
    tools: ["app_guide"],
  },
  {
    // Putting a named item in the cart is a catalog lookup first, not cart
    // arithmetic. The actual add remains a user-confirmed UI action.
    intent: MIMO_INTENTS.CATALOG_SEARCH,
    score: 0.955,
    pattern: /(?:(?:ضيف|ضيفلي|حط|حطلي|add).{0,55}(?:سله|سلة|cart|basket)|(?:سله|سلة|cart|basket).{0,55}(?:ضيف|ضيفلي|حط|حطلي|add))/u,
    tools: ["search_products"],
  },
  {
    intent: MIMO_INTENTS.CART_DELIVERY_MATH,
    score: 0.94,
    pattern: /(?:احسب|calculate|checkout total|guessed fees|three stores|سله|المجموع|مجموع|توصيل|قسيمه|خصم|قسم|نقسم|تقسيم الحساب|علي \d+|كم يطلع|كم يصير|كم المبلغ|اجور|رسوم|دينار|iqd|الفرق بين خيارين|ثلاثه متاجر)/u,
    tools: ["quote_order", "calculate", "my_coupons"],
  },
  {
    intent: MIMO_INTENTS.CATALOG_SEARCH,
    score: 0.91,
    pattern: /(?:ابحث|دور|find(?: me)?|search(?: for)?|القي|متجر|متاجر|ماركت|سوبرماركت|محل|مطعم|منتج|سعر|ارخص|اغلي|مقارنه|عروض|متوفر|المفتوحه|المفتوحة|اعلي تقييم|أعلى تقييم|الاكثر طلب|الأكثر طلب|منيو|وجبه|شاحن|حفاضات|عطر|دواء|صيدليه|صيدلية|صيدليات|غدا|عشا|فطور|اكل|آكل|اتسوق|أتسوق|جوعان|حلو|مشاوي|كباب|برگر|برغر|بيتزا|باجه|ملابس|هديه|ضيافه|ضيافة|ضيوف|^(?:بيض|سلك|دجاج|قيمر|ريزو|صونده|صوندة|انشائيه|انشائية)$|(?:(?:اريد|يوجد|اكو|جيب|جيبلي|احتاج).{0,45}(?:تماته|طماطه|طماطم|زيت|كوكيز|بسكويت|شوكولاته|بوظه|ايسكريم|معجون|اسنان|صابون|صابونه|تونا|سمج|سمك|معلب|مي صحه|ماء|جبس|چبس|بيض|سلك|دجاج|قيمر|ريزو|صونده|صوندة|انشائيه|انشائية)))/u,
    tools: ["search_products", "find_stores", "get_store_menu", "pick_for_me"],
  },
  {
    intent: MIMO_INTENTS.GREETING_CHAT,
    score: 0.86,
    pattern: /^(?:هلا|هلي|هلو|hello|السلام عليكم|سلام|صباح الخير|مساء الخير|كيفك|هلا ميمو كيف|شكو ميمو|اهلين ميمو|ميمو (?:كيف حالك|صباح الخير|مساء الخير|شكرا|اخبرني نكته|انا سعيد)|شكرا|تسلم|خوش|زين|مرحبا)(?:\s|$)/u,
    tools: [],
  },
  {
    intent: MIMO_INTENTS.APP_HELP,
    score: 0.88,
    pattern: /(?:ما يشتغل|ما يفتح|ما اكدر اطلب|مداكدر اطلب|ما اقدر اطلب|التطبيق|بلتطبيق|i need help|ساعدني|login|اسجل|تسجيل|دخول|عنوان|اشعار|تغيير اللغه|حول اللغه|حولي اللغه|ليش بالانجليزي|استعاده الحساب|استرجع حساب|الغاء طلب|زر الالغاء|رمز احاله|رمز احالة|كود مؤثر|دفع الكتروني|دفع المترووي|(?:الصفحات|صفحه).*(?:تحمل|تحميل)|(?:النت|انترنت).*(?:ضعيف|ماكو|تحميل|الصفحات)|(?:كيف|شلون) (?:اسجل|ادخل|الغي|ادفع|اضيف|افتح|استخدم)|ادفع|تكسي|تاكسي|وين القاه|وين الكاه)/u,
    tools: ["app_guide"],
  },
]);

export function classifyMimoIntent(value) {
  const normalized = normalizeMimoText(value);
  const variant = detectMimoVariant(value);
  if (isMimoPlaceQuery(normalized)) {
    return { intent: MIMO_INTENTS.APP_HELP, confidence: 0.968, normalized, variant, suggestedTools: ["search_places"] };
  }
  for (const rule of RULES) {
    if (rule.pattern.test(normalized)) {
      return { intent: rule.intent, confidence: rule.score, normalized, variant, suggestedTools: rule.tools };
    }
  }
  return {
    intent: MIMO_INTENTS.GENERAL_QUESTION,
    confidence: 0.55,
    normalized,
    variant,
    suggestedTools: [],
  };
}

/**
 * Force only the first, unambiguous data lookup. The model still extracts
 * arguments and chooses follow-up tools, but it cannot answer a live app
 * question from memory or skip the authoritative source entirely.
 */
export function initialMimoToolChoice(value, classification = classifyMimoIntent(value)) {
  const n = classification.normalized;
  let name = null;
  if (isMimoPlaceQuery(n)) name = "search_places";
  else if (/(?:(?:الغ|الغي|الغاء|إلغاء|cancel).*(?:طلب|order)|(?:طلب|order).*(?:الغ|الغي|الغاء|إلغاء|cancel))/u.test(n)) name = "my_recent_orders";
  else if (/(?:(?<![\p{L}\p{N}])(?:نفس|كرر|كررلي|تكرار|عيد|عيدلي|رجع|رجعلي|اعد|اعدلي|اعيد|اعيدلي)(?![\p{L}\p{N}]).{0,35}(?:طلبي|الطلب|طلب)|(?:طلبي|الطلب|طلب).{0,35}(?<![\p{L}\p{N}])(?:اريده|رجعه|كرره|عيده|تكرار)(?![\p{L}\p{N}])|last (?:order|طلب).*(?:رجع|repeat)|repeat(?: my)? last (?:order|طلب))/u.test(n)) name = "reorder_last";
  else if (/(?:(?:تكسي|تاكسي|taxi).*(?:محد|ما حد|لا يوجد|ماكو|no).*(?:قبل|سائق|سايق|كابتن|driver|accepted)|(?:محد|ما حد|لا يوجد|ماكو|لم يقبل).*(?:قبل|وافق).*(?:تكسي|تاكسي|taxi|رحله|مشوار|السياره)|(?:محد|ما حد|لا يوجد|ماكو|لم يقبل).*(?:سائق|سايق|كابتن|driver).*(?:تكسي|تاكسي|taxi|رحله|مشوار)|taxi.*no driver.*accepted)/u.test(n)) name = "app_guide";
  else if (/(?:(?:احتاج|اريد|دور|ابحث).{0,24}(?:خدمه|سباك|كهربائي|تنظيف|تبريد|تصليح)|(?:سباك|كهربائي|فني تبريد|عامل تنظيف).{0,24}(?:احتاج|اريد|دور|ابحث))/u.test(n)) name = "search_services";
  else if (classification.intent === MIMO_INTENTS.APP_HELP) name = "app_guide";
  else if (classification.intent === MIMO_INTENTS.ORDER_STATUS_ETA) name = "my_recent_orders";
  else if (
    classification.intent === MIMO_INTENTS.COMPLAINT_ESCALATION
    && /(?:اريد|ابي|ارفع|حولني|احچي|اتكلم).*(?:دعم|اداره|موظف)|(?:دعم|اداره).*(?:اريد|مباشر)/u.test(n)
  ) name = "escalate_to_admin";
  else if (/(?:كوبون|coupon|قسيمه)/u.test(n) && !/(?:احسب|المجموع|كم يطلع|كم يصير)/u.test(n)) name = "my_coupons";
  else if (classification.intent === MIMO_INTENTS.CATALOG_SEARCH) {
    if (/(?:اختارلي|اختار لي|اختر لي|اختار انت)/u.test(n)) name = "pick_for_me";
    else {
      name = /(?:متجر|محل|مطعم|ماركت|سوبرماركت|ملابس|هدية|الجديد|الجديده|افضل مطعم|احسن مطعم|اتسوق|اكل|صيدليه|صيدليات|المفتوحه|اعلي تقييم|الاكثر طلب)/u.test(n)
        ? "find_stores"
        : "search_products";
    }
  } else if (classification.intent === MIMO_INTENTS.CART_DELIVERY_MATH && /(?:كباب|برگر|برغر|بيتزا|شاحن|منتج|وجبه|اخذت|اخذ)/u.test(n)) {
    name = "search_products";
  }
  return name ? { type: "function", function: { name } } : "required";
}

export function mimoIntentPromptHint(value) {
  const result = classifyMimoIntent(value);
  return [
    "Deterministic routing hint (advisory; verify entities and live facts with tools):",
    `intent=${result.intent}`,
    `variant=${result.variant}`,
    `normalized=${JSON.stringify(result.normalized)}`,
    `suggested_tools=${result.suggestedTools.join(",") || "none"}`,
  ].join(" ");
}

