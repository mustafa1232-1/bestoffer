import assert from "node:assert/strict";
import test from "node:test";

import {
  assertSafeE2EBaseUrl,
  isProductionAllowed,
  isProductionBaseUrl,
  localDefaultBaseUrl,
  PRODUCTION_BASE_URL,
} from "../scripts/e2eTargetSafety.js";

const quiet = { argv: ["node", "script.js"], envVars: {} };

test("e2e scripts default to a local server", () => {
  assert.match(localDefaultBaseUrl(), /^http:\/\/127\.0\.0\.1:\d+$/);
  assert.equal(isProductionBaseUrl(localDefaultBaseUrl()), false);
});

test("production and other Railway hosts are detected", () => {
  assert.equal(isProductionBaseUrl(PRODUCTION_BASE_URL), true);
  assert.equal(isProductionBaseUrl("https://bestoffer-staging.up.railway.app/"), true);
  assert.equal(isProductionBaseUrl("http://localhost:3000"), false);
  assert.equal(isProductionBaseUrl("not a url"), false);
});

test("production base url is refused without explicit opt-in", () => {
  assert.throws(
    () => assertSafeE2EBaseUrl(PRODUCTION_BASE_URL, { scriptName: "t", ...quiet }),
    /Refusing to run t against production/
  );
});

test("production base url is allowed with flag or env opt-in", () => {
  assert.equal(
    assertSafeE2EBaseUrl(`${PRODUCTION_BASE_URL}/`, {
      argv: ["node", "script.js", "--allow-production"],
      envVars: {},
    }),
    PRODUCTION_BASE_URL
  );
  assert.equal(isProductionAllowed({ argv: [], envVars: { ALLOW_E2E_PRODUCTION_TARGET: "true" } }), true);
  assert.equal(isProductionAllowed({ argv: [], envVars: { ALLOW_PRODUCTION: "1" } }), true);
  assert.equal(isProductionAllowed({ argv: [], envVars: { RAILWAY_SERVICE_NAME: "bestoffer" } }), false);
});

test("local base urls pass through normalized", () => {
  assert.equal(
    assertSafeE2EBaseUrl("http://127.0.0.1:3000/", { scriptName: "t", ...quiet }),
    "http://127.0.0.1:3000"
  );
});
