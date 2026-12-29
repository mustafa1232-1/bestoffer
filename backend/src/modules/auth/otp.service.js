import jwt from "jsonwebtoken";
import crypto from "node:crypto";

import { env } from "../../config/env.js";
import { q } from "../../config/db.js";
import { AppError } from "../../shared/utils/errors.js";
import {
  iraqiMobilePhoneError,
  normalizeIraqiMobilePhone,
  normalizePhone,
} from "../../shared/utils/phone.js";

const OTP_PROOF_TTL = "10m";
const OTP_VERIFY_DEDUP_TTL_MS = 10_000;
const otpVerificationFlights = new Map();
const ALLOWED_PURPOSES = new Set([
  "register",
  "pin_reset",
  "phone_verify",
  "change_pin",
  "change_phone_old",
  "change_phone_new",
  "delete_account",
  "restore_account",
  "new_device",
]);

function assertConfigured() {
  if (!env.baghdadScriptOtpApiKey) {
    throw new AppError("OTP_PROVIDER_NOT_CONFIGURED", { status: 503 });
  }
  if (!new Set(["sms", "whatsapp"]).has(env.baghdadScriptOtpChannel)) {
    throw new AppError("OTP_PROVIDER_CHANNEL_INVALID", { status: 503 });
  }
}

function normalizePurpose(value) {
  const purpose = String(value || "register").trim().toLowerCase();
  if (!ALLOWED_PURPOSES.has(purpose)) {
    throw new AppError("OTP_PURPOSE_INVALID", { status: 400 });
  }
  return purpose;
}

function normalizeChannel(value) {
  const channel = String(value || env.baghdadScriptOtpChannel || "sms")
    .trim()
    .toLowerCase();
  if (!new Set(["sms", "whatsapp"]).has(channel)) {
    throw new AppError("OTP_PHONE_OR_CHANNEL_INVALID", { status: 422 });
  }
  return channel;
}

function normalizeIraqiMobile(value) {
  const phone = normalizeIraqiMobilePhone(value);
  if (phone) return phone;
  throw new AppError(iraqiMobilePhoneError(value) || "INVALID_PHONE", {
    status: 422,
  });
}

async function assertCustomerPurposeAllowed(phone, purpose) {
  if (purpose === "register" || purpose === "change_phone_new") return;
  const row = (
    await q(
      `SELECT role FROM app_user WHERE phone_normalized=$1 LIMIT 1`,
      [normalizePhone(phone)],
    )
  ).rows[0];
  // Do not disclose account existence to anonymous callers. Existing internal
  // roles are explicitly denied because customer OTP is not used for internal roles.
  if (row && row.role !== "user") {
    throw new AppError("OTP_USER_ACCOUNTS_ONLY", { status: 403 });
  }
}

function providerError(status, payload) {
  const statusMap = {
    401: "OTP_PROVIDER_AUTH_FAILED",
    402: "OTP_PROVIDER_BALANCE_LOW",
    404: "OTP_REQUEST_NOT_FOUND",
    410: "OTP_EXPIRED",
    422: "OTP_PHONE_OR_CHANNEL_INVALID",
    429: "OTP_RATE_LIMITED",
    503: "OTP_DELIVERY_UNAVAILABLE",
  };
  const error = new AppError(statusMap[status] || "OTP_PROVIDER_FAILED", {
    status: status >= 400 && status < 500 ? status : 502,
  });
  error.details = {
    providerStatus: status,
    providerMessage:
      typeof payload?.error === "string" ? payload.error.slice(0, 200) : null,
  };
  return error;
}

