import assert from "node:assert/strict";
import test from "node:test";

import { APP_GUIDE, findGuide, ORDER_STATUS_GUIDE, resolveMimoGuideLocally, validateMimoAppGuide } from "../modules/mimo/mimo.appguide.js";
import { diagnose, escalate, learnPlaybook, ticketsStatus } from "../modules/mimo/mimo.support.js";
import { agreedToEscalate, createMimoToolbox } from "../modules/mimo/mimo.tools.js";

const NOW = new Date("2026-10-18T12:00:00Z").getTime();
const minsAgo = (m) => new Date(NOW - m * 60000).toISOString();

function supportDeps(overrides = {}) {
  const calls = { tickets: [], notes: [], notified: [], playbooks: [] };
  const deps = {
    calls,
    async account() {
      return { id: 7, full_name: "مصطفى", is_account_disabled: false, locked_until: null, phone_verified_at: "2026-01-01", account_deleted: false };
    },
    async recentOrders() {
      return [
        { id: 901, status: "pending", merchant_name: "برونتو", created_at: minsAgo(35) },
        { id: 900, status: "completed", merchant_name: "أبو علي", created_at: minsAgo(3000) },
      ];
    },
    async currentRide() {
      return null;
    },
    async counts() {
      return { addresses: 1, defaultAddresses: 1, pushTokens: 0 };
    },
    async myTickets() {
      return [];
    },
    async lastAgentMessage() {
      return { body: "كلمنا المحل وراح يطلع طلبك هسه" };
    },
    async createTicket(input) {
      calls.tickets.push(input);
      return { id: 55, ticket_number: "SUP-55", assigned_user_id: 3, sla: { firstResponseDueAt: "x" } };
    },
    async addMimoNote(ticketId, body) {
      calls.notes.push({ ticketId, body });
    },
    async admins() {
      return [1, 2];
    },
    async notify(p) {
      calls.notified.push(p);
    },
    async realtime() {},
    async ticketTranscript() {
      return {
        ticket: { id: 55, ticket_number: "SUP-55", subject: "🤖 ميمو: الطلب ما يتحرك", description: "طلبي معلگ", channel: "mimo", resolution_summary: "المحل ما شاف الطلب، اتصلنا بيه" },
        messages: [{ author_role: "customer", body: "طلبي من ساعة" }, { author_role: "agent", body: "اتصلنا بالمحل" }],
        notes: [{ author_role: "mimo", body: "عمو مشكلة" }],
      };
    },
    async savePlaybook(row) {
      calls.playbooks.push(row);
    },
    ...overrides,
  };
  return deps;
}

test("diagnose spots a stuck order and missing push registration", async () => {
  const out = await diagnose(supportDeps(), 7, { clientInfo: { platform: "android", appVersion: "4.2", online: true }, now: NOW });
  assert.equal(out.activeOrders.length, 1);
  assert.equal(out.activeOrders[0].meaning, "بانتظار موافقة المحل");
  assert.equal(out.activeOrders[0].minutesAgo, 35);
  assert.ok(out.findings.some((f) => /901 still waiting for the store after 35/.test(f)));
  assert.ok(out.findings.some((f) => /push notifications/.test(f)));
  assert.equal(out.device.platform, "android");
});

test("diagnose explains checkout blockers from verified live state", async () => {
  const deps = supportDeps({
    async account() {
      return { id: 7, is_account_disabled: false, locked_until: null, phone_verified_at: null, account_deleted: false };
    },
    async counts() {
      return { addresses: 2, defaultAddresses: 0, pushTokens: 1 };
    },
  });
  const out = await diagnose(deps, 7, {
    area: "orders",
    clientInfo: { online: true, cart: { items: 0 } },
    now: NOW,
  });
  assert.equal(out.account.phoneVerified, false);
  assert.equal(out.device.cartItems, 0);
  assert.ok(out.findings.some((item) => /Phone number is not verified/u.test(item)));
  assert.ok(out.findings.some((item) => /none is set as default/u.test(item)));
  assert.ok(out.findings.some((item) => /empty cart/u.test(item)));
});

test("escalation needs the user's OK", () => {
  assert.equal(agreedToEscalate("طلبي ما وصل", "هلا"), false);
  assert.equal(agreedToEscalate("إي ارفعها", "أرفعها للإدارة؟"), true);
  assert.equal(agreedToEscalate("اريد احچي ويه الدعم", ""), true);
  assert.equal(agreedToEscalate("اي", "شنو تريد تاكل؟"), false);
});

