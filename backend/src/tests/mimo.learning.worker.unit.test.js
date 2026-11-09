import assert from "node:assert/strict";
import test from "node:test";

import { maintainMimoKnowledge, mimoLearningWorkerStatus } from "../modules/mimo/mimo.learning.worker.js";

test("learning worker exposes operational status without secrets", () => {
  const status = mimoLearningWorkerStatus();
  assert.equal(typeof status.scheduled, "boolean");
  assert.equal(typeof status.running, "boolean");
  assert.equal(Object.hasOwn(status, "apiKey"), false);
  assert.equal(Object.hasOwn(status, "databaseUrl"), false);
});

test("learning maintenance enriches old answers and quarantines unsafe knowledge", async () => {
  const calls = [];
  const client = {
    async query(sql, params = []) {
      calls.push({ sql: String(sql), params });
      if (/pg_try_advisory_lock/.test(sql)) return { rows: [{ locked: true }], rowCount: 1 };
      if (/SELECT id, actor_ref, lang/.test(sql)) return {
        rows: [
          {
            id: 1,
            lang: "ar",
            question_redacted: "شنو عاصمة العراق",
            answer_redacted: "عاصمة العراق بغداد.",
            source_kind: "web_grounded",
            learning_metadata: {
              version: 2,
              evidence: [{ title: "Official", url: "https://example.org/fact" }],
              evidenceCheckedAt: "2026-10-01T10:00:00.000Z",
            },
          },
          { id: 2, lang: "ar", question_redacted: "شنو رمز الدخول", answer_redacted: "رمز الدخول 1234", learning_metadata: {} },
        ],
        rowCount: 2,
      };
      if (/INSERT INTO mimo_ai\.answer_cache/.test(sql)) return { rowCount: 1, rows: [] };
      if (/UPDATE mimo_ai\.answer_cache SET\s+canonical_question/.test(sql)) return { rowCount: 1, rows: [] };
      if (/feedback_down >= 3/.test(sql)) return { rowCount: 0, rows: [] };
      if (/expires_at <= NOW/.test(sql)) return { rowCount: 1, rows: [] };
      if (/DELETE FROM mimo_ai\.provider_call/.test(sql)) return { rowCount: 4, rows: [] };
      if (/DELETE FROM mimo_ai\.knowledge_gap/.test(sql)) return { rowCount: 3, rows: [] };
      return { rows: [], rowCount: 0 };
    },
    release() {},
  };
  const summary = await maintainMimoKnowledge({ limit: 20, pool: { connect: async () => client } });
  assert.equal(summary.inspected, 2);
  assert.equal(summary.enriched, 2);
  assert.equal(summary.review, 2);
  assert.equal(summary.feedbackAdjusted, 0);
  assert.equal(summary.expired, 1);
  assert.equal(summary.providerCallsPruned, 4);
  assert.equal(summary.knowledgeGapsPruned, 3);
  assert.ok(summary.foundationSeeded >= 40);
  const updates = calls.filter((call) => /canonical_question/.test(call.sql) && /^UPDATE/.test(call.sql.trim()));
  assert.equal(updates.length, 2);
  assert.equal(updates[0].params[9], "review");
  assert.equal(
    JSON.parse(updates[0].params[8]).evidenceCheckedAt,
    "2026-10-01T10:00:00.000Z",
  );
  assert.equal(updates[1].params[9], "review");
  assert.ok(calls.some((call) => call.sql === "COMMIT"));
  assert.ok(calls.some((call) => /learning_metadata->>'version'/u.test(call.sql)));
  assert.ok(calls.some((call) => /status = 'open' AND occurrences = 1/.test(call.sql)));
  assert.ok(calls.some((call) => /pg_advisory_unlock/.test(call.sql)));
});

test("learning maintenance skips when another instance holds the lock", async () => {
  const client = {
    async query() { return { rows: [{ locked: false }], rowCount: 1 }; },
    release() {},
  };
  const out = await maintainMimoKnowledge({ pool: { connect: async () => client } });
  assert.equal(out.skipped, "locked");
  assert.equal(out.inspected, 0);
});
