import { normalizeMimoText } from "./mimo.normalize.js";
import { MIMO_CUSTOMER_APP_MAP } from "./mimo.app-map.js";

/**
 * How Maslaki works — the facts Mimo uses to guide users and troubleshoot.
 * Written from the real app/backend behaviour (routes, statuses, rules).
 * Keep entries short and factual; Mimo rephrases them in his own voice.
 */

export const ORDER_STATUS_GUIDE = {
  pending: "بانتظار موافقة المحل",
  approved: "المحل وافق",
  accepted_by_store: "المحل استلم الطلب",
  preparing: "المحل يحضّر الطلب",
  ready_for_delivery: "الطلب جاهز وينتظر المندوب",
  courier_requested: "ندوّر على مندوب توصيل",
  courier_assigned: "انعين مندوب وراح للمحل",
  picked_up: "المندوب استلم الطلب وبالطريق",
  on_the_way: "الطلب بالطريق إلك",
  arrived: "المندوب وصل لعنوانك",
  delivered: "انوصل الطلب",
  delivered_by_courier: "المندوب سلّم الطلب — أكّد الاستلام",
  received_by_customer: "استلمت الطلب",
  completed: "الطلب مكتمل",
  cancelled_by_customer: "انت لغيت الطلب",
  cancelled_by_store: "المحل لغى الطلب",
  cancelled_by_admin: "الإدارة لغت الطلب",
  cancelled: "الطلب ملغي",
  failed_delivery: "التوصيل فشل",
  returned_if_needed: "الطلب ترجّع",
};

