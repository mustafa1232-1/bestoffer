import { env } from "../../config/env.js";
import { runMimoTurn } from "./mimo.agent.js";
import { findGuide, resolveMimoGuideLocally } from "./mimo.appguide.js";
import { buildDashboard, createDefaultDashboardDeps, estimateCost } from "./mimo.dashboard.js";
import { loadDirectory } from "./mimo.directory.js";
import { createMimoGateway, meterLlm } from "./mimo.llm.js";
import { createDefaultProactiveDeps, pickNudge } from "./mimo.proactive.js";
import { createDefaultKnowledgeDeps } from "./mimo.knowledge.js";
import { resolveMimoCatalogLocally } from "./mimo.catalog.js";
import { createDefaultMemoryDeps, loadMimoMemory } from "./mimo.memory.js";
import { resolveMimoMathLocally } from "./mimo.math.js";
import { createDefaultSupportDeps, learnPlaybook } from "./mimo.support.js";
import { createMimoToolbox } from "./mimo.tools.js";
import { classifyMimoIntent, initialMimoToolChoice, MIMO_INTENTS } from "./mimo.intent.js";
import { formatMimoOrderStatus, isDirectMimoOrderStatus } from "./mimo.order-status.js";
import { mimoEmbedder } from "./mimo.embedding.js";
import { resolveMimoFoundation } from "./mimo.foundation.js";
import { analyzeMimoLearning, mimoLearningScope } from "./mimo.learning.js";
import { mimoLearningWorkerStatus } from "./mimo.learning.worker.js";
import { analyzeMimoConversation, buildMimoClarification, buildMimoSecurityResponse } from "./mimo.context.js";
import {
  beginMimoTurn,
  findMimoCachedAnswer,
  finishMimoTurn,
  isMimoCacheEligible,
  listMimoAnswerMemory,
  listMimoKnowledgeGaps,
  mimoProviderHealthRows,
  reviewMimoAnswerMemory,
  reviewMimoKnowledgeGap,
  deleteMimoAnswerMemory,
  rateMimoCachedAnswer,
  recordMimoKnowledgeGap,
  recordMimoProviderEvent,
  sanitizeMimoCacheUi,
} from "./mimo.store.js";

let sharedLlm = null;
const within = async (promise, ms, fallback = null) => {
  let timer = null;
  try {
    return await Promise.race([
      promise,
      new Promise((resolve) => {
        timer = setTimeout(() => resolve(fallback), ms);
      }),
    ]);
  } finally {
    if (timer) clearTimeout(timer);
  }
};
let memoryDeps = null;
function mem() {
  memoryDeps ??= createDefaultMemoryDeps();
  return memoryDeps;
}
let supportDeps = null;
function supportD() {
  supportDeps ??= createDefaultSupportDeps();
  return supportDeps;
}
let dashboardDeps = null;
function dashboard() {
  dashboardDeps ??= createDefaultDashboardDeps();
  return dashboardDeps;
}
let proactiveDeps = null;
function proactive() {
  proactiveDeps ??= createDefaultProactiveDeps();
  return proactiveDeps;
}
let knowledgeDeps = null;
function knowledge() {
  knowledgeDeps ??= createDefaultKnowledgeDeps();
  return knowledgeDeps;
}

/** Test seam. */
export function __setMimoMemoryDepsForTests(value) {
  memoryDeps = value;
}
function llm() {
  sharedLlm ??= createMimoGateway(undefined, {
    onProviderEvent: (event) => recordMimoProviderEvent(event),
  });
  return sharedLlm;
}

/** Test seam. */
export function __setMimoLlmForTests(value) {
  sharedLlm = value;
}

let firstNameOf = (userId) => loadFirstName(userId);
let catalogResolver = resolveMimoCatalogLocally;
/** Test seam. */
export function __setMimoFirstNameForTests(fn) {
  firstNameOf = fn || ((userId) => loadFirstName(userId));
}

/** Test seam. */
export function __setMimoCatalogResolverForTests(fn) {
  catalogResolver = fn || resolveMimoCatalogLocally;
}

async function loadFirstName(userId) {
  try {
    const { findUserByIdWithAuthFields } = await import("../auth/auth.repo.js");
    const user = await findUserByIdWithAuthFields(userId);
    const full = String(user?.full_name || "").trim();
    return full ? full.split(/\s+/)[0] : null;
  } catch {
    return null;
  }
}

export function validateMimoChatBody(body = {}) {
  const errors = {};
  if (!Array.isArray(body.messages) || body.messages.length === 0) {
    errors.messages = "REQUIRED";
  } else if (body.messages.length > 40) {
    errors.messages = "TOO_MANY";
  } else {
    const last = body.messages[body.messages.length - 1];
    if (last?.role !== "user" || !String(last?.content || "").trim()) {
      errors.messages = "LAST_MUST_BE_USER";
    }
  }
  if (body.lang != null && !["ar", "en"].includes(body.lang)) errors.lang = "INVALID";
  if (body.summary != null && (typeof body.summary !== "string" || body.summary.length > 4000)) {
    errors.summary = "INVALID";
  }
  if (body.attachments != null && (!Array.isArray(body.attachments) || body.attachments.length > 4)) {
    errors.attachments = "INVALID";
  }
  return { ok: Object.keys(errors).length === 0, errors };
}

