import * as repo from "./payments.repo.js";
import { createFibCardClient, fibCardConfigFromEnv } from "./fib-card.client.js";
import { createFibClient, fibConfigFromEnv } from "./fib.client.js";
import { createPaymentsService } from "./payments.service.js";
import {
  createZaincashClient,
  transactionIdFromPayload,
  verifyZaincashJwt,
  zaincashConfigFromEnv,
} from "./zaincash.client.js";
import { AppError } from "../../shared/utils/errors.js";

let service = null;

function defaultService() {
  if (service) return service;
  const fib = createFibClient(fibConfigFromEnv());
  service = createPaymentsService({
    repo,
    fib,
    card: createFibCardClient(fibCardConfigFromEnv()),
    zaincash: createZaincashClient(zaincashConfigFromEnv()),
    orders: {
      previewOrder: async (...args) => (await import("../orders/orders.service.js")).previewOrder(...args),
      createPrepaidOrderGroup: async (...args) =>
        (await import("../orders/orders.service.js")).createPrepaidOrderGroup(...args),
    },
    notify: async (n) => (await import("../notifications/notifications.repo.js")).createNotification(n),
  });
  return service;
}

/** Test seam. */
export function __setPaymentsServiceForTests(value) {
  service = value;
}

export function paymentsService() {
  return defaultService();
}

/** Where FIB should call us back (public HTTPS base of this API). */
function callbackBaseUrl(req) {
  const configured = String(process.env.PUBLIC_API_BASE_URL || "").trim();
  const raw = configured || `${req.protocol}://${req.get("host")}`;
  let url;
  try {
    url = new URL(raw);
  } catch {
    throw new AppError("PAYMENT_CALLBACK_BASE_URL_INVALID", { status: 503 });
  }
  const isLocal = ["localhost", "127.0.0.1", "::1"].includes(url.hostname);
  if (url.protocol !== "https:" && !isLocal) {
    throw new AppError("PAYMENT_CALLBACK_BASE_URL_HTTPS_REQUIRED", { status: 503 });
  }
  if (!configured && String(process.env.NODE_ENV || "").toLowerCase() === "production") {
    throw new AppError("PAYMENT_CALLBACK_BASE_URL_REQUIRED", { status: 503 });
  }
  return url.origin;
}

export async function methods(_req, res, next) {
  try {
    return res.json(defaultService().availableMethods());
  } catch (error) {
    return next(error);
  }
}

/** POST /api/payments/checkout { method: "fib", idempotencyKey, order: {...cart payload} } */
export async function startCheckout(req, res, next) {
  try {
    const body = req.body || {};
    const out = await defaultService().startCheckout(req.userId, {
      method: body.method,
      idempotencyKey: body.idempotencyKey,
      order: body.order,
      callbackBaseUrl: callbackBaseUrl(req),
    });
    return res.status(201).json({ checkout: out });
  } catch (error) {
    return next(error);
  }
}

export async function getCheckout(req, res, next) {
  try {
    const out = await defaultService().getCheckout(req.userId, String(req.params.publicId));
    return res.json({ checkout: out });
  } catch (error) {
    return next(error);
  }
}

export async function cancelCheckout(req, res, next) {
  try {
    const out = await defaultService().cancelCheckout(req.userId, String(req.params.publicId));
    return res.json({ checkout: out });
  } catch (error) {
    return next(error);
  }
}

/**
 * POST /api/payments/fib/callback/:publicId/:token — called by FIB. Always 200
 * (FIB only needs an ack); the token gates whether we re-check, and the
 * re-check itself asks FIB for the truth.
 */
export async function fibCallback(req, res) {
  res.status(200).json({ ok: true });
  defaultService()
    .handleCallback(String(req.params.publicId), String(req.params.token))
    .catch((error) => console.warn("[payments] callback sync failed:", error?.code || error?.message));
}

/**
 * GET /api/payments/card/return/:publicId — where FIB's card page sends the
 * customer back. Re-checks the payment and tells them to return to the app.
 */