export const APP_GUIDE = [
  ...MIMO_CUSTOMER_APP_MAP,
  {
    id: "order_how",
    topic: "orders",
    keys: ["اطلب", "طلب", "شلون اطلب", "order", "checkout", "سلة", "اشتري"],
    text: "تختار المحل ← تضيف المنتجات للسلة ← تفتح السلة ← «مراجعة نهائية» ← تختار العنوان والملاحظة والكوبون وطريقة الدفع المتاحة ← تأكيد. طرق الدفع اللي تظهر إلك تنجلب مباشرة من التطبيق وقد تشمل الكاش وFIB والبطاقة. تگدر تطلب من 3 محلات كحد أقصى بنفس الطلب، ومسلكي يجمعها ضمن توصيل مجمّع واحد؛ المراجعة النهائية من السيرفر هي المرجع للسعر والأجور.",
  },
  {
    id: "order_track",
    topic: "orders",
    keys: ["تتبع", "وين طلبي", "تأخر", "متأخر", "track", "late", "حالة الطلب"],
    text: "من «الطلبات» بالشريط السفلي تشوف حالة كل طلب وتتبعه على الخريطة وتگدر ترسل رابط التتبع لأحد. إذا تأخر: افتح الطلب وتواصل ويه المحل أو المندوب من صفحة الطلب، وإذا ما تحلّت ارفع مشكلة للدعم.",
  },
  {
    id: "order_cancel",
    topic: "orders",
    keys: ["الغي", "الغاء", "إلغاء", "cancel", "ابطل"],
    text: "تگدر تلغي الطلب بنفسك من صفحة الطلب ما دام حالته: بانتظار الموافقة، أو وافق المحل، أو يحضّر، أو يدوّر مندوب. بعد ما يستلمه المندوب ما ينلغي من التطبيق — تواصل ويه الدعم.",
  },
  {
    id: "order_return",
    topic: "orders",
    keys: ["ارجاع", "إرجاع", "رجع", "غلط", "ناقص", "تالف", "return", "wrong item", "missing"],
    text: "إذا وصلك غلط أو ناقص أو تالف: من صفحة الطلب اطلب «إرجاع/مشكلة» واكتب السبب مع صورة إذا تگدر. وإذا عاجل ارفعها للدعم.",
  },
  {
    id: "order_after",
    topic: "orders",
    keys: ["تقييم", "قيم", "اعادة الطلب", "نفس الطلب", "reorder", "rate", "استلمت"],
    text: "بعد ما يوصل: أكّد الاستلام، وقيّم المحل والمندوب والمنتجات. وتگدر تعيد نفس الطلب بزر «إعادة الطلب».",
  },
  {
    id: "coupons",
    topic: "offers",
    keys: ["كوبون", "خصم", "كود", "coupon", "promo", "عروض"],
    text: "رموز الخصم ما يعرضها ميمو. إذا وصلك رمز من حملة رسمية، اكتبه بالسلة قبل التأكيد حتى يتحقق السيرفر من مدته وحده الأدنى والمحلات المشمولة.",
  },
  {
    id: "grouped_delivery_fee",
    topic: "orders",
    keys: ["اجور التوصيل", "أجور التوصيل", "توصيل عدة متاجر", "توصيل مجمع", "رسوم التوصيل", "delivery fee", "عدة محلات"],
    text: "بالتوصيل المجمّع: 1,000 د.ع لأول متجر و500 د.ع لكل متجر إضافي، وبحد أقصى 2,000 د.ع. التطبيق يعرضها بالسلة وبالمراجعة النهائية، لكن التسعيرة النهائية الراجعة من السيرفر هي المرجع.",
  },
  {
    id: "influencer_code_coupon",
    topic: "account",
    keys: ["رمز المؤثر", "كود المؤثر", "كوبون المؤثر", "رمز المشهور", "influencer code", "referral code"],
    text: "رمز المؤثر غير كوبون المؤثر: الرمز ينكتب عند إنشاء الحساب حتى ينسب التسجيل للمؤثر ويُستخدم مرة واحدة للحساب، أما الكوبون فهو خصم تسويقي مستقل تُطبق عليه شروطه عند الطلب. إدخال واحد ما يعوّض الثاني.",
  },
  {
    id: "address",
    topic: "account",
    keys: ["عنوان", "العنوان", "بلوك", "عمارة", "address", "location", "موقع"],
    text: "العناوين تنضاف وتتعدل من حسابك أو وقت المراجعة النهائية بالسلة (البلوك والعمارة والشقة). إذا الموقع ما يشتغل: فعّل صلاحية الموقع للتطبيق من إعدادات الموبايل.",
  },
  {
    id: "pin_reset",
    topic: "account",
    keys: ["نسيت", "الرمز", "رمز", "pin", "password", "باسورد", "ما اگدر ادخل", "تسجيل الدخول", "login"],
    text: "إذا نسيت الرمز: من شاشة الدخول دوس «نسيت الرمز الخاص بي»، اكتب رقم الهاتف المرتبط بالحساب، ثم أدخل OTP المرسل على واتساب. بعد نجاح التحقق اختار رمزاً سرياً جديداً. لا تعطي OTP أو رمزك لأي شخص، وإذا ما عندك الرقم القديم تواصل ويه الدعم.",
  },
  {
    id: "account_misc",
    topic: "account",
    keys: ["لغة", "اللغة", "حذف الحساب", "احذف", "اشعارات", "notifications", "delete account", "language"],
    text: "من «الحساب» ← الإعدادات: تغيّر اللغة، الإشعارات، المظهر، وتشغيل/إطفاء ميمو. تغيير الرمز وحذف الحساب يحتاجان تحقق OTP. حذف الحساب قابل للاسترجاع خلال 7 أيام، وبعدها يصير الحذف نهائياً.",
  },
  {
    id: "mimo_memory_privacy",
    topic: "account",
    keys: ["ذاكرة ميمو", "ميمو يتذكر", "شنو يعرف عني", "امسح ذاكرة ميمو", "خصوصية ميمو", "mimo memory"],
    text: "ذاكرة ميمو اختيارية من إعداداته. يحفظ فقط تفضيلات طويلة الأمد تصرّح بيها مثل الأكل المفضل أو الحساسية، وما لازم يحفظ كلمة سر أو OTP أو بطاقة. تگدر تسأله شنو يعرف عنك، تطلب منه ينسى معلومة، أو تطفي الذاكرة والتخصيص.",
  },
  {
    id: "session_expired",
    topic: "account",
    keys: ["انتهت الجلسة", "الجلسة منتهية", "سجل دخول مجددا", "session expired", "logged out"],
    text: "رسالة «انتهت الجلسة» تعني أن رمز الدخول الحالي ما عاد صالحاً. ارجع لشاشة الدخول وسجّل من جديد؛ إذا تكررت بعد دخول ناجح، حدّث التطبيق وارفع المشكلة للدعم مع وقت ظهورها، بدون إرسال رمزك.",
  },
  {
    id: "location_signup",
    topic: "account",
    keys: ["شغل الموقع", "الموقع شغال", "إنشاء حساب", "انشاء حساب", "صلاحية الموقع", "precise location", "location permission"],
    text: "إنشاء الحساب ما يحتاج تشغيل الموقع. الموقع يُطلب فقط عند اختيار عنوان أو طلب خدمة تعتمد على المكان مثل التوصيل والتكسي؛ وقتها فعّل السماح أثناء الاستخدام والموقع الدقيق حتى يتحدد مكانك بصورة صحيحة. إذا ظهر طلب الموقع أثناء التسجيل، حدّث التطبيق لآخر نسخة؛ وإذا استمر أرسل للدعم نوع الجهاز وإصدار التطبيق.",
  },
  {
    id: "taxi_how",
    topic: "taxi",
    keys: ["تكسي", "taxi", "كابتن", "سايق", "سائق", "سيارة", "السيارة", "مشوار", "رحلة", "اجرة", "أجرة"],
    text: "التكسي: تحدد مكان الانطلاق والوصول، تقترح الأجرة، والكباتن القريبين يوافقون أو يقترحون سعر. إذا ماكو أحد قبل تگدر «ترفع الأجرة». خلال الرحلة تگدر تحچي ويه الكابتن أو تتصل بيه، تشارك رابط الرحلة ويه أهلك، وأكو زر طوارئ. بعدها تقيّم الكابتن. تگدر تلغي الرحلة من شاشتها.",
  },
  {
    id: "taxi_problems",
    topic: "taxi",
    keys: ["ماكو كابتن", "ماكو سايق", "ماكو سائق", "محد قبل", "ما حد وافق", "لم يقبل", "no captain", "no driver", "الكابتن تأخر", "ما اجه"],
    text: "إذا محد قبل: ارفع الأجرة شوية أو انتظر، وتأكد إن موقع الانطلاق صحيح. إذا الكابتن تأخر: تواصل وياه من الرحلة. أي مشكلة أمان: زر الطوارئ فوراً.",
  },
  {
    id: "services",
    topic: "services",
    keys: ["خدمة", "خدمات", "سباك", "كهربائي", "فني", "حجز", "service", "booking"],
    text: "خدمات مسلكي: تدوّر على الخدمة (سباكة، كهرباء، تبريد، تنظيف...)، تشوف مقدم الخدمة وسعره وتقييمه، وتحجز أو تراسله. بعد الخدمة تقيّمه.",
  },
  {
    id: "community",
    topic: "community",
    keys: ["مجتمع", "منشور", "بوست", "ستوري", "ريلز", "community", "post", "story", "reel", "رسائل", "شات", "بلاغ", "ابلاغ"],
    text: "المجتمع (تبويب مجتمع): تنشر منشورات وصور وستوري وريلز، تتابع الناس، تعلّق وتتفاعل، وتراسل من تبويب الرسائل (بيها مكالمات وملصقات). إذا شفت شي مسيء: دوس على النقاط الثلاث ← إبلاغ.",
  },
  {
    id: "community_block_report",
    topic: "community",
    keys: ["احظر مستخدم", "حظر شخص", "فك الحظر", "ابلغ عن منشور", "إبلاغ عن منشور", "محتوى مسيء", "block user", "report post"],
    text: "من ملف المستخدم تگدر تحظره أو تفك الحظر. وللمنشور المسيء افتح قائمة النقاط الثلاث واختر «إبلاغ» وحدد السبب. الحظر والإبلاغ إجراءان مختلفان: الحظر يوقف العلاقة بين الحسابين، والإبلاغ يرسل المحتوى للمراجعة.",
  },
  {
    id: "community_identity",
    topic: "community",
    keys: ["اسمي ما يظهر", "صورتي ما تظهر", "صاحب المنشور", "اسم المستخدم فوق الريل", "هوية المنشور", "profile missing", "post author"],
    text: "المنشور والريل والتعليق المفروض يعرضون هوية صاحب المحتوى حسب بيانات حسابه. إذا الاسم أو الصورة ما ظهروا، حدّث الصفحة وتأكد أن الحساب مو محذوف؛ وإذا استمرت ارفع للدعم رابط أو صورة المحتوى بدون بيانات حساسة.",
  },
  {
    id: "community_comments",
    topic: "community",
    keys: ["التعليقات ما تظهر", "افتح التعليقات", "تعليقات الريل", "تعليق المنشور", "comments missing", "reel comments"],
    text: "التعليقات تُفتح من زر التعليقات بالمنشور أو الريل. إذا ما ظهرت، جرّب تحديث المحتوى وافحص الإنترنت؛ قد يكون التعليق محذوفاً أو المحتوى غير متاح. لا تعتبر عدد التعليقات دليلاً أن كلها ما زالت ظاهرة.",
  },
  {
    id: "social_call_microphone",
    topic: "community",
    keys: ["الميكروفون ما يشتغل", "صوت المكالمة", "ما يسمعني", "مكالمة بدون صوت", "microphone call", "call no audio"],
    text: "إذا الطرف الثاني ما يسمعك بالمكالمة: فعّل صلاحية الميكروفون لمسلكي من إعدادات الهاتف، تأكد أن زر الكتم مطفي، وافصل سماعة بلوتوث غير مقصودة. بعدها أعد فتح المكالمة؛ إذا استمرت ارفع للدعم نوع الجهاز ووقت المشكلة.",
  },
  {
    id: "social_call_background",
    topic: "community",
    keys: ["المكالمة تنقطع بالخلفية", "تنقطع عند غلق الشاشة", "الاتصال بالخلفية", "مكالمة تغلق", "background call", "screen lock call"],
    text: "إذا المكالمة تنقطع عند قفل الشاشة أو الخروج: فعّل إشعارات مسلكي، اسمح بنشاط الخلفية، واستثنه من توفير البطارية إذا جهازك يوفر هالخيار. لا تغلق التطبيق بالقوة أثناء المكالمة؛ وإذا استمرت المشكلة حدّث التطبيق وارفعها للدعم.",
  },
  {
    id: "pharmacy",
    topic: "pharmacy",
    keys: ["صيدلية", "دواء", "وصفة", "pharmacy", "prescription"],
    text: "الصيدليات من قسم التسوق. بعض الأدوية تحتاج وصفة: ترفع صورة الوصفة وقت الطلب والصيدلي يراجعها. للجرعات والاستشارة اسأل الصيدلي.",
  },
  {
    id: "notifications_fix",
    topic: "troubleshooting",
    keys: ["توصلني", "اشعارات", "الاشعارات", "اشعار", "notification", "push"],
    text: "إذا الإشعارات ما توصل: تأكد إن إشعارات مسلكي مفعّلة من إعدادات الموبايل، شيل التطبيق من «توفير البطارية»، وسجّل خروج ودخول حتى يتسجل جهازك من جديد.",
  },
  {
    id: "app_slow_crash",
    topic: "troubleshooting",
    keys: ["يعلگ", "يعلق", "بطيء", "يطفي", "ما يفتح", "الصفحات", "تحميل", "النت", "crash", "slow", "freeze", "خلل", "مشكلة بالتطبيق"],
    text: "إذا التطبيق يعلگ أو بطيء: تأكد من الإنترنت، سكّر التطبيق وافتحه، حدّثه لآخر نسخة من المتجر، وإذا بقت المشكلة فرّغ الكاش من إعدادات الموبايل. إذا تكررت أرفعها للدعم ويه وصف شنو صار بالضبط.",
  },
  {
    id: "upload_fail",
    topic: "troubleshooting",
    keys: ["ما يرفع", "رفع صورة", "الصورة", "upload", "image"],
    text: "إذا الصورة ما ترتفع: تأكد من صلاحية الصور/الكاميرا للتطبيق، جرّب صورة أصغر، وتأكد من الإنترنت.",
  },
  {
    id: "support_contact",
    topic: "support",
    keys: ["دعم", "شكوى", "ادارة", "الإدارة", "support", "complaint", "مشكلة"],
    text: "الدعم: من «الحساب» ← الدعم ترفع تذكرة وتتابعها وتراسل الموظف. أو احچي ويه ميمو وهو يرفعها للإدارة إذا ما گدر يحلها.",
  },
  {
    id: "support_link_active",
    topic: "support",
    keys: ["اربط الطلب بالدعم", "ربط طلب", "ربط رحلة", "تذكرة عن طلب", "تذكرة عن رحلة", "link order", "link ride"],
    text: "داخل محادثة الدعم تگدر تربط التذكرة بطلب أو رحلة نشطة تخص حسابك حتى يشوف الفريق الحالة الصحيحة. تظهر الكيانات النشطة الخاصة بك فقط؛ إذا ما ظهر الطلب أو الرحلة افتح تفاصيله أولاً وتأكد أنه مو منتهي.",
  },
  {
    id: "forced_update",
    topic: "troubleshooting",
    keys: ["تحديث اجباري", "تحديث إجباري", "لازم احدث", "نسخة قديمة", "force update", "update required"],
    text: "إذا ظهر تحديث إجباري، نزّل آخر نسخة من متجر جهازك وافتحها من جديد. على الويب حدّث الصفحة؛ وإذا بقيت النسخة القديمة أغلق التبويب وافتح الموقع مرة ثانية حتى يتجدد الكاش.",
  },
];

