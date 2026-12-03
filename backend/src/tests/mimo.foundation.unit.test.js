import assert from "node:assert/strict";
import test from "node:test";

import { MIMO_FOUNDATION_KNOWLEDGE, MIMO_FOUNDATION_REVISION, resolveMimoFoundation, validateMimoFoundation } from "../modules/mimo/mimo.foundation.js";
import { seedMimoFoundation } from "../modules/mimo/mimo.learning.worker.js";

test("Mimo foundation is stable, broad and has no duplicate questions", () => {
  const result = validateMimoFoundation();
  assert.ok(result.entries >= 128);
  assert.ok(result.questions >= 360);
  assert.ok(result.canonicalQuestions >= 128);
  assert.ok(MIMO_FOUNDATION_KNOWLEDGE.some((entry) => entry.topic === "iraq"));
  assert.ok(MIMO_FOUNDATION_KNOWLEDGE.some((entry) => entry.topic === "security"));
  assert.ok(MIMO_FOUNDATION_KNOWLEDGE.some((entry) => entry.topic === "digital_literacy"));
  assert.ok(MIMO_FOUNDATION_KNOWLEDGE.some((entry) => entry.topic === "basmaya"));
  assert.ok(MIMO_FOUNDATION_KNOWLEDGE.some((entry) => entry.topic === "iraq_culture"));
  assert.ok(MIMO_FOUNDATION_KNOWLEDGE.some((entry) => entry.topic === "cars_safety"));
  assert.equal(Object.isFrozen(MIMO_FOUNDATION_KNOWLEDGE), true);
  assert.ok(MIMO_FOUNDATION_KNOWLEDGE.every((entry) =>
    Object.isFrozen(entry) && Object.isFrozen(entry.questions)));
  assert.match(MIMO_FOUNDATION_REVISION, /^[a-f0-9]{64}$/u);
});

test("foundation validation blocks conflicting, live and high-risk fixed answers", () => {
  assert.throws(
    () => validateMimoFoundation([
      { topic: 'one', questions: ['شنو عاصمة العراق؟'], answer: 'بغداد' },
      { topic: 'two', questions: ['ما هي عاصمة العراق؟'], answer: 'البصرة' },
    ]),
    /CONFLICTING_MIMO_FOUNDATION_ANSWER/u,
  );
  assert.throws(
    () => validateMimoFoundation([
      { topic: 'medical', questions: ['شنو جرعة هذا الدواء؟'], answer: 'خذ حبتين' },
    ]),
    /UNSAFE_MIMO_FOUNDATION/u,
  );
  assert.throws(
    () => validateMimoFoundation([
      { topic: 'market', questions: ['شكد سعر الدولار؟'], answer: 'سعر الدولار ثابت' },
    ]),
    /UNSAFE_MIMO_FOUNDATION/u,
  );
});

