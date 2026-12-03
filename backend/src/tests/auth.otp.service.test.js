import assert from "node:assert/strict";
import test from "node:test";

import { env } from "../config/env.js";
import {
  assertOtpProof,
  requestOtp,
  verifyOtp,
} from "../modules/auth/otp.service.js";

test("SMS OTP request normalizes Iraqi phone and never exposes provider secrets", async (t) => {
  const previousFetch = globalThis.fetch;
  const previousKey = env.baghdadScriptOtpApiKey;
  const previousChannel = env.baghdadScriptOtpChannel;
  env.baghdadScriptOtpApiKey = "test-secret-key";
  env.baghdadScriptOtpChannel = "sms";
  t.after(() => {
    globalThis.fetch = previousFetch;
    env.baghdadScriptOtpApiKey = previousKey;
    env.baghdadScriptOtpChannel = previousChannel;
  });

  globalThis.fetch = async (_url, options) => {
    assert.equal(options.headers.Authorization, "Bearer test-secret-key");
    assert.deepEqual(JSON.parse(options.body), {
      phone: "07701234567",
      channel: "sms",
    });
    return new Response(
      JSON.stringify({
        success: true,
        request_id: "req_12345678",
        channel: "sms_asiacell",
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
    channel: "sms_asiacell",
  });
  assert.equal("apiKey" in result, false);
});

test("OTP accepts spaced Iraqi formats and a redundant trunk zero after +964", async (t) => {
  const previousFetch = globalThis.fetch;
  const previousKey = env.baghdadScriptOtpApiKey;
  env.baghdadScriptOtpApiKey = "test-secret-key";
  t.after(() => {
    globalThis.fetch = previousFetch;
    env.baghdadScriptOtpApiKey = previousKey;
  });
  const seen = [];
  globalThis.fetch = async (_url, options) => {
    seen.push(JSON.parse(options.body).phone);
    return new Response(
      JSON.stringify({ success: true, request_id: "req_12345678" }),
      { status: 200, headers: { "content-type": "application/json" } },
    );
  };
  for (const phone of [
    "0772 277 3237",
    "+964 772 277 3237",
    "+964 0772 277 3237",
    "00964 (772) 277-3237",
    "+٩٦٤ ٧٧٢ ٢٧٧ ٣٢٣٧",
  ]) {
    await requestOtp({ phone, purpose: "register", channel: "whatsapp" });
  }
  assert.deepEqual(seen, Array(5).fill("07722773237"));
});

test("OTP reports incomplete, long and invalid-prefix Iraqi phones precisely", async () => {
  await assert.rejects(
    () => requestOtp({ phone: "+964 772 27", purpose: "register" }),
    /PHONE_NUMBER_INCOMPLETE/,
  );
  await assert.rejects(
    () => requestOtp({ phone: "+964 772 277 32377", purpose: "register" }),
    /PHONE_NUMBER_TOO_LONG/,
  );
  await assert.rejects(
    () => requestOtp({ phone: "+964 662 277 3237", purpose: "register" }),
    /PHONE_NUMBER_INVALID_PREFIX/,
  );
});

test("OTP request forwards an explicitly selected WhatsApp channel", async (t) => {
  const previousFetch = globalThis.fetch;
  const previousKey = env.baghdadScriptOtpApiKey;
  env.baghdadScriptOtpApiKey = "test-secret-key";
  t.after(() => {
    globalThis.fetch = previousFetch;
    env.baghdadScriptOtpApiKey = previousKey;
  });

  globalThis.fetch = async (_url, options) => {
    assert.equal(JSON.parse(options.body).channel, "whatsapp");
    return new Response(
      JSON.stringify({
        success: true,
        request_id: "req_87654321",
        channel: "whatsapp",
        expires_in: 300,
      }),
      { status: 200, headers: { "content-type": "application/json" } },
    );
  };

  const result = await requestOtp({
    phone: "07701234567",
    purpose: "register",
    channel: "whatsapp",
  });
  assert.equal(result.channel, "whatsapp");
});

test("OTP request rejects unsupported delivery channels before provider call", async () => {
  await assert.rejects(
    () =>
      requestOtp({
        phone: "07701234567",
        purpose: "register",
        channel: "email",
      }),
    /OTP_PHONE_OR_CHANNEL_INVALID/,
  );
});

test("simultaneous duplicate OTP verification consumes one provider attempt", async (t) => {
  const previousFetch = globalThis.fetch;
  const previousKey = env.baghdadScriptOtpApiKey;
  env.baghdadScriptOtpApiKey = "test-secret-key";
  t.after(() => {
    globalThis.fetch = previousFetch;
    env.baghdadScriptOtpApiKey = previousKey;
  });

  let providerCalls = 0;
  globalThis.fetch = async () => {
    providerCalls += 1;
    await new Promise((resolve) => setTimeout(resolve, 20));
    return new Response(
      JSON.stringify({ verified: false, attempts_remaining: 2 }),
      { status: 200, headers: { "content-type": "application/json" } },
    );
  };

  const attempt = () =>
    verifyOtp({
      phone: "07701234567",
      purpose: "register",
      requestId: "req_duplicate1",
      code: "123456",
    });
  const results = await Promise.allSettled([attempt(), attempt()]);

  assert.equal(providerCalls, 1);
  assert.equal(results[0].status, "rejected");
  assert.equal(results[1].status, "rejected");
  assert.match(results[0].reason.message, /OTP_CODE_INCORRECT/);
  assert.equal(results[0].reason, results[1].reason);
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
