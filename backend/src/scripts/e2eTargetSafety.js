/* eslint-disable no-console */
// Guards HTTP base URLs used by QA/E2E/load scripts. Scripts default to a
// local server and refuse production hosts unless the run opts in explicitly
// (ALLOW_E2E_PRODUCTION_TARGET=true, ALLOW_PRODUCTION=1 or --allow-production).

export const PRODUCTION_BASE_URL = "https://bestoffer-production.up.railway.app";

const PRODUCTION_HOSTS = new Set(["bestoffer-production.up.railway.app"]);

function readString(value) {
  return String(value ?? "").trim();
}

function isTruthyFlag(value) {
  return ["1", "true", "yes", "on"].includes(readString(value).toLowerCase());
}

export function localDefaultBaseUrl() {
  const port = Number(readString(process.env.PORT)) || 3000;
  return `http://127.0.0.1:${port}`;
}

export function isProductionAllowed({
  argv = process.argv,
  envVars = process.env,
} = {}) {
  return (
    isTruthyFlag(envVars.ALLOW_E2E_PRODUCTION_TARGET) ||
    isTruthyFlag(envVars.ALLOW_PRODUCTION) ||
    (Array.isArray(argv) && argv.includes("--allow-production"))
  );
}

export function isProductionBaseUrl(baseUrl) {
  let host = "";
  try {
    host = new URL(readString(baseUrl)).hostname.toLowerCase();
  } catch (_) {
    return false;
  }
  if (!host) return false;
  return (
    PRODUCTION_HOSTS.has(host) ||
    host.endsWith(".up.railway.app") ||
    host.endsWith(".railway.app") ||
    host.endsWith(".railway.internal")
  );
}

export function assertSafeE2EBaseUrl(
  baseUrl,
  { scriptName = "e2e", argv = process.argv, envVars = process.env } = {}
) {
  const normalized = readString(baseUrl).replace(/\/+$/, "");
  const production = isProductionBaseUrl(normalized);
  console.log(
    `[${scriptName}] base_url=${normalized || "(empty)"}${production ? " (production)" : ""}`
  );
  if (production && !isProductionAllowed({ argv, envVars })) {
    throw new Error(
      `Refusing to run ${scriptName} against production (${normalized}). ` +
        "Pass --allow-production or set ALLOW_E2E_PRODUCTION_TARGET=true to target it intentionally."
    );
  }
  return normalized;
}