test("foundation answers Iraqi paraphrases locally without an AI provider", () => {
  assert.equal(resolveMimoFoundation("عمو شنو عاصمة العراق")?.text, "عاصمة العراق هي بغداد.");
  assert.equal(resolveMimoFoundation("الواي فاي والداتا شنو الفرق بينهم؟")?.topic, "digital_literacy");
  assert.match(resolveMimoFoundation("اكو واي فاي بس ماكو انترنت ليش؟")?.text || "", /مو نفس الشي/u);
  assert.match(resolveMimoFoundation("احد طلب مني رمز التحقق شسوي؟")?.text || "", /لا تعطي/u);
  assert.match(resolveMimoFoundation("أقرأ وأنسى بسرعة شسوي؟")?.text || "", /تسترجع/u);
  assert.match(resolveMimoFoundation("شلون احسب سعر القطعة؟")?.text || "", /اقسم/u);
  assert.match(resolveMimoFoundation("الرام نفس مساحة الهاتف؟")?.text || "", /مساحة عمل مؤقتة/u);
  assert.match(resolveMimoFoundation("incognito يخفي كلشي؟")?.text || "", /ما يخفي نشاطك/u);
  assert.match(resolveMimoFoundation("شلون اكتب شكوى واضحة؟")?.text || "", /الخطوات/u);
  assert.match(resolveMimoFoundation("اذا مسحت التطبيق يروح الحساب؟")?.text || "", /ما تعني حذف الحساب/u);
  assert.match(resolveMimoFoundation("الكليو شكد غرام؟")?.text || "", /1000 غرام/u);
  assert.equal(resolveMimoFoundation("الكيلو كم متر؟"), null);
  assert.equal(resolveMimoFoundation("كيلو شكد متر"), null);
  assert.match(resolveMimoFoundation("الكيلومتر كم متر؟")?.text || "", /1000 متر/u);
  assert.match(resolveMimoFoundation("ليش يصير ليل ونهار؟")?.text || "", /دوران الأرض/u);
  assert.match(resolveMimoFoundation("قانون مساحة المستطيل شنو؟")?.text || "", /الطول مضروباً بالعرض/u);
  assert.match(resolveMimoFoundation("شنو الفرق بين الحقيقة والرأي؟")?.text || "", /يمكن فحصها/u);
  assert.match(resolveMimoFoundation("GB كم MB؟")?.text || "", /1000 MB/u);
  assert.match(resolveMimoFoundation("شنو الفرق بين مسح الكاش ومسح البيانات؟")?.text || "", /الملفات المؤقتة/u);
  assert.match(resolveMimoFoundation("zip شنو يعني؟")?.text || "", /ملفاً أو أكثر/u);
  assert.match(resolveMimoFoundation("الاستنتاج يعتبر حقيقة؟")?.text || "", /ما نعرضه كحقيقة مؤكدة/u);
  assert.match(resolveMimoFoundation("التزامن يثبت السبب؟")?.text || "", /مو بالضرورة/u);
  assert.match(resolveMimoFoundation("شلون اقارن بين خيارين بعدل؟")?.text || "", /حدد المعايير/u);
  assert.match(resolveMimoFoundation("متى اسأل سؤال توضيحي؟")?.text || "", /سؤالاً واحداً محدداً/u);
  assert.match(resolveMimoFoundation("ليش تاريخ المصدر مهم؟")?.text || "", /تصف الوضع الحالي/u);
  assert.match(resolveMimoFoundation("السعر زاد كم بالمية؟")?.text || "", /القيمة القديمة/u);
  assert.match(resolveMimoFoundation("گوگل متصفح لو محرك بحث؟")?.text || "", /المتصفح برنامج/u);
  assert.match(resolveMimoFoundation("دخلت معلوماتي برابط مشبوه شسوي؟")?.text || "", /غيّر كلمة السر/u);
  assert.match(resolveMimoFoundation("العينة تمثل الجميع؟")?.text || "", /ما تمثل الجميع/u);
  assert.match(resolveMimoFoundation("شلون احل سوء تفاهم؟")?.text || "", /بدون اتهام/u);
  assert.match(resolveMimoFoundation("خصم كبير يعني صفقة جيدة؟")?.text || "", /السعر النهائي/u);
  assert.match(resolveMimoFoundation("الخبر منتشر يعني موثوق؟")?.text || "", /الانتشار يقيس التفاعل/u);
  assert.match(resolveMimoFoundation("هل AI ممكن يخطأ؟")?.text || "", /معلومة تبدو مقنعة/u);
  assert.match(resolveMimoFoundation("رأي الأغلبية دليل؟")?.text || "", /ما يحول الادعاء/u);
  assert.match(resolveMimoFoundation("كل الشغلات مهمة شسوي؟")?.text || "", /أثرها وموعدها/u);
  assert.match(resolveMimoFoundation("ليش نشوف البرق قبل الرعد؟")?.text || "", /الضوء يصل/u);
  assert.match(resolveMimoFoundation("kW و kWh شنو الفرق؟")?.text || "", /الطاقة المستهلكة/u);
  assert.match(resolveMimoFoundation("متى استخدم الوسيط بدل المعدل؟")?.text || "", /قيم شاذة/u);
  assert.match(resolveMimoFoundation("المبيعات كلها ربح؟")?.text || "", /طرح التكاليف/u);
  assert.match(resolveMimoFoundation("ليش المشروع يربح وما عنده كاش؟")?.text || "", /توقيته/u);
  assert.equal(resolveMimoFoundation("منو احسن مطعم قريب؟"), null);
  assert.equal(resolveMimoFoundation("شكد سعر الدولار اليوم؟"), null);
});