export async function cardReturn(req, res) {
  const row = await repo.getByPublicId(String(req.params.publicId)).catch(() => null);
  if (row) {
    defaultService()
      .syncCheckout(row.id)
      .catch((error) => console.warn("[payments] card return sync failed:", error?.code || error?.message));
  }
  res.setHeader("Cache-Control", "no-store");
  // Static page: allow only its own inline style (the app-wide CSP drops it).
  res.setHeader("Content-Security-Policy", "default-src 'none'; style-src 'unsafe-inline'; frame-ancestors 'none'");
  res.type("html").send(`<!doctype html><html lang="ar" dir="rtl"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>مسلكي</title>
<style>body{font-family:system-ui,sans-serif;background:#f6f3ec;color:#0b2440;display:flex;min-height:100vh;align-items:center;justify-content:center;margin:0}
.c{background:#fff;border-radius:18px;padding:28px 22px;max-width:360px;text-align:center;box-shadow:0 6px 24px #0001}</style></head>
<body><div class="c"><h2>تمّت خطوة البطاقة ✅</h2><p>ارجع لتطبيق مسلكي، راح يتأكد الدفع ويوصل طلبك للمتجر تلقائياً.</p>
<p style="color:#5b6470;font-size:13px">You can close this page and return to the Maslaki app.</p></div></body></html>`);
}

/**
 * GET /api/payments/zaincash/return/:publicId?result=success|failure&token=JWT
 * Where ZainCash's page sends the customer back. The HS256 token is verified,
 * then the inquiry API remains the source of truth for the payment result.
 */
export async function zaincashReturn(req, res) {
  let row = null;
  const config = zaincashConfigFromEnv();
  const payload = verifyZaincashJwt(req.query?.token, config.apiKey);
  const transactionId = transactionIdFromPayload(payload);
  if (transactionId) {
    try {
      row = await defaultService().handleZaincashHint({
        publicId: String(req.params.publicId),
        transactionId,
      });
    } catch (error) {
      console.warn("[payments] zaincash return sync failed:", error?.code || error?.message);
    }
  }
  const status = String(row?.status || "");
  const ok = ["paid", "creating_order", "order_created"].includes(status);
  const failed = ["declined", "cancelled"].includes(status);
  const title = ok ? "تم الدفع بزين كاش ✅" : failed ? "ما اكتمل الدفع" : "نتحقق من الدفع…";
  const body = ok
    ? "ارجع لتطبيق مسلكي، طلبك راح يوصل للمتجر تلقائياً."
    : failed
      ? "ما انسحب منك أي مبلغ. ارجع لتطبيق مسلكي وحاول مرة ثانية."
      : "ارجع لتطبيق مسلكي، راح يتأكد الدفع تلقائياً خلال لحظات.";
  res.setHeader("Cache-Control", "no-store");
  res.setHeader("Content-Security-Policy", "default-src 'none'; style-src 'unsafe-inline'; frame-ancestors 'none'");
  res.type("html").send(`<!doctype html><html lang="ar" dir="rtl"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>مسلكي</title>
<style>body{font-family:system-ui,sans-serif;background:#f6f3ec;color:#0b2440;display:flex;min-height:100vh;align-items:center;justify-content:center;margin:0}
.c{background:#fff;border-radius:18px;padding:28px 22px;max-width:360px;text-align:center;box-shadow:0 6px 24px #0001}</style></head>
<body><div class="c"><h2>${title}</h2><p>${body}</p>
<p style="color:#5b6470;font-size:13px">You can close this page and return to the Maslaki app.</p></div></body></html>`);
}

/**
 * POST /api/payments/zaincash/webhook { webhook_token } — production only,
 * registered by ZainCash. A verified JWT only tells us which payment to
 * re-check; the inquiry API remains the source of truth.
 */
export async function zaincashWebhook(req, res) {
  const config = zaincashConfigFromEnv();
  const payload = verifyZaincashJwt(req.body?.webhook_token, config.apiKey);
  const transactionId = transactionIdFromPayload(payload);
  if (!transactionId) return res.status(401).json({ ok: false });
  res.status(200).json({ ok: true });
  defaultService()
    .handleZaincashHint({ transactionId })
    .catch((error) => console.warn("[payments] zaincash webhook sync failed:", error?.code || error?.message));
}

const ADMIN_STATUSES = [
  "awaiting_payment",
  "paid",
  "creating_order",
  "order_created",
  "cancelled",
  "declined",
  "refund_pending",
  "refunded",
  "needs_review",
];

export async function adminList(req, res, next) {
  try {
    const status = ADMIN_STATUSES.includes(req.query?.status) ? req.query.status : null;
    const rows = await repo.listForAdmin({ status, limit: req.query?.limit, offset: req.query?.offset });
    return res.json({ items: rows });
  } catch (error) {
    return next(error);
  }
}

export async function adminSync(req, res, next) {
  try {
    const row = await repo.getByPublicId(String(req.params.publicId));
    if (!row) return res.status(404).json({ message: "PAYMENT_NOT_FOUND" });
    const out = await defaultService().syncCheckout(row.id);
    const { qr_code, callback_token, checkout_payload, ...safe } = out || {};
    return res.json({ item: safe });
  } catch (error) {
    return next(error);
  }
}
