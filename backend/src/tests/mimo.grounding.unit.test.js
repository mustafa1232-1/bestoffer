import assert from "node:assert/strict";
import test from "node:test";

import { groundMimoVisibleAnswer, hasUngroundedActionCompletion, ungroundedLiveNumbers } from "../modules/mimo/mimo.grounding.js";
import { MIMO_INTENTS } from "../modules/mimo/mimo.intent.js";

test("live prices, ratings and ETA numbers must exist in tool evidence", () => {
  assert.deepEqual(ungroundedLiveNumbers({
    question: "شگد أجرة التكسي؟",
    answer: "الأجرة 14-16 ألف دينار وتوصل خلال 20 دقيقة",
    evidence: "",
    intent: MIMO_INTENTS.APP_HELP,
  }), ["14", "16", "20"]);
  assert.deepEqual(ungroundedLiveNumbers({
    question: "شگد يكلف التكسي من بلوك A2 الى M5؟",
    answer: "تكلفة التاكسي مع رسوم أساسية تقريباً 2,000-3,000 د.",
    evidence: "التكسي يعرض الأجرة المباشرة بعد تحديد الموقع",
    intent: MIMO_INTENTS.APP_HELP,
  }), ["2,000", "3,000"]);
  assert.deepEqual(ungroundedLiveNumbers({
    question: "شكد سعر الكباب؟",
    answer: "السعر 12,000 دينار والتقييم 4.8 من 160 زبون",
    evidence: '{"price":12000,"rating":4.8,"rating_count":160}',
    intent: MIMO_INTENTS.CATALOG_SEARCH,
  }), []);
});

test("user-provided numbers and general knowledge are not falsely blocked", () => {
  assert.deepEqual(ungroundedLiveNumbers({
    question: "ميزانيتي 10 الاف",
    answer: "أرتبلك خيارات ضمن 10 آلاف دينار",
    evidence: "",
    intent: MIMO_INTENTS.CATALOG_SEARCH,
  }), []);
  assert.deepEqual(ungroundedLiveNumbers({
    question: "من بنى بغداد؟",
    answer: "بناها المنصور سنة 762 م",
    evidence: "",
    intent: MIMO_INTENTS.GENERAL_QUESTION,
  }), []);
});

test("unsupported live numbers become an honest no-guess answer", () => {
  const result = groundMimoVisibleAnswer({
    question: "متى يوصل طلبي؟",
    answer: "يوصل خلال 15 دقيقة",
    evidence: '{"status":"on_the_way"}',
    intent: MIMO_INTENTS.ORDER_STATUS_ETA,
    lang: "ar",
  });
  assert.deepEqual(result.violations, ["15"]);
  assert.doesNotMatch(result.text, /15/);
  assert.match(result.text, /بدون تخمين/);
});

test("Mimo cannot claim a sensitive action succeeded without tool evidence", () => {
  assert.equal(hasUngroundedActionCompletion({
    answer: "تم إلغاء طلبك بنجاح",
    evidence: '{"order_id":350,"status":"pending"}',
  }), true);
  assert.equal(hasUngroundedActionCompletion({
    answer: "تم إلغاء طلبك بنجاح",
    evidence: '{"order_id":350,"cancelled":true}',
  }), false);
  const blocked = groundMimoVisibleAnswer({
    question: "الغي طلبي",
    answer: "تم إلغاء الطلب",
    evidence: '{"error":"STORE_ALREADY_PREPARING"}',
    intent: MIMO_INTENTS.ORDER_STATUS_ETA,
    lang: "ar",
  });
  assert.equal(blocked.actionViolation, true);
  assert.doesNotMatch(blocked.text, /تم إلغاء/u);
  assert.match(blocked.text, /ما أگدر أأكد/u);
});
