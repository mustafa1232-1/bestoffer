import assert from "node:assert/strict";
import test from "node:test";

import { env } from "../config/env.js";
import { requireAuth } from "../shared/middleware/auth.middleware.js";

async function runRequireAuth(req) {
  await new Promise((resolve, reject) => {
    requireAuth(req, {}, (error) => {
      if (error) reject(error);
      else resolve();
    });
  });
}

test("requireAuth is idempotent when an earlier middleware already authenticated", async () => {
  const req = {
    userId: 42,
    userRole: "admin",
    userIsSuperAdmin: true,
    userIsTaxiCaptain: false,
    headers: {},
  };
  const res = {};

  await new Promise((resolve, reject) => {
    requireAuth(req, res, (error) => {
      if (error) reject(error);
      else resolve();
    });
  });

  assert.equal(req.userId, 42);
  assert.equal(req.userRole, "admin");
  assert.equal(req.userIsSuperAdmin, true);
});

test("unverified customers can read update notifications and keep web push registered", async () => {
  const previous = env.otpUserVerificationRequired;
  env.otpUserVerificationRequired = true;
  try {
    for (const [method, originalUrl] of [
      ["GET", "/api/notifications?unreadOnly=0&limit=100"],
      ["GET", "/api/notifications/unread-count"],
      ["GET", "/api/notifications/stream?channel=notifications"],
      ["POST", "/api/notifications/push-token"],
      ["PATCH", "/api/notifications/123/read"],
      ["PATCH", "/api/notifications/read-all"],
      ["GET", "/api/v1/notifications?limit=100"],
    ]) {
      await runRequireAuth({
        userId: 42,
        userRole: "user",
        method,
        originalUrl,
        headers: {},
      });
    }
  } finally {
    env.otpUserVerificationRequired = previous;
  }
});
