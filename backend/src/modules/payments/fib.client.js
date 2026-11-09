/**
 * First Iraqi Bank (FIB) online-payment API client.
 *
 * Verified against the FIB stage environment (2026-10-20):
 *   POST {base}/auth/realms/fib-online-shop/protocol/openid-connect/token
 *        (form: grant_type=client_credentials, client_id, client_secret)
 *        → { access_token, expires_in: 60, token_type: "Bearer" }
 *   POST {base}/protected/v1/payments
 *        { monetaryValue: { amount, currency: "IQD" }, statusCallbackUrl,
 *          description, expiresIn: "PT15M" }            → 201
 *        → { paymentId, readableCode, qrCode (data:image/png;base64,…),
 *            validUntil, personalAppLink, businessAppLink, corporateAppLink }
 *        Rejects: amount 0 / fractional (400), expiresIn below the minimum
 *        (EXPIRES_IN_OUT_OF_BOUNDS).
 *   GET  {base}/protected/v1/payments/{id}/status
 *        → { paymentId, status: UNPAID|PAID|DECLINED|REFUND_REQUESTED|REFUNDED,
 *            paidAt, amount: { amount, currency }, decliningReason, declinedAt,
 *            paidBy: { name, iban } }                    (404 PAYMENT_NOT_FOUND)
 *   POST {base}/protected/v1/payments/{id}/cancel → 204 (status turns DECLINED /
 *        PAYMENT_CANCELLATION a few seconds later — never assume it at once)
 *   POST {base}/protected/v1/payments/{id}/refund → 202 (only PAID, only within
 *        24h of payment; poll status until REFUNDED)
 *
 * Secrets come from the environment only and are never logged.
 */

const TOKEN_PATH = "/auth/realms/fib-online-shop/protocol/openid-connect/token";
const REQUEST_TIMEOUT_MS = 12_000;

export class FibError extends Error {
  constructor(code, { status = null, providerCode = null, retryable = false } = {}) {
    super(code);
    this.name = "FibError";
    this.code = code;
    this.httpStatus = status;
    this.providerCode = providerCode;
    this.retryable = retryable;
  }
}

export function fibConfigFromEnv(env = process.env) {
  const enabled = ["1", "true", "yes", "on"].includes(String(env.FIB_ENABLED || "").trim().toLowerCase());
  const baseUrl = String(env.FIB_BASE_URL || "").trim().replace(/\/+$/, "");
  const clientId = String(env.FIB_CLIENT_ID || "").trim();
  const clientSecret = String(env.FIB_CLIENT_SECRET || "").trim();
  return {
    enabled: enabled && Boolean(baseUrl && clientId && clientSecret),
    baseUrl,
    clientId,
    clientSecret,
    /** stage vs production, for display/diagnostics only */
    environment: /stage|uat|test/i.test(baseUrl) ? "stage" : "production",
  };
}

/**
 * @param {ReturnType<typeof fibConfigFromEnv>} config
 * @param {{ fetchImpl?: typeof fetch, now?: () => number }} [options]
 */