const APP_GUIDE_TOPICS = new Set([
  "orders", "offers", "account", "taxi", "services", "community",
  "pharmacy", "troubleshooting", "support",
]);
const APP_GUIDE_UNSAFE = /(?:https?:\/\/|(?:otp|password|passcode|cvv|pin|رمز\s*(?:الدخول|التحقق)|كلمة\s*(?:السر|المرور))\s*[:=\-]\s*\S+)/iu;

export function validateMimoAppGuide(entries = APP_GUIDE) {
  const ids = new Set();
  for (const entry of entries) {
    if (!entry?.id || !APP_GUIDE_TOPICS.has(entry.topic)
        || !Array.isArray(entry.keys) || entry.keys.length === 0
        || String(entry.text || "").trim().length < 10) {
      throw new Error("INVALID_MIMO_APP_GUIDE_ENTRY");
    }
    if (ids.has(entry.id)) throw new Error(`DUPLICATE_MIMO_APP_GUIDE_ID:${entry.id}`);
    if (APP_GUIDE_UNSAFE.test(entry.text)) throw new Error(`UNSAFE_MIMO_APP_GUIDE:${entry.id}`);
    ids.add(entry.id);
  }
  return { entries: entries.length, topics: new Set(entries.map((entry) => entry.topic)).size };
}

