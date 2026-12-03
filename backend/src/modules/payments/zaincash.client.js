import crypto from "node:crypto";
import jwt from "jsonwebtoken";

import { FibError } from "./fib.client.js";

/**
 * ZainCash Payment Gateway v2 client (hosted wallet page: redirect + OTP).
 *
 * Verified against UAT (https://pg-api-uat.zaincash.iq, 2026-12-01):
 *   POST /oauth2/token  (form: grant_type=client_credentials, client_id,
 *        client_secret, scope="payment:read payment:write")
 *        → { access_token (RS256 JWT), expires_in, ... }
 *   POST /api/v2/payment-gateway/transaction/init (Bearer, JSON)
 *        { language: "ar"|"en"|"ku" (lower case — "Ar" is rejected),
 *          externalReferenceId (UUID, unique), orderId, serviceType,
 *          amount: { value, currency: "IQD" },
 *          redirectUrls: { successUrl, failureUrl } }
 *        → 200 { status: "SUCCESS", transactionDetails: { transactionId,
 *               externalReferenceId, orderId, amount }, redirectUrl,
 *               expiryTime (+15 min), createdAt }
 *        Errors come back as HTTP 200 too: { err: { msg }, redirectUrl: null }.
 *   GET  /api/v2/payment-gateway/transaction/inquiry/{transactionId}
 *        → { status: PENDING|OTP_SENT|CUSTOMER_AUTHENTICATION_REQUIRED|
 *                    SUCCESS|FAILED|EXPIRED|REFUNDED,
 *            transactionDetails: { transactionId, operationId, amount:
 *              { currency, value, feeValue } }, customer: { phone },
 *            timeStamps: { expiryTime, completedAt, ... } }
 *   POST /api/v2/payment-gateway/transaction/reverse (scope reverse:write)
 *        { transactionId, reason } — full refund of a SUCCESS payment.
 *        → 200 { status: "COMPLETED", refundType: "FULL_REFUND", amount, errorMessage }
 *        and the inquiry then says REFUNDED.
 *   Full UAT cycle checked: init → pay on the hosted page (test wallet + OTP)
 *   → inquiry SUCCESS (amount.value = our amount; the customer's fee is a
 *   separate feeValue) → reverse COMPLETED → inquiry REFUNDED.
 *
 * There is no cancel endpoint: an unpaid transaction simply EXPIRES after
 * 15 minutes. Redirect/webhook JWTs are signature-verified and only trigger
 * a re-check through the inquiry API, which remains the source of truth.
 *
 * Secrets come from the environment only and are never logged.
 */

const REQUEST_TIMEOUT_MS = 15_000;
const PAYMENT_SCOPE = "payment:read payment:write";
const REVERSE_SCOPE = "reverse:write";
const ZAINCASH_HOST_SUFFIX = ".zaincash.iq";
const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

function isTrustedZaincashUrl(value) {
  try {
    const url = new URL(String(value || ""));
    const host = url.hostname.toLowerCase();
    return url.protocol === "https:" && (host === "zaincash.iq" || host.endsWith(ZAINCASH_HOST_SUFFIX));
  } catch {
    return false;
  }
}

export function zaincashConfigFromEnv(env = process.env) {
  const enabled = ["1", "true", "yes", "on"].includes(String(env.ZAINCASH_ENABLED || "").trim().toLowerCase());
  const baseUrl = String(env.ZAINCASH_BASE_URL || "").trim().replace(/\/+$/, "");
  const clientId = String(env.ZAINCASH_CLIENT_ID || "").trim();
  const clientSecret = String(env.ZAINCASH_CLIENT_SECRET || "").trim();
  const apiKey = String(env.ZAINCASH_API_KEY || "").trim();
  // A service category from ZainCash's own example ("Delivery" fits Maslaki);
  // UAT accepts it. Override with ZAINCASH_SERVICE_TYPE if ZainCash asks.
  const serviceType = String(env.ZAINCASH_SERVICE_TYPE || "").trim() || "Delivery";
  const language = ["ar", "en", "ku"].includes(String(env.ZAINCASH_LANGUAGE || "").trim().toLowerCase())
    ? String(env.ZAINCASH_LANGUAGE).trim().toLowerCase()
    : "ar";
  return {
    enabled: enabled && Boolean(isTrustedZaincashUrl(baseUrl) && clientId && clientSecret && apiKey && serviceType),
    baseUrl,
    clientId,
    clientSecret,
    apiKey,
    serviceType,
    language,
    environment: /uat|stage|test/i.test(baseUrl) ? "uat" : "production",
  };
}