/** POST /api/mimo/feedback — 👍/👎 on a Mimo answer (learning signal). */
export async function feedback(req, res, next) {
  try {
    const body = req.body || {};
    const up = body.rating === "up";
    if (!["up", "down"].includes(body.rating)) {
      return res.status(400).json({ message: "VALIDATION_ERROR", fields: { rating: "INVALID" } });
    }
    const memory = await loadMimoMemory(mem(), req.userId).catch(() => null);
    const allowedReasons = new Set([
      "incorrect",
      "misunderstood",
      "outdated",
      "unclear",
      "not_completed",
      "need_human",
    ]);
    const reason = allowedReasons.has(String(body.reason || ""))
      ? String(body.reason)
      : null;
    await mem().logEvent({
      userId: memory?.improveOn === false ? null : req.userId,
      kind: up ? "feedback_up" : "feedback_down",
      text: String(body.answer || "").slice(0, 600),
      detail: {
        question: String(body.question || "").slice(0, 400),
        reason,
        refs: String(body.refs || "").slice(0, 300),
      },
    });
    void rateMimoCachedAnswer({
      userId: req.userId,
      question: String(body.question || "").slice(0, 1200),
      rating: body.rating,
      cacheId: body.cacheId,
      reason,
    }).catch(() => {});
    return res.json({ ok: true });
  } catch (error) {
    return next(error);
  }
}

/** POST /api/mimo/cart-added — the user confirmed a Mimo cart proposal. */
export async function cartAdded(req, res, next) {
  try {
    const items = Array.isArray(req.body?.items) ? req.body.items.slice(0, 20) : [];
    const memory = await loadMimoMemory(mem(), req.userId).catch(() => null);
    await mem().logEvent({
      userId: memory?.improveOn === false ? null : req.userId,
      kind: "cart_added",
      text: null,
      detail: { items: items.map((i) => ({ productId: Number(i.productId) || null, quantity: Number(i.quantity) || 1 })) },
    });
    return res.json({ ok: true });
  } catch (error) {
    return next(error);
  }
}

/** POST /api/mimo/local-turn — records answers produced by the on-device brain. */
export async function localTurn(req, res, next) {
  try {
    const question = String(req.body?.question || "").trim().slice(0, 1200);
    const answer = String(req.body?.answer || "").trim().slice(0, 4000);
    if (!question || !answer) {
      return res.status(400).json({ message: "VALIDATION_ERROR" });
    }
    const lang = req.body?.lang === "en" ? "en" : "ar";
    const context = req.body?.context && typeof req.body.context === "object" ? req.body.context : {};
    const turn = await beginMimoTurn({
      userId: req.userId,
      conversationId: context.conversationId,
      turnId: context.turnId,
      question,
      lang,
      context,
      source: "offline",
    });
    await finishMimoTurn({
      turn,
      userId: req.userId,
      question,
      answer,
      lang,
      source: "offline",
      ui: Array.isArray(req.body?.ui) ? req.body.ui : [],
    });
    return res.json({ ok: true });
  } catch (error) {
    return next(error);
  }
}

/**
 * POST /api/mimo/admin/tickets/:ticketId/teach — an admin teaches Mimo how
 * this problem is solved (also learned automatically when the ticket resolves).
 */
export async function adminTeach(req, res, next) {
  try {
    const ticketId = Number(req.params.ticketId);
    const solution = String(req.body?.solution || "").trim().slice(0, 2000);
    if (!ticketId || solution.length < 5) {
      return res.status(400).json({ message: "VALIDATION_ERROR", fields: { solution: "REQUIRED" } });
    }
    const client = llm();
    const out = await learnPlaybook(supportD(), client, { ticketId, adminSolution: solution });
    if (out.learned) {
      await supportD()
        .addMimoNote(ticketId, `تعلمت 🙏 من هسه إذا أحد گال "${out.problem}" راح أگله: ${out.solution}`)
        .catch(() => {});
    }
    return res.json(out);
  } catch (error) {
    return next(error);
  }
}

/** Called when any support ticket is resolved: Mimo learns from his own tickets. */
export function onSupportTicketResolved(ticket) {
  if (!ticket || ticket.channel !== "mimo") return;
  const client = llm();
  if (!client.enabled) return;
  learnPlaybook(supportD(), client, { ticketId: Number(ticket.id) })
    .then((out) => {
      if (out.learned) {
        return supportD().addMimoNote(
          Number(ticket.id),
          `شفت شلون انحلت 👀 وتعلمتها: إذا أحد گال "${out.problem}" — ${out.solution}`
        );
      }
      return null;
    })
    .catch(() => {});
}

