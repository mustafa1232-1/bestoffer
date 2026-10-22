import assert from "node:assert/strict";
import test from "node:test";

import { purgeMimoUserData } from "../modules/mimo/mimo.store.js";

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