validateMimoAppGuide();
for (const entry of APP_GUIDE) {
  Object.freeze(entry.keys);
  Object.freeze(entry);
}
Object.freeze(APP_GUIDE);
Object.freeze(ORDER_STATUS_GUIDE);

/** Picks the guide entries most relevant to a question. */
export function findGuide(query, { limit = 3 } = {}) {
  const q = normalizeMimoText(query);
  // Describing a problem? Prefer the troubleshooting entries.
  const isProblem = /(ما يشتغل|ما يفتح|ما توصل|ما يوصل|مشكلة|خلل|عطل|يعلگ|يعلق|ما اگدر|ما أگدر|not working|doesn't|can't|problem)/i.test(q);
  const scored = APP_GUIDE.map((g) => {
    // Prefer the most specific matching phrase. Summing overlapping aliases
    // (e.g. "طلب", "اطلب", "شلون اطلب") made broad articles outrank an
    // exact destination such as "شلون اطلب تكسي".
    const keyScore = [...new Set(g.keys.map((key) => normalizeMimoText(key)))].reduce((best, normalizedKey) => {
      return q.includes(normalizedKey)
        ? Math.max(best, normalizedKey.length)
        : best;
    }, 0);
    return {
      g,
      score: keyScore +
        (q.includes(g.topic) ? 2 : 0) +
        (keyScore > 0 && isProblem && g.topic === "troubleshooting" ? 6 : 0),
    };
  })
    .filter((x) => x.score > 0)
    .sort((a, b) => b.score - a.score)
    .slice(0, limit);
  return scored.map(({ g }) => ({ id: g.id, topic: g.topic, how: g.text }));
}