/** GET /api/mimo/admin/insights — what people ask for that the app lacks. */
export async function insights(req, res, next) {
  try {
    const days = Math.max(1, Math.min(180, Number(req.query?.days) || 30));
    return res.json(await mem().insights({ days }));
  } catch (error) {
    return next(error);
  }
}

/** Hosts our uploads live on: this API and the public R2 bucket. */
export function uploadHosts(req) {
  const hosts = new Set();
  const host = req?.get?.("host");
  if (host) hosts.add(String(host).toLowerCase());
  try {
    if (env.cfR2PublicBaseUrl) hosts.add(new URL(env.cfR2PublicBaseUrl).host.toLowerCase());
  } catch {
    // ignore a malformed base URL
  }
  return hosts;
}

function isOwnUpload(fileUrl, hosts) {
  if (/^\/uploads\/[^\s]+$/i.test(fileUrl)) return true;
  try {
    const u = new URL(fileUrl);
    return /^https?:$/.test(u.protocol) && hosts.has(u.host.toLowerCase());
  } catch {
    return false;
  }
}

/**
 * Only our own uploaded files (from /api/support/attachments) are accepted —
 * never an arbitrary external link (it would land in a ticket admins open).
 */
export function safeAttachments(list, hosts = new Set()) {
  if (!Array.isArray(list)) return [];
  return list
    .slice(0, 4)
    .filter((a) => a && typeof a.fileUrl === "string" && isOwnUpload(a.fileUrl, hosts))
    .filter((a) => !a.mimeType || /^image\//i.test(String(a.mimeType)))
    .map((a) => ({
      fileUrl: String(a.fileUrl).slice(0, 600),
      storageKey: a.storageKey ? String(a.storageKey).slice(0, 300) : null,
      fileName: a.fileName ? String(a.fileName).slice(0, 200) : null,
      mimeType: a.mimeType ? String(a.mimeType).slice(0, 60) : "image/jpeg",
      fileSizeBytes: Number(a.fileSizeBytes) || null,
    }));
}

/** Converts accepted local upload paths to URLs a vision provider can fetch. */
export function visionAttachments(list, req) {
  const protocol = String(req?.protocol || "https").replace(/[^a-z]/gi, "") || "https";
  const host = String(req?.get?.("host") || "").trim();
  return (Array.isArray(list) ? list : [])
    .map((attachment) => {
      const fileUrl = String(attachment?.fileUrl || "");
      if (/^https?:\/\//i.test(fileUrl)) return attachment;
      if (!host || !/^\/uploads\//i.test(fileUrl)) return null;
      return { ...attachment, fileUrl: `${protocol}://${host}${fileUrl}` };
    })
    .filter(Boolean);
}

/** GET /api/mimo/admin/dashboard?days=30 */
export async function adminDashboard(req, res, next) {
  try {
    const [report, stored] = await Promise.all([
      buildDashboard(dashboard(), { days: req.query?.days }),
      mimoProviderHealthRows().catch(() => ({ database: null, providers: [], stats: {} })),
    ]);
    const runtime = typeof llm().status === "function" ? llm().status() : [];
    return res.json({
      ...report,
      aiGateway: { runtime, ...stored, learningWorker: mimoLearningWorkerStatus() },
    });
  } catch (error) {
    return next(error);
  }
}

/** GET /api/mimo/admin/knowledge?status=&q=&offset= */
export async function adminKnowledge(req, res, next) {
  try {
    const status = ["verified", "community", "rejected"].includes(req.query?.status) ? req.query.status : null;
    const q = typeof req.query?.q === "string" && req.query.q.trim() ? req.query.q.trim().slice(0, 80) : null;
    const offset = Math.max(0, Number(req.query?.offset) || 0);
    return res.json({ items: await dashboard().knowledge({ status, q, limit: 50, offset }) });
  } catch (error) {
    return next(error);
  }
}

/** PATCH /api/mimo/admin/knowledge/:id {status?, answer?} */
export async function adminUpdateKnowledge(req, res, next) {
  try {
    const id = Number(req.params.id);
    const status = req.body?.status;
    const answer = typeof req.body?.answer === "string" ? req.body.answer.trim().slice(0, 900) : null;
    if (!id || (status != null && !["verified", "community", "rejected"].includes(status)) || (answer != null && answer.length < 2)) {
      return res.status(400).json({ message: "VALIDATION_ERROR" });
    }
    const row = await dashboard().updateKnowledge(id, { status: status || null, answer });
    if (!row) return res.status(404).json({ message: "NOT_FOUND" });
    return res.json({ item: row });
  } catch (error) {
    return next(error);
  }
}

/** DELETE /api/mimo/admin/knowledge/:id */
export async function adminDeleteKnowledge(req, res, next) {
  try {
    const ok = await dashboard().deleteKnowledge(Number(req.params.id));
    return ok ? res.json({ ok: true }) : res.status(404).json({ message: "NOT_FOUND" });
  } catch (error) {
    return next(error);
  }
}

/** GET /api/mimo/admin/providers — configured providers and circuit state. */
export async function adminProviders(req, res, next) {
  try {
    const runtime = typeof llm().status === "function" ? llm().status() : [];
    const stored = await mimoProviderHealthRows().catch(() => ({ database: null, providers: [], stats: {} }));
    return res.json({ runtime, ...stored });
  } catch (error) {
    return next(error);
  }
}

/** GET /api/mimo/admin/answer-memory — redacted auto-learned answers. */
export async function adminAnswerMemory(req, res, next) {
  try {
    return res.json({
      items: await listMimoAnswerMemory({
        status: typeof req.query?.status === "string" ? req.query.status : null,
        sourceKind: typeof req.query?.source === "string" ? req.query.source : null,
        search: typeof req.query?.q === "string" ? req.query.q : null,
        limit: req.query?.limit,
        offset: req.query?.offset,
      }),
    });
  } catch (error) {
    return next(error);
  }
}

/** PATCH /api/mimo/admin/answer-memory/:id {status?, answer?}. */
export async function adminReviewAnswerMemory(req, res, next) {
  try {
    const status = req.body?.status ?? null;
    const answer = req.body?.answer ?? null;
    if (status == null && answer == null) return res.status(400).json({ message: "VALIDATION_ERROR" });
    const item = await reviewMimoAnswerMemory(req.params.id, { status, answer });
    return item ? res.json({ item }) : res.status(404).json({ message: "NOT_FOUND" });
  } catch (error) {
    if (/^INVALID_MIMO_ANSWER/.test(String(error?.message || ""))) {
      return res.status(400).json({ message: "VALIDATION_ERROR" });
    }
    return next(error);
  }
}

/** DELETE /api/mimo/admin/answer-memory/:id. */
export async function adminDeleteAnswerMemory(req, res, next) {
  try {
    const deleted = await deleteMimoAnswerMemory(req.params.id);
    return deleted ? res.json({ ok: true }) : res.status(404).json({ message: "NOT_FOUND" });
  } catch (error) {
    return next(error);
  }
}

/** GET /api/mimo/admin/knowledge-gaps — frequent unanswered or uncertain questions. */
export async function adminKnowledgeGaps(req, res, next) {
  try {
    return res.json({
      items: await listMimoKnowledgeGaps({
        status: typeof req.query?.status === "string" ? req.query.status : null,
        search: typeof req.query?.q === "string" ? req.query.q : null,
        limit: req.query?.limit,
        offset: req.query?.offset,
      }),
    });
  } catch (error) {
    return next(error);
  }
}

/** PATCH /api/mimo/admin/knowledge-gaps/:id {status, answer?}. */
export async function adminReviewKnowledgeGap(req, res, next) {
  try {
    const item = await reviewMimoKnowledgeGap(req.params.id, {
      status: req.body?.status,
      answer: req.body?.answer ?? null,
    });
    return item ? res.json({ item }) : res.status(404).json({ message: "NOT_FOUND" });
  } catch (error) {
    if (/^INVALID_MIMO_GAP/.test(String(error?.message || ""))) {
      return res.status(400).json({ message: "VALIDATION_ERROR" });
    }
    return next(error);
  }
}

/** GET /api/mimo/directory — every store & service, for Mimo's instant offline brain. */
export async function directory(req, res, next) {
  try {
    res.setHeader("Cache-Control", "private, max-age=60");
    return res.json(await loadDirectory());
  } catch (error) {
    return next(error);
  }
}

/** GET /api/mimo/nudge?lang=ar — today's proactive suggestion (or null). */
export async function nudge(req, res, next) {
  try {
    const lang = req.query?.lang === "en" ? "en" : "ar";
    return res.json({ nudge: await pickNudge(proactive(), req.userId, { lang }) });
  } catch (error) {
    return next(error);
  }
}

/** POST /api/mimo/proactive {nudgeId, event: shown|tapped} */
export async function proactiveEvent(req, res, next) {
  try {
    const event = req.body?.event;
    if (!["shown", "tapped"].includes(event)) return res.status(400).json({ message: "VALIDATION_ERROR" });
    await mem().logEvent({
      userId: req.userId,
      kind: event === "shown" ? "proactive_shown" : "proactive_tapped",
      text: String(req.body?.nudgeId || "").slice(0, 120),
      detail: { kind: String(req.body?.kind || "").slice(0, 30) },
    });
    return res.json({ ok: true });
  } catch (error) {
    return next(error);
  }
}

const FALLBACK_SECTIONS = [
  ["shopping", "التسوق", "Shopping"],
  ["taxi", "التكسي", "Taxi"],
  ["services", "الخدمات", "Services"],
  ["pharmacy", "الصيدليات", "Pharmacy"],
  ["offers", "العروض", "Offers"],
  ["orders", "طلباتي", "My orders"],
];

/**
 * Offline brain: used when the LLM is unavailable (no credit, disabled,
 * provider down). It offers buttons that OPEN the sections directly — quick
 * replies would just ask the same unavailable brain again and loop.
 */
export function fallbackReply(lang = "ar") {
  const ar = lang !== "en";
  return {
    text: ar
      ? "هسه دماغي شوية تعبان 😅 ما أگدر أجاوب على الأسئلة بهاللحظة، بس أگدر أوديك مباشرة للي تريده:"
      : "My brain is resting right now 😅 I can't answer questions at the moment, but I can take you straight there:",
    ui: [
      ...FALLBACK_SECTIONS.map(([section, arLabel, enLabel]) => ({
        type: "open_section",
        section,
        label: ar ? arLabel : enLabel,
      })),
      { type: "mood", mood: "thinking" },
    ],
  };
}

/**
 * Useful zero-provider fallback for app questions. It only uses the static,
 * code-derived guide and section navigation; it never invents live state.
 */
export function contextualFallbackReply(question, lang = "ar") {
  if (lang === "en") return fallbackReply(lang);
  const classification = classifyMimoIntent(question);
  let guide = findGuide(question, { limit: 2 });
  if (classification.intent === MIMO_INTENTS.ORDER_STATUS_ETA) {
    const isRepeat = /(?:نفس|كرر|عيد|رجع|اعد|اعيد|reorder|last order)/iu.test(question);
    guide = isRepeat ? [] : findGuide("تتبع وين طلبي حالة الطلب", { limit: 1 });
  }
  const topic = guide[0]?.topic;
  const sectionByTopic = {
    orders: "orders",
    taxi: "taxi",
    account: null,
    troubleshooting: null,
    support: null,
    offers: "offers",
    community: "community",
    services: "services",
    pharmacy: "pharmacy",
  };
  let section = sectionByTopic[topic] || null;
  if (classification.intent === MIMO_INTENTS.ORDER_STATUS_ETA) section = "orders";
  else if (classification.intent === MIMO_INTENTS.CATALOG_SEARCH) section = "shopping";
  else if (classification.intent === MIMO_INTENTS.CART_DELIVERY_MATH) section = "cart";

  if (guide.length) {
    return {
      text: guide.map((item) => item.how).join("\n"),
      contextual: true,
      sourceTool: "app_guide",
      ui: [
        ...(section ? [{ type: "open_section", section }] : []),
        { type: "mood", mood: "thinking" },
      ],
    };
  }
  if (section) {
    const text = section === "orders"
      ? "افتح «طلباتي» حتى تشوف الحالة الحالية من السيرفر بدون تخمين."
      : section === "cart"
        ? "افتح السلة والمراجعة النهائية حتى تشوف المبلغ والأجور الحقيقية من السيرفر."
        : "أفتح لك القسم المطلوب هسه حتى تكمل مباشرة.";
    return { text, contextual: true, sourceTool: null, ui: [{ type: "open_section", section }, { type: "mood", mood: "thinking" }] };
  }
  return fallbackReply(lang);
}

/**
 * POST /api/mimo/chat — body {messages:[{role,content}], lang, context}.
 * Streams Server-Sent Events: status, delta, ui, done (and error).
 */
export async function chat(req, res, next) {
  const body = req.body || {};
  const v = validateMimoChatBody(body);
  if (!v.ok) {
    return res.status(400).json({ message: "VALIDATION_ERROR", fields: v.errors });
  }
  const lang = body.lang === "en" ? "en" : "ar";
  const context = body.context && typeof body.context === "object" ? body.context : {};
  const question = String(body.messages.at(-1)?.content || "").trim();
  const conversation = analyzeMimoConversation(body.messages, { summary: body.summary });
  const contextualQuestion = conversation.routingQuestion || question;
  const cacheEligible = isMimoCacheEligible(question, {
    historyLength: body.messages.length,
    summary: body.summary,
    attachments: Array.isArray(body.attachments) ? body.attachments : [],
    context,
  });
  const storedTurn = beginMimoTurn({
    userId: req.userId,
    conversationId: context.conversationId,
    turnId: context.turnId,
    question,
    lang,
    context,
    attachments: Array.isArray(body.attachments) ? body.attachments : [],
  }).catch((error) => {
    console.warn(`[mimo-db] could not store user turn: ${error?.message || error}`);
    return null;
  });

  res.status(200);
  res.setHeader("Content-Type", "text/event-stream; charset=utf-8");
  res.setHeader("Cache-Control", "no-cache, no-transform");
  res.setHeader("Connection", "keep-alive");
  res.setHeader("X-Accel-Buffering", "no");
  res.flushHeaders?.();

  const abort = new AbortController();
  // `req` has already emitted "close" once its body was read, so watch the
  // response: it closes when the user stops/leaves before Mimo finished.
  res.on("close", () => {
    if (!res.writableFinished) abort.abort();
  });
  const emit = (event, data) => {
    if (res.writableEnded) return;
    res.write(`event: ${event}\ndata: ${JSON.stringify(data)}\n\n`);
  };
  const heartbeat = setInterval(() => {
    if (!res.writableEnded) res.write(": ping\n\n");
  }, 15000);

  try {
    const localGuardReply = buildMimoSecurityResponse(conversation, lang);
    const clarification = localGuardReply || buildMimoClarification(conversation, lang);
    if (clarification) {
      const clarificationUi = [
        ...(clarification.replies.length ? [{ type: "replies", items: clarification.replies }] : []),
        { type: "mood", mood: "curious" },
      ];
      emit("delta", { text: clarification.text });
      for (const event of clarificationUi) emit("ui", event);
      emit("done", {
        text: clarification.text,
        ui: clarificationUi.map((item) => item.type),
        refs: "",
        clarification: true,
        reason: clarification.reason,
      });
      const turn = await storedTurn;
      if (turn) {
        await finishMimoTurn({
          turn,
          userId: req.userId,
          question,
          answer: clarification.text,
          lang,
          source: localGuardReply ? "security_guard" : "clarification",
          ui: clarificationUi,
          metadata: { reason: clarification.reason },
        }).catch(() => {});
      }
      return undefined;
    }

    const orderIntent = classifyMimoIntent(contextualQuestion);
    const orderTool = initialMimoToolChoice(contextualQuestion, orderIntent);
    if (!conversation.multiRequest && conversation.taskExclusions.length === 0
        && req.userId
        && isDirectMimoOrderStatus(question, orderIntent.intent, orderTool?.function?.name)
        && !(body.attachments || []).length) {
      const orderLookup = createMimoToolbox({ userId: req.userId, lang });
      const orderResult = await within(orderLookup.run("my_recent_orders", { limit: 5 }).catch(() => null), 1_500);
      const answer = formatMimoOrderStatus(question, orderResult, lang);
      const ui = [{ type: "open_section", section: "orders" }];
      emit("delta", { text: answer.text });
      for (const event of ui) emit("ui", event);
      emit("done", { text: answer.text, ui: ui.map(({ type }) => type), refs: "" });
      const turn = await storedTurn;
      if (turn) {
        await finishMimoTurn({
          turn, userId: req.userId, question, answer: answer.text, lang,
          source: "local_order_status", ui, metadata: { outcome: answer.outcome },
        }).catch(() => {});
      }
      return undefined;
    }

    // The fast catalog path only sees names/descriptions and cannot prove an
    // ingredient or exclusion is absent. Let the full agent handle those
    // requests so it can warn and verify instead of presenting a false-safe card.
    const localCatalog = conversation.taskExclusions.length
      ? null
      : await within(
          catalogResolver({ question: contextualQuestion, userId: req.userId, lang }).catch(() => null),
          1_200
        );
    if (localCatalog) {
      emit("delta", { text: localCatalog.text });
      for (const event of localCatalog.ui || []) emit("ui", event);
      emit("done", {
        text: localCatalog.text,
        ui: (localCatalog.ui || []).map((item) => item?.type).filter(Boolean),
        refs: "",
        localCatalog: true,
        products: Number(localCatalog.products || 0),
      });
      const turn = await storedTurn;
      if (turn) {
        await finishMimoTurn({
          turn,
          userId: req.userId,
          question,
          answer: localCatalog.text,
          lang,
          source: "local_catalog",
          ui: localCatalog.ui,
          metadata: { terms: localCatalog.terms, addRequested: localCatalog.addRequested === true },
        }).catch(() => {});
      }
      return undefined;
    }

    const localMath = resolveMimoMathLocally(question);
    if (localMath) {
      emit("delta", { text: localMath.text });
      emit("ui", { type: "mood", mood: "happy" });
      emit("done", { text: localMath.text, ui: ["mood"], refs: "", localMath: true });
      const turn = await storedTurn;
      if (turn) {
        await finishMimoTurn({
          turn,
          userId: req.userId,
          question,
          answer: localMath.text,
          lang,
          source: "local_math",
          ui: [{ type: "mood", mood: "happy" }],
          metadata: { operation: localMath.operation, result: localMath.result },
        }).catch(() => {});
      }
      return undefined;
    }

    const foundation = resolveMimoFoundation(question);
    if (foundation) {
      emit("delta", { text: foundation.text });
      emit("ui", { type: "mood", mood: "happy" });
      emit("done", {
        text: foundation.text,
        ui: ["mood"],
        refs: "",
        localFoundation: true,
        topic: foundation.topic,
        match: foundation.match,
      });
      const turn = await storedTurn;
      if (turn) {
        await finishMimoTurn({
          turn,
          userId: req.userId,
          question,
          answer: foundation.text,
          lang,
          source: "curated_foundation",
          ui: [{ type: "mood", mood: "happy" }],
          metadata: { topic: foundation.topic, match: foundation.match, confidence: foundation.confidence },
        }).catch(() => {});
      }
      return undefined;
    }

    const localGuide = resolveMimoGuideLocally(question);
    if (localGuide) {
      emit("delta", { text: localGuide.text });
      for (const event of localGuide.ui) emit("ui", event);
      emit("done", {
        text: localGuide.text,
        ui: localGuide.ui.map((item) => item.type),
        refs: "",
        localGuide: true,
        topic: localGuide.topic,
      });
      const turn = await storedTurn;
      if (turn) {
        await finishMimoTurn({
          turn,
          userId: req.userId,
          question,
          answer: localGuide.text,
          lang,
          source: "app_guide",
          ui: localGuide.ui,
          metadata: { topic: localGuide.topic, guideIds: localGuide.guideIds },
        }).catch(() => {});
      }
      return undefined;
    }

    if (cacheEligible) {
      let cached = await within(
        findMimoCachedAnswer({ question, userId: req.userId, lang }).catch(() => null),
        450
      );
      let questionEmbedding = null;
      if (!cached && mimoEmbedder().enabled) {
        questionEmbedding = await within(
          mimoEmbedder().embed(question, { signal: abort.signal }).catch(() => null),
          1_800
        );
        if (questionEmbedding) {
          cached = await within(
            findMimoCachedAnswer({
              question,
              userId: req.userId,
              lang,
              embedding: questionEmbedding,
            }).catch(() => null),
            450
          );
        }
      }
      if (cached) {
        const text = String(cached.answer_redacted || "").trim();
        emit("delta", { text });
        const cachedUi = Array.isArray(cached.ui) ? cached.ui : [];
        for (const event of cachedUi) emit("ui", event);
        emit("done", {
          text,
          ui: cachedUi.map((item) => item?.type).filter(Boolean),
          refs: "",
          cached: true,
          cacheMatch: cached.match,
          cacheScore: Math.round(Number(cached.score || 0) * 1000) / 1000,
          cacheId: Number(cached.id),
        });
        const turn = await storedTurn;
        if (turn) {
          await finishMimoTurn({
            turn,
            userId: req.userId,
            question,
            answer: text,
            lang,
            provider: cached.provider,
            model: cached.model,
            source: "cache",
            ui: cachedUi,
            metadata: { cacheId: Number(cached.id), match: cached.match, score: cached.score },
          }).catch(() => {});
        }
        return undefined;
      }
    }

    const base = llm();
    if (!base.enabled) throw Object.assign(new Error("MIMO_LLM_DISABLED"), { code: "MIMO_LLM_DISABLED" });
    const meter = meterLlm(base);
    const client = meter.llm;
    const started = Date.now();
    const attachments = safeAttachments(body.attachments, uploadHosts(req));
    const modelAttachments = visionAttachments(attachments, req);
    const [firstName, memory] = await Promise.all([
      firstNameOf(req.userId),
      loadMimoMemory(mem(), req.userId).catch(() => null),
    ]);
    let finishInfo = null;
    const result = await runMimoTurn({
      llm: client,
      toolbox: createMimoToolbox({
        userId: req.userId,
        lang,
        memoryDeps: mem(),
        memory,
        llm: client,
        knowledgeDeps: knowledge(),
        signal: abort.signal,
        supportDeps: supportD(),
        clientInfo: {
          ...(context.client && typeof context.client === "object" ? context.client : {}),
          ...(context.cart && typeof context.cart === "object" ? { cart: context.cart } : {}),
        },
        userName: firstName,
        attachments,
      }),
      attachments: modelAttachments,
      summary: typeof body.summary === "string" ? body.summary : "",
      memory,
      memoryDeps: mem(),
      userId: req.userId,
      history: body.messages,
      firstName,
      lang,
      context,
      emit,
      signal: abort.signal,
      onFinish: (turn) => {
        finishInfo = turn;
        const input = meter.calls.reduce((a, c) => a + (c.inputTokens || 0), 0);
        const output = meter.calls.reduce((a, c) => a + (c.outputTokens || 0), 0);
        mem()
          .logEvent({
            userId: memory?.improveOn === false ? null : req.userId,
            kind: "usage",
            text: null,
            detail: {
              ms: Date.now() - started,
              steps: turn.steps,
              tools: turn.tools || [],
              models: [...new Set(meter.calls.map((c) => c.model))],
              calls: meter.calls.length,
              webSearches: meter.calls.filter((c) => c.webSearch).length,
              inputTokens: input,
              outputTokens: output,
              costUsd: estimateCost(meter.calls),
            },
          })
          .catch(() => {});
      },
    });
    const turn = await storedTurn;
    if (turn && result?.text) {
      const sanitizedCacheUi = sanitizeMimoCacheUi(result.ui || []);
      const safeUi = sanitizedCacheUi.length === (result.ui || []).length;
      const safeTools = (finishInfo?.tools || []).every((name) =>
        ["think_deeply", "web_search", "recall_knowledge"].includes(String(name))
      );
      const shouldCache = cacheEligible && safeUi && safeTools && memory?.improveOn !== false;
      const embedding = shouldCache && mimoEmbedder().enabled
        ? await mimoEmbedder().embed(question, { signal: abort.signal }).catch(() => null)
        : null;
      const lastCall = meter.calls.at(-1) || {};
      const personalized = Boolean(memory?.profile || memory?.memories?.length || (firstName && result.text.includes(firstName)));
      const learning = analyzeMimoLearning({
        question,
        answer: result.text,
        lang,
        source: "live",
        tools: finishInfo?.tools || [],
        sources: sanitizedCacheUi
          .filter((item) => item.type === "sources")
          .flatMap((item) => item.items || []),
      });
      if (learning.evidence.length) {
        learning.evidenceCheckedAt = new Date().toISOString();
      }
      if (cacheEligible) {
        if (!learning.reusable) {
          void recordMimoKnowledgeGap({
            question,
            lang,
            errorCode: learning.uncertain ? "UNCERTAIN_ANSWER" : "NON_REUSABLE_ANSWER",
            candidateAnswer: result.text,
            candidateSource: learning.sourceKind,
          }).catch(() => {});
        } else if (learning.globallyShareable === true) {
          void recordMimoKnowledgeGap({
            question,
            lang,
            candidateAnswer: result.text,
            candidateSource: learning.sourceKind,
            resolved: true,
          }).catch(() => {});
        } else {
          void recordMimoKnowledgeGap({
            question,
            lang,
            candidateAnswer: result.text,
            candidateSource: learning.sourceKind,
          }).catch(() => {});
        }
      }
      await finishMimoTurn({
        turn,
        userId: req.userId,
        question,
        answer: result.text,
        lang,
        provider: lastCall.provider || null,
        model: lastCall.model || null,
        source: "live",
        ui: result.ui,
        cache: shouldCache && learning.reusable,
        cacheScope: mimoLearningScope(learning, { personalized }),
        embedding,
        learning,
        metadata: {
          steps: result.steps,
          tools: finishInfo?.tools || [],
          inputTokens: meter.calls.reduce((a, c) => a + (c.inputTokens || 0), 0),
          outputTokens: meter.calls.reduce((a, c) => a + (c.outputTokens || 0), 0),
        },
      }).catch((error) => {
        console.warn(`[mimo-db] could not store assistant turn: ${error?.message || error}`);
      });
    }
  } catch (error) {
    if (!abort.signal.aborted) {
      if (error?.partialStreamed === true) {
        // Some text is already on screen. Appending the generic fallback would
        // duplicate or contradict it, so close this partial reply cleanly.
        const partialText = String(error?.mimoPartialText || "").trim();
        emit("done", {
          text: partialText,
          partial: true,
          reason: error?.code || "MIMO_PROVIDER_STREAM_INTERRUPTED",
        });
        const turn = await storedTurn;
        if (turn && partialText) {
          await finishMimoTurn({
            turn,
            userId: req.userId,
            question,
            answer: partialText,
            lang,
            source: "partial",
            ui: Array.isArray(error?.mimoPartialUi) ? error.mimoPartialUi : [],
            metadata: { reason: error?.code || "MIMO_PROVIDER_STREAM_INTERRUPTED" },
          }).catch(() => {});
        }
        return undefined;
      }
      // Visible in the server logs (e.g. MIMO_LLM_NO_CREDIT = OpenAI credit ran out).
      console.warn(`[mimo] fallback reply: ${error?.code || error?.message || "MIMO_FAILED"}`);
      const fb = contextualFallbackReply(contextualQuestion, lang);
      emit("delta", { text: fb.text });
      for (const event of fb.ui) emit("ui", event);
      emit("done", { text: fb.text, fallback: true, reason: error?.code || "MIMO_FAILED" });
      if (cacheEligible) {
        void recordMimoKnowledgeGap({
          question,
          lang,
          errorCode: error?.code || error?.message || "MIMO_FAILED",
        }).catch(() => {});
      }
      const turn = await storedTurn;
      if (turn) {
        await finishMimoTurn({
          turn,
          userId: req.userId,
          question,
          answer: fb.text,
          lang,
          source: "fallback",
          ui: fb.ui,
          metadata: { reason: error?.code || error?.message || "MIMO_FAILED" },
        }).catch(() => {});
      }
    }
  } finally {
    clearInterval(heartbeat);
    if (!res.writableEnded) res.end();
  }
  return undefined;
}
