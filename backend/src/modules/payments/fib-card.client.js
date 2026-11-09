import crypto from "node:crypto";

import { FibError } from "./fib.client.js";

/**
 * FIB card payment gateway (Visa/Mastercard, redirect + 3-D Secure).
 *
 * Verified against UAT (https://uatswitch.fib.iq/ACS24, 2026-10-20):
 *   POST /api/v1/auth/token   {acquirer, dateTime "dd/MM/yyyy HH:mm:ss",
 *        institution, merchantId, orderId, terminalNumber} → {accessToken, expiresIn: 600}
 *        The token is bound to that orderId.
 *   POST /api/v1/payment/initiate (Bearer) {amount "6500", currency "IQD",
 *        orderId, recurringFlag "F", redirectUrl, callbackUrl, clientInfo}
 *        → {redirectUrl (FIB-hosted card page), paymentId}
 *        Re-using an orderId → 403 "Order id already processed".
 *   POST /api/v1/payments/status (Bearer) {orderId, paymentId}
 *        → 404 "No transaction found" until the card is submitted;
 *        → {errorCode "000", paymentData: {status SUCCESS|PENDING|ERROR|FAILED,
 *           returnCode "000", amount "6500", currency, hiddenCardNumber,
 *           authorizationCode, reference, paymentDate}}
 *   Every request carries X-HMAC = hex HMAC-SHA512(secret, JSON of the body
 *   with keys sorted case-insensitively, recursively). There is NO refund or
 *   cancel endpoint for single payments.
 *
 * Secrets come from the environment only and are never logged.
 */

const REQUEST_TIMEOUT_MS = 15_000;

export function fibCardConfigFromEnv(env = process.env) {
  const enabled = ["1", "true", "yes", "on"].includes(String(env.FIB_CARD_ENABLED || "").trim().toLowerCase());
  const config = {
    baseUrl: String(env.FIB_CARD_BASE_URL || "").trim().replace(/\/+$/, ""),
    terminalNumber: String(env.FIB_CARD_TERMINAL_NUMBER || "").trim(),
    institution: String(env.FIB_CARD_INSTITUTION || "").trim(),
    merchantId: String(env.FIB_CARD_MERCHANT_ID || "").trim(),
    acquirer: String(env.FIB_CARD_ACQUIRER || "").trim(),
    hmacSecret: String(env.FIB_CARD_HMAC_SECRET || "").trim(),
  };
  const complete = Object.values(config).every(Boolean);
  return {
    ...config,
    enabled: enabled && complete,
    environment: /uat|stage|test/i.test(config.baseUrl) ? "uat" : "production",
  };
}

/** Keys sorted case-insensitively at every level (FIB's signing rule). */
export function sortKeysDeep(value) {
  if (!value || typeof value !== "object" || Array.isArray(value)) return value;
  return Object.fromEntries(
    Object.keys(value)
      .sort((a, b) => a.toLowerCase().localeCompare(b.toLowerCase()))
      .map((key) => [key, sortKeysDeep(value[key])])
  );
}

export function signBody(body, secret) {
  return crypto.createHmac("sha512", secret).update(JSON.stringify(sortKeysDeep(body))).digest("hex");
}

/** dd/MM/yyyy HH:mm:ss in Baghdad time (what the terminal clock is set to). */
export function gatewayDateTime(date = new Date()) {
  const parts = Object.fromEntries(
    new Intl.DateTimeFormat("en-GB", {
      timeZone: "Asia/Baghdad",
      day: "2-digit",
      month: "2-digit",
      year: "numeric",
      hour: "2-digit",
      minute: "2-digit",
      second: "2-digit",
      hour12: false,
    })
      .formatToParts(date)
      .map((p) => [p.type, p.value])
  );
  const hour = parts.hour === "24" ? "00" : parts.hour;
  return `${parts.day}/${parts.month}/${parts.year} ${hour}:${parts.minute}:${parts.second}`;
}

/** A fresh gateway orderId (unique per payment attempt, ≤ 32 chars). */
export function newGatewayOrderId() {
  return `MSLK${Date.now()}${crypto.randomInt(100, 999)}`;
}

