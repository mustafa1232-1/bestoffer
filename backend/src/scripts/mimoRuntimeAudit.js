import { closeMimoStore, mimoDatabaseStatus, mq } from "../config/mimo-db.js";
import { mimoProviderConfigsFromEnv } from "../modules/mimo/mimo.llm.js";

const timeoutMs = Math.max(5_000, Math.min(30_000, Number(process.env.MIMO_PROVIDER_TIMEOUT_MS) || 22_000));

function present(name) {
  return Boolean(String(process.env[name] || "").trim());
}

async function probeProvider(provider) {
  const { baseUrl, apiKey, headers = {} } = provider.clientConfig;
  const started = Date.now();
  try {
    const response = await fetch(`${baseUrl}/models`, {
      headers: {
        Authorization: `Bearer ${apiKey}`,
        ...headers,
      },
      signal: AbortSignal.timeout(timeoutMs),
    });
    return {
      name: provider.name,
      configured: true,
      authenticated: response.ok,
      status: response.status,
      latencyMs: Date.now() - started,
      modelsConfigured: provider.clientConfig.models.length,
    };
  } catch (error) {
    return {
      name: provider.name,
      configured: true,
      authenticated: false,
      status: null,
      latencyMs: Date.now() - started,
      error: String(error?.name || "PROBE_FAILED"),
      modelsConfigured: provider.clientConfig.models.length,
    };
  }
}

const database = { ...mimoDatabaseStatus(), connected: false, schemaReady: false };
try {
  const result = await mq("SELECT current_database() AS name, to_regnamespace('mimo_ai') IS NOT NULL AS schema_ready");
  database.connected = true;
  database.schemaReady = Boolean(result.rows[0]?.schema_ready);
} catch (error) {
  database.error = String(error?.code || error?.name || "DATABASE_PROBE_FAILED");
}

const providers = mimoProviderConfigsFromEnv();
const providerResults = await Promise.all(providers.map(probeProvider));
const required = {
  MIMO_DATABASE_URL: present("MIMO_DATABASE_URL"),
  MIMO_USER_REF_SECRET: present("MIMO_USER_REF_SECRET"),
};
const optionalWithDefaults = {
  MIMO_PROVIDER_ORDER: present("MIMO_PROVIDER_ORDER"),
  MIMO_PROVIDER_TIMEOUT_MS: present("MIMO_PROVIDER_TIMEOUT_MS"),
  MIMO_PROVIDER_RETRIES: present("MIMO_PROVIDER_RETRIES"),
  MIMO_DB_POOL_MAX: present("MIMO_DB_POOL_MAX"),
};
const failures = [];
if (!required.MIMO_DATABASE_URL) failures.push("MIMO_DATABASE_URL is missing");
if (!required.MIMO_USER_REF_SECRET) failures.push("MIMO_USER_REF_SECRET is missing");
if (!database.physicallySeparate) failures.push("Mimo database is not physically separate from the application database");
if (!database.connected) failures.push("Mimo database connection failed");
if (!database.schemaReady) failures.push("mimo_ai schema is not ready");
if (!providerResults.length) failures.push("No AI provider is configured");
for (const provider of providerResults) {
  if (!provider.authenticated) failures.push(`${provider.name} authentication probe failed`);
}

const report = {
  ok: failures.length === 0,
  required,
  optionalWithDefaults,
  effectiveDefaults: {
    providerTimeoutMs: timeoutMs,
    providerRetries: Number(process.env.MIMO_PROVIDER_RETRIES) || 0,
    databasePoolMax: Number(process.env.MIMO_DB_POOL_MAX) || 3,
  },
  database,
  providerOrder: providerResults.map((item) => item.name),
  providers: providerResults,
  failures,
};

console.log(JSON.stringify(report, null, 2));
await closeMimoStore();
process.exitCode = report.ok ? 0 : 1;
