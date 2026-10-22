import crypto from "node:crypto";

import { ensureMimoStore, mimoActorRef, mimoDatabaseStatus, mimoPool, mq } from "../../config/mimo-db.js";
import { keywords, normalizeText } from "./mimo.knowledge.js";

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
  return text;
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
  if (historyLength > 2 || String(summary || "").trim() || attachments.length) return false;
  if (Number(context?.cart?.items) > 0) return false;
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

export function rankMimoCachedRows(rows, { queryWords, actorRef, embedding = null } = {}) {
  let best = null;
  for (const row of rows || []) {
    // SQL already applies this scope. Keep the check here as defense in depth
    // so a future query change cannot leak a personalized cached answer.
    if (row?.actor_ref != null && String(row.actor_ref).trim() !== String(actorRef || "").trim()) continue;
    const lexical = lexicalMetrics(queryWords, row?.keywords);
    const storedEmbedding = Array.isArray(row?.embedding) ? row.embedding : null;
    const semantic = embedding?.vector && (!row?.embedding_model || row.embedding_model === embedding.model)
      ? cosine(embedding.vector, storedEmbedding)
      : 0;
    const lexicalScore = Math.max(
      lexical.jaccard,
      lexical.hits >= 2 ? lexical.containment * 0.88 : 0
    );
    const score = Math.max(semantic, lexicalScore, semantic * 0.82 + lexical.jaccard * 0.18);
    if (!best || score > best.score) best = { row, score, semantic, ...lexical };
  }
  if (!best) return null;
  const strongSemantic = best.semantic >= 0.92;
  const strongLexical = best.hits >= 2 && best.containment >= 0.8 && best.jaccard >= 0.5;
  if (!strongSemantic && !strongLexical) return null;
  return { ...best.row, match: strongSemantic ? "semantic" : "keywords", score: best.score };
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
     ORDER BY (actor_ref IS NOT NULL) DESC, confidence DESC, updated_at DESC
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
  const result = await mq(
    `SELECT * FROM mimo_ai.answer_cache
     WHERE lang = $1 AND status = 'active'
       AND (expires_at IS NULL OR expires_at > NOW())
       AND (actor_ref IS NULL OR actor_ref = $2)
       AND (keywords && $3::text[] OR embedding IS NOT NULL)
     ORDER BY hits DESC, updated_at DESC
     LIMIT 180`,
    [lang, actorRef, queryWords]
  );

  const best = rankMimoCachedRows(result.rows, { queryWords, actorRef, embedding });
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
  ttlDays = 30,
  metadata = {},
}) {
  await ensureMimoStore();
  const actorRef = turn?.actorRef || mimoActorRef(userId);
  const conversationId = safeId(turn?.conversationId, "server_conversation");
  const turnId = safeId(turn?.turnId, "server_turn");
  const cleanAnswer = redactMimoText(answer);
  if (!cleanAnswer) return;
  const normalized = normalizeCacheQuestion(question);
  const qHash = sha256(`${lang}:${normalized}`);
  const safeUi = (Array.isArray(ui) ? ui : []).filter((item) =>
    ["open_section", "replies", "mood"].includes(String(item?.type || ""))
  ).slice(0, 8);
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
        Math.max(1, Math.min(365, Number(ttlDays) || 30)),
      ];
      const conflict = scopedActor == null
        ? "(question_hash, lang) WHERE actor_ref IS NULL"
        : "(actor_ref, question_hash, lang) WHERE actor_ref IS NOT NULL";
      await client.query(
        `INSERT INTO mimo_ai.answer_cache
           (actor_ref, lang, question_redacted, normalized_question, question_hash, keywords,
            answer_redacted, ui, provider, model, embedding, embedding_model, expires_at)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8::jsonb,$9,$10,$11::jsonb,$12,NOW() + ($13::int * INTERVAL '1 day'))
         ON CONFLICT ${conflict} DO UPDATE SET
           answer_redacted = EXCLUDED.answer_redacted,
           ui = EXCLUDED.ui,
           provider = EXCLUDED.provider,
           model = EXCLUDED.model,
           embedding = COALESCE(EXCLUDED.embedding, mimo_ai.answer_cache.embedding),
           embedding_model = COALESCE(EXCLUDED.embedding_model, mimo_ai.answer_cache.embedding_model),
           status = 'active',
           expires_at = EXCLUDED.expires_at,
           updated_at = NOW()`,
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

export async function rateMimoCachedAnswer({ userId, question, rating }) {
  await ensureMimoStore();
  const normalized = normalizeCacheQuestion(question);
  if (!normalized) return;
  const actorRef = mimoActorRef(userId);
  const up = rating === "up";
  await mq(
    `UPDATE mimo_ai.answer_cache SET
       feedback_up = feedback_up + $3,
       feedback_down = feedback_down + $4,
       status = CASE
         WHEN feedback_down + $4 >= 3 AND feedback_down + $4 > (feedback_up + $3) * 2 THEN 'review'
         ELSE status
       END,
       updated_at = NOW()
     WHERE id = (
       SELECT id FROM mimo_ai.answer_cache
       WHERE normalized_question = $1 AND (actor_ref IS NULL OR actor_ref = $2)
       ORDER BY (actor_ref IS NOT NULL) DESC, updated_at DESC LIMIT 1
     )`,
    [normalized, actorRef, up ? 1 : 0, up ? 0 : 1]
  );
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
         (SELECT COALESCE(SUM(hits), 0) FROM mimo_ai.answer_cache) AS cache_hits`
    ),
  ]);
  return {
    database: mimoDatabaseStatus(),
    providers: result.rows,
    stats: stats.rows[0] || {},
  };
}