/** Verify redirect/webhook tokens before using any claim, as required by ZainCash. */
export function verifyZaincashJwt(token, apiKey) {
  const raw = String(token || "").trim();
  const secret = String(apiKey || "").trim();
  if (!raw || raw.length > 8192 || !secret) return null;
  try {
    const payload = jwt.verify(raw, secret, { algorithms: ["HS256"] });
    return payload && typeof payload === "object" ? payload : null;
  } catch {
    return null;
  }
}

/** Maps a ZainCash inquiry status onto the FIB-style statuses the service uses. */
export function normalizeZaincashStatus(raw) {
  const s = String(raw || "").trim().toUpperCase();
  if (s === "SUCCESS") return "PAID";
  if (s === "FAILED" || s === "EXPIRED") return "DECLINED";
  if (s === "REFUNDED") return "REFUNDED";
  return "UNPAID"; // PENDING, OTP_SENT, CUSTOMER_AUTHENTICATION_REQUIRED, unknown
}

/**
 * Reads (does NOT verify) a JWT's payload and finds the transaction id in it.
 * Safe because callers only use it to decide WHICH payment to re-check.
 */
export function transactionIdFromPayload(payload) {
  if (!payload || typeof payload !== "object") return null;
  const candidates = [
    payload?.data?.transactionId,
    payload?.data?.transactionDetails?.transactionId,
    payload?.transactionId,
    payload?.transactionDetails?.transactionId,
  ];
  return candidates.find((value) => typeof value === "string" && UUID_RE.test(value)) || null;
}

/** Backwards-compatible decoder for diagnostics only. Never use it to process money. */
export function transactionIdFromJwt(token) {
  const parts = String(token || "").split(".");
  if (parts.length !== 3 || String(token).length > 8192) return null;
  try {
    return transactionIdFromPayload(JSON.parse(Buffer.from(parts[1], "base64url").toString("utf8")));
  } catch {
    return null;
  }
}

