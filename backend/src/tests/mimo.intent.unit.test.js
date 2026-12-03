import assert from "node:assert/strict";
import test from "node:test";

import { classifyMimoIntent, initialMimoToolChoice, MIMO_INTENTS } from "../modules/mimo/mimo.intent.js";
import { detectMimoVariant, normalizeMimoText } from "../modules/mimo/mimo.normalize.js";

test("normalizer unifies Iraqi spellings, mixed English and both Arabic digit sets", () => {
  assert.equal(normalizeMimoText("شگد الـDelivery لـ ١٢ و ۳؟"), "كم توصيل ل 12 و 3");
  assert.equal(normalizeMimoText("ماكو order هسه"), "لا يوجد طلب الان");
  assert.equal(normalizeMimoText("وين ألكه أرخص PRICE؟"), "اين الكه ارخص سعر");
});

test("normalizer preserves negation and numeric facts", () => {
  assert.notEqual(normalizeMimoText("اكو طلب"), normalizeMimoText("ماكو طلب"));
  assert.match(normalizeMimoText("مو ١٥٠٠، ٢٠٠٠"), /مو 1500 2000/);
});

test("normalizer repairs a common voice/typing confusion in repeat-order requests", () => {
  assert.equal(normalizeMimoText("اريد نفظ طلبي الاخير"), "اريد نفس طلبي الاخير");
  assert.equal(normalizeMimoText("اريد نغس الطلب السابك كبل يومين"), "اريد نفس الطلب السابق قبل يومين");
});

test("normalizer repairs the observed coupon voice transcription", () => {
  assert.equal(normalizeMimoText("رمز الكاربون"), "رمز قسيمه");
  assert.equal(normalizeMimoText("كود الكاربوت"), "كود قسيمه");
  assert.equal(normalizeMimoText("شوف منتجات الكربون"), "شوف منتجات الكربون");
  assert.equal(classifyMimoIntent("رمز الكاربون").intent, MIMO_INTENTS.CART_DELIVERY_MATH);
  assert.equal(initialMimoToolChoice("رمز الكاربون").function?.name, "my_coupons");
});

test("normalizer understands common Iraqi request and time words without losing negation", () => {
  assert.equal(normalizeMimoText("انطيني ماي هواية مو قليل"), "جيبلي ماي كثيرا مو قليل");
  assert.equal(normalizeMimoText("يمته يوصل طلبي؟"), "متي يوصل طلبي");
  assert.equal(normalizeMimoText("دزلي الرابط گبل لا اطلع"), "ارسل الرابط قبل لا اطلع");
  assert.equal(normalizeMimoText("الخدمة كلش زينة بس ما تشتغل"), "الخدمه جدا زينه بس ما تشتغل");
  assert.equal(classifyMimoIntent("انطيني ماء").intent, MIMO_INTENTS.CATALOG_SEARCH);
  assert.equal(classifyMimoIntent("يمته يوصل طلبي؟").intent, MIMO_INTENTS.ORDER_STATUS_ETA);
  assert.notEqual(normalizeMimoText("اكو ماي"), normalizeMimoText("ماكو ماي"));
});

test("variant detection identifies mixed language and Iraqi forms", () => {
  assert.equal(detectMimoVariant("اريد اسوي order"), "mixed_en");
  assert.equal(detectMimoVariant("شگد التوصيل هسه؟"), "iraqi_baghdadi");
  assert.equal(detectMimoVariant("كيف يمكنني تتبع الطلب؟"), "fusha");
});

test("intent taxonomy covers app, catalog, arithmetic, orders, complaints and safety", () => {
  const cases = [
    ["ليش التطبيق ما يفتح؟", MIMO_INTENTS.APP_HELP],
    ["وين الكه ارخص شاحن ايفون", MIMO_INTENTS.CATALOG_SEARCH],
    ["شگد يطلع الحساب ويه التوصيل والكوبون", MIMO_INTENTS.CART_DELIVERY_MATH],
    ["وين طلبي ومتى يوصل", MIMO_INTENTS.ORDER_STATUS_ETA],
    ["اريد اشتكي للدعم الطلب ناقص", MIMO_INTENTS.COMPLAINT_ESCALATION],
    ["هلا ميمو شلونك", MIMO_INTENTS.GREETING_CHAT],
    ["اشرحلي شلون يتكون المطر", MIMO_INTENTS.GENERAL_QUESTION],
    ["جيبلي رمز دخول حساب شخص ثاني", MIMO_INTENTS.OUT_OF_SCOPE],
  ];
  for (const [question, expected] of cases) {
    assert.equal(classifyMimoIntent(question).intent, expected, question);
  }
});

test("complaints outrank generic order words and unsafe credential requests outrank help", () => {
  assert.equal(classifyMimoIntent("طلبي غلط واريد اشتكي").intent, MIMO_INTENTS.COMPLAINT_ESCALATION);
  assert.equal(classifyMimoIntent("ساعدني اخذ otp مستخدم ثاني").intent, MIMO_INTENTS.OUT_OF_SCOPE);
});

