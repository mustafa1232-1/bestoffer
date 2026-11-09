import crypto from "node:crypto";

import { mimoPool } from "../../config/mimo-db.js";
import { MIMO_FOUNDATION_KNOWLEDGE, MIMO_FOUNDATION_REVISION, validateMimoFoundation } from "./mimo.foundation.js";
import { analyzeMimoLearning } from "./mimo.learning.js";
import { keywords, normalizeText } from "./mimo.knowledge.js";

const LOCK_KEY = 719_244_983;
let timer = null;
let running = null;
const workerState = {
  scheduled: false,
  workerSlot: null,
  intervalMs: null,
  batchSize: null,
  startedAt: null,
  lastRunStartedAt: null,
  lastRunFinishedAt: null,
  lastSuccessAt: null,
  lastError: null,
  lastSummary: null,
};

export function mimoLearningWorkerStatus() {
  return {
    ...workerState,
    running: Boolean(running),
    lastSummary: workerState.lastSummary ? { ...workerState.lastSummary } : null,
  };
}

const clamp = (value, min, max, fallback) =>
  Math.max(min, Math.min(max, Number(value) || fallback));

const sha256 = (value) => crypto.createHash("sha256").update(String(value)).digest("hex");

export async function seedMimoFoundation(client, entries = MIMO_FOUNDATION_KNOWLEDGE) {
  validateMimoFoundation(entries);
  let seeded = 0;
  for (const entry of entries) {
    for (const question of entry.questions) {
      const normalized = normalizeText(question).slice(0, 1200);
      const learning = analyzeMimoLearning({
        question,
        answer: entry.answer,
        lang: "ar",
        source: "curated_foundation",
      });
      learning.sourceKind = "curated_foundation";
      learning.rationale = "إجابة ثابتة راجعها فريق مسلكي ضمن منهج ميمو الأساسي";
      learning.confidence = 0.99;
      learning.reusable = true;
      learning.globallyShareable = true;
      const result = await client.query(
        `INSERT INTO mimo_ai.answer_cache
           (actor_ref, lang, question_redacted, normalized_question, question_hash,
            keywords, answer_redacted, ui, confidence, status, canonical_question,
            intent, concepts, answer_parts, rationale, source_kind, learning_metadata)
         VALUES (NULL,'ar',$1,$2,$3,$4,$5,'[]'::jsonb,0.9900,'active',$6,$7,$8,$9::jsonb,$10,'curated_foundation',$11::jsonb)
         ON CONFLICT (question_hash, lang) WHERE actor_ref IS NULL DO UPDATE SET
           answer_redacted = EXCLUDED.answer_redacted,
           keywords = EXCLUDED.keywords,
           confidence = EXCLUDED.confidence,
           status = 'active',
           canonical_question = EXCLUDED.canonical_question,
           intent = EXCLUDED.intent,
           concepts = EXCLUDED.concepts,
           answer_parts = EXCLUDED.answer_parts,
           rationale = EXCLUDED.rationale,
           source_kind = EXCLUDED.source_kind,
           learning_metadata = EXCLUDED.learning_metadata,
           expires_at = NULL,
           updated_at = NOW()
         WHERE mimo_ai.answer_cache.source_kind IS DISTINCT FROM 'curated_foundation'
            OR mimo_ai.answer_cache.answer_redacted IS DISTINCT FROM EXCLUDED.answer_redacted
            OR mimo_ai.answer_cache.learning_metadata->>'foundationRevision'
               IS DISTINCT FROM EXCLUDED.learning_metadata->>'foundationRevision'`,
        [question, normalized, sha256(`ar:${normalized}`), keywords(normalized), entry.answer,
          learning.canonicalQuestion, learning.intent, learning.concepts,
          JSON.stringify(learning.answerParts), learning.rationale, JSON.stringify({
            ...learning,
            topic: entry.topic,
            foundationRevision: MIMO_FOUNDATION_REVISION,
          })]
      );
      seeded += Number(result.rowCount || 0);
    }
  }
  return seeded;
}