test("escalate opens a mimo ticket, writes 'عمو مشكلة' and alerts admins", async () => {
  const deps = supportDeps();
  const out = await escalate(deps, 7, {
    domain: "delivery",
    problem: "الطلب 901 من ساعة ما انقبل",
    stepsTried: ["شفنا حالة الطلب", "حاولنا نتواصل ويه المحل"],
    urgency: "urgent",
    orderId: 901,
    userName: "مصطفى",
  });
  const t = deps.calls.tickets[0];
  assert.equal(t.channel, "mimo");
  assert.equal(t.priority, "urgent");
  assert.equal(t.domain, "DELIVERY");
  assert.equal(t.entityType, "order");
  assert.match(deps.calls.notes[0].body, /عمو مشكلة/);
  assert.match(deps.calls.notes[0].body, /مصطفى/);
  assert.match(deps.calls.notes[0].body, /• حاولنا نتواصل ويه المحل/);
  // Admins 1, 2 + the auto-assigned agent 3.
  assert.deepEqual(deps.calls.notified.map((n) => n.userId).sort(), [1, 2, 3]);
  assert.equal(deps.calls.notified[0].type, "support.mimo.escalation");
  // Admins see what happened and the tap opens that exact ticket.
  assert.match(deps.calls.notified[0].title, /^🚨 تذكرة دعم عاجلة: /);
  assert.match(deps.calls.notified[0].body, /SUP-55/);
  assert.equal(deps.calls.notified[0].payload.target, "admin_support_ticket");
  assert.equal(deps.calls.notified[0].payload.entityId, deps.calls.notified[0].payload.ticketId);
  assert.match(deps.calls.notified[0].payload.textEn.title, /^🚨 Urgent support ticket: /);
  assert.equal(out.ticketNumber, "SUP-55");
});

test("toolbox asks before escalating and never opens duplicate tickets", async () => {
  const deps = supportDeps({
    async myTickets() {
      return [{ id: 40, ticket_number: "SUP-40", status: "ASSIGNED", channel: "mimo" }];
    },
  });
  const box = createMimoToolbox({ userId: 7, deps: {}, supportDeps: deps });
  box.setUserMessage("طلبي ما وصل", "هلا");
  const ask = await box.run("escalate_to_admin", { domain: "DELIVERY", problem: "x" });
  assert.equal(ask.reason, "NEEDS_USER_OK");
  box.setUserMessage("إي ارفعها", "أرفعها للإدارة؟");
  const out = await box.run("escalate_to_admin", { domain: "DELIVERY", problem: "بعده ما وصل" });
  assert.equal(out.existingTicket, true);
  assert.equal(deps.calls.tickets.length, 0, "reused the open ticket");
  assert.match(deps.calls.notes[0].body, /تحديث من ميمو/);
  const ui = await box.display("respond", { text: "رفعتها", mood: "happy" });
  assert.equal(ui[0].type, "ticket");
  assert.equal(ui[0].ticketNumber, "SUP-40");
});

test("ticket status relays the support team's latest reply", async () => {
  const deps = supportDeps({
    async myTickets() {
      return [{ id: 55, ticket_number: "SUP-55", status: "IN_PROGRESS", subject: "🤖 ميمو: طلب", channel: "mimo" }];
    },
  });
  const out = await ticketsStatus(deps, 7);
  assert.equal(out[0].lastSupportReply, "كلمنا المحل وراح يطلع طلبك هسه");
  assert.equal(out[0].fromMimo, true);
});

test("a resolved ticket becomes a playbook Mimo can reuse", async () => {
  const deps = supportDeps();
  const llm = {
    async complete({ messages }) {
      assert.match(messages[1].content, /اتصلنا بالمحل/);
      assert.doesNotMatch(messages[1].content, /\[internal mimo\]/, "Mimo's own notes are not learned from");
      return {
        content: JSON.stringify({
          problem: "طلبي من مدة طويلة بانتظار موافقة المحل",
          solution: "إذا الطلب بقى بانتظار المحل أكثر من 20 دقيقة، نبلغ الدعم يتصلون بالمحل",
          self_service: false,
          topic: "orders",
        }),
      };
    },
  };
  const out = await learnPlaybook(deps, llm, { ticketId: 55 });
  assert.equal(out.learned, true);
  const pb = deps.calls.playbooks[0];
  assert.match(pb.question_key, /^support:/);
  assert.equal(pb.topic, "support:orders");
  assert.match(pb.answer, /يحلها فريق الدعم/);
  assert.equal(pb.evidence[0].ticketId, 55);
});

test("app guide answers how-to questions with the real rules", () => {
  const cancel = findGuide("شلون الغي طلبي؟");
  assert.equal(cancel[0].id, "order_cancel");
  assert.match(cancel[0].how, /يدوّر مندوب/);
  assert.equal(findGuide("نسيت الرمز ما اگدر ادخل")[0].id, "pin_reset");
  assert.equal(findGuide("ما توصلني اشعارات")[0].id, "notifications_fix");
  const order = findGuide("شلون اطلب وادفع؟").find((entry) => entry.id === "order_how");
  assert.match(order.how, /FIB/);
  assert.match(order.how, /توصيل مجمّع واحد/);
  assert.doesNotMatch(order.how, /الدفع كاش عند الاستلام/);
  assert.match(findGuide("شلون تنحسب أجور توصيل عدة متاجر؟")[0].how, /1,000 د\.ع/u);
  assert.match(findGuide("شنو الفرق بين رمز المؤثر وكوبون المؤثر؟")[0].how, /غير كوبون المؤثر/u);
  assert.match(findGuide("انتهت الجلسة شسوي؟")[0].how, /سجّل من جديد/u);
  assert.match(findGuide("شلون اربط رحلة بتذكرة الدعم؟")[0].how, /رحلة نشطة/u);
  assert.match(findGuide("شلون احظر مستخدم مسيء؟")[0].how, /الحظر والإبلاغ إجراءان مختلفان/u);
  assert.match(findGuide("المكالمة تنقطع عند غلق الشاشة شسوي؟")[0].how, /نشاط الخلفية/u);
  assert.match(findGuide("الطرف الثاني ما يسمعني بالمكالمة")[0].how, /صلاحية الميكروفون/u);
});

