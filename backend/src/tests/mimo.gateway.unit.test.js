import assert from "node:assert/strict";
import test from "node:test";

import { createMimoGateway, createMimoLlm, mimoProviderConfigsFromEnv } from "../modules/mimo/mimo.llm.js";

function provider(name, baseUrl, key = `${name}-secret`, supportsVision = false) {
  return {
    name,
    supportsSearch: false,
    supportsVision,
    clientConfig: {
      provider: name,
      apiKey: key,
      baseUrl,
      models: [`${name}-model`],
      deepModels: [`${name}-model`],
      utilityModels: [`${name}-model`],
      searchModels: [],
      timeoutMs: 1000,
      maxRetries: 0,
      temperature: 0.2,
    },
  };
}

function jsonResponse(content, status = 200) {
  return {
    ok: status >= 200 && status < 300,
    status,
    headers: { get: () => null },
    body: null,
    async json() {
      return { choices: [{ message: { content } }], usage: { prompt_tokens: 2, completion_tokens: 1 } };
    },
  };
}

function sseBody(chunks, finalError = null) {
  return (async function* () {
    for (const chunk of chunks) {
      yield new TextEncoder().encode(`data: ${JSON.stringify(chunk)}\n\n`);
    }
    if (finalError) throw finalError;
    yield new TextEncoder().encode("data: [DONE]\n\n");
  })();
}

test("gateway fails over in provider order and opens a circuit", async () => {
  let now = 1_000;
  const calls = [];
  let firstHealthy = false;
  const gateway = createMimoGateway(
    [provider("first", "https://first.test"), provider("second", "https://second.test")],
    {
      now: () => now,
      fetchImpl: async (url) => {
        calls.push(url);
        if (url.startsWith("https://first.test") && !firstHealthy) return jsonResponse("", 500);
        return jsonResponse(url.startsWith("https://first.test") ? "first-ok" : "second-ok");
      },
    }
  );

  const initial = await gateway.complete({ messages: [{ role: "user", content: "hello" }] });
  assert.equal(initial.provider, "second");
  assert.deepEqual(calls.map((url) => new URL(url).host), ["first.test", "second.test"]);

  calls.length = 0;
  await gateway.complete({ messages: [{ role: "user", content: "again" }] });
  assert.deepEqual(calls.map((url) => new URL(url).host), ["second.test"], "open circuit skips the failed provider");

  firstHealthy = true;
  now += 6_000;
  calls.length = 0;
  const recovered = await gateway.complete({ messages: [{ role: "user", content: "retry" }] });
  assert.equal(recovered.provider, "first");
  assert.deepEqual(calls.map((url) => new URL(url).host), ["first.test"]);
});

test("gateway never switches model or provider after visible streamed text", async () => {
  const calls = [];
  const streamError = Object.assign(new Error("stream disconnected"), { code: "STREAM_BROKEN" });
  const first = provider("first", "https://first.test");
  first.clientConfig.models = ["first-a", "first-b"];
  const gateway = createMimoGateway([first, provider("second", "https://second.test")], {
    fetchImpl: async (url) => {
      calls.push(url);
      return {
        ok: true,
        status: 200,
        headers: { get: () => null },
        body: sseBody([{ choices: [{ delta: { tool_calls: [{ index: 0, function: { name: "respond", arguments: '{"text":"partial' } }] } }] }], streamError),
      };
    },
  });
  const deltas = [];
  await assert.rejects(
    () => gateway.chat({ messages: [{ role: "user", content: "hi" }], onToolDelta: (_index, name, value) => deltas.push(`${name}:${value}`) }),
    (error) => error === streamError && error.partialStreamed === true
  );
  assert.deepEqual(deltas, ['respond:{"text":"partial']);
  assert.equal(calls.length, 1, "no second model or provider may duplicate a partial answer");
});

test("gateway redacts direct secrets before sending messages to providers", async () => {
  let sent = "";
  const gateway = createMimoGateway([provider("safe", "https://safe.test", "never-return-this-key")], {
    fetchImpl: async (_url, init) => {
      sent = JSON.parse(init.body).messages[0].content;
      return jsonResponse("ok");
    },
  });
  await gateway.complete({
    messages: [{ role: "user", content: "email a@b.com phone 07712345678 OTP: 123456 card 4111 1111 1111 1111" }],
  });
  assert.match(sent, /\[EMAIL\]/);
  assert.match(sent, /\[PHONE\]/);
  assert.match(sent, /\[SECRET\]/);
  assert.match(sent, /\[CARD\]/);
  assert.doesNotMatch(sent, /a@b\.com|07712345678|123456|4111/);
  assert.doesNotMatch(JSON.stringify(gateway.status()), /never-return-this-key/);
});