export function createFibClient(config, { fetchImpl = globalThis.fetch, now = () => Date.now() } = {}) {
  let token = null;
  let tokenExpiresAt = 0;
  let tokenInFlight = null;

  async function call(url, init) {
    let res;
    try {
      res = await fetchImpl(url, { ...init, signal: AbortSignal.timeout(REQUEST_TIMEOUT_MS) });
    } catch (error) {
      throw new FibError("FIB_UNREACHABLE", { retryable: true, providerCode: error?.name || null });
    }
    const text = await res.text().catch(() => "");
    let json = null;
    if (text) {
      try {
        json = JSON.parse(text);
      } catch {
        json = null;
      }
    }
    return { status: res.status, json };
  }

  function providerCodeOf(json) {
    return (
      (Array.isArray(json?.errors) && json.errors[0]?.code) ||
      json?.error ||
      json?.code ||
      null
    );
  }

  async function fetchToken() {
    const { status, json } = await call(`${config.baseUrl}${TOKEN_PATH}`, {
      method: "POST",
      headers: { "content-type": "application/x-www-form-urlencoded", accept: "application/json" },
      body: new URLSearchParams({
        grant_type: "client_credentials",
        client_id: config.clientId,
        client_secret: config.clientSecret,
      }).toString(),
    });
    if (status !== 200 || !json?.access_token) {
      throw new FibError("FIB_AUTH_FAILED", {
        status,
        providerCode: providerCodeOf(json),
        retryable: status >= 500,
      });
    }
    token = json.access_token;
    // Tokens live 60s; renew 15s early so a request never carries a stale one.
    const lifetimeSec = Math.max(5, Number(json.expires_in) || 60);
    tokenExpiresAt = now() + Math.max(1, lifetimeSec - 15) * 1000;
    return token;
  }

  async function accessToken() {
    if (token && now() < tokenExpiresAt) return token;
    tokenInFlight ??= fetchToken().finally(() => {
      tokenInFlight = null;
    });
    return tokenInFlight;
  }

  async function authed(method, path, body) {
    const send = async () => {
      const bearer = await accessToken();
      return call(`${config.baseUrl}${path}`, {
        method,
        headers: {
          authorization: `Bearer ${bearer}`,
          accept: "application/json",
          ...(body ? { "content-type": "application/json" } : {}),
        },
        body: body ? JSON.stringify(body) : undefined,
      });
    };
    let out = await send();
    if (out.status === 401) {
      // Token expired between check and use: renew once.
      token = null;
      out = await send();
    }
    return out;
  }

  return {
    enabled: config.enabled,
    environment: config.environment,

    /** Creates a 15-minute payment for a whole-IQD amount. */
    async createPayment({ amountIqd, description, callbackUrl }) {
      if (!Number.isInteger(amountIqd) || amountIqd <= 0) {
        throw new FibError("FIB_AMOUNT_INVALID");
      }
      const { status, json } = await authed("POST", "/protected/v1/payments", {
        monetaryValue: { amount: String(amountIqd), currency: "IQD" },
        statusCallbackUrl: callbackUrl,
        description: String(description || "").slice(0, 50) || undefined,
        expiresIn: "PT15M",
      });
      if (status !== 201 && status !== 200) {
        throw new FibError("FIB_CREATE_FAILED", {
          status,
          providerCode: providerCodeOf(json),
          retryable: status >= 500,
        });
      }
      if (!json?.paymentId) throw new FibError("FIB_CREATE_FAILED", { status, providerCode: "NO_PAYMENT_ID" });
      return {
        paymentId: String(json.paymentId),
        readableCode: json.readableCode ? String(json.readableCode) : null,
        qrCode: typeof json.qrCode === "string" ? json.qrCode : null,
        validUntil: json.validUntil ? new Date(json.validUntil) : null,
        personalAppLink: json.personalAppLink || null,
        businessAppLink: json.businessAppLink || null,
        corporateAppLink: json.corporateAppLink || null,
      };
    },

    /** Current provider status, normalized. */
    async getStatus(paymentId) {
      const { status, json } = await authed("GET", `/protected/v1/payments/${encodeURIComponent(paymentId)}/status`);
      if (status === 404) throw new FibError("FIB_PAYMENT_NOT_FOUND", { status, providerCode: providerCodeOf(json) });
      if (status !== 200 || !json?.status) {
        throw new FibError("FIB_STATUS_FAILED", { status, providerCode: providerCodeOf(json), retryable: true });
      }
      const amount = Number(json.amount?.amount);
      return {
        paymentId: String(json.paymentId || paymentId),
        status: String(json.status).toUpperCase(),
        amountIqd: Number.isFinite(amount) ? amount : null,
        currency: json.amount?.currency ? String(json.amount.currency) : null,
        paidAt: json.paidAt ? new Date(json.paidAt) : null,
        decliningReason: json.decliningReason ? String(json.decliningReason) : null,
        declinedAt: json.declinedAt ? new Date(json.declinedAt) : null,
        paidBy: json.paidBy
          ? { name: json.paidBy.name ? String(json.paidBy.name) : null, iban: json.paidBy.iban ? String(json.paidBy.iban) : null }
          : null,
      };
    },

    async cancel(paymentId) {
      const { status, json } = await authed("POST", `/protected/v1/payments/${encodeURIComponent(paymentId)}/cancel`);
      if (status !== 204 && status !== 200 && status !== 202) {
        throw new FibError("FIB_CANCEL_FAILED", { status, providerCode: providerCodeOf(json), retryable: status >= 500 });
      }
    },

    async refund(paymentId) {
      const { status, json } = await authed("POST", `/protected/v1/payments/${encodeURIComponent(paymentId)}/refund`);
      if (status !== 202 && status !== 200 && status !== 204) {
        throw new FibError("FIB_REFUND_FAILED", { status, providerCode: providerCodeOf(json), retryable: status >= 500 });
      }
    },
  };
}
