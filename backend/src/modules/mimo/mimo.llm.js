/**
 * Client for OpenAI-compatible Chat Completions used by Mimo:
 *   - chat():     streaming answer with tool calling (the main brain)
 *   - complete(): one-shot calls for helpers — deep reasoning, web search,
 *                 fact verification, conversation summaries.
 * Handles both classic models (gpt-4.1) and reasoning families (gpt-5.x, o3)
 * which take different parameters, and falls back to the next model.
 */

const DEFAULT_BASE_URL = "https://api.openai.com/v1";

function clampInt(value, min, max, fallback) {
  const n = Number.parseInt(String(value ?? ""), 10);
  if (!Number.isFinite(n)) return fallback;
  return Math.max(min, Math.min(max, n));
}

const list = (...v) => [...new Set(v.map((x) => String(x || "").trim()).filter(Boolean))];

export function mimoLlmConfigFromEnv(env = process.env) {
  return {
    provider: "openai",
    apiKey: String(env.MIMO_API_KEY || env.OPENAI_API_KEY || "").trim(),
    baseUrl: String(env.MIMO_BASE_URL || env.OPENAI_BASE_URL || DEFAULT_BASE_URL)
      .trim()
      .replace(/\/+$/, ""),
    // Main conversational brain (tool calling + streaming).
    models: list(env.MIMO_MODEL || "gpt-4.1", env.MIMO_FALLBACK_MODEL || env.OPENAI_MODEL || "gpt-4.1-mini"),
    // Hard logic / math / multi-step reasoning.
    deepModels: list(env.MIMO_DEEP_MODEL || "gpt-5.5", "o3", "gpt-4.1"),
    // Live web search via the Responses API web_search tool (high rate
    // limits); the dedicated search model is only a last resort (45k TPM).
    searchModels: list(env.MIMO_SEARCH_MODEL || "gpt-5.4-mini", "gpt-4.1", "gpt-5-search-api"),
    // Cheap helpers: summaries, fact judging.
    utilityModels: list(env.MIMO_UTILITY_MODEL || "gpt-5.4-mini", "gpt-4.1-mini"),
    reasoningEffort: String(env.MIMO_REASONING_EFFORT || "low"),
    timeoutMs: clampInt(env.MIMO_TIMEOUT_MS, 5000, 120000, 60000),
    temperature: Number.isFinite(Number(env.MIMO_TEMPERATURE)) ? Number(env.MIMO_TEMPERATURE) : 0.45,
  };
}

/** gpt-5.x / o-series: no temperature, max_completion_tokens, reasoning_effort. */
export function isReasoningFamily(model) {
  return /^(gpt-5|o\d)/i.test(String(model || ""));
}

function isSearchModel(model) {
  return /search/i.test(String(model || ""));
}

export function buildRequestBody(model, { messages, tools, toolChoice, maxTokens, temperature, reasoningEffort, stream, responseFormat }) {
  const body = {
    model,
    messages,
    ...(stream ? { stream: true, stream_options: { include_usage: true } } : {}),
  };
  if (isSearchModel(model)) {
    body.web_search_options = { search_context_size: "medium" };
    body.max_completion_tokens = maxTokens;
    return body; // search models reject temperature/tools
  }
  if (isReasoningFamily(model)) {
    body.max_completion_tokens = maxTokens;
    if (!/chat/i.test(model) && reasoningEffort) body.reasoning_effort = reasoningEffort;
  } else {
    body.max_tokens = maxTokens;
    if (temperature != null) body.temperature = temperature;
  }
  if (tools?.length) {
    body.tools = tools;
    body.tool_choice = toolChoice || "auto";
    body.parallel_tool_calls = true;
  }
  if (responseFormat) body.response_format = responseFormat;
  return body;
}

/** 429 because the account ran out of credit (not a temporary rate limit). */
async function isOutOfCredit(res) {
  try {
    const j = await res.clone().json();
    return ["insufficient_quota", "credit_balance_exhausted", "billing_hard_limit_reached"].includes(j?.error?.code);
  } catch {
    return false;
  }
}