test("vision requests skip text-only providers and redact multimodal text", async () => {
  const calls = [];
  let sent;
  const gateway = createMimoGateway(
    [
      provider("text", "https://text.test"),
      provider("vision", "https://vision.test", "vision-secret", true),
    ],
    {
      fetchImpl: async (url, init) => {
        calls.push(new URL(url).host);
        sent = JSON.parse(init.body).messages[0].content;
        return jsonResponse("ok");
      },
    }
  );
  assert.equal(gateway.visionEnabled, true);
  await gateway.complete({
    requiresVision: true,
    messages: [{
      role: "user",
      content: [
        { type: "text", text: "OTP: 123456 phone 07712345678" },
        { type: "image_url", image_url: { url: "https://app.test/uploads/a.jpg", detail: "high" } },
        { type: "unknown", payload: "drop me" },
      ],
    }],
  });
  assert.deepEqual(calls, ["vision.test"]);
  assert.match(sent[0].text, /\[SECRET\].*\[PHONE\]/);
  assert.equal(sent[1].image_url.url, "https://app.test/uploads/a.jpg");
  assert.equal(sent[1].image_url.detail, "low");
  assert.equal(sent.length, 2);
});

test("LLM timeout remains active while an SSE response body is stalled", async () => {
  const llm = createMimoLlm(
    {
      provider: "slow",
      apiKey: "secret",
      baseUrl: "https://slow.test",
      models: ["slow-model"],
      timeoutMs: 30,
      maxRetries: 0,
      temperature: 0.2,
    },
    {
      fetchImpl: async (_url, init) => ({
        ok: true,
        status: 200,
        headers: { get: () => null },
        body: (async function* () {
          await new Promise((resolve, reject) => {
            if (init.signal.aborted) return reject(init.signal.reason);
            init.signal.addEventListener("abort", () => reject(init.signal.reason), { once: true });
          });
          yield new Uint8Array();
        })(),
      }),
    }
  );
  const started = Date.now();
  await assert.rejects(() => llm.chat({ messages: [{ role: "user", content: "hello" }] }));
  assert.ok(Date.now() - started < 500, "body timeout should abort promptly");
});

test("LLM recovers whole JSON textual tool calls instead of exposing them", async () => {
  const textual = JSON.stringify([[{ name: "find_stores", parameters: { query: "برگر" } }]]);
  const llm = createMimoLlm(
    {
      provider: "text-tools",
      apiKey: "secret",
      baseUrl: "https://text-tools.test",
      models: ["model"],
      timeoutMs: 1000,
      maxRetries: 0,
      temperature: 0.2,
    },
    {
      fetchImpl: async () => ({
        ok: true,
        status: 200,
        headers: { get: () => null },
        body: sseBody([{ choices: [{ delta: { content: textual } }] }]),
      }),
    }
  );
  const deltas = [];
  const result = await llm.chat({ messages: [{ role: "user", content: "مطعم برگر" }], onDelta: (value) => deltas.push(value) });
  assert.equal(result.content, "");
  assert.deepEqual(deltas, [], "raw tool JSON must never reach the user stream");
  assert.deepEqual(result.toolCalls, [{ id: "text_tool_1", name: "find_stores", arguments: '{"query":"برگر"}' }]);
});

test("LLM removes provider planning preambles from plain answers", async () => {
  const llm = createMimoLlm(
    { provider: "plain", apiKey: "secret", baseUrl: "https://plain.test", models: ["model"], timeoutMs: 1000, maxRetries: 0, temperature: 0.2 },
    { fetchImpl: async () => ({ ok: true, status: 200, headers: { get: () => null }, body: sseBody([{ choices: [{ delta: { content: "We should answer directly.\nبغداد" } }] }]) }) }
  );
  const deltas = [];
  const result = await llm.chat({ messages: [], onDelta: (value) => deltas.push(value) });
  assert.equal(result.content, "بغداد");
  assert.deepEqual(deltas, ["بغداد"]);
});

test("default provider order favors verified fast tool providers", () => {
  const env = {
    GROQ_API_KEY: "g",
    MISTRAL_API_KEY: "m",
    CEREBRAS_API_KEY: "c",
    OPENROUTER_API_KEY: "r",
    GEMINI_API_KEY: "x",
    OPENAI_API_KEY: "o",
  };
  assert.deepEqual(
    mimoProviderConfigsFromEnv(env).map((item) => item.name),
    ["groq", "cerebras", "gemini", "openrouter", "mistral", "openai"]
  );
  assert.deepEqual(mimoProviderConfigsFromEnv({ ...env, MIMO_PROVIDER_ORDER: "gemini,groq" }).slice(0, 2).map((item) => item.name), ["gemini", "groq"]);
});