async function callProvider(endpoint, body) {
  assertConfigured();
  const baseUrl = env.baghdadScriptOtpBaseUrl.replace(/\/+$/, "");
  let response;
  try {
    response = await fetch(`${baseUrl}/${endpoint}`, {
      method: "POST",
      headers: {
        Authorization: `Bearer ${env.baghdadScriptOtpApiKey}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify(body),
      signal: AbortSignal.timeout(20_000),
    });
  } catch (cause) {
    const error = new AppError("OTP_PROVIDER_UNREACHABLE", { status: 502 });
    error.cause = cause;
    throw error;
  }

  const payload = await response.json().catch(() => ({}));
  if (!response.ok) throw providerError(response.status, payload);
  return payload;
}

export function isOtpConfigured() {
  return Boolean(env.baghdadScriptOtpApiKey);
}

export async function requestOtp({ phone, purpose, channel }) {
  const normalizedPhone = normalizeIraqiMobile(phone);
  const normalizedPurpose = normalizePurpose(purpose);
  const normalizedChannel = normalizeChannel(channel);
  await assertCustomerPurposeAllowed(normalizedPhone, normalizedPurpose);
  const payload = await callProvider("send.php", {
    phone: normalizedPhone,
    channel: normalizedChannel,
  });
  if (payload?.success !== true || !payload?.request_id) {
    throw providerError(502, payload);
  }
  return {
    accepted: true,
    requestId: String(payload.request_id),
    purpose: normalizedPurpose,
    expiresIn: Number(payload.expires_in || 300),
    retryAfter: 60,
    channel: String(payload.channel || normalizedChannel),
  };
}

async function verifyOtpOnce({
  phone,
  purpose,
  requestId,
  code,
  userId = null,
  deviceFingerprint = null,
}) {
  const normalizedPhone = normalizeIraqiMobile(phone);
  const normalizedPurpose = normalizePurpose(purpose);
  await assertCustomerPurposeAllowed(normalizedPhone, normalizedPurpose);
  const normalizedRequestId = String(requestId || "").trim();
  const normalizedCode = normalizePhone(code);
  if (!/^req_[A-Za-z0-9_-]{8,120}$/.test(normalizedRequestId)) {
    throw new AppError("OTP_REQUEST_INVALID", { status: 400 });
  }
  if (!/^\d{6}$/.test(normalizedCode)) {
    throw new AppError("OTP_CODE_INVALID", { status: 400 });
  }

  const payload = await callProvider("verify.php", {
    request_id: normalizedRequestId,
    code: normalizedCode,
  });
  if (payload?.verified !== true) {
    const error = new AppError("OTP_CODE_INCORRECT", { status: 401 });
    error.details = {
      attemptsRemaining: Number(payload?.attempts_remaining || 0),
    };
    throw error;
  }
  const verifiedPhone = normalizeIraqiMobile(payload.phone || normalizedPhone);
  if (verifiedPhone !== normalizedPhone) {
    throw new AppError("OTP_PHONE_MISMATCH", { status: 409 });
  }

  const jti = crypto.randomUUID();
  const expiresAt = new Date(Date.now() + 10 * 60 * 1000);
  await q(
    `INSERT INTO otp_security_proof
      (proof_jti, user_id, phone, purpose, request_id, device_fingerprint, expires_at)
     VALUES ($1,$2,$3,$4,$5,$6,$7)`,
    [
      jti,
      Number(userId) > 0 ? Number(userId) : null,
      normalizedPhone,
      normalizedPurpose,
      normalizedRequestId,
      deviceFingerprint || null,
      expiresAt,
    ],
  );

  // A successful OTP challenge proves ownership of this phone regardless of
  // the follow-up action (PIN reset, account settings, deletion, etc.). Keep
  // registration backward-compatible: when no account exists yet this update
  // is simply a no-op and registration marks the newly-created user later.
  await q(
    `UPDATE app_user
     SET phone_verified_at = COALESCE(phone_verified_at, NOW()),
         phone_verification_version = GREATEST(
           COALESCE(phone_verification_version, 0),
           $2::int
         ),
         phone_verification_device_fingerprint = COALESCE(
           $3::text,
           phone_verification_device_fingerprint
         )
     WHERE phone_normalized = $1
       AND role = 'user'`,
    [
      normalizePhone(normalizedPhone),
      Number(env.otpUserVerificationVersion || 1),
      deviceFingerprint || null,
    ],
  );
  const proof = jwt.sign(
    {
      sub: normalizedPhone,
      purpose: normalizedPurpose,
      type: "otp_proof",
      requestId: normalizedRequestId,
      jti,
      userId: Number(userId) > 0 ? Number(userId) : null,
      dvh: deviceFingerprint || null,
    },
    env.jwtSecret,
    { algorithm: "HS256", expiresIn: OTP_PROOF_TTL },
  );
  return { verified: true, proof, phone: normalizedPhone };
}

export async function verifyOtp(args) {
  const phone = normalizeIraqiMobile(args?.phone);
  const purpose = normalizePurpose(args?.purpose);
  const requestId = String(args?.requestId || "").trim();
  const normalizedCode = normalizePhone(args?.code);
  const flightKey = crypto
    .createHash("sha256")
    .update(
      JSON.stringify({
        phone,
        purpose,
        requestId,
        code: normalizedCode,
        userId: Number(args?.userId || 0),
        deviceFingerprint: String(args?.deviceFingerprint || ""),
      }),
    )
    .digest("hex");
  const existing = otpVerificationFlights.get(flightKey);
  if (existing) return existing;

  const flight = verifyOtpOnce(args).finally(() => {
    const cleanupTimer = setTimeout(() => {
      if (otpVerificationFlights.get(flightKey) === flight) {
        otpVerificationFlights.delete(flightKey);
      }
    }, OTP_VERIFY_DEDUP_TTL_MS);
    cleanupTimer.unref?.();
  });
  otpVerificationFlights.set(flightKey, flight);
  return flight;
}

export async function assertOtpProof({
  proof,
  phone,
  purpose,
  userId = null,
  deviceFingerprint = null,
}) {
  const normalizedPhone = normalizeIraqiMobile(phone);
  const normalizedPurpose = normalizePurpose(purpose);
  if (!proof) throw new AppError("OTP_VERIFICATION_REQUIRED", { status: 403 });
  let payload;
  try {
    payload = jwt.verify(String(proof), env.jwtSecret, {
      algorithms: ["HS256"],
    });
  } catch (_) {
    throw new AppError("OTP_PROOF_INVALID_OR_EXPIRED", { status: 403 });
  }
  if (
    payload?.type !== "otp_proof" ||
    payload?.purpose !== normalizedPurpose ||
    payload?.sub !== normalizedPhone
  ) {
    throw new AppError("OTP_PROOF_MISMATCH", { status: 403 });
  }
  if (
    Number(userId) > 0 &&
    Number(payload.userId || 0) > 0 &&
    Number(payload.userId) !== Number(userId)
  ) {
    throw new AppError("OTP_PROOF_USER_MISMATCH", { status: 403 });
  }
  if (
    deviceFingerprint &&
    payload.dvh &&
    String(payload.dvh) !== String(deviceFingerprint)
  ) {
    throw new AppError("OTP_PROOF_DEVICE_MISMATCH", { status: 403 });
  }
  const stored = (
    await q(
      `SELECT proof_jti, consumed_at, expires_at
       FROM otp_security_proof
       WHERE proof_jti=$1
       LIMIT 1`,
      [String(payload.jti || "")],
    )
  ).rows[0];
  if (
    !stored ||
    stored.consumed_at != null ||
    new Date(stored.expires_at).getTime() <= Date.now()
  ) {
    throw new AppError("OTP_PROOF_USED_OR_EXPIRED", { status: 403 });
  }
  return payload;
}

// Phone verification is allowed to finish from the signed, single-use OTP
// proof even when the app's access token expired while the user was entering
// the code. The phone is only used to select the expected claim; assertOtpProof
// still verifies the JWT signature, purpose, expiry, device binding and the
// unconsumed database proof before returning it.
export async function assertPhoneVerificationProof({
  proof,
  deviceFingerprint = null,
}) {
  if (!proof) throw new AppError("OTP_VERIFICATION_REQUIRED", { status: 403 });
  const decoded = jwt.decode(String(proof));
  const phone = normalizeIraqiMobile(decoded?.sub);
  return assertOtpProof({
    proof,
    phone,
    purpose: "phone_verify",
    userId: null,
    deviceFingerprint,
  });
}

export async function consumeOtpProof(payload, action) {
  const result = await q(
    `UPDATE otp_security_proof
     SET consumed_at=NOW(), consumed_action=$2
     WHERE proof_jti=$1
       AND consumed_at IS NULL
       AND expires_at > NOW()
     RETURNING id`,
    [String(payload?.jti || ""), String(action || "otp_action").slice(0, 80)],
  );
  if (!result.rows[0]) {
    throw new AppError("OTP_PROOF_USED_OR_EXPIRED", { status: 409 });
  }
  return true;
}