/** Parses an OpenAI SSE body into JSON chunks. */
async function* readSseJson(body) {
  const decoder = new TextDecoder();
  let buffer = "";
  for await (const chunk of body) {
    buffer += typeof chunk === "string" ? chunk : decoder.decode(chunk, { stream: true });
    let idx;
    while ((idx = buffer.indexOf("\n")) >= 0) {
      const line = buffer.slice(0, idx).trim();
      buffer = buffer.slice(idx + 1);
      if (!line.startsWith("data:")) continue;
      const data = line.slice(5).trim();
      if (!data || data === "[DONE]") continue;
      try {
        yield JSON.parse(data);
      } catch {
        // Ignore keep-alives / partial garbage.
      }
    }
  }
}

/** Token counts from chat (prompt/completion) or responses (input/output). */
export function normalizeUsage(u) {
  if (!u) return { inputTokens: 0, outputTokens: 0 };
  return {
    inputTokens: Number(u.prompt_tokens ?? u.input_tokens ?? 0) || 0,
    outputTokens: Number(u.completion_tokens ?? u.output_tokens ?? 0) || 0,
  };
}

function shouldStopModelFallback(error, signal) {
  const code = String(error?.code || error?.message || "");
  return Boolean(signal?.aborted) || code === "MIMO_LLM_NO_CREDIT" || /^MIMO_LLM_HTTP_(401|403|429)$/.test(code);
}

