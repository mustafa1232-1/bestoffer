const finiteVector = (value) => {
  if (!Array.isArray(value) || value.length === 0) return null;
  const vector = value.map(Number);
  return vector.every(Number.isFinite) ? vector : null;
};

// Embeddings are an optimization. A slow embedding must never delay the answer
// more than asking the live model directly would.
async function postJson(url, { headers, body, signal, timeoutMs = 1600 }) {
  const timeout = new AbortController();
  const timer = setTimeout(() => timeout.abort(), timeoutMs);
  const abort = () => timeout.abort();
  signal?.addEventListener?.("abort", abort, { once: true });
  try {
    const response = await fetch(url, {
      method: "POST",
      headers: { "Content-Type": "application/json", ...headers },
      body: JSON.stringify(body),
      signal: timeout.signal,
    });
    if (!response.ok) throw new Error(`MIMO_EMBEDDING_HTTP_${response.status}`);
    return response.json();
  } finally {
    clearTimeout(timer);
    signal?.removeEventListener?.("abort", abort);
  }
}

function providers(env = process.env) {
  const out = [];
  const cfKey = String(env.CLOUDFLARE_API_TOKEN || "").trim();
  const cfAccount = String(env.CLOUDFLARE_ACCOUNT_ID || "").trim();
  if (cfKey && cfAccount) {
    out.push({
      name: "cloudflare",
      model: String(env.MIMO_CLOUDFLARE_EMBEDDING_MODEL || "@cf/baai/bge-m3"),
      async embed(text, signal) {
        const data = await postJson(
          `https://api.cloudflare.com/client/v4/accounts/${cfAccount}/ai/run/${this.model}`,
          { headers: { Authorization: `Bearer ${cfKey}` }, body: { text: [text] }, signal }
        );
        return finiteVector(data?.result?.data?.[0] || data?.result?.[0]);
      },
    });
  }
  const mistralKey = String(env.MISTRAL_API_KEY || "").trim();
  if (mistralKey) {
    out.push({
      name: "mistral",
      model: String(env.MIMO_MISTRAL_EMBEDDING_MODEL || "mistral-embed"),
      async embed(text, signal) {
        const data = await postJson("https://api.mistral.ai/v1/embeddings", {
          headers: { Authorization: `Bearer ${mistralKey}` },
          body: { model: this.model, input: [text] },
          signal,
        });
        return finiteVector(data?.data?.[0]?.embedding);
      },
    });
  }
  const openaiKey = String(env.OPENAI_API_KEY || "").trim();
  if (openaiKey) {
    out.push({
      name: "openai",
      model: String(env.MIMO_OPENAI_EMBEDDING_MODEL || "text-embedding-3-small"),
      async embed(text, signal) {
        const data = await postJson("https://api.openai.com/v1/embeddings", {
          headers: { Authorization: `Bearer ${openaiKey}` },
          body: { model: this.model, input: text, dimensions: 768 },
          signal,
        });
        return finiteVector(data?.data?.[0]?.embedding);
      },
    });
  }
  return out;
}

let shared = null;

export function createMimoEmbedder(env = process.env) {
  const entries = providers(env).map((provider) => ({ provider, openUntil: 0 }));
  return {
    enabled: entries.length > 0,
    async embed(text, { signal } = {}) {
      for (const entry of entries) {
        if (entry.openUntil > Date.now()) continue;
        try {
          const vector = await entry.provider.embed(String(text || "").slice(0, 1800), signal);
          if (!vector?.length) throw new Error("MIMO_EMBEDDING_EMPTY");
          entry.openUntil = 0;
          return { vector, model: `${entry.provider.name}:${entry.provider.model}` };
        } catch (error) {
          if (signal?.aborted) throw error;
          entry.openUntil = Date.now() + 60_000;
        }
      }
      return null;
    },
  };
}

export function mimoEmbedder() {
  shared ??= createMimoEmbedder();
  return shared;
}

