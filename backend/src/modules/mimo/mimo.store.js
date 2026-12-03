import crypto from "node:crypto";

import { ensureMimoStore, mimoActorRef, mimoDatabaseStatus, mimoPool, mq, withMimoTransaction } from "../../config/mimo-db.js";
import { keywords, normalizeText } from "./mimo.knowledge.js";
import {
  analyzeMimoLearning,
  canonicalizeMimoQuestion,
  mimoIntentCompatible,
  mimoLearningTtlDays,
  mimoQuestionPolarity,
} from "./mimo.learning.js";
import { classifyMimoIntent } from "./mimo.intent.js";

const MAX_STORED_TEXT = 8_000;

const clean = (value, max = MAX_STORED_TEXT) =>
  String(value ?? "").replace(/\u0000/g, "").trim().slice(0, max);

const sha256 = (value) => crypto.createHash("sha256").update(String(value || "")).digest("hex");

export function redactMimoText(value) {
  let text = clean(value);
  text = text.replace(/[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}/gi, "[EMAIL]");
  text = text.replace(/(?:\+?964|0)?7\d{9}\b/g, "[PHONE]");
  text = text.replace(
    /\b(?:otp|pin|password|passcode|رمز\s*(?:الدخول|التحقق|السري)?|كلمة\s*(?:السر|المرور))\s*[:=\-]?\s*\S+/giu,
    "[SECRET]"
  );
  text = text.replace(/\beyJ[A-Za-z0-9_-]{12,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\b/g, "[TOKEN]");
  text = text.replace(/(?:\d[ -]?){13,19}/g, (match) => {
    const digits = match.replace(/\D/g, "");
    return digits.length >= 13 && digits.length <= 19 ? "[CARD]" : match;
  });
  text = text.replace(
    /(?:رقم\s*(?:البطاقه|البطاقة)\s*(?:الوطنيه|الوطنية)?|رقم\s*(?:الهويه|الهوية)|national\s*id)\s*[:=\-]?\s*[A-Z0-9\-]{6,24}/giu,
    "[ID]"
  );
  text = text.replace(
    /(?<!\d)-?\d{1,2}\.\d{4,}\s*[,،]\s*-?\d{1,3}\.\d{4,}(?!\d)/gu,
    "[LOCATION]"
  );
  return text;
}

export function sanitizeMimoCacheUi(ui) {
  return (Array.isArray(ui) ? ui : []).flatMap((item) => {
    const type = String(item?.type || "");
    if (type === "mood") {
      return [{ type, mood: clean(item?.mood, 24) || "happy" }];
    }
    if (type === "open_section") {
      const section = clean(item?.section, 48);
      return section ? [{ type, section }] : [];
    }
    if (type === "replies") {
      const options = (Array.isArray(item?.options) ? item.options : [])
        .map((value) => clean(value, 120)).filter(Boolean).slice(0, 5);
      return options.length ? [{ type, options }] : [];
    }
    if (type === "sources") {
      const items = (Array.isArray(item?.items) ? item.items : []).flatMap((source) => {
        try {
          const url = new URL(String(source?.url || ""));
          if (!["http:", "https:"].includes(url.protocol)) return [];
          return [{
            title: clean(source?.title, 160),
            url: url.toString().slice(0, 1000),
          }];
        } catch {
          return [];
        }
      }).slice(0, 6);
      return items.length ? [{ type, items }] : [];
    }
    return [];
  }).slice(0, 8);
}

function safeId(value, prefix) {
  const text = String(value || "").trim();
  if (/^[A-Za-z0-9:_-]{1,96}$/.test(text)) return text;
  return `${prefix}_${crypto.randomUUID()}`;
}

function actorScopedId(value, prefix, actorRef) {
  const clientId = safeId(value, prefix);
  return `${prefix}_${sha256(`${actorRef}:${clientId}`).slice(0, 64)}`;
}

export function normalizeCacheQuestion(question) {
  return normalizeText(redactMimoText(question)).slice(0, 1200);
}

export function isMimoCacheEligible(question, { historyLength = 1, summary = "", attachments = [], context = {} } = {}) {
  const text = normalizeCacheQuestion(question);
  if (!text || text.length < 4) return false;
  // Mutating requests must always reach live tools. Never answer a cancellation
  // request from the semantic/lexical answer cache.
  if (/(?:(?:الغ|الغي|الغاء|إلغاء|ابطل|cancel).*(?:طلب|order)|(?:طلب|order).*(?:الغ|الغي|الغاء|إلغاء|ابطل|cancel))/iu.test(text)) {
    return false;
  }
  if (historyLength > 2 || String(summary || "").trim() || attachments.length) return false;
  if (Number(context?.cart?.items) > 0) return false;
  // First-person identity and location statements belong only to the current
  // conversation. They must never become reusable knowledge or review gaps.
  if (/(?:اسمي|اني\s+(?:ساكن|من)|انا\s+(?:ساكن|من)|عمري|رقمي|عنواني|موقعي|بريدي|my\s+(?:name|address|phone|location|email)\s+is)/iu.test(text)) {
    return false;
  }
  // Anything whose answer may change or expose account state must go through
  // Mimo's live application tools instead of a saved answer.
  return !/(طلب|طلبي|طلبات|سله|سلة|عربه|عربة|سعر|اسعار|خصم|عرض|عروض|متجر|مطعم|صيدلي|دلفري|توصيل|سائق|تكسي|تاكسي|رحله|رحلة|رصيد|حسابي|عنوان|موقع|شكوى|دعم|متوفر|مفتوح|الان|اليوم|order|cart|price|offer|store|restaurant|delivery|driver|taxi|trip|balance|account|address|location|support|available|open now|today)/iu.test(text);
}

function cosine(a, b) {
  if (!Array.isArray(a) || !Array.isArray(b) || !a.length || a.length !== b.length) return 0;
  let dot = 0;
  let aa = 0;
  let bb = 0;
  for (let i = 0; i < a.length; i += 1) {
    const x = Number(a[i]);
    const y = Number(b[i]);
    if (!Number.isFinite(x) || !Number.isFinite(y)) return 0;
    dot += x * y;
    aa += x * x;
    bb += y * y;
  }
  return aa > 0 && bb > 0 ? dot / Math.sqrt(aa * bb) : 0;
}

const MIMO_SOURCE_TRUST = Object.freeze({
  admin_reviewed: 1,
  curated_foundation: 1,
  app_database: 0.95,
  web_grounded: 0.9,
  learned_knowledge: 0.85,
  learned_cache: 0.75,
  model_reasoning: 0.45,
});

export function mimoSourceTrust(sourceKind) {
  return MIMO_SOURCE_TRUST[String(sourceKind || "")] ?? 0.4;
}

function lexicalMetrics(queryWords, rowWords) {
  const query = new Set(queryWords || []);
  const row = new Set(rowWords || []);
  if (!query.size || !row.size) return { hits: 0, jaccard: 0, containment: 0 };
  let hits = 0;
  for (const word of query) if (row.has(word)) hits += 1;
  return {
    hits,
    jaccard: hits / (query.size + row.size - hits),
    containment: hits / Math.min(query.size, row.size),
  };
}

export function rankMimoCachedRows(rows, {
  queryWords,
  queryConcepts = [],
  queryIntent = null,
  queryPolarity = null,
  actorRef,
  embedding = null,
} = {}) {
  let best = null;
  for (const row of rows || []) {
    // SQL already applies this scope. Keep the check here as defense in depth
    // so a future query change cannot leak a personalized cached answer.
    if (row?.actor_ref != null && String(row.actor_ref).trim() !== String(actorRef || "").trim()) continue;
    if (!mimoIntentCompatible(queryIntent, row?.intent)) continue;
    const rowPolarity = row?.learning_metadata?.polarity ||
      mimoQuestionPolarity(row?.canonical_question || row?.question_redacted || "");
    if (queryPolarity && rowPolarity !== queryPolarity) continue;
    const lexical = lexicalMetrics(queryWords, row?.keywords);
    const conceptual = lexicalMetrics(queryConcepts, row?.concepts);
    const storedEmbedding = Array.isArray(row?.embedding) ? row.embedding : null;
    const semantic = embedding?.vector && (!row?.embedding_model || row.embedding_model === embedding.model)
      ? cosine(embedding.vector, storedEmbedding)
      : 0;
    const lexicalScore = Math.max(
      lexical.jaccard,
      lexical.hits >= 2 ? lexical.containment * 0.88 : 0
    );
    const conceptScore = conceptual.hits >= 2
      ? Math.max(conceptual.jaccard, conceptual.containment * 0.86)
      : 0;
    const feedbackTotal = Number(row?.feedback_up || 0) + Number(row?.feedback_down || 0);
    const feedbackQuality = feedbackTotal > 0 ? Number(row?.feedback_up || 0) / feedbackTotal : 0.8;
    const confidence = Math.max(0, Math.min(1, Number(row?.confidence ?? 0.9)));
    const sourceTrust = mimoSourceTrust(row?.source_kind);
    const rawScore = Math.max(semantic, lexicalScore, conceptScore, semantic * 0.78 + conceptScore * 0.22);
    const score = rawScore * (0.72 + confidence * 0.12 + feedbackQuality * 0.06 + sourceTrust * 0.1);
    if (!best || score > best.score) best = { row, score, semantic, conceptScore, ...lexical };
  }
  if (!best) return null;
  const strongSemantic = best.semantic >= 0.92;
  const strongLexical = best.hits >= 2 && best.containment >= 0.8 && best.jaccard >= 0.5;
  const strongConcept = best.conceptScore >= 0.72;
  if (!strongSemantic && !strongLexical && !strongConcept) return null;
  return { ...best.row, match: strongSemantic ? "semantic" : strongConcept ? "concepts" : "keywords", score: best.score };
}

async function touchCache(id) {
  await mq(
    "UPDATE mimo_ai.answer_cache SET hits = hits + 1, updated_at = NOW() WHERE id = $1",
    [id]
  );
}

export async function findMimoCachedAnswer({ question, userId, lang = "ar", embedding = null }) {
  await ensureMimoStore();
  const normalized = normalizeCacheQuestion(question);
  if (!normalized) return null;
  const actorRef = mimoActorRef(userId);
  const hash = sha256(`${lang}:${normalized}`);
  const exact = await mq(
    `SELECT * FROM mimo_ai.answer_cache
     WHERE question_hash = $1 AND lang = $2
       AND status = 'active'
       AND (expires_at IS NULL OR expires_at > NOW())
       AND (actor_ref IS NULL OR actor_ref = $3)
     ORDER BY
       CASE source_kind
         WHEN 'admin_reviewed' THEN 100
         WHEN 'curated_foundation' THEN 100
         WHEN 'app_database' THEN 95
         WHEN 'web_grounded' THEN 90
         WHEN 'learned_knowledge' THEN 85
         WHEN 'learned_cache' THEN 75
         ELSE 40
       END DESC,
       (actor_ref IS NOT NULL) DESC, confidence DESC, updated_at DESC
     LIMIT 1`,
    [hash, lang, actorRef]
  );
  const exactRow = exact.rows[0];
  const exactInScope = exactRow && (
    exactRow.actor_ref == null || String(exactRow.actor_ref).trim() === String(actorRef).trim()
  );
  if (exactInScope) {
    void touchCache(exactRow.id).catch(() => {});
    return { ...exactRow, match: "exact", score: 1 };
  }

  const queryWords = keywords(normalized);
  const canonical = canonicalizeMimoQuestion(question);
  const queryConcepts = keywords(canonical);
  const queryIntent = classifyMimoIntent(question).intent;
  const queryPolarity = mimoQuestionPolarity(question);
  const result = await mq(
    `SELECT * FROM mimo_ai.answer_cache
     WHERE lang = $1 AND status = 'active'
       AND (expires_at IS NULL OR expires_at > NOW())
       AND (actor_ref IS NULL OR actor_ref = $2)
       AND (keywords && $3::text[] OR concepts && $4::text[] OR embedding IS NOT NULL)
     ORDER BY hits DESC, updated_at DESC
     LIMIT 180`,
    [lang, actorRef, queryWords, queryConcepts]
  );

  const best = rankMimoCachedRows(result.rows, {
    queryWords,
    queryConcepts,
    queryIntent,
    queryPolarity,
    actorRef,
    embedding,
  });
  if (!best) return null;
  void touchCache(best.id).catch(() => {});
  return best;
}

export async function beginMimoTurn({ userId, conversationId, turnId, question, lang = "ar", context = {}, attachments = [], source = "live" }) {
  await ensureMimoStore();
  const actorRef = mimoActorRef(userId);
  // Client IDs are useful for retries, but never use them as global database
  // identifiers: another account must not be able to collide with them.
  const conversation = actorScopedId(conversationId, "conversation", actorRef);
  const turn = actorScopedId(turnId, "turn", actorRef);
  const content = redactMimoText(question);
  const client = await mimoPool.connect();
  try {
    await client.query("BEGIN");
    await client.query(
      `INSERT INTO mimo_ai.conversation (id, actor_ref, lang, platform, app_version)
       VALUES ($1,$2,$3,$4,$5)
       ON CONFLICT (id) DO UPDATE SET
         lang = EXCLUDED.lang,
         platform = COALESCE(EXCLUDED.platform, mimo_ai.conversation.platform),
         app_version = COALESCE(EXCLUDED.app_version, mimo_ai.conversation.app_version),
         updated_at = NOW()`,
      [conversation, actorRef, lang, clean(context?.client?.platform, 24) || null, clean(context?.client?.appVersion, 48) || null]
    );
    const inserted = await client.query(
      `INSERT INTO mimo_ai.message
         (conversation_id, turn_id, actor_ref, role, content_redacted, content_hash, source, metadata)
       VALUES ($1,$2,$3,'user',$4,$5,$6,$7::jsonb)
       ON CONFLICT (conversation_id, turn_id, role) DO NOTHING
       RETURNING id, (xmax = 0) AS inserted`,
      [conversation, turn, actorRef, content, sha256(content), clean(source, 24), JSON.stringify({ attachmentCount: attachments.length })]
    );
    if (inserted.rows[0]?.inserted === true) {
      await client.query(
        "UPDATE mimo_ai.conversation SET message_count = message_count + 1, updated_at = NOW() WHERE id = $1",
        [conversation]
      );
    }
    await client.query("COMMIT");
    return { conversationId: conversation, turnId: turn, actorRef };
  } catch (error) {
    await client.query("ROLLBACK");
    throw error;
  } finally {
    client.release();
  }
}

export async function finishMimoTurn({
  turn,
  userId,
  question,
  answer,
  lang = "ar",
  provider = null,
  model = null,
  source = "live",
  ui = [],
  cache = false,
  cacheScope = "user",
  embedding = null,
  ttlDays = null,
  metadata = {},
  learning = null,
}) {
  await ensureMimoStore();
  const actorRef = turn?.actorRef || mimoActorRef(userId);
  const conversationId = safeId(turn?.conversationId, "server_conversation");
  const turnId = safeId(turn?.turnId, "server_turn");
  const cleanAnswer = redactMimoText(answer);
  if (!cleanAnswer) return;
  const normalized = normalizeCacheQuestion(question);
  const qHash = sha256(`${lang}:${normalized}`);
  const safeUi = sanitizeMimoCacheUi(ui);
  const client = await mimoPool.connect();
  try {
    await client.query("BEGIN");
    const inserted = await client.query(
      `INSERT INTO mimo_ai.message
         (conversation_id, turn_id, actor_ref, role, content_redacted, content_hash, source, provider, model, metadata)
       VALUES ($1,$2,$3,'assistant',$4,$5,$6,$7,$8,$9::jsonb)
       ON CONFLICT (conversation_id, turn_id, role) DO UPDATE SET
         content_redacted = EXCLUDED.content_redacted,
         content_hash = EXCLUDED.content_hash,
         source = EXCLUDED.source,
         provider = EXCLUDED.provider,
         model = EXCLUDED.model,
         metadata = EXCLUDED.metadata
       RETURNING id, (xmax = 0) AS inserted`,
      [conversationId, turnId, actorRef, cleanAnswer, sha256(cleanAnswer), clean(source, 24), clean(provider, 32) || null, clean(model, 120) || null, JSON.stringify(metadata || {})]
    );
    if (inserted.rows[0]?.inserted === true) {
      await client.query(
        "UPDATE mimo_ai.conversation SET message_count = message_count + 1, updated_at = NOW() WHERE id = $1",
        [conversationId]
      );
    }
    if (cache && normalized) {
      const learned = learning || analyzeMimoLearning({
        question,
        answer: cleanAnswer,
        lang,
        source,
        tools: Array.isArray(metadata?.tools) ? metadata.tools : [],
      });
      if (learned.reusable !== true) {
        await client.query("COMMIT");
        return;
      }
      const effectiveTtlDays = mimoLearningTtlDays(learned, {
        fallback: 14,
        maximum: ttlDays,
      });
      if (effectiveTtlDays <= 0) {
        await client.query("COMMIT");
        return;
      }
      const storedLearning = { ...learned, cacheTtlDays: effectiveTtlDays };
      const scopedActor = cacheScope === "global" ? null : actorRef;
      const params = [
        scopedActor,
        lang,
        redactMimoText(question),
        normalized,
        qHash,
        keywords(normalized),
        cleanAnswer,
        JSON.stringify(safeUi),
        clean(provider, 32) || null,
        clean(model, 120) || null,
        embedding?.vector ? JSON.stringify(embedding.vector) : null,
        embedding?.model || null,
        effectiveTtlDays,
        learned.canonicalQuestion,
        learned.intent,
        learned.concepts,
        JSON.stringify(learned.answerParts),
        learned.rationale,
        learned.sourceKind,
        Number(learned.confidence) || 0.9,
        JSON.stringify(storedLearning),
      ];
      const conflict = scopedActor == null
        ? "(question_hash, lang) WHERE actor_ref IS NULL"
        : "(actor_ref, question_hash, lang) WHERE actor_ref IS NOT NULL";
      await client.query(
        `INSERT INTO mimo_ai.answer_cache
           (actor_ref, lang, question_redacted, normalized_question, question_hash, keywords,
            answer_redacted, ui, provider, model, embedding, embedding_model, expires_at,
            canonical_question, intent, concepts, answer_parts, rationale, source_kind,
            confidence, learning_metadata)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8::jsonb,$9,$10,$11::jsonb,$12,NOW() + ($13::int * INTERVAL '1 day'),
                 $14,$15,$16,$17::jsonb,$18,$19,$20,$21::jsonb)
         ON CONFLICT ${conflict} DO UPDATE SET
           answer_redacted = EXCLUDED.answer_redacted,
           ui = EXCLUDED.ui,
           provider = EXCLUDED.provider,
           model = EXCLUDED.model,
           embedding = COALESCE(EXCLUDED.embedding, mimo_ai.answer_cache.embedding),
           embedding_model = COALESCE(EXCLUDED.embedding_model, mimo_ai.answer_cache.embedding_model),
           canonical_question = EXCLUDED.canonical_question,
           intent = EXCLUDED.intent,
           concepts = EXCLUDED.concepts,
           answer_parts = EXCLUDED.answer_parts,
           rationale = EXCLUDED.rationale,
           source_kind = EXCLUDED.source_kind,
           confidence = EXCLUDED.confidence,
           learning_metadata = EXCLUDED.learning_metadata,
           status = 'active',
           expires_at = EXCLUDED.expires_at,
           updated_at = NOW()
         WHERE
           CASE EXCLUDED.source_kind
             WHEN 'admin_reviewed' THEN 100
             WHEN 'curated_foundation' THEN 100
             WHEN 'app_database' THEN 90
             WHEN 'web_grounded' THEN 85
             WHEN 'learned_knowledge' THEN 80
             WHEN 'learned_cache' THEN 70
             ELSE 40
           END >=
           CASE mimo_ai.answer_cache.source_kind
             WHEN 'admin_reviewed' THEN 100
             WHEN 'curated_foundation' THEN 100
             WHEN 'app_database' THEN 90
             WHEN 'web_grounded' THEN 85
             WHEN 'learned_knowledge' THEN 80
             WHEN 'learned_cache' THEN 70
             ELSE 0
           END`,
        params
      );
    }
    await client.query("COMMIT");
  } catch (error) {
    await client.query("ROLLBACK");
    throw error;
  } finally {
    client.release();
  }
}

export async function recordMimoProviderEvent(event) {
  await ensureMimoStore();
  const provider = clean(event?.provider, 32);
  if (!provider) return;
  await Promise.all([
    mq(
      `INSERT INTO mimo_ai.provider_call
         (provider, model, operation, ok, latency_ms, error_code, input_tokens, output_tokens)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8)`,
      [provider, clean(event.model, 120) || null, clean(event.operation, 24) || "chat", event.ok === true,
        Number(event.latencyMs) || null, clean(event.errorCode, 160) || null,
        Number(event.inputTokens) || 0, Number(event.outputTokens) || 0]
    ),
    mq(
      `INSERT INTO mimo_ai.provider_health
         (provider, available, consecutive_failures, last_error, last_latency_ms, last_success_at, cooldown_until)
       VALUES ($1,$2,$3,$4,$5,$6,$7)
       ON CONFLICT (provider) DO UPDATE SET
         available = EXCLUDED.available,
         consecutive_failures = CASE WHEN EXCLUDED.available THEN 0 ELSE mimo_ai.provider_health.consecutive_failures + 1 END,
         last_error = EXCLUDED.last_error,
         last_latency_ms = EXCLUDED.last_latency_ms,
         last_success_at = COALESCE(EXCLUDED.last_success_at, mimo_ai.provider_health.last_success_at),
         cooldown_until = EXCLUDED.cooldown_until,
         updated_at = NOW()`,
      [provider, event.ok === true, event.ok === true ? 0 : 1, clean(event.errorCode, 160) || null,
        Number(event.latencyMs) || null, event.ok === true ? new Date() : null, event.cooldownUntil || null]
    ),
  ]);
}

export async function rateMimoCachedAnswer(
  { userId, question, rating, cacheId = null, reason = null },
  { query = mq, ensure = ensureMimoStore, actorRefFor = mimoActorRef } = {}
) {
  await ensure();
  const normalized = normalizeCacheQuestion(question);
  const numericCacheId = Number(cacheId);
  if (!normalized && (!Number.isSafeInteger(numericCacheId) || numericCacheId <= 0)) return false;
  const actorRef = actorRefFor(userId);
  const up = rating === "up";
  const allowedReasons = new Set(["incorrect", "misunderstood", "outdated", "unclear", "not_completed", "need_human"]);
  const normalizedReason = rating === "down" && allowedReasons.has(String(reason || ""))
    ? String(reason)
    : null;
  const severe = ["incorrect", "outdated", "need_human"].includes(normalizedReason);
  const increments = [up ? 1 : 0, up ? 0 : 1];
  if (Number.isSafeInteger(numericCacheId) && numericCacheId > 0) {
    const result = await query(
      `UPDATE mimo_ai.answer_cache SET
         feedback_up = feedback_up + $3,
         feedback_down = feedback_down + $4,
         feedback_reasons = CASE
           WHEN $6::text IS NULL THEN feedback_reasons
           ELSE jsonb_set(
             feedback_reasons,
             ARRAY[$6::text],
             to_jsonb(COALESCE((feedback_reasons ->> $6::text)::int, 0) + 1),
             true
           )
         END,
         status = CASE
           WHEN $5::boolean AND actor_ref IS NOT NULL THEN 'review'
           WHEN $5::boolean AND feedback_down + $4 >= 2 THEN 'review'
           WHEN feedback_down + $4 >= 3 AND feedback_down + $4 > (feedback_up + $3) * 2 THEN 'review'
           ELSE status
         END,
         updated_at = NOW()
       WHERE id = $1 AND (actor_ref IS NULL OR actor_ref = $2)`,
      [numericCacheId, actorRef, ...increments, severe, normalizedReason]
    );
    return Number(result.rowCount || 0) > 0;
  }
  const result = await query(
    `UPDATE mimo_ai.answer_cache SET
       feedback_up = feedback_up + $3,
       feedback_down = feedback_down + $4,
       feedback_reasons = CASE
         WHEN $6::text IS NULL THEN feedback_reasons
         ELSE jsonb_set(
           feedback_reasons,
           ARRAY[$6::text],
           to_jsonb(COALESCE((feedback_reasons ->> $6::text)::int, 0) + 1),
           true
         )
       END,
       status = CASE
         WHEN $5::boolean AND actor_ref IS NOT NULL THEN 'review'
         WHEN $5::boolean AND feedback_down + $4 >= 2 THEN 'review'
         WHEN feedback_down + $4 >= 3 AND feedback_down + $4 > (feedback_up + $3) * 2 THEN 'review'
         ELSE status
       END,
       updated_at = NOW()
     WHERE id = (
       SELECT id FROM mimo_ai.answer_cache
       WHERE normalized_question = $1 AND (actor_ref IS NULL OR actor_ref = $2)
       ORDER BY (actor_ref IS NOT NULL) DESC, updated_at DESC LIMIT 1
     )`,
    [normalized, actorRef, ...increments, severe, normalizedReason]
  );
  return Number(result.rowCount || 0) > 0;
}

export async function recordMimoKnowledgeGap(
  {
    question,
    lang = "ar",
    errorCode = null,
    candidateAnswer = null,
    candidateSource = null,
    resolved = false,
  },
  { query = mq, ensure = ensureMimoStore } = {}
) {
  await ensure();
  const redactedQuestion = redactMimoText(question);
  const normalized = normalizeCacheQuestion(redactedQuestion);
  if (!normalized || normalized.length < 4) return null;
  const analysis = analyzeMimoLearning({
    question: redactedQuestion,
    answer: candidateAnswer || "لا يوجد جواب بعد",
    lang,
    source: candidateSource || "knowledge_gap",
  });
  // Iraqi paraphrases such as "شنو...؟" and formal "ما هي...؟" should
  // increase one gap counter instead of creating parallel review work.
  const canonicalGapQuestion = analysis.canonicalQuestion || normalized;
  const gapConcepts = keywords(canonicalGapQuestion).slice(0, 24).sort();
  const polarity = /(?:^|\s)(?:لا|ليس|مو|غير|بدون)(?:\s|$)/u.test(canonicalGapQuestion)
    ? "negative"
    : "positive";
  const gapFingerprint = `${analysis.intent}:${polarity}:${gapConcepts.join("|") || canonicalGapQuestion}`;
  const answer = candidateAnswer ? redactMimoText(candidateAnswer) : null;
  const status = resolved ? "resolved" : answer ? "candidate" : "open";
  const result = await query(
    `INSERT INTO mimo_ai.knowledge_gap
       (lang, question_redacted, normalized_question, question_hash, intent,
        concepts, status, candidate_answer, candidate_source, last_error, resolved_at)
     VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,
             CASE WHEN $7 = 'resolved' THEN NOW() ELSE NULL END)
     ON CONFLICT (question_hash, lang) DO UPDATE SET
       occurrences = mimo_ai.knowledge_gap.occurrences + 1,
       question_redacted = EXCLUDED.question_redacted,
       intent = EXCLUDED.intent,
       concepts = EXCLUDED.concepts,
       status = CASE
         WHEN mimo_ai.knowledge_gap.status = 'ignored' THEN 'ignored'
         WHEN EXCLUDED.status = 'resolved' THEN 'resolved'
         WHEN mimo_ai.knowledge_gap.status = 'resolved' THEN 'resolved'
         WHEN EXCLUDED.status = 'candidate' THEN 'candidate'
         ELSE mimo_ai.knowledge_gap.status
       END,
       candidate_answer = CASE
         WHEN mimo_ai.knowledge_gap.status = 'resolved' AND EXCLUDED.status <> 'resolved'
           THEN mimo_ai.knowledge_gap.candidate_answer
         ELSE COALESCE(EXCLUDED.candidate_answer, mimo_ai.knowledge_gap.candidate_answer)
       END,
       candidate_source = CASE
         WHEN mimo_ai.knowledge_gap.status = 'resolved' AND EXCLUDED.status <> 'resolved'
           THEN mimo_ai.knowledge_gap.candidate_source
         ELSE COALESCE(EXCLUDED.candidate_source, mimo_ai.knowledge_gap.candidate_source)
       END,
       last_error = COALESCE(EXCLUDED.last_error, mimo_ai.knowledge_gap.last_error),
       last_seen_at = NOW(),
       resolved_at = CASE
         WHEN EXCLUDED.status = 'resolved' THEN NOW()
         ELSE mimo_ai.knowledge_gap.resolved_at
       END,
       updated_at = NOW()
     RETURNING id, status, occurrences`,
    [lang, redactedQuestion, normalized, sha256(`${lang}:${gapFingerprint}`), analysis.intent,
      gapConcepts, status, answer, clean(candidateSource, 32) || null,
      clean(errorCode, 160) || null]
  );
  return result.rows[0] || null;
}

const KNOWLEDGE_GAP_STATUSES = new Set(["open", "candidate", "resolved", "ignored"]);

export async function listMimoKnowledgeGaps(
  { status = null, search = null, limit = 50, offset = 0 } = {},
  { query = mq, ensure = ensureMimoStore } = {}
) {
  await ensure();
  const normalizedStatus = KNOWLEDGE_GAP_STATUSES.has(status) ? status : null;
  const term = clean(search, 100) || null;
  const result = await query(
    `SELECT id, lang, question_redacted AS question, intent, concepts, occurrences,
            status, candidate_answer, candidate_source, last_error,
            first_seen_at, last_seen_at, resolved_at, updated_at
     FROM mimo_ai.knowledge_gap
     WHERE ($1::text IS NULL OR status = $1)
       AND ($2::text IS NULL OR question_redacted ILIKE '%' || $2 || '%'
                            OR candidate_answer ILIKE '%' || $2 || '%'
                            OR $2 = ANY(concepts))
     ORDER BY CASE status WHEN 'open' THEN 0 WHEN 'candidate' THEN 1 ELSE 2 END,
              occurrences DESC, last_seen_at DESC
     LIMIT $3 OFFSET $4`,
    [normalizedStatus, term, clampListNumber(limit, 1, 100, 50), clampListNumber(offset, 0, 100_000, 0)]
  );
  return result.rows;
}

export async function reviewMimoKnowledgeGap(
  id,
  { status, answer = null } = {},
  { query = null, ensure = ensureMimoStore, transaction = withMimoTransaction } = {}
) {
  await ensure();
  const numericId = Number(id);
  if (!Number.isSafeInteger(numericId) || numericId <= 0) throw new TypeError("INVALID_MIMO_GAP_ID");
  if (!KNOWLEDGE_GAP_STATUSES.has(status)) throw new TypeError("INVALID_MIMO_GAP_STATUS");
  const safeAnswer = answer == null ? null : redactMimoText(answer);
  if (status === "resolved" && (!safeAnswer || safeAnswer.length < 2)) {
    throw new TypeError("INVALID_MIMO_GAP_ANSWER");
  }
  const execute = async (runQuery) => {
  const current = await runQuery(
    `SELECT id, lang, question_redacted, normalized_question, question_hash,
            candidate_answer, status
     FROM mimo_ai.knowledge_gap WHERE id = $1 LIMIT 1`,
    [numericId]
  );
  const row = current.rows[0];
  if (!row) return null;
  const finalAnswer = safeAnswer || row.candidate_answer || null;
  if (status === "resolved") {
    const learning = analyzeMimoLearning({
      question: row.question_redacted,
      answer: finalAnswer,
      lang: row.lang,
      source: "admin_reviewed",
    });
    learning.sourceKind = "admin_reviewed";
    learning.rationale = "راجع الأدمن هذه الإجابة واعتمد محتواها";
    learning.confidence = 0.99;
    learning.reusable = true;
    learning.globallyShareable = true;
    await runQuery(
      `INSERT INTO mimo_ai.answer_cache
         (actor_ref, lang, question_redacted, normalized_question, question_hash,
          keywords, answer_redacted, ui, expires_at, canonical_question, intent,
          concepts, answer_parts, rationale, source_kind, confidence, learning_metadata, status)
       VALUES (NULL,$1,$2,$3,$4,$5,$6,'[]'::jsonb,NOW() + INTERVAL '365 days',$7,$8,$9,$10::jsonb,$11,
               'admin_reviewed',0.9900,$12::jsonb,'active')
       ON CONFLICT (question_hash, lang) WHERE actor_ref IS NULL DO UPDATE SET
         answer_redacted = EXCLUDED.answer_redacted,
         canonical_question = EXCLUDED.canonical_question,
         intent = EXCLUDED.intent,
         concepts = EXCLUDED.concepts,
         answer_parts = EXCLUDED.answer_parts,
         rationale = EXCLUDED.rationale,
         source_kind = 'admin_reviewed', confidence = 0.9900,
         learning_metadata = EXCLUDED.learning_metadata, status = 'active',
         expires_at = EXCLUDED.expires_at, updated_at = NOW()`,
      [row.lang, row.question_redacted, row.normalized_question,
        sha256(`${row.lang}:${row.normalized_question}`),
        keywords(row.normalized_question), finalAnswer, learning.canonicalQuestion,
        learning.intent, learning.concepts, JSON.stringify(learning.answerParts),
        learning.rationale, JSON.stringify(learning)]
    );
  }
  const updated = await runQuery(
    `UPDATE mimo_ai.knowledge_gap SET
       status = $2,
       candidate_answer = COALESCE($3, candidate_answer),
       candidate_source = CASE WHEN $2 = 'resolved' THEN 'admin_reviewed' ELSE candidate_source END,
       resolved_at = CASE WHEN $2 = 'resolved' THEN NOW() ELSE NULL END,
       updated_at = NOW()
     WHERE id = $1
     RETURNING id, lang, question_redacted AS question, intent, concepts, occurrences,
               status, candidate_answer, candidate_source, last_error,
               first_seen_at, last_seen_at, resolved_at, updated_at`,
    [numericId, status, safeAnswer]
  );
  return updated.rows[0] || null;
  };
  return query ? execute(query) : transaction(execute);
}

/**
 * Permanently removes every user-scoped record from Mimo's dedicated store.
 * The actor reference is a one-way HMAC, so the deletion must happen while the
 * application still knows the numeric account id and the current secret.
 */
export async function purgeMimoUserData(
  userId,
  {
    ensure = ensureMimoStore,
    pool = mimoPool,
    actorRefFor = mimoActorRef,
  } = {}
) {
  const normalizedUserId = Number(userId);
  if (!Number.isInteger(normalizedUserId) || normalizedUserId <= 0) {
    throw new TypeError("A valid user id is required to purge Mimo data");
  }
  await ensure();
  const actorRef = actorRefFor(normalizedUserId);
  const client = await pool.connect();
  try {
    await client.query("BEGIN");
    const messages = await client.query(
      "DELETE FROM mimo_ai.message WHERE actor_ref = $1",
      [actorRef]
    );
    const conversations = await client.query(
      "DELETE FROM mimo_ai.conversation WHERE actor_ref = $1",
      [actorRef]
    );
    const cachedAnswers = await client.query(
      "DELETE FROM mimo_ai.answer_cache WHERE actor_ref = $1",
      [actorRef]
    );
    await client.query("COMMIT");
    return {
      conversations: Number(conversations.rowCount || 0),
      messages: Number(messages.rowCount || 0),
      cachedAnswers: Number(cachedAnswers.rowCount || 0),
    };
  } catch (error) {
    try {
      await client.query("ROLLBACK");
    } catch {
      // Preserve the original deletion error.
    }
    throw error;
  } finally {
    client.release();
  }
}

export async function mimoProviderHealthRows() {
  await ensureMimoStore();
  const [result, stats] = await Promise.all([
    mq(
      `SELECT provider, available, consecutive_failures, last_error, last_latency_ms,
              last_success_at, cooldown_until, updated_at
       FROM mimo_ai.provider_health ORDER BY provider`
    ),
    mq(
      `SELECT
         (SELECT COUNT(*) FROM mimo_ai.conversation) AS conversations,
         (SELECT COUNT(*) FROM mimo_ai.message) AS messages,
         (SELECT COUNT(*) FROM mimo_ai.answer_cache WHERE status = 'active') AS cached_answers,
         (SELECT COUNT(*) FROM mimo_ai.answer_cache WHERE source_kind = 'curated_foundation' AND status = 'active') AS foundation_answers,
         (SELECT COUNT(*) FROM mimo_ai.answer_cache WHERE status = 'review') AS answers_needing_review,
         (SELECT COUNT(*) FROM mimo_ai.knowledge_gap WHERE status IN ('open','candidate')) AS knowledge_gaps,
         (SELECT COALESCE(SUM(hits), 0) FROM mimo_ai.answer_cache) AS cache_hits`
    ),
  ]);
  return {
    database: mimoDatabaseStatus(),
    providers: result.rows,
    stats: stats.rows[0] || {},
  };
}

const ANSWER_STATUSES = new Set(["active", "review", "rejected"]);

export async function listMimoAnswerMemory(
  { status = null, sourceKind = null, search = null, limit = 50, offset = 0 } = {},
  { query = mq, ensure = ensureMimoStore } = {}
) {
  await ensure();
  const normalizedStatus = ANSWER_STATUSES.has(status) ? status : null;
  const source = clean(sourceKind, 32) || null;
  const term = clean(search, 100) || null;
  const result = await query(
    `SELECT id, lang, question_redacted AS question, answer_redacted AS answer,
            intent, concepts, answer_parts, rationale, source_kind, confidence,
            status, hits, feedback_up, feedback_down, feedback_reasons,
            expires_at, created_at, updated_at,
            learning_metadata->'evidence' AS evidence,
            learning_metadata->>'evidenceCheckedAt' AS evidence_checked_at,
            learning_metadata->>'evidenceVerified' AS evidence_verified,
            learning_metadata->'qualityFlags' AS quality_flags,
            learning_metadata->'answerStructure' AS answer_structure,
            CASE WHEN actor_ref IS NULL THEN 'global' ELSE 'user' END AS scope
     FROM mimo_ai.answer_cache
     WHERE ($1::text IS NULL OR status = $1)
       AND ($2::text IS NULL OR source_kind = $2)
       AND ($3::text IS NULL OR question_redacted ILIKE '%' || $3 || '%'
                            OR answer_redacted ILIKE '%' || $3 || '%'
                            OR $3 = ANY(concepts))
       AND (actor_ref IS NULL OR status = 'review')
     ORDER BY CASE status WHEN 'review' THEN 0 WHEN 'active' THEN 1 ELSE 2 END,
              feedback_down DESC, updated_at DESC
     LIMIT $4 OFFSET $5`,
    [normalizedStatus, source, term, clampListNumber(limit, 1, 100, 50), clampListNumber(offset, 0, 100_000, 0)]
  );
  return result.rows;
}

function clampListNumber(value, min, max, fallback) {
  return Math.max(min, Math.min(max, Number(value) || fallback));
}

export async function reviewMimoAnswerMemory(
  id,
  { status = null, answer = null } = {},
  { query = mq, ensure = ensureMimoStore } = {}
) {
  await ensure();
  const numericId = Number(id);
  if (!Number.isSafeInteger(numericId) || numericId <= 0) throw new TypeError("INVALID_MIMO_ANSWER_ID");
  if (status != null && !ANSWER_STATUSES.has(status)) throw new TypeError("INVALID_MIMO_ANSWER_STATUS");
  const nextAnswer = answer == null ? null : clean(answer, 8_000);
  if (answer != null && nextAnswer.length < 2) throw new TypeError("INVALID_MIMO_ANSWER");
  const current = await query(
    `SELECT id, lang, question_redacted, answer_redacted, status
     FROM mimo_ai.answer_cache WHERE id = $1 LIMIT 1`,
    [numericId]
  );
  const row = current.rows[0];
  if (!row) return null;
  const finalAnswer = nextAnswer || row.answer_redacted;
  const learning = analyzeMimoLearning({
    question: row.question_redacted,
    answer: finalAnswer,
    lang: row.lang,
    source: "admin_reviewed",
  });
  learning.sourceKind = "admin_reviewed";
  learning.rationale = "راجع الأدمن هذه الإجابة واعتمد محتواها";
  learning.confidence = 0.99;
  learning.reusable = (status || row.status) !== "rejected";
  learning.globallyShareable = learning.reusable;
  const updated = await query(
    `UPDATE mimo_ai.answer_cache SET
       answer_redacted = $2,
       status = COALESCE($3, status),
       canonical_question = $4,
       intent = $5,
       concepts = $6,
       answer_parts = $7::jsonb,
       rationale = $8,
       source_kind = 'admin_reviewed',
       confidence = 0.9900,
       learning_metadata = $9::jsonb,
       updated_at = NOW()
     WHERE id = $1
     RETURNING id, question_redacted AS question, answer_redacted AS answer,
               status, intent, concepts, rationale, source_kind, confidence, updated_at`,
    [numericId, finalAnswer, status, learning.canonicalQuestion, learning.intent,
      learning.concepts, JSON.stringify(learning.answerParts), learning.rationale,
      JSON.stringify(learning)]
  );
  return updated.rows[0] || null;
}

export async function deleteMimoAnswerMemory(
  id,
  { query = mq, ensure = ensureMimoStore } = {}
) {
  await ensure();
  const numericId = Number(id);
  if (!Number.isSafeInteger(numericId) || numericId <= 0) return false;
  const result = await query("DELETE FROM mimo_ai.answer_cache WHERE id = $1", [numericId]);
  return Number(result.rowCount || 0) > 0;
}