test("expanded Iraqi, Basmaya and car knowledge works offline", () => {
  assert.match(resolveMimoFoundation("بسماية وين مكانها؟")?.text || "", /جنوب شرق بغداد/u);
  assert.match(resolveMimoFoundation("ليش يسموه العراق بلاد الرافدين؟")?.text || "", /دجلة والفرات/u);
  assert.match(resolveMimoFoundation("السيارة ارتفعت حرارتها شسوي؟")?.text || "", /لا تفتح غطاء الرديتر/u);
  assert.match(resolveMimoFoundation("ضغط التواير شكد يكون؟")?.text || "", /ملصق باب السائق/u);
  assert.match(resolveMimoFoundation("ثقافة العراقيين كلها وحدة؟")?.text || "", /متنوع/u);
});

test("practical technology, reasoning and Iraqi culture knowledge works offline", () => {
  assert.match(resolveMimoFoundation("شنو الـ API؟")?.text || "", /واجهة منظمة/u);
  assert.match(resolveMimoFoundation("ليش الذكاء الاصطناعي يختلق جواب؟")?.text || "", /غير صحيح/u);
  assert.match(resolveMimoFoundation("شارع المتنبي ليش مشهور؟")?.text || "", /مكتبات/u);
  assert.match(resolveMimoFoundation("شنو الشناشيل؟")?.text || "", /خشبية/u);
  assert.match(resolveMimoFoundation("شنو الفرق بين APK و AAB؟")?.text || "", /حزمة نشر/u);
  assert.match(resolveMimoFoundation("شنو مشكلة N+1؟")?.text || "", /استعلام/u);
  assert.match(resolveMimoFoundation("شنو CDN؟")?.text || "", /خوادم موزعة/u);
  assert.match(resolveMimoFoundation("شنو طاق كسرى؟")?.text || "", /قوسه الآجري/u);
});

test("foundation seeding stores reviewed global answers without expiry", async () => {
  const calls = [];
  const client = {
    async query(sql, params) {
      calls.push({ sql: String(sql), params });
      return { rowCount: 1, rows: [] };
    },
  };
  const entries = [{
    topic: "iraq",
    questions: ["شنو عاصمة العراق؟", "ما هي عاصمة العراق؟"],
    answer: "عاصمة العراق هي بغداد.",
  }];
  assert.equal(await seedMimoFoundation(client, entries), 2);
  assert.equal(calls.length, 2);
  assert.match(calls[0].sql, /actor_ref.*NULL/s);
  assert.match(calls[0].sql, /curated_foundation/);
  assert.match(calls[0].sql, /expires_at = NULL/);
  assert.match(calls[0].sql, /foundationRevision/);
  assert.equal(calls[0].params[4], "عاصمة العراق هي بغداد.");
  assert.equal(calls[0].params[2].length, 64);
  assert.equal(JSON.parse(calls[0].params[10]).foundationRevision, MIMO_FOUNDATION_REVISION);
});

test("foundation refuses a fuzzy question when two different answers tie", () => {
  const entries = [
    {
      topic: "source",
      questions: ["شلون افحص مصدر الخبر"],
      answer: "افتح المصدر الأصلي.",
    },
    {
      topic: "date",
      questions: ["شلون افحص تاريخ الخبر"],
      answer: "راجع تاريخ النشر.",
    },
  ];
  assert.equal(resolveMimoFoundation("شلون افحص مصدر وتاريخ الخبر", entries), null);
  assert.equal(resolveMimoFoundation("شلون افحص مصدر الخبر", entries)?.topic, "source");
});

test("foundation index keeps exact and fuzzy lookup results stable across repeated calls", () => {
  for (let index = 0; index < 20; index += 1) {
    assert.equal(resolveMimoFoundation("شنو عاصمة العراق؟")?.match, "exact");
    assert.match(resolveMimoFoundation("عمو عاصمت العراق شنو")?.text || "", /بغداد/u);
  }
});

test("mutable custom packs are rebuilt instead of serving a stale compiled index", () => {
  const entries = [{ topic: "demo", questions: ["شنو اللون؟"], answer: "أزرق." }];
  assert.equal(resolveMimoFoundation("شنو اللون؟", entries)?.text, "أزرق.");
  entries[0].answer = "أخضر.";
  assert.equal(resolveMimoFoundation("شنو اللون؟", entries)?.text, "أخضر.");
});