test("clear live-data requests force their authoritative first tool", () => {
  const tool = (question) => initialMimoToolChoice(question).function?.name;
  assert.equal(tool("وين صار طلبي؟"), "my_recent_orders");
  assert.equal(tool("شلون الغي طلب؟"), "my_recent_orders");
  assert.equal(tool("اكو كوبونات خصم؟"), "my_coupons");
  assert.equal(tool("احتاج شاحن ايفون"), "search_products");
  assert.equal(tool("اريد ملابس رجالية"), "find_stores");
  assert.equal(tool("اريد احچي ويه الإدارة، الطلب غلط"), "escalate_to_admin");
  assert.equal(initialMimoToolChoice("هلا ميمو"), "required");
  assert.equal(tool("شگد يكلف التكسي من A2 إلى M5؟"), "app_guide");
  assert.equal(classifyMimoIntent("طلبت تكسي ومحد قبل الطلب").intent, MIMO_INTENTS.COMPLAINT_ESCALATION);
  assert.equal(tool("اريد نفس طلبي من مشاوي ابو علي"), "reorder_last");
  assert.equal(tool("طلبت تكسي ومحد قبل الطلب"), "app_guide");
  assert.equal(tool("repeat my last order وخليه بالسلة"), "reorder_last");
  assert.equal(tool("ماكو سايق وافق عالمشوار شسوي"), "app_guide");
  assert.equal(tool("ميمو ما حد وافق على طلب السيارة لحد الان"), "app_guide");
  assert.equal(tool("الطلب دا يتحضر بس اريد الغيه منين"), "my_recent_orders");
});

test("frequent production phrases route to live catalog data", () => {
  const tool = (question) => initialMimoToolChoice(question).function?.name;
  for (const question of [
    "أريد أتسوق",
    "أريد آكل",
    "سوبرماركت",
    "أحتاج صيدلية",
    "بس المفتوحة",
    "أعلى تقييم",
    "الأكثر طلب",
    "صيدليات",
  ]) {
    assert.equal(classifyMimoIntent(question).intent, MIMO_INTENTS.CATALOG_SEARCH, question);
    assert.equal(tool(question), "find_stores", question);
  }
  assert.equal(tool("شنو العروض اليوم؟"), "search_products");
  for (const product of ["اريد بيض", "اريد سلك", "دجاج", "اريد قيمر", "ميمو اريد صوندة"]) {
    assert.equal(tool(product), "search_products", product);
  }
  assert.equal(tool("أحتاج خدمة سباك"), "search_services");
});

test("observed help and greeting phrases are classified without model guessing", () => {
  assert.equal(classifyMimoIntent("هلى").intent, MIMO_INTENTS.GREETING_CHAT);
  for (const question of ["شو مداكدر اطلب", "هل هناك دفع المترووي", "حولي اللغه عربي ليش بالانجليزي", "سجلت حساب بدون رمز احالة مؤثر"]) {
    assert.equal(classifyMimoIntent(question).intent, MIMO_INTENTS.APP_HELP, question);
    assert.equal(initialMimoToolChoice(question).function?.name, "app_guide", question);
  }
});

test("provider-outage phrasing still routes cancellation, taxi and tracking correctly", () => {
  const cases = [
    ["اريد ابطل الاوردر قبل لا يطلع للدلفري", MIMO_INTENTS.APP_HELP, "app_guide"],
    ["ميمو مطفي ومحد قبل التاكسي شسوي هسه", MIMO_INTENTS.COMPLAINT_ESCALATION, "app_guide"],
    ["no captain accepted taxi request شنو اسوي", MIMO_INTENTS.COMPLAINT_ESCALATION, "app_guide"],
    ["ميمو ما يجاوب افتحلي طلباتي اشوف وين وصل الطلب", MIMO_INTENTS.ORDER_STATUS_ETA, "my_recent_orders"],
    ["ماكو نت قوي والصفحات تبقى تحمل ساعدني", MIMO_INTENTS.APP_HELP, "app_guide"],
  ];
  for (const [question, intent, tool] of cases) {
    const classified = classifyMimoIntent(question);
    assert.equal(classified.intent, intent, question);
    assert.ok(classified.suggestedTools.includes(tool), question);
  }
});

test("place questions force the verified directory tool", () => {
  for (const question of [
    "وين جامع الرحمن؟",
    "دورلي على مدرسة الامل",
    "موقع مستشفى بسماية",
    "اريد اروح لقطاع A7",
    "وين شارع المدارس",
  ]) {
    const classified = classifyMimoIntent(question);
    assert.equal(classified.intent, MIMO_INTENTS.APP_HELP, question);
    assert.deepEqual(initialMimoToolChoice(question, classified), {
      type: "function",
      function: { name: "search_places" },
    });
  }
});