function textualToolCalls(content) {
  const raw = String(content || "").trim().replace(/^```(?:json)?\s*/i, "").replace(/\s*```$/, "");
  if (!raw || !/^[\[{]/.test(raw)) return [];
  try {
    const parsed = JSON.parse(raw);
    const flattened = [];
    const visit = (value) => {
      if (Array.isArray(value)) return value.forEach(visit);
      if (!value || typeof value !== "object") return;
      const name = String(value.name || value.function?.name || "").trim();
      const args = value.parameters ?? value.arguments ?? value.function?.arguments;
      if (!/^[a-z][a-z0-9_]{1,63}$/i.test(name) || args == null) return;
      flattened.push({
        id: `text_tool_${flattened.length + 1}`,
        name,
        arguments: typeof args === "string" ? args : JSON.stringify(args),
      });
    };
    visit(parsed);
    return flattened;
  } catch {
    return [];
  }
}

function stripModelMetaPreamble(content) {
  return String(content || "")
    .replace(/^(?:(?:we\s+(?:need|should|must|will|can|answer|respond)\b|i\s+(?:need|should|must|will)\b)[^\n]*\n)+/giu, "")
    .replace(/^<(?:analysis|thinking)>[\s\S]*?<\/(?:analysis|thinking)>\s*/iu, "")
    .trim();
}

/**
 * Wraps an llm so every call made during one Mimo reply is metered (for the
 * admin dashboard's usage & estimated-cost view).
 */
export function meterLlm(llm) {
  const calls = [];
  const record = (u) => calls.push(u);
  return {
    calls,
    llm: {
      ...llm,
      chat: (args) => llm.chat({ ...args, onUsage: record }),
      complete: (args) => llm.complete({ ...args, onUsage: record }),
    },
  };
}

export function createMimoLlm(config = mimoLlmConfigFromEnv(), { fetchImpl = fetch } = {}) {
  const enabled = Boolean(config.apiKey) && config.models.length > 0;
  const provider = String(config.provider || "openai").trim() || "openai";

  async function post(body, opts = {}) {
    // Retry the SAME model on rate limits / transient errors before falling back.
    const maxRetries = clampInt(config.maxRetries, 0, 3, 2);
    for (let attempt = 0; ; attempt += 1) {
      const res = await postOnce(body, opts);
      if (res.status === 429 && (await isOutOfCredit(res))) {
        // No balance left: retrying or switching models can't help.
        const err = new Error("MIMO_LLM_NO_CREDIT");
        err.code = "MIMO_LLM_NO_CREDIT";
        throw err;
      }
      const transient = res.status === 429 || res.status >= 500;
      if (!transient || attempt >= maxRetries || opts.signal?.aborted) return res;
      const retryAfter = Number(res.headers?.get?.("retry-after"));
      const waitMs = Number.isFinite(retryAfter) && retryAfter > 0 ? Math.min(retryAfter * 1000, 8000) : 800 * (attempt + 1) ** 2;
      try {
        await res.body?.cancel?.();
      } catch {
        // ignore
      }
      await new Promise((r) => setTimeout(r, waitMs));
    }
  }

  async function postOnce(body, { signal, timeoutMs = config.timeoutMs, path = "/chat/completions" } = {}) {
    // Keep the deadline signal alive for the entire response-body read. A
    // timer cleared as soon as fetch() returns only protects response headers,
    // leaving a stalled SSE/JSON body able to hang indefinitely.
    const deadline = AbortSignal.timeout(Math.max(1, Number(timeoutMs) || config.timeoutMs || 60_000));
    const requestSignal = signal ? AbortSignal.any([signal, deadline]) : deadline;
    return fetchImpl(`${config.baseUrl}${path}`, {
      method: "POST",
      headers: {
        Authorization: `Bearer ${config.apiKey}`,
        "Content-Type": "application/json",
        ...(config.headers || {}),
      },
      body: JSON.stringify(body),
      signal: requestSignal,
    });
  }

  function assertEnabled() {
    if (!enabled) {
      const err = new Error("MIMO_LLM_DISABLED");
      err.code = "MIMO_LLM_DISABLED";
      throw err;
    }
  }

  /**
   * Streaming main brain.
   * @returns {Promise<{content: string, toolCalls: Array<{id,name,arguments}>, model: string}>}
   */
  async function chat({ messages, tools, onDelta, onToolDelta, signal, maxTokens = 1400, toolChoice = "auto", onUsage }) {
    assertEnabled();
    let lastError = null;
    for (const model of config.models) {
      let visibleStreamed = false;
      try {
        const response = await post(
          buildRequestBody(model, {
            messages,
            tools,
            toolChoice,
            maxTokens: isReasoningFamily(model) ? maxTokens + 2000 : maxTokens,
            temperature: config.temperature,
            reasoningEffort: config.reasoningEffort,
            stream: true,
          }),
          { signal }
        );
        if (!response.ok || !response.body) {
          lastError = new Error(`MIMO_LLM_HTTP_${response.status}`);
          lastError.code = `MIMO_LLM_HTTP_${response.status}`;
          if ([401, 403, 429].includes(response.status)) throw lastError;
          continue;
        }
        let content = "";
        let usage = null;
        const calls = new Map();
        for await (const json of readSseJson(response.body)) {
          if (json?.usage) usage = json.usage;
          const delta = json?.choices?.[0]?.delta;
          if (!delta) continue;
          if (typeof delta.content === "string" && delta.content) {
            content += delta.content;
          }
          for (const tc of delta.tool_calls || []) {
            const key = tc.index ?? 0;
            const prev = calls.get(key) || { id: "", name: "", arguments: "" };
            if (tc.id) prev.id = tc.id;
            if (tc.function?.name) prev.name += tc.function.name;
            if (tc.function?.arguments) prev.arguments += tc.function.arguments;
            calls.set(key, prev);
            if (tc.function?.arguments) {
              // Only `respond` tool arguments are streamed to the user. Other
              // tool arguments remain internal and may safely retry.
              if (prev.name === "respond") visibleStreamed = true;
              onToolDelta?.(key, prev.name, tc.function.arguments);
            }
          }
        }
        let toolCalls = [...calls.values()].filter((c) => c.name);
        if (!toolCalls.length) {
          const recovered = textualToolCalls(content);
          if (recovered.length) {
            toolCalls = recovered;
            content = "";
          } else {
            content = stripModelMetaPreamble(content);
            if (content) {
              visibleStreamed = true;
              onDelta?.(content);
            }
          }
        } else {
          // Some compatible providers place internal planning beside native
          // tool calls. The tool result/`respond` call is the only user-facing
          // output for that step.
          content = "";
        }
        const result = { content, toolCalls, model, provider, usage: normalizeUsage(usage) };
        onUsage?.({ provider, model, ...result.usage, kind: "chat" });
        return result;
      } catch (error) {
        if (visibleStreamed) {
          error.partialStreamed = true;
          throw error;
        }
        if (shouldStopModelFallback(error, signal)) throw error;
        lastError = error;
      }
    }
    throw lastError || new Error("MIMO_LLM_FAILED");
  }

  /** Web search through the Responses API `web_search` tool. */
  async function searchWithResponses(model, { messages, maxTokens, signal, timeoutMs, onUsage }) {
    const instructions = messages.filter((m) => m.role === "system").map((m) => m.content).join("\n\n");
    const input = messages
      .filter((m) => m.role !== "system")
      .map((m) => m.content)
      .join("\n\n");
    const body = {
      model,
      tools: [{ type: "web_search" }],
      instructions: instructions || undefined,
      input,
      max_output_tokens: isReasoningFamily(model) ? maxTokens + 3000 : maxTokens,
      ...(isReasoningFamily(model) ? { reasoning: { effort: "low" } } : { temperature: 0.2 }),
    };
    const response = await post(body, { signal, timeoutMs, path: "/responses" });
    if (!response.ok) {
      const error = new Error(`MIMO_LLM_HTTP_${response.status}`);
      error.code = error.message;
      throw error;
    }
    const data = await response.json();
    let text = "";
    const sources = [];
    for (const item of data?.output || []) {
      if (item.type !== "message") continue;
      for (const c of item.content || []) {
        if (typeof c.text === "string") text += c.text;
        for (const a of c.annotations || []) {
          if (a?.type === "url_citation" && a.url && !sources.some((s) => s.url === a.url)) {
            sources.push({ title: String(a.title || "").slice(0, 120), url: a.url });
          }
        }
      }
    }
    text = text.trim();
    if (!text) throw new Error("MIMO_LLM_EMPTY");
    const usage = normalizeUsage(data?.usage);
    onUsage?.({ provider, model, ...usage, kind: "search", webSearch: true });
    return { content: text, sources: sources.slice(0, 6), model, provider, usage };
  }

  /**
   * One-shot helper call. `kind` picks the model family:
   *   "deep" (reasoning), "search" (web), "utility" (cheap helpers).
   * @returns {Promise<{content: string, sources: Array<{title,url}>, model: string}>}
   */
  async function complete({ kind = "utility", messages, maxTokens = 900, reasoningEffort, json = false, signal, timeoutMs, onUsage }) {
    assertEnabled();
    const models =
      kind === "deep" ? config.deepModels : kind === "search" ? config.searchModels : config.utilityModels;
    let lastError = null;
    for (const model of models) {
      if (kind === "search" && !isSearchModel(model)) {
        try {
          return await searchWithResponses(model, {
            messages,
            maxTokens,
            signal,
            timeoutMs: timeoutMs || config.timeoutMs,
            onUsage,
          });
        } catch (error) {
          if (shouldStopModelFallback(error, signal)) throw error;
          lastError = error;
          continue;
        }
      }
      try {
        const response = await post(
          buildRequestBody(model, {
            messages,
            maxTokens: isReasoningFamily(model) && !isSearchModel(model) ? maxTokens + 4000 : maxTokens,
            temperature: 0.2,
            reasoningEffort: reasoningEffort || (kind === "deep" ? "high" : "none"),
            responseFormat: json && !isSearchModel(model) ? { type: "json_object" } : undefined,
          }),
          { signal, timeoutMs: timeoutMs || (kind === "deep" ? 90000 : config.timeoutMs) }
        );
        if (!response.ok) {
          lastError = new Error(`MIMO_LLM_HTTP_${response.status}`);
          lastError.code = `MIMO_LLM_HTTP_${response.status}`;
          if ([401, 403, 429].includes(response.status)) throw lastError;
          continue;
        }
        const data = await response.json();
        const msg = data?.choices?.[0]?.message || {};
        const content = String(msg.content || "").trim();
        if (!content) {
          lastError = new Error("MIMO_LLM_EMPTY");
          continue;
        }
        const sources = [];
        for (const a of msg.annotations || []) {
          const c = a?.url_citation;
          if (c?.url && !sources.some((s) => s.url === c.url)) {
            sources.push({ title: String(c.title || "").slice(0, 120), url: c.url });
          }
        }
        const usage = normalizeUsage(data?.usage);
        onUsage?.({ provider, model, ...usage, kind, webSearch: kind === "search" });
        return { content, sources: sources.slice(0, 6), model, provider, usage };
      } catch (error) {
        if (shouldStopModelFallback(error, signal)) throw error;
        lastError = error;
      }
    }
    throw lastError || new Error("MIMO_LLM_FAILED");
  }

  return { enabled, chat, complete, models: config.models, provider, config };
}

const DEFAULT_PROVIDER_MODELS = Object.freeze({
  groq: ["openai/gpt-oss-120b", "qwen/qwen3.8-27b"],
  mistral: ["mistral-small-latest", "ministral-8b-latest"],
  cerebras: ["gpt-oss-120b", "qwen-3.8-27b"],
  cloudflare: ["@cf/meta/llama-3.1-8b-instruct-fast", "@cf/meta/llama-3.1-8b-instruct"],
  openrouter: ["openrouter/free"],
  nvidia: ["meta/llama-3.1-70b-instruct"],
  huggingface: ["openai/gpt-oss-120b"],
  gemini: ["gemini-3.8-flash"],
  anthropic: ["claude-haiku-4-5-20251001"],
  openai: ["gpt-4.1-mini", "gpt-4.1"],
});

function csvModels(env, name, fallback) {
  const raw = String(env[name] || "").trim();
  return raw ? list(...raw.split(",")) : list(...fallback);
}

function providerConfig({
  env,
  name,
  keyName,
  baseUrl,
  modelEnv,
  fallbackModels,
  priority,
  headers,
  supportsSearch = false,
  supportsVision = false,
}) {
  const apiKey = String(env[keyName] || "").trim();
  if (!apiKey) return null;
  const models = csvModels(env, modelEnv, fallbackModels);
  return {
    name,
    priority,
    supportsSearch,
    supportsVision,
    clientConfig: {
      provider: name,
      apiKey,
      baseUrl: String(baseUrl || "").replace(/\/+$/, ""),
      models,
      deepModels: models,
      utilityModels: models,
      searchModels: supportsSearch ? models : [],
      timeoutMs: clampInt(env.MIMO_PROVIDER_TIMEOUT_MS || env.MIMO_TIMEOUT_MS, 5000, 120000, 22000),
      maxRetries: clampInt(env.MIMO_PROVIDER_RETRIES, 0, 3, 0),
      temperature: Number.isFinite(Number(env.MIMO_TEMPERATURE)) ? Number(env.MIMO_TEMPERATURE) : 0.45,
      reasoningEffort: String(env.MIMO_REASONING_EFFORT || "low"),
      headers,
    },
  };
}

/**
 * Every provider is optional. Adding only its API key enables it. Model lists
 * may be overridden with comma-separated MIMO_<PROVIDER>_MODELS values.
 */
export function mimoProviderConfigsFromEnv(env = process.env) {
  const cloudflareAccount = String(env.CLOUDFLARE_ACCOUNT_ID || "").trim();
  const appUrl = String(env.PUBLIC_APP_URL || env.WEB_APP_URL || "https://maslaki-app.web.app").trim();
  const providers = [
    providerConfig({
      env,
      name: "custom",
      keyName: "MIMO_API_KEY",
      baseUrl: env.MIMO_BASE_URL || DEFAULT_BASE_URL,
      modelEnv: "MIMO_MODELS",
      fallbackModels: list(env.MIMO_MODEL || "gpt-4.1", env.MIMO_FALLBACK_MODEL || "gpt-4.1-mini"),
      priority: 0,
      supportsSearch: /api\.openai\.com/i.test(String(env.MIMO_BASE_URL || DEFAULT_BASE_URL)),
      supportsVision: /api\.openai\.com/i.test(String(env.MIMO_BASE_URL || DEFAULT_BASE_URL)),
    }),
    providerConfig({ env, name: "groq", keyName: "GROQ_API_KEY", baseUrl: "https://api.groq.com/openai/v1", modelEnv: "MIMO_GROQ_MODELS", fallbackModels: DEFAULT_PROVIDER_MODELS.groq, priority: 10 }),
    providerConfig({ env, name: "mistral", keyName: "MISTRAL_API_KEY", baseUrl: "https://api.mistral.ai/v1", modelEnv: "MIMO_MISTRAL_MODELS", fallbackModels: DEFAULT_PROVIDER_MODELS.mistral, priority: 50 }),
    providerConfig({ env, name: "cerebras", keyName: "CEREBRAS_API_KEY", baseUrl: "https://api.cerebras.ai/v1", modelEnv: "MIMO_CEREBRAS_MODELS", fallbackModels: DEFAULT_PROVIDER_MODELS.cerebras, priority: 20 }),
    cloudflareAccount
      ? providerConfig({ env, name: "cloudflare", keyName: "CLOUDFLARE_API_TOKEN", baseUrl: `https://api.cloudflare.com/client/v4/accounts/${cloudflareAccount}/ai/v1`, modelEnv: "MIMO_CLOUDFLARE_MODELS", fallbackModels: DEFAULT_PROVIDER_MODELS.cloudflare, priority: 40 })
      : null,
    providerConfig({
      env,
      name: "openrouter",
      keyName: "OPENROUTER_API_KEY",
      baseUrl: "https://openrouter.ai/api/v1",
      modelEnv: "MIMO_OPENROUTER_MODELS",
      fallbackModels: DEFAULT_PROVIDER_MODELS.openrouter,
      priority: 40,
      headers: { "HTTP-Referer": appUrl, "X-Title": "Maslaki Mimo" },
    }),
    providerConfig({ env, name: "nvidia", keyName: "NVIDIA_API_KEY", baseUrl: "https://integrate.api.nvidia.com/v1", modelEnv: "MIMO_NVIDIA_MODELS", fallbackModels: DEFAULT_PROVIDER_MODELS.nvidia, priority: 60 }),
    providerConfig({ env, name: "huggingface", keyName: "HUGGINGFACE_API_KEY", baseUrl: "https://router.huggingface.co/v1", modelEnv: "MIMO_HUGGINGFACE_MODELS", fallbackModels: DEFAULT_PROVIDER_MODELS.huggingface, priority: 65 }),
    providerConfig({ env, name: "gemini", keyName: "GEMINI_API_KEY", baseUrl: "https://generativelanguage.googleapis.com/v1beta/openai", modelEnv: "MIMO_GEMINI_MODELS", fallbackModels: DEFAULT_PROVIDER_MODELS.gemini, priority: 30, supportsVision: true }),
    providerConfig({
      env,
      name: "anthropic",
      keyName: "ANTHROPIC_API_KEY",
      baseUrl: "https://api.anthropic.com/v1",
      modelEnv: "MIMO_ANTHROPIC_MODELS",
      fallbackModels: DEFAULT_PROVIDER_MODELS.anthropic,
      priority: 80,
      headers: { "anthropic-version": "2023-06-01", "x-api-key": String(env.ANTHROPIC_API_KEY || "").trim() },
    }),
    providerConfig({ env, name: "openai", keyName: "OPENAI_API_KEY", baseUrl: env.OPENAI_BASE_URL || DEFAULT_BASE_URL, modelEnv: "MIMO_OPENAI_MODELS", fallbackModels: DEFAULT_PROVIDER_MODELS.openai, priority: 90, supportsSearch: true, supportsVision: true }),
  ].filter(Boolean);

  const wanted = String(env.MIMO_PROVIDER_ORDER || "")
    .split(",")
    .map((x) => x.trim().toLowerCase())
    .filter(Boolean);
  const rank = new Map(wanted.map((name, index) => [name, index]));
  providers.sort((a, b) => {
    const ar = rank.has(a.name) ? rank.get(a.name) : wanted.length + a.priority;
    const br = rank.has(b.name) ? rank.get(b.name) : wanted.length + b.priority;
    return ar - br;
  });

  // MIMO_API_KEY commonly aliases OPENAI_API_KEY. Do not spend the same key
  // twice through an identical endpoint after one failed request.
  const seen = new Set();
  return providers.filter((p) => {
    const identity = `${p.clientConfig.baseUrl}|${p.clientConfig.apiKey}`;
    if (seen.has(identity)) return false;
    seen.add(identity);
    return true;
  });
}

function providerCooldown(error, failures) {
  const code = String(error?.code || error?.message || "");
  if (/NO_CREDIT|401|403/.test(code)) return 60 * 60_000;
  if (/429|RATE|QUOTA/.test(code)) return Math.min(15 * 60_000, 30_000 * Math.max(1, failures));
  return Math.min(5 * 60_000, 5_000 * 2 ** Math.min(6, Math.max(0, failures - 1)));
}

function redactProviderText(value) {
  return String(value ?? "")
    .replace(/[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}/gi, "[EMAIL]")
    .replace(/(?:\+?964|0)?7\d{9}\b/g, "[PHONE]")
    .replace(/\b(?:otp|pin|password|passcode|رمز\s*(?:الدخول|التحقق|السري)?|كلمة\s*(?:السر|المرور))\s*[:=\-]?\s*\S+/giu, "[SECRET]")
    .replace(/\beyJ[A-Za-z0-9_-]{12,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\b/g, "[TOKEN]")
    .replace(/(?:\d[ -]?){13,19}/g, (match) => {
      const digits = match.replace(/\D/g, "");
      return digits.length >= 13 && digits.length <= 19 ? "[CARD]" : match;
    });
}

function redactProviderMessages(messages) {
  if (!Array.isArray(messages)) return messages;
  return messages.map((message) => {
    if (!message || typeof message !== "object") return message;
    if (typeof message.content === "string") {
      return { ...message, content: redactProviderText(message.content) };
    }
    if (Array.isArray(message.content)) {
      return {
        ...message,
        content: message.content
          .map((part) => {
            if (!part || typeof part !== "object") return null;
            if (part.type === "text") return { ...part, text: redactProviderText(part.text) };
            if (part.type === "image_url" && /^https?:\/\/[^\s]+$/i.test(String(part.image_url?.url || ""))) {
              return {
                type: "image_url",
                image_url: { url: String(part.image_url.url).slice(0, 1200), detail: "low" },
              };
            }
            return null;
          })
          .filter(Boolean),
      };
    }
    return message;
  });
}

/**
 * Availability-aware facade over all configured providers. It uses one
 * provider at a time, opens a circuit after failure, and immediately moves to
 * the next provider. No API key is ever returned by status().
 */
export function createMimoGateway(
  providerConfigs = mimoProviderConfigsFromEnv(),
  { fetchImpl = fetch, onProviderEvent = null, now = () => Date.now() } = {}
) {
  const entries = providerConfigs.map((definition) => ({
    definition,
    client: createMimoLlm(definition.clientConfig, { fetchImpl }),
    failures: 0,
    openUntil: 0,
    lastError: null,
    lastLatencyMs: null,
    lastSuccessAt: null,
  }));

  const notify = (event) => {
    try {
      const out = onProviderEvent?.(event);
      out?.catch?.(() => {});
    } catch {
      // Observability must never break a reply.
    }
  };

  async function call(method, args = {}) {
    let lastError = null;
    const candidates = entries.filter((entry) => {
      if (!entry.client.enabled || entry.openUntil > now()) return false;
      if (method === "complete" && args.kind === "search" && !entry.definition.supportsSearch) return false;
      if (args.requiresVision && !entry.definition.supportsVision) return false;
      return true;
    });
    if (!candidates.length) {
      const error = new Error(entries.length ? "MIMO_ALL_PROVIDERS_COOLDOWN" : "MIMO_LLM_DISABLED");
      error.code = error.message;
      throw error;
    }

    for (const entry of candidates) {
      const started = now();
      let streamed = false;
      const wrapped = {
        ...args,
        messages: redactProviderMessages(args.messages),
        ...(method === "chat" && args.onDelta
          ? {
              onDelta(value) {
                streamed = streamed || Boolean(value);
                args.onDelta(value);
              },
            }
          : {}),
        ...(method === "chat" && args.onToolDelta
          ? {
              onToolDelta(...values) {
                // The `respond` tool streams its text through arguments rather
                // than message content, so this is user-visible output too.
                if (values[1] === "respond") streamed = true;
                args.onToolDelta(...values);
              },
            }
          : {}),
      };
      try {
        const result = await entry.client[method](wrapped);
        entry.failures = 0;
        entry.openUntil = 0;
        entry.lastError = null;
        entry.lastLatencyMs = Math.max(0, now() - started);
        entry.lastSuccessAt = new Date(now()).toISOString();
        notify({
          provider: entry.definition.name,
          model: result?.model || null,
          operation: method,
          ok: true,
          latencyMs: entry.lastLatencyMs,
          inputTokens: Number(result?.usage?.inputTokens) || 0,
          outputTokens: Number(result?.usage?.outputTokens) || 0,
        });
        return result;
      } catch (error) {
        if (args.signal?.aborted) throw error;
        entry.failures += 1;
        entry.lastError = String(error?.code || error?.message || "MIMO_PROVIDER_FAILED").slice(0, 160);
        entry.lastLatencyMs = Math.max(0, now() - started);
        entry.openUntil = now() + providerCooldown(error, entry.failures);
        notify({ provider: entry.definition.name, model: null, operation: method, ok: false, latencyMs: entry.lastLatencyMs, errorCode: entry.lastError, cooldownUntil: new Date(entry.openUntil).toISOString() });
        lastError = error;
        // Once text reached the user, switching providers would duplicate the
        // beginning of the answer. Let the controller finish with its fallback.
        if (streamed || error?.partialStreamed) {
          error.partialStreamed = true;
          break;
        }
      }
    }
    const error = lastError || new Error("MIMO_LLM_FAILED");
    if (!error.code) error.code = "MIMO_LLM_FAILED";
    throw error;
  }

  return {
    enabled: entries.some((entry) => entry.client.enabled),
    visionEnabled: entries.some((entry) => entry.client.enabled && entry.definition.supportsVision),
    providers: entries.map((entry) => entry.definition.name),
    chat: (args) => call("chat", args),
    complete: (args) => call("complete", args),
    status: () =>
      entries.map((entry) => ({
        provider: entry.definition.name,
        configured: entry.client.enabled,
        available: entry.client.enabled && entry.openUntil <= now(),
        supportsVision: Boolean(entry.definition.supportsVision),
        models: [...entry.client.models],
        failures: entry.failures,
        cooldownUntil: entry.openUntil > now() ? new Date(entry.openUntil).toISOString() : null,
        lastError: entry.lastError,
        lastLatencyMs: entry.lastLatencyMs,
        lastSuccessAt: entry.lastSuccessAt,
      })),
  };
}
