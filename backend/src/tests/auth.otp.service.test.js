import assert from "node:assert/strict";
import test from "node:test";

import { env } from "../config/env.js";
import {
  assertOtpProof,
  requestOtp,
  verifyOtp,
} from "../modules/auth/otp.service.js";

test("WhatsApp OTP request normalizes Iraqi phone and never exposes provider secrets", async (t) => {
  const previousFetch = globalThis.fetch;
  const previousKey = env.baghdadScriptOtpApiKey;
  env.baghdadScriptOtpApiKey = "test-secret-key";
  t.after(() => {
    globalThis.fetch = previousFetch;
    env.baghdadScriptOtpApiKey = previousKey;
  });

  globalThis.fetch = async (_url, options) => {
    assert.equal(options.headers.Authorization, "Bearer test-secret-key");
    assert.deepEqual(JSON.parse(options.body), {
      phone: "07701234567",
      channel: "whatsapp",
    });
    return new Response(
      JSON.stringify({
        success: true,
        request_id: "req_12345678",
        expires_in: 300,
      }),
      { status: 200, headers: { "content-type": "application/json" } },
    );
  };

  const result = await requestOtp({
    phone: "+964 770 123 4567",
    purpose: "register",
  });
  assert.deepEqual(result, {
    accepted: true,
    requestId: "req_12345678",
    purpose: "register",
    expiresIn: 300,
    retryAfter: 60,
  });
  assert.equal("apiKey" in result, false);
});

test("verified OTP proof is bound to its phone and purpose", async (t) => {
  const previousFetch = globalThis.fetch;
  const previousKey = env.baghdadScriptOtpApiKey;
  const previousJwtSecret = env.jwtSecret;
  env.baghdadScriptOtpApiKey = "test-secret-key";
  env.jwtSecret = "test-jwt-secret-that-is-long-enough-for-hs256";
  t.after(() => {
    globalThis.fetch = previousFetch;
    env.baghdadScriptOtpApiKey = previousKey;
    env.jwtSecret = previousJwtSecret;
  });

  globalThis.fetch = async () =>
    new Response(
      JSON.stringify({
        success: true,
        verified: true,
        phone: "07701234567",
      }),
      { status: 200, headers: { "content-type": "application/json" } },
    );

  const result = await verifyOtp({
    phone: "07701234567",
    purpose: "register",
    requestId: "req_12345678",
    code: "123456",
  });
  assert.equal(result.verified, true);
  assert.equal(
    (await assertOtpProof({
      proof: result.proof,
      phone: "07701234567",
      purpose: "register",
    })).sub,
    "07701234567",
  );
  await assert.rejects(
    () =>
      assertOtpProof({
        proof: result.proof,
        phone: "07701234568",
        purpose: "register",
      }),
    /OTP_PROOF_MISMATCH/,
  );
});