export function createZaincashClient(config, { fetchImpl = globalThis.fetch, now = () => Date.now() } = {}) {
  const tokens = new Map(); // scope → { token, expiresAt, inFlight }

  async function call(url, init) {
    let res;
    try {
      res = await fetchImpl(url, { ...init, signal: AbortSignal.timeout(REQUEST_TIMEOUT_MS) });
    } catch (error) {
      throw new FibError("ZAINCASH_UNREACHABLE", { retryable: true, providerCode: error?.name || null });
    }
    const text = await res.text().catch(() => "");
    let json = null;
    try {
      json = text ? JSON.parse(text) : null;
    } catch {
      json = null;
    }
    return { status: res.status, json };
  }

  const providerCodeOf = (json) =>
    String(json?.err?.msg || json?.error?.code || json?.error || json?.code || json?.message || "").slice(0, 80) || null;

  async function fetchToken(scope) {
    const { status, json } = await call(`${config.baseUrl}/oauth2/token`, {
      method: "POST",
      headers: { "content-type": "application/x-www-form-urlencoded", accept: "application/json" },
      body: new URLSearchParams({
        grant_type: "client_credentials",
        client_id: config.clientId,
        client_secret: config.clientSecret,
        scope,
      }).toString(),
    });
    if (status !== 200 || !json?.access_token) {
      throw new FibError("ZAINCASH_AUTH_FAILED", { status, providerCode: providerCodeOf(json), retryable: status >= 500 });
    }
    const lifetimeSec = Math.max(10, Number(json.expires_in) || 300);
    tokens.set(scope, { token: json.access_token, expiresAt: now() + Math.max(5, lifetimeSec - 30) * 1000 });
    return json.access_token;
  }

  async function accessToken(scope) {
    const entry = tokens.get(scope);
    if (entry?.token && now() < entry.expiresAt) return entry.token;
    if (entry?.inFlight) return entry.inFlight;
    const inFlight = fetchToken(scope).finally(() => {
      const current = tokens.get(scope);
      if (current) delete current.inFlight;
    });
    tokens.set(scope, { ...(entry || {}), inFlight });
    return inFlight;
  }

  async function authed(scope, method, path, body) {
    const send = async () =>
      call(`${config.baseUrl}${path}`, {
        method,
        headers: {
          authorization: `Bearer ${await accessToken(scope)}`,
          accept: "application/json",
          ...(body ? { "content-type": "application/json" } : {}),
        },
        body: body ? JSON.stringify(body) : undefined,
      });
    let out = await send();
    if (out.status === 401) {
      tokens.delete(scope);
      out = await send();
    }
    return out;
  }

  return {
    enabled: config.enabled,
    environment: config.environment,
    supportsRefund: true,

    /** Starts a wallet payment; the customer pays on ZainCash's hosted page. */
    async initiate({ orderId, amountIqd, successUrl, failureUrl, externalReferenceId = crypto.randomUUID() }) {
      if (!Number.isInteger(amountIqd) || amountIqd <= 0) throw new FibError("ZAINCASH_AMOUNT_INVALID");
      const { status, json } = await authed(PAYMENT_SCOPE, "POST", "/api/v2/payment-gateway/transaction/init", {
        language: config.language,
        externalReferenceId,
        orderId: String(orderId).slice(0, 64),
        serviceType: config.serviceType,
        amount: { value: amountIqd, currency: "IQD" },
        redirectUrls: { successUrl, failureUrl },
      });
      const transactionId = json?.transactionDetails?.transactionId;
      if (status !== 200 || json?.err || !UUID_RE.test(String(transactionId || "")) || !isTrustedZaincashUrl(json?.redirectUrl)) {
        // A 200 with { err } is a definitive rejection; report it as a 4xx.
        throw new FibError("ZAINCASH_INIT_FAILED", {
          status: status === 200 && json?.err ? 400 : status,
          providerCode: providerCodeOf(json) || (status === 200 ? "NO_PAYMENT_ID" : null),
          retryable: status >= 500,
        });
      }
      return {
        paymentId: String(transactionId),
        externalReferenceId,
        redirectUrl: String(json.redirectUrl),
        validUntil: json.expiryTime ? new Date(json.expiryTime) : null,
      };
    },

    /** Current provider status, normalized like the FIB client. */
    async getStatus(paymentId) {
      const { status, json } = await authed(
        PAYMENT_SCOPE,
        "GET",
        `/api/v2/payment-gateway/transaction/inquiry/${encodeURIComponent(paymentId)}`
      );
      if (status === 404) {
        throw new FibError("FIB_PAYMENT_NOT_FOUND", { status, providerCode: providerCodeOf(json) });
      }
      if (status !== 200 || !json?.status) {
        throw new FibError("ZAINCASH_STATUS_FAILED", { status, providerCode: providerCodeOf(json), retryable: true });
      }
      const raw = String(json.status).toUpperCase();
      const details = json.transactionDetails || {};
      const amount = Number(details.amount?.value);
      const normalized = normalizeZaincashStatus(raw);
      const completedAt = json.timeStamps?.completedAt ? new Date(json.timeStamps.completedAt) : null;
      const phone = json.customer?.phone ? String(json.customer.phone) : null;
      return {
        paymentId: String(details.transactionId || paymentId),
        status: normalized,
        rawStatus: raw,
        amountIqd: Number.isFinite(amount) ? amount : null,
        currency: details.amount?.currency ? String(details.amount.currency) : null,
        paidAt: normalized === "PAID" ? completedAt || new Date(now()) : null,
        decliningReason: normalized === "DECLINED" ? (raw === "EXPIRED" ? "PAYMENT_EXPIRATION" : raw) : null,
        declinedAt: normalized === "DECLINED" ? completedAt : null,
        // Wallet number of the payer (masked by the service before storing).
        paidBy: phone ? { name: null, iban: phone } : null,
        reference: details.operationId ? String(details.operationId).slice(0, 64) : null,
        externalReferenceId: details.externalReferenceId ? String(details.externalReferenceId) : null,
        orderId: details.orderId ? String(details.orderId) : null,
      };
    },

    /** Full reversal of a successful payment. */
    async refund(paymentId, reason = "Order could not be completed") {
      const { status, json } = await authed(REVERSE_SCOPE, "POST", "/api/v2/payment-gateway/transaction/reverse", {
        transactionId: String(paymentId),
        reason: String(reason || "refund").replace(/[+,]/g, " ").trim().slice(0, 44),
      });
      // UAT answers 200 { status: "COMPLETED", refundType: "FULL_REFUND", errorMessage: null }.
      const rejected = Boolean(json?.err || json?.errorMessage) || /FAIL|REJECT|DECLIN/i.test(String(json?.status || ""));
      if (status < 200 || status >= 300 || rejected) {
        throw new FibError("ZAINCASH_REFUND_FAILED", {
          status: status >= 200 && status < 300 && rejected ? 400 : status,
          providerCode: providerCodeOf(json) || (json?.errorMessage ? String(json.errorMessage).slice(0, 80) : null),
          retryable: status >= 500,
        });
      }
    },
  };
}
