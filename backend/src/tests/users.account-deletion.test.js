import assert from "node:assert/strict";
import { randomInt, randomUUID } from "node:crypto";
import test from "node:test";

import { app } from "../app.js";
import { env } from "../config/env.js";
import { q } from "../config/db.js";
import { createUser } from "../modules/auth/auth.repo.js";
import { verifyOtp } from "../modules/auth/otp.service.js";
import { deleteMyAccount } from "../modules/users/users.service.js";
import { hashPin } from "../shared/utils/hash.js";
import {
  assertStatus,
  createActor,
  request,
  startLocalServer,
  stopLocalServer,
} from "../scripts/e2eTestUtils.js";

function makePhone(prefix = "077") {
  return `${prefix}${String(randomInt(0, 100_000_000)).padStart(8, "0")}`;
}

function makeUsername(prefix) {
  return `${prefix}_${randomUUID().replace(/-/g, "").slice(0, 8)}`.slice(0, 24);
}

async function createAuthUser({ role = "user", phone = makePhone(), name }) {
  return createUser({
    fullName: name || `Delete Test ${randomUUID().slice(0, 8)}`,
    username: makeUsername("del"),
    phone,
    pinHash: await hashPin("1234"),
    block: "A1",
    buildingNumber: "A101",
    apartment: "101",
    imageUrl: "https://cdn.example.com/profile.jpg",
    role,
    analyticsConsentGranted: true,
    analyticsConsentVersion: "account_deletion_test_v1",
    analyticsConsentGrantedAt: new Date().toISOString(),
    chatQualityReviewConsent: true,
  });
}

async function cleanupUsers(userIds) {
  const ids = userIds.map(Number).filter((id) => id > 0);
  if (ids.length === 0) return;
  await q(`DELETE FROM app_user WHERE id = ANY($1::bigint[])`, [ids]).catch(
    () => {}
  );
}

async function issueDeleteProof(_t, user) {
  const previousFetch = globalThis.fetch;
  const previousKey = env.baghdadScriptOtpApiKey;
  env.baghdadScriptOtpApiKey = "account-delete-test-key";
  globalThis.fetch = async () =>
    new Response(
      JSON.stringify({ success: true, verified: true, phone: user.phone }),
      { status: 200, headers: { "content-type": "application/json" } },
    );
  try {
    return (await verifyOtp({
      phone: user.phone,
      purpose: "delete_account",
      requestId: `req_${randomUUID().replace(/-/g, "").slice(0, 16)}`,
      code: "123456",
      userId: Number(user.id),
    })).proof;
  } finally {
    globalThis.fetch = previousFetch;
    env.baghdadScriptOtpApiKey = previousKey;
  }
}

test("account deletion rejects unauthenticated requests", async () => {
  const { server, baseUrl } = await startLocalServer(app);
  try {
    const actor = createActor("guest-delete", `acct-${Date.now()}`);
    actor.appFlavor = "user";
    const res = await request(baseUrl, actor, "DELETE", "/api/users/me", {});
    assertStatus(res, 401, "unauthenticated account deletion");
    assert.match(String(res.data?.message || ""), /NO_TOKEN|INVALID_TOKEN/);
  } finally {
    await stopLocalServer(server);
  }
});

test("verified account deletion schedules the grace period and revokes all sessions", async (t) => {
  const { server, baseUrl } = await startLocalServer(app);
  const runTag = `acct-delete-${Date.now().toString(36)}`;
  const actor = createActor("delete-primary", runTag);
  const second = createActor("delete-secondary", runTag);
  actor.appFlavor = "user";
  second.appFlavor = "user";
  const fixture = { user: await createAuthUser({ role: "user" }) };
  const userId = Number(fixture.user.id);

  try {
    const login = await request(baseUrl, actor, "POST", "/api/auth/login", {
      phone: fixture.user.phone,
      pin: "1234",
    });
    assertStatus(login, 200, "primary login");
    actor.token = String(login.data?.token || "");
    actor.sessionId = Number(login.data?.sessionId || 0);

    const secondLogin = await request(baseUrl, second, "POST", "/api/auth/login", {
      phone: fixture.user.phone,
      pin: "1234",
    });
    assertStatus(secondLogin, 200, "secondary login");
    second.token = String(secondLogin.data?.token || "");

    const pushToken = `push-${runTag}`;
    const push = await request(
      baseUrl,
      actor,
      "POST",
      "/api/notifications/push-token",
      {
        token: pushToken,
        platform: "fcm",
        appVersion: "test/1",
        deviceModel: "node-test",
        locale: "en",
      }
    );
    assertStatus(push, 204, "register push token");

    const deleted = await request(baseUrl, actor, "DELETE", "/api/users/me", {
      note: "test requested deletion",
      otpProof: await issueDeleteProof(t, fixture.user),
    });
    assertStatus(deleted, 200, "delete account");
    assert.equal(deleted.data?.success, true);
    assert.equal(
      deleted.data?.status,
      "pending_deletion",
      `unexpected deletion payload: ${JSON.stringify(deleted.data)}`,
    );
    assert.ok(deleted.data?.recoverableUntil);

    const sessionsAfter = await request(
      baseUrl,
      second,
      "GET",
      "/api/auth/sessions"
    );
    assertStatus(sessionsAfter, 401, "other session revoked after deletion");

    const db = await q(
      `SELECT
         u.full_name,
         u.phone,
         u.is_account_disabled,
         u.account_deleted,
         u.account_deletion_status,
         u.account_deletion_scheduled_at
       FROM app_user u
       WHERE u.id = $1`,
      [userId]
    );
    const row = db.rows[0];
    assert.equal(row.full_name, fixture.user.full_name);
    assert.equal(row.phone, fixture.user.phone);
    assert.equal(row.is_account_disabled, true);
    assert.equal(row.account_deleted, false);
    assert.equal(row.account_deletion_status, "pending");
    assert.ok(row.account_deletion_scheduled_at);

    const pushRows = await q(
      `SELECT is_active, push_token, device_model, locale
       FROM user_push_token
       WHERE user_id = $1`,
      [userId]
    );
    assert.equal(pushRows.rows.length >= 1, true);
    assert.equal(pushRows.rows.every((row) => row.is_active === false), true);
    assert.equal(pushRows.rows.some((row) => row.push_token === pushToken), true);
  } finally {
    await stopLocalServer(server);
    await cleanupUsers([userId]);
  }
});

test("account deletion proof is single-use", async (t) => {
  const user = await createAuthUser({ role: "user", phone: makePhone("079") });
  const userId = Number(user.id);
  try {
    const proof = await issueDeleteProof(t, user);
    const first = await deleteMyAccount(
      userId,
      { note: "first delete", otpProof: proof },
      { authSessionId: 1 }
    );
    assert.equal(first.success, true);
    assert.equal(first.status, "pending_deletion");

    await assert.rejects(
      () => deleteMyAccount(
        userId,
        { note: "second delete", otpProof: proof },
        { authSessionId: 1 },
      ),
      /OTP_PROOF_USED_OR_EXPIRED/,
    );
  } finally {
    await cleanupUsers([userId]);
  }
});
