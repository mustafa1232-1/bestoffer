import assert from "node:assert/strict";
import test from "node:test";

import { purgeMimoUserData, rankMimoCachedRows } from "../modules/mimo/mimo.store.js";

test("keyword recall accepts a close paraphrase without requiring an embedding", () => {
  const out = rankMimoCachedRows(
    [
      {
        id: 1,
        actor_ref: null,
        keywords: ["واجب", "رياضيات", "كسور"],
        answer_redacted: "جواب محفوظ",
      },
    ],
    { queryWords: ["واجب", "كسور"] }
  );
  assert.equal(out?.id, 1);
  assert.equal(out?.match, "keywords");
});

test("keyword recall rejects weak overlap and another user's personalized answer", () => {
  const out = rankMimoCachedRows(
    [
      { id: 1, actor_ref: "actor-other", keywords: ["واجب", "كسور"] },
      { id: 2, actor_ref: null, keywords: ["واجب", "فيزياء", "جامعي"] },
    ],
    { queryWords: ["واجب", "كسور"], actorRef: "actor-current" }
  );
  assert.equal(out, null);
});

test("semantic recall requires the same embedding model and a strong score", () => {
  const rows = [
    { id: 1, actor_ref: null, keywords: [], embedding: [1, 0], embedding_model: "model-a" },
  ];
  assert.equal(
    rankMimoCachedRows(rows, {
      queryWords: ["سؤال", "مختلف"],
      embedding: { vector: [1, 0], model: "model-b" },
    }),
    null
  );
  const out = rankMimoCachedRows(rows, {
    queryWords: ["سؤال", "مختلف"],
    embedding: { vector: [0.99, 0.01], model: "model-a" },
  });
  assert.equal(out?.id, 1);
  assert.equal(out?.match, "semantic");
});

test("account deletion purges user-scoped rows from the dedicated Mimo database", async () => {
  const calls = [];
  let released = false;
  const client = {
    async query(sql, params = []) {
      calls.push({ sql: String(sql), params });
      if (/DELETE FROM mimo_ai\.message/.test(sql)) return { rowCount: 4 };
      if (/DELETE FROM mimo_ai\.conversation/.test(sql)) return { rowCount: 2 };
      if (/DELETE FROM mimo_ai\.answer_cache/.test(sql)) return { rowCount: 3 };
      return { rowCount: 0 };
    },
    release() {
      released = true;
    },
  };
  let ensured = false;
  const out = await purgeMimoUserData(42, {
    ensure: async () => {
      ensured = true;
    },
    pool: { connect: async () => client },
    actorRefFor: (id) => `actor-${id}`,
  });

  assert.equal(ensured, true);
  assert.deepEqual(out, { conversations: 2, messages: 4, cachedAnswers: 3 });
  assert.equal(released, true);
  assert.equal(calls[0].sql, "BEGIN");
  assert.equal(calls.at(-1).sql, "COMMIT");
  assert.equal(calls.filter((call) => call.params[0] === "actor-42").length, 3);
});

test("Mimo purge rolls back and releases its connection after a database error", async () => {
  const calls = [];
  let released = false;
  const client = {
    async query(sql) {
      calls.push(String(sql));
      if (/DELETE FROM mimo_ai\.message/.test(sql)) throw new Error("database unavailable");
      return { rowCount: 0 };
    },
    release() {
      released = true;
    },
  };

  await assert.rejects(
    purgeMimoUserData(7, {
      ensure: async () => {},
      pool: { connect: async () => client },
      actorRefFor: () => "actor-7",
    }),
    /database unavailable/
  );
  assert.deepEqual(calls, ["BEGIN", "DELETE FROM mimo_ai.message WHERE actor_ref = $1", "ROLLBACK"]);
  assert.equal(released, true);
});

test("Mimo purge rejects invalid account ids before touching either database", async () => {
  let touched = false;
  await assert.rejects(
    purgeMimoUserData("not-an-id", {
      ensure: async () => {
        touched = true;
      },
    }),
    /valid user id/
  );
  assert.equal(touched, false);
});