const GUIDE_SECTION = Object.freeze({
  orders: "orders",
  taxi: "taxi",
  offers: "offers",
  community: "community",
  services: "services",
  pharmacy: "pharmacy",
});

const GUIDE_ID_SECTION = Object.freeze({
  cart_direct_entry: "cart",
});

/**
 * Answers stable Maslaki how-to/troubleshooting questions without spending an
 * AI call. Live account state and mutations are deliberately excluded.
 */
export function resolveMimoGuideLocally(query) {
  const normalized = normalizeMimoText(query);
  if (!normalized) return null;
  const asksProcedure = /(?:شلون|كيف|طريقه|طريقة|منين|وين الكه|وين القى|ما يشتغل|ما يفتح|ما توصل|مشكله|مشكلة|بطيء|يعلق|يعلگ|استخدم|استعمال|تفعيل|صلاحيات|اشعارات|إشعارات|تحديث|كاش|حذف الحساب|افتح|وديني)/u.test(normalized);
  if (!asksProcedure) return null;

  // These need authenticated live tools or an explicit confirmation, never a
  // static article. Keep the patterns broad on purpose.
  const needsLiveState = /(?:(?:الغ|الغي|الغاء|ابطل|cancel).*(?:طلب|رحله|تكسي)|(?:وين|اين|تتبع|حاله|وصل|تاخر).*(?:طلبي|الطلب|رحلتي)|(?:طلبي|رحلتي|حسابي|رصيدي|كوبوناتي)|(?:محد|ما حد|لا يوجد).*(?:سائق|سايق|كابتن)|(?:استرجاع|ارجع فلوس|refund)|(?:اشتك|شكوى|دعم).*(?:طلبي|حسابي))/u.test(normalized);
  if (needsLiveState) return null;

  const guides = findGuide(query, { limit: 2 });
  if (!guides.length) return null;
  const primary = guides[0];
  const targetSection = GUIDE_ID_SECTION[primary.id] || GUIDE_SECTION[primary.topic];
  return {
    text: guides.map((item) => item.how).join("\n"),
    topic: primary.topic,
    guideIds: guides.map((item) => item.id),
    ui: [
      ...(targetSection
        ? [{ type: "open_section", section: targetSection }]
        : []),
      { type: "mood", mood: "thinking" },
    ],
  };
}