export function createFibCardClient(config, { fetchImpl = globalThis.fetch, now = () => new Date() } = {}) {
  async function post(path, body, bearer = null) {
    const sorted = sortKeysDeep(body);
    let res;
    try {
      res = await fetchImpl(`${config.baseUrl}${path}`, {
        method: "POST",
        headers: {
          "content-type": "application/json",
          accept: "application/json",
          "X-HMAC": signBody(sorted, config.hmacSecret),
          ...(bearer ? { authorization: `Bearer ${bearer}` } : {}),
        },
        body: JSON.stringify(sorted),
        signal: AbortSignal.timeout(REQUEST_TIMEOUT_MS),
      });
    } catch (error) {
      throw new FibError("FIB_CARD_UNREACHABLE", { retryable: true, providerCode: error?.name || null });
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

  async function tokenFor(orderId) {
    const { status, json } = await post("/api/v1/auth/token", {
      acquirer: config.acquirer,
      dateTime: gatewayDateTime(now()),
      institution: config.institution,
      merchantId: config.merchantId,
      orderId,
      terminalNumber: config.terminalNumber,
    });
    if (status !== 200 || !json?.accessToken) {
      throw new FibError("FIB_CARD_AUTH_FAILED", {
        status,
        providerCode: json?.description || json?.errorCode || null,
        retryable: status >= 500,
      });
    }
    return json.accessToken;
  }

  return {
    enabled: config.enabled,
    environment: config.environment,
    supportsRefund: false,

    /** Starts a card payment; the customer pays on the returned FIB page. */
    async initiate({ orderId, amountIqd, redirectUrl, callbackUrl, clientName = null }) {
      if (!Number.isInteger(amountIqd) || amountIqd <= 0) throw new FibError("FIB_AMOUNT_INVALID");
      const token = await tokenFor(orderId);
      const { status, json } = await post(
        "/api/v1/payment/initiate",
        {
          amount: String(amountIqd),
          currency: "IQD",
          orderId,
          recurringFlag: "F",
          redirectUrl,
          callbackUrl,
          ...(clientName ? { clientInfo: { clientName: String(clientName).slice(0, 80) } } : {}),
        },
        token
      );
      if (status !== 200 || !json?.paymentId || !json?.redirectUrl) {
        throw new FibError("FIB_CARD_INITIATE_FAILED", {
          status,
          providerCode: json?.description || json?.errorCode || null,
          retryable: status >= 500,
        });
      }
      return { paymentId: String(json.paymentId), redirectUrl: String(json.redirectUrl) };
    },

    /**
     * Normalized like the FIB online client: UNPAID or PAID — never DECLINED.
     * ERROR/FAILED is only the latest attempt (seen live mid 3-D Secure, and
     * the hosted page lets the customer try again on the same paymentId, which
     * then succeeds), so it comes back as UNPAID + attemptFailed. Only our own
     * window (CARD_WINDOW_MS in the service) closes a card payment.
     */
    async getStatus({ orderId, paymentId }) {
      const token = await tokenFor(orderId);
      const { status, json } = await post("/api/v1/payments/status", { orderId, paymentId }, token);
      if (status === 404) {
        return { paymentId, status: "UNPAID", amountIqd: null, currency: null };
      }
      if (status !== 200 || !json) {
        throw new FibError("FIB_CARD_STATUS_FAILED", {
          status,
          providerCode: json?.description || json?.errorCode || null,
          retryable: true,
        });
      }
      const data = json.paymentData || {};
      const raw = String(data.status || "").toUpperCase();
      const ok = raw === "SUCCESS" && String(data.returnCode || "") === "000" && String(json.errorCode || "000") === "000";
      const amount = Number(data.amount);
      const failed = raw === "ERROR" || raw === "FAILED" || (raw === "SUCCESS" && !ok);
      return {
        paymentId: String(data.paymentId || paymentId),
        status: ok ? "PAID" : "UNPAID",
        amountIqd: Number.isFinite(amount) ? amount : null,
        currency: data.currency ? String(data.currency) : null,
        paidAt: ok ? new Date(now()) : null,
        decliningReason: null,
        attemptFailed: failed ? String(data.codeDescription || json.description || raw || "FAILED").slice(0, 40) : null,
        paidBy: null,
        cardMasked: data.hiddenCardNumber ? String(data.hiddenCardNumber).slice(0, 32) : null,
        authorizationCode: data.authorizationCode ? String(data.authorizationCode).slice(0, 32) : null,
        reference: data.reference ? String(data.reference).slice(0, 64) : null,
      };
    },
  };
}