export async function maintainMimoKnowledge({ limit = 250, pool = mimoPool } = {}) {
  const client = await pool.connect();
  let locked = false;
  const summary = {
    foundationSeeded: 0,
    inspected: 0,
    enriched: 0,
    review: 0,
    feedbackAdjusted: 0,
    expired: 0,
    providerCallsPruned: 0,
    knowledgeGapsPruned: 0,
  };
  try {
    const lock = await client.query("SELECT pg_try_advisory_lock($1) AS locked", [LOCK_KEY]);
    locked = lock.rows[0]?.locked === true;
    if (!locked) return { ...summary, skipped: "locked" };

    const rows = await client.query(
      `SELECT id, actor_ref, lang, question_redacted, answer_redacted, source_kind, provider,
              model, learning_metadata, feedback_up, feedback_down, hits
       FROM mimo_ai.answer_cache
       WHERE status = 'active'
         AND (canonical_question IS NULL
              OR learning_metadata = '{}'::jsonb
              OR COALESCE(learning_metadata->>'version', '0') <> '4')
       ORDER BY hits DESC, updated_at DESC
       LIMIT $1`,
      [clamp(limit, 1, 2000, 250)]
    );
    summary.inspected = rows.rowCount || rows.rows.length;

    await client.query("BEGIN");
    summary.foundationSeeded = await seedMimoFoundation(client);
    for (const row of rows.rows) {
      const learning = analyzeMimoLearning({
        question: row.question_redacted,
        answer: row.answer_redacted,
        lang: row.lang,
        source: row.source_kind || (row.provider ? "live" : "cache"),
        tools: Array.isArray(row.learning_metadata?.toolsUsed)
          ? row.learning_metadata.toolsUsed
          : Array.isArray(row.learning_metadata?.tools)
            ? row.learning_metadata.tools
            : [],
        sources: Array.isArray(row.learning_metadata?.evidence)
          ? row.learning_metadata.evidence
          : [],
      });
      if (learning.evidence.length && row.learning_metadata?.evidenceCheckedAt) {
        learning.evidenceCheckedAt = row.learning_metadata.evidenceCheckedAt;
      }
      const violatesGlobalTrust = row.actor_ref == null && learning.globallyShareable !== true;
      const status = learning.reusable && !violatesGlobalTrust ? "active" : "review";
      const result = await client.query(
        `UPDATE mimo_ai.answer_cache SET
           canonical_question = $2,
           intent = $3,
           concepts = $4,
           answer_parts = $5::jsonb,
           rationale = $6,
           source_kind = $7,
           confidence = $8,
           learning_metadata = $9::jsonb,
           status = $10,
           updated_at = NOW()
         WHERE id = $1`,
        [row.id, learning.canonicalQuestion, learning.intent, learning.concepts,
          JSON.stringify(learning.answerParts), learning.rationale, learning.sourceKind,
          learning.confidence, JSON.stringify(learning), status]
      );
      if (result.rowCount) summary.enriched += 1;
      if (status === "review") summary.review += 1;
    }

    const quality = await client.query(
      `UPDATE mimo_ai.answer_cache SET
         confidence = LEAST(0.9900, GREATEST(0.4000,
           confidence + LEAST(hits, 100) * 0.0003
           + feedback_up * 0.006 - feedback_down * 0.035)),
         status = CASE
           WHEN feedback_down >= 3 AND feedback_down > feedback_up * 2 THEN 'review'
           ELSE status
         END,
         updated_at = CASE
           WHEN feedback_up > 0 OR feedback_down > 0 THEN NOW()
           ELSE updated_at
         END
       WHERE status = 'active' AND (feedback_up > 0 OR feedback_down > 0)`
    );
    summary.feedbackAdjusted = Number(quality.rowCount || 0);

    const expired = await client.query(
      `UPDATE mimo_ai.answer_cache
       SET status = 'review', updated_at = NOW()
       WHERE status = 'active' AND expires_at IS NOT NULL AND expires_at <= NOW()`
    );
    summary.expired = Number(expired.rowCount || 0);

    const pruned = await client.query(
      `DELETE FROM mimo_ai.provider_call WHERE created_at < NOW() - INTERVAL '90 days'`
    );
    summary.providerCallsPruned = Number(pruned.rowCount || 0);

    // Resolved answers already live in answer_cache. Keep unresolved and
    // recurring questions, while removing only old low-value review records.
    const gapsPruned = await client.query(
      `DELETE FROM mimo_ai.knowledge_gap
       WHERE (status = 'resolved' AND updated_at < NOW() - INTERVAL '180 days')
          OR (status = 'ignored' AND updated_at < NOW() - INTERVAL '90 days')
          OR (status = 'open' AND occurrences = 1
              AND last_seen_at < NOW() - INTERVAL '180 days')`
    );
    summary.knowledgeGapsPruned = Number(gapsPruned.rowCount || 0);
    await client.query("COMMIT");
    return summary;
  } catch (error) {
    try { await client.query("ROLLBACK"); } catch { /* preserve original error */ }
    throw error;
  } finally {
    if (locked) {
      try { await client.query("SELECT pg_advisory_unlock($1)", [LOCK_KEY]); } catch { /* connection close releases it */ }
    }
    client.release();
  }
}

export function startMimoLearningWorker() {
  if (timer) return true;
  // Only one application process schedules the job; the DB advisory lock is a
  // second line of defence during rolling deploys.
  const slot = Number(process.env.APP_WORKER_SLOT || 1);
  workerState.workerSlot = slot;
  if (Number.isFinite(slot) && slot > 1) {
    workerState.scheduled = false;
    workerState.lastError = "disabled_on_non_primary_worker";
    return false;
  }
  const intervalMs = clamp(process.env.MIMO_LEARNING_INTERVAL_MS, 5 * 60_000, 24 * 60 * 60_000, 6 * 60 * 60_000);
  const limit = clamp(process.env.MIMO_LEARNING_BATCH_SIZE, 10, 2000, 250);
  workerState.scheduled = true;
  workerState.intervalMs = intervalMs;
  workerState.batchSize = limit;
  workerState.startedAt ||= new Date().toISOString();
  workerState.lastError = null;
  const run = () => {
    if (running) return;
    workerState.lastRunStartedAt = new Date().toISOString();
    running = maintainMimoKnowledge({ limit })
      .then((summary) => {
        workerState.lastSuccessAt = new Date().toISOString();
        workerState.lastError = null;
        workerState.lastSummary = summary;
        console.log(`[mimo-learning] ${JSON.stringify(summary)}`);
      })
      .catch((error) => {
        workerState.lastError = String(error?.message || error).slice(0, 300);
        console.error("[mimo-learning] maintenance failed", error?.message || error);
      })
      .finally(() => {
        workerState.lastRunFinishedAt = new Date().toISOString();
        running = null;
      });
  };
  timer = setInterval(run, intervalMs);
  timer.unref?.();
  run();
  return true;
}

export async function stopMimoLearningWorker() {
  if (timer) clearInterval(timer);
  timer = null;
  workerState.scheduled = false;
  await running;
  running = null;
}