test("complete customer app map explains real navigation paths", () => {
  const cases = [
    ["شلون أضيف منتج للسلة؟", "add_to_cart", /إضافة إلى السلة/u],
    ["وين أغير رقم هاتفي؟", "account_change_phone", /الرقم القديم/u],
    ["شلون أنشر ريل؟", "social_create_reel", /راجع النتيجة/u],
    ["وين أقدم على وظيفة؟", "jobs_apply", /طلباتي/u],
    ["شلون أطلب تكسي؟", "taxi_entry_map", /نقطة الانطلاق/u],
    ["وين أغير الثيم؟", "settings_appearance", /المظهر/u],
    ["شلون أبيع سيارتي؟", "cars_publish", /معلومات السيارة/u],
    ["كيف أمسح الكاش؟", "settings_cache", /الملفات المؤقتة/u],
    ["شو مداكدر اطلب؟", "checkout_cannot_order", /رقم الهاتف موثّق/u],
    ["هل هناك دفع المترووي؟", "payment_methods_live", /تُعرض من السيرفر/u],
    ["سجلت بدون رمز إحالة", "referral_after_signup", /أثناء إنشاء الحساب/u],
    ["شنو تكدر تسوي؟", "mimo_identity_capabilities", /البيانات الحية/u],
    ["حولي اللغة عربي", "mimo_language_reply", /جاوبني بالعراقي/u],
    ["وين السلة؟", "cart_direct_entry", /مراجعة نهائية/u],
  ];
  for (const [question, id, answerPattern] of cases) {
    const result = findGuide(question, { limit: 1 })[0];
    assert.equal(result?.id, id, question);
    assert.match(result?.how || "", answerPattern, question);
  }
  assert.ok(validateMimoAppGuide().entries >= 80);
});

test("app guide is immutable, unique and contains no embedded credentials", () => {
  const report = validateMimoAppGuide();
  assert.ok(report.entries >= 25);
  assert.ok(report.topics >= 8);
  assert.equal(Object.isFrozen(APP_GUIDE), true);
  assert.ok(APP_GUIDE.every((entry) => Object.isFrozen(entry) && Object.isFrozen(entry.keys)));
  assert.equal(Object.isFrozen(ORDER_STATUS_GUIDE), true);
  assert.equal(ORDER_STATUS_GUIDE.cancelled, "الطلب ملغي");
  assert.throws(
    () => validateMimoAppGuide([
      { id: "same", topic: "orders", keys: ["واحد"], text: "شرح صحيح وطويل كفاية" },
      { id: "same", topic: "orders", keys: ["اثنين"], text: "شرح ثاني وطويل كفاية" },
    ]),
    /DUPLICATE_MIMO_APP_GUIDE_ID/u,
  );
  assert.throws(
    () => validateMimoAppGuide([
      { id: "secret", topic: "account", keys: ["رمز"], text: "رمز الدخول: 1234 لاستخدامه بالحساب" },
    ]),
    /UNSAFE_MIMO_APP_GUIDE/u,
  );
});

test("stable app procedures resolve locally while live customer actions do not", () => {
  const notifications = resolveMimoGuideLocally("الاشعارات ما توصلني شلون اصلحها؟");
  assert.equal(notifications?.topic, "troubleshooting");
  assert.match(notifications?.text || "", /إشعارات مسلكي/);

  const ordering = resolveMimoGuideLocally("شلون اطلب من أكثر من متجر؟");
  assert.equal(ordering?.topic, "orders");
  assert.ok(ordering?.ui.some((item) => item.type === "open_section" && item.section === "orders"));

  const fees = resolveMimoGuideLocally("شلون تنحسب اجور التوصيل لعدة محلات؟");
  assert.match(fees?.text || "", /500 د\.ع لكل متجر إضافي/u);
  const location = resolveMimoGuideLocally("الموقع شغال بس ما اكدر انشئ حساب شلون اصلحه؟");
  assert.match(location?.text || "", /الموقع الدقيق/u);

  const cart = resolveMimoGuideLocally("افتح السلة");
  assert.ok(cart?.ui.some((item) => item.type === "open_section" && item.section === "cart"));
  const community = resolveMimoGuideLocally("وديني للمجتمع");
  assert.ok(community?.ui.some((item) => item.type === "open_section" && item.section === "community"));

  assert.equal(resolveMimoGuideLocally("شلون الغي طلبي الحالي؟"), null);
  assert.equal(resolveMimoGuideLocally("وين وصل طلبي؟"), null);
  assert.equal(resolveMimoGuideLocally("محد قبل رحلة التكسي شسوي؟"), null);
});
