import compression from "compression";
import cors from "cors";
import express from "express";
import fs from "fs";

import { getDbFailoverState, q } from "./config/db.js";
import { env } from "./config/env.js";
import { redisHealthSnapshot } from "./config/redis.js";
import {
  getSupabaseRealtimeReadiness,
  getSupabaseRealtimeStatus,
} from "./config/supabase.js";
import { adminRouter } from "./modules/admin/admin.routes.js";
import { budgetRouter, recipesRouter, budgetRecipesAdminRouter } from "./modules/budget-recipes/routes.js";
import { assistantRouter } from "./modules/assistant/assistant.routes.js";
import { mimoRouter } from "./modules/mimo/mimo.routes.js";
import { paymentsRouter } from "./modules/payments/payments.routes.js";
import { authRouter } from "./modules/auth/auth.routes.js";
import { behaviorRouter } from "./modules/behavior/behavior.routes.js";
import { getUserPublicById } from "./modules/auth/auth.repo.js";
import { carsRouter } from "./modules/cars/cars.routes.js";
import { commerceRouter } from "./modules/commerce/commerce.routes.js";
import { companyRouter } from "./modules/company/company.routes.js";
import { couponsRouter } from "./modules/coupons/coupons.routes.js";
import { deliveryRouter } from "./modules/delivery/delivery.routes.js";
import { parcelsAdminRouter, parcelsCourierRouter, parcelsRouter } from "./modules/parcels/parcels.js";
import { accountantRouter } from "./modules/accountant/accountant.routes.js";
import { feedRouter } from "./modules/feed/feed.routes.js";
import { hrRouter } from "./modules/hr/hr.routes.js";
import { jobsRouter } from "./modules/jobs/jobs.routes.js";
import {
  merchantsRouter,
} from "./modules/merchants/merchants.routes.js";
import * as merchantsController from "./modules/merchants/merchants.controller.js";
import * as catalogSearchController from "./modules/search/search.controller.js";
import { notificationsRouter } from "./modules/notifications/notifications.routes.js";
import {
  openMarketAdminRouter,
  openMarketRouter,
} from "./modules/open-market/open-market.routes.js";
import { getPushConfigStatus, getPushTokenPresence } from "./modules/notifications/notifications.repo.js";
import { liveCartsRouter } from "./modules/live-carts/live-carts.routes.js";
import { ordersRouter } from "./modules/orders/orders.routes.js";
import { ownerRouter } from "./modules/owner/owner.routes.js";
import * as adminOpsController from "./modules/admin/admin.ops.controller.js";
import {
  paidUpgradesAdminRouter,
  paidUpgradesRouter,
} from "./modules/paid-upgrades/paid-upgrades.routes.js";
import { pharmacyRouter } from "./modules/pharmacy/pharmacy.routes.js";
import { subscriptionsAdminRouter } from "./modules/subscriptions/subscriptions.routes.js";
import { productsRouter } from "./modules/products/products.routes.js";
import { realtimeRouter } from "./modules/realtime/realtime.routes.js";
import { securityRouter } from "./modules/security/security.routes.js";
import {
  realEstateAdminRouter,
  realEstateRouter,
} from "./modules/real-estate/real-estate.routes.js";
import {
  servicesAdminRouter,
  servicesProviderRouter,
  servicesPublicRouter,
  servicesRequestsRouter,
  servicesReviewsRouter,
} from "./modules/services/services.routes.js";
import {
  sectionAvailabilityAdminRouter,
  sectionAvailabilityPublicRouter,
} from "./modules/sections/sections.routes.js";
import { taxiRouter } from "./modules/taxi/taxi.routes.js";
import { settingsPublicRouter } from "./modules/settings/settings.routes.js";
import { supportRouter } from "./modules/support/support.routes.js";
import { staffRouter } from "./modules/employees/staff.routes.js";
import { guidesRouter } from "./modules/guides/guides.routes.js";
import { gamesRouter } from "./modules/games/games.routes.js";
import { accountRouter, usersRouter } from "./modules/users/users.routes.js";
import { optionalAuth, requireAuth } from "./shared/middleware/auth.middleware.js";
import { createOpsRouter } from "./ops/routes/ops.routes.js";
import { createOpsWebhooksRouter } from "./ops/routes/opsWebhooks.routes.js";
import { attachDatadogRequestMetrics } from "./ops/tools/datadogTool.js";
import {
  errorHandler,
  jsonSyntaxErrorHandler,
  notFoundHandler,
} from "./shared/middleware/error.middleware.js";
import { createRateLimiter } from "./shared/middleware/rate-limit.middleware.js";
import {
  requestLogger,
  withRequestContext,
} from "./shared/middleware/request-context.middleware.js";
import { sanitizeInputMiddleware } from "./shared/middleware/input-sanitize.middleware.js";
import { attachOptionalAuth } from "./shared/middleware/optional-auth.middleware.js";
import { firewallGuard } from "./shared/middleware/firewall.middleware.js";
import { securityHeaders } from "./shared/middleware/security.middleware.js";
import { activityAuditMiddleware } from "./shared/middleware/activity-audit.middleware.js";
import { getRequestSigningRuntimeStatus } from "./modules/security/security.service.js";
import { getUploadRuntimeStatus } from "./shared/utils/upload.js";
import { buildRtcConfigForUser, getRtcConfigStatus } from "./shared/utils/rtc-config.js";
import {
  streamConfigHealth,
  classifyStreamConfig,
} from "./modules/feed/feed.stream-config.js";
import {
  missingImagePng,
  resolveUploadFilePath,
  uploadsDir,
} from "./shared/utils/uploads.js";
import {
  buildTransientRealtimeProbeFailure,
  resolveRealtimeProbeWithinDeadline,
} from "./shared/utils/realtime-readiness.js";

export const app = express();

const HEALTH_REALTIME_CACHE_TTL_MS = 2 * 60_000;
const HEALTH_REALTIME_FAILURE_CACHE_TTL_MS = 15_000;
const HEALTH_REALTIME_INITIAL_WAIT_MS = 250;
const HEALTH_REALTIME_REFRESH_DEADLINE_MS = 7_500;
const HEALTH_REALTIME_PENDING_MAX_AGE_MS =
  HEALTH_REALTIME_REFRESH_DEADLINE_MS + 1_000;
let healthRealtimeReadinessValue = null;
let healthRealtimeReadinessExpiresAt = 0;
let healthRealtimeReadinessUpdatedAt = 0;
let healthRealtimeReadinessPending = null;
let healthRealtimeReadinessPendingStartedAt = 0;

function buildRealtimeProbeFailure(reason, error = null) {
  const status = getSupabaseRealtimeStatus();
  return buildTransientRealtimeProbeFailure({
    reason,
    status,
    error,
  });
}

function withRealtimeProbeMetadata(value, { cached, stale, refreshing }) {
  return {
    ...value,
    probe: {
      cached,
      stale,
      refreshing,
      checkedAt:
        healthRealtimeReadinessUpdatedAt > 0
          ? new Date(healthRealtimeReadinessUpdatedAt).toISOString()
          : null,
    },
  };
}

function startHealthRealtimeReadinessRefresh() {
  const startedAt = Date.now();
  if (
    healthRealtimeReadinessPending &&
    startedAt - healthRealtimeReadinessPendingStartedAt <
      HEALTH_REALTIME_PENDING_MAX_AGE_MS
  ) {
    return healthRealtimeReadinessPending;
  }

  // A provider promise must never pin the cache in `refreshing` forever. The
  // bounded wrapper below normally settles it, while this guard also recovers
  // from a stale promise left behind by an interrupted runtime/provider call.
  healthRealtimeReadinessPending = null;
  healthRealtimeReadinessPendingStartedAt = startedAt;

  // The Supabase readiness probe performs real authorization writes. Keep one
  // probe in flight and cache its result so health endpoints never amplify a
  // transient provider slowdown into a request storm.
  const providerProbe = Promise.resolve()
    .then(() => getSupabaseRealtimeReadiness())
    .catch((error) =>
      buildRealtimeProbeFailure(
        error?.code === "REALTIME_TIMEOUT"
          ? "realtime_probe_timeout"
          : "realtime_probe_failed",
        error
      )
    );
  const pending = resolveRealtimeProbeWithinDeadline(providerProbe, {
    timeoutMs: HEALTH_REALTIME_REFRESH_DEADLINE_MS,
    onTimeout: () => buildRealtimeProbeFailure("realtime_probe_timeout"),
  })
    .then((value) => {
      const now = Date.now();
      healthRealtimeReadinessValue = value;
      healthRealtimeReadinessUpdatedAt = now;
      healthRealtimeReadinessExpiresAt =
        now +
        (value?.ok === true
          ? HEALTH_REALTIME_CACHE_TTL_MS
          : HEALTH_REALTIME_FAILURE_CACHE_TTL_MS);
      return value;
    });
  healthRealtimeReadinessPending = pending;
  void pending.finally(() => {
    if (healthRealtimeReadinessPending === pending) {
      healthRealtimeReadinessPending = null;
      healthRealtimeReadinessPendingStartedAt = 0;
    }
  });
  return pending;
}

async function waitForInitialRealtimeProbe(pending) {
  let timer = null;
  try {
    return await Promise.race([
      pending.then((value) => ({ timedOut: false, value })),
      new Promise((resolve) => {
        timer = setTimeout(
          () => resolve({ timedOut: true, value: null }),
          HEALTH_REALTIME_INITIAL_WAIT_MS
        );
        timer.unref?.();
      }),
    ]);
  } finally {
    if (timer) clearTimeout(timer);
  }
}

async function getHealthRealtimeReadiness({ waitForInitial = true } = {}) {
  const now = Date.now();
  if (
    healthRealtimeReadinessValue != null &&
    now < healthRealtimeReadinessExpiresAt
  ) {
    return withRealtimeProbeMetadata(healthRealtimeReadinessValue, {
      cached: true,
      stale: false,
      refreshing: false,
    });
  }

  if (healthRealtimeReadinessValue != null) {
    startHealthRealtimeReadinessRefresh();
    return withRealtimeProbeMetadata(healthRealtimeReadinessValue, {
      cached: true,
      stale: true,
      refreshing: true,
    });
  }

  const pending = startHealthRealtimeReadinessRefresh();
  if (!waitForInitial) {
    return withRealtimeProbeMetadata(
      buildRealtimeProbeFailure("realtime_probe_refreshing"),
      { cached: false, stale: false, refreshing: true }
    );
  }
  const result = await waitForInitialRealtimeProbe(pending);
  if (!result.timedOut) {
    return withRealtimeProbeMetadata(result.value, {
      cached: false,
      stale: false,
      refreshing: false,
    });
  }

  // A provider probe can occasionally finish just after the bounded wait.
  // Keep serving the last known-good result while the single refresh remains
  // in flight. This prevents an idle service from returning a one-off 503 on
  // the first readiness request without masking a known failed probe.
  if (healthRealtimeReadinessValue?.ok === true) {
    return withRealtimeProbeMetadata(healthRealtimeReadinessValue, {
      cached: true,
      stale: true,
      refreshing: true,
    });
  }

  // Do not let a third-party readiness probe hang /ready or /health/details.
  // The in-flight probe continues and populates the cache for the next request.
  return withRealtimeProbeMetadata(
    buildRealtimeProbeFailure("realtime_probe_timeout"),
    { cached: false, stale: false, refreshing: true }
  );
}

function normalizeRateLimitPath(req) {
  const raw = String(req.originalUrl || req.url || req.path || "").trim();
  const withoutQuery = raw.split("?")[0] || "";
  if (withoutQuery.startsWith("/api/v1/")) {
    return withoutQuery.replace(/^\/api\/v1\//, "/api/");
  }
  if (withoutQuery === "/api/v1") return "/api";
  if (withoutQuery.startsWith("/api/")) return withoutQuery;
  if (withoutQuery.startsWith("/")) return `/api${withoutQuery}`;
  return `/api/${withoutQuery}`;
}

function isPublicCatalogPath(path) {
  if (path === "/api/merchants") return true;
  if (path === "/api/merchants/activities") return true;
  if (path === "/api/merchants/discovery/options") return true;
  if (path === "/api/catalog-search/suggest") return true;
  if (path === "/api/catalog-search/products") return true;
  if (path === "/api/catalog-search/lookup") return true;
  return /^\/api\/merchants\/\d+(?:\/(?:products|categories))?$/.test(path);
}

function shouldSkipGlobalRateLimit(req) {
  if (req.method !== "GET") return false;
  if (Number(req.userId) > 0 || Number(req.authUserId) > 0) return false;
  return isPublicCatalogPath(normalizeRateLimitPath(req));
}

function shouldCompress(req, res) {
  const contentType = String(res.getHeader("Content-Type") || "");
  if (contentType.includes("text/event-stream")) return false;
  if (req.path.includes("/stream")) return false;
  return compression.filter(req, res);
}

function captureJsonRawBody(req, res, buf) {
  if (buf && buf.length > 0) {
    req.rawBody = Buffer.from(buf);
  }
}

function setUploadResponseHeaders(res, filePath) {
  res.setHeader("X-Content-Type-Options", "nosniff");
  res.setHeader("Cross-Origin-Resource-Policy", "cross-origin");
  const safeInlineExtRe =
    /\.(?:png|jpe?g|webp|gif|mp4|mov|webm|mkv|3gp|m4a|aac|mp3|wav|ogg|opus|pdf)$/i;
  if (!safeInlineExtRe.test(String(filePath || ""))) {
    res.setHeader("Content-Disposition", "attachment");
  }
}

function setNoStoreHeaders(res) {
  res.setHeader("Cache-Control", "no-store, private");
  res.setHeader("Pragma", "no-cache");
}

function encodeHtml(value) {
  return String(value || "")
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&#39;");
}

function parseAppLinkFingerprints() {
  return String(process.env.ANDROID_APP_LINKS_SHA256_CERTS || "")
    .split(/[,\n]/)
    .map((value) => value.trim().toUpperCase())
    .filter((value) => /^[0-9A-F]{2}(?::[0-9A-F]{2}){31}$/.test(value));
}

function buildReelIntentUrl(reelId, canonicalUrl) {
  const fallback = encodeURIComponent(canonicalUrl);
  return `intent://open/reel/${Number(reelId)}#Intent;scheme=maslaki-user;package=com.maslaki.user;S.browser_fallback_url=${fallback};end`;
}

function sendReelOpenPage(req, res) {
  const reelId = Number(req.params.reelId);
  if (!Number.isInteger(reelId) || reelId <= 0) {
    return res.status(404).send("Not found");
  }
  const canonicalUrl = `${req.protocol}://${req.get("host")}/r/${reelId}`;
  const intentUrl = buildReelIntentUrl(reelId, canonicalUrl);
  const appSchemeUrl = `maslaki-user://open/reel/${reelId}`;
  res
    .status(200)
    .set("Content-Type", "text/html; charset=utf-8")
    .set("Cache-Control", "public, max-age=300")
    .send(`<!doctype html>
<html lang="ar" dir="rtl">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>فتح الريل - مسلكي</title>
  <meta property="og:type" content="video.other">
  <meta property="og:title" content="ريل على مسلكي">
  <meta property="og:url" content="${encodeHtml(canonicalUrl)}">
  <script>
    window.location.replace(${JSON.stringify(intentUrl)});
    setTimeout(function () {
      window.location.href = ${JSON.stringify(appSchemeUrl)};
    }, 700);
  </script>
</head>
<body style="margin:0;background:#081724;color:#fff;font-family:system-ui,-apple-system,Segoe UI,sans-serif;display:grid;min-height:100vh;place-items:center;text-align:center">
  <main style="padding:24px;max-width:420px">
    <h1 style="font-size:22px;margin:0 0 12px">فتح الريل في تطبيق مسلكي</h1>
    <p style="opacity:.78;margin:0 0 20px">إذا لم يفتح التطبيق تلقائياً اضغط الزر.</p>
    <a href="${encodeHtml(intentUrl)}" style="display:inline-block;background:#f6c343;color:#07111d;text-decoration:none;font-weight:800;border-radius:999px;padding:12px 18px">فتح الريل</a>
  </main>
</body>
</html>`);
}

// Catalog search is public (guests search before login) and keystroke-driven,
// so it gets its own per-client ceilings instead of the global limiter.
const catalogSuggestRateLimiter = createRateLimiter({
  windowMs: 60_000,
  maxRequests: 300,
  keyPrefix: "catalog-search-suggest",
  backend: "local",
});
const catalogSearchRateLimiter = createRateLimiter({
  windowMs: 60_000,
  maxRequests: 120,
  keyPrefix: "catalog-search-products",
});

function registerPublicCatalogRoutes(prefix = "/api") {
  app.get(
    `${prefix}/catalog-search/suggest`,
    catalogSuggestRateLimiter,
    catalogSearchController.suggest
  );
  app.get(
    `${prefix}/catalog-search/products`,
    catalogSearchRateLimiter,
    catalogSearchController.searchProducts
  );
  app.get(
    `${prefix}/catalog-search/lookup`,
    catalogSearchRateLimiter,
    catalogSearchController.lookup
  );
  app.get(`${prefix}/merchants`, merchantsController.list);
  app.get(`${prefix}/merchants/activities`, merchantsController.listActivities);
  app.get(
    `${prefix}/merchants/discovery/options`,
    merchantsController.listActivityDiscoveryOptions
  );
  app.get(`${prefix}/merchants/:merchantId(\\d+)`, merchantsController.getById);
  app.get(
    `${prefix}/merchants/:merchantId(\\d+)/products`,
    merchantsController.listProducts
  );
  app.get(
    `${prefix}/merchants/:merchantId(\\d+)/categories`,
    merchantsController.listCategories
  );
}

function mountApiSurface(prefix = "/api") {
  app.use(`${prefix}/auth`, authRouter);
  app.use(`${prefix}/users`, usersRouter);
  app.use(`${prefix}/account`, accountRouter);
  app.use(`${prefix}/admin/budget-recipes`, budgetRecipesAdminRouter);
  app.use(`${prefix}/budget`, budgetRouter);
  app.use(`${prefix}/recipes`, recipesRouter);
  app.use(`${prefix}/admin`, adminRouter);
  app.use(`${prefix}/merchants`, merchantsRouter);
  app.use(`${prefix}/owner`, ownerRouter);
  app.use(`${prefix}/orders`, ordersRouter);
  app.use(`${prefix}/live-carts`, liveCartsRouter);
  // Parcel delivery: couriers under /delivery (delivery surface), before the delivery router.
  app.use(`${prefix}/delivery/parcels`, parcelsCourierRouter);
  app.use(`${prefix}/parcels`, parcelsRouter);
  app.use(`${prefix}/delivery`, deliveryRouter);
  app.use(`${prefix}/notifications`, notificationsRouter);
  app.use(`${prefix}/open-market`, openMarketRouter);
  app.use(`${prefix}/paid-upgrades`, paidUpgradesRouter);
  app.use(`${prefix}/coupons`, couponsRouter);
  app.use(`${prefix}/assistant`, assistantRouter);
  app.use(`${prefix}/mimo`, mimoRouter);
  app.use(`${prefix}/payments`, paymentsRouter);
  app.use(`${prefix}/cars`, carsRouter);
  app.use(`${prefix}/behavior`, behaviorRouter);
  app.use(`${prefix}/taxi`, taxiRouter);
  app.use(`${prefix}/real-estate`, realEstateRouter);
  app.use(`${prefix}/sections`, sectionAvailabilityPublicRouter);
  app.use(`${prefix}/settings`, settingsPublicRouter);
  app.use(`${prefix}/support`, supportRouter);
  app.use(`${prefix}/staff`, staffRouter);
  app.use(`${prefix}/guides`, guidesRouter);
  app.use(`${prefix}/games`, gamesRouter);
  app.use(`${prefix}/services/public`, servicesPublicRouter);
  app.use(`${prefix}/services/provider`, servicesProviderRouter);
  app.use(`${prefix}/services/requests`, servicesRequestsRouter);
  app.use(`${prefix}/services/reviews`, servicesReviewsRouter);
  app.use(`${prefix}/pharmacy`, pharmacyRouter);
  app.use(`${prefix}/products`, productsRouter);
  app.use(`${prefix}/realtime`, realtimeRouter);
  app.use(`${prefix}/security`, securityRouter);
  app.use(`${prefix}/feed`, feedRouter);
  app.use(`${prefix}/jobs`, jobsRouter);
  app.use(`${prefix}/company`, companyRouter);
  app.use(`${prefix}/hr`, hrRouter);
  app.use(`${prefix}/accountant`, accountantRouter);
  // optionalAuth: the app always sends its token, so crashes are tied to the
  // user/role; an invalid token still records the crash anonymously.
  app.post(
    `${prefix}/system/crash-events`,
    optionalAuth,
    adminOpsController.reportCrashEvent
  );
  // WebRTC TURN/ICE config for in-app calls. Authenticated so TURN credentials
  // (and their cost) are never handed to anonymous callers.
  app.get(`${prefix}/system/rtc-config`, requireAuth, async (req, res, next) => {
    try {
      res.json(await buildRtcConfigForUser(req.userId));
    } catch (e) {
      next(e);
    }
  });
  app.use(`${prefix}/commerce`, commerceRouter);
  app.use(prefix, commerceRouter);
  app.use(`${prefix}/admin/paid-upgrades`, paidUpgradesAdminRouter);
  app.use(`${prefix}/admin/open-market`, openMarketAdminRouter);
  app.use(`${prefix}/admin/parcels`, parcelsAdminRouter);
  app.use(`${prefix}/admin/merchant-subscriptions`, subscriptionsAdminRouter);
  app.use(`${prefix}/admin/real-estate`, realEstateAdminRouter);
  app.use(`${prefix}/admin/services`, servicesAdminRouter);
  app.use(`${prefix}/admin/sections`, sectionAvailabilityAdminRouter);
  app.get(`${prefix}/me`, requireAuth, async (req, res, next) => {
    try {
      const user = await getUserPublicById(req.userId);
      res.json({ user });
    } catch (e) {
      next(e);
    }
  });
  app.get(`${prefix}/users/me`, requireAuth, async (req, res, next) => {
    try {
      const user = await getUserPublicById(req.userId);
      res.json({ user });
    } catch (e) {
      next(e);
    }
  });
}

app.set("trust proxy", true);
app.disable("x-powered-by");

const corsOrigins = env.corsOrigins;
const allowAllOrigins =
  !env.isProduction &&
  (corsOrigins.length === 0 || corsOrigins.includes("*"));

app.use(withRequestContext);
app.use(requestLogger({ enabled: env.logHttpRequests }));
app.use(attachDatadogRequestMetrics());
app.use(securityHeaders);
app.use(firewallGuard({ stage: "pre" }));
app.use(
  compression({
    filter: shouldCompress,
    threshold: 1024,
    level: 6,
  })
);
app.use(attachOptionalAuth);
app.use(
  cors({
    origin(origin, callback) {
      if (!origin || allowAllOrigins || corsOrigins.includes(origin)) {
        callback(null, true);
        return;
      }

      const error = new Error("CORS_NOT_ALLOWED");
      error.status = 403;
      callback(error);
    },
    credentials: true,
    methods: ["GET", "POST", "PUT", "PATCH", "DELETE", "OPTIONS"],
    allowedHeaders: [
      "Content-Type",
      "Authorization",
      "X-Request-Id",
      "X-Device-Id",
      "X-Installation-Id",
      "X-Client-Platform",
      "X-App-Flavor",
      "X-App-Version",
      "X-Device-Model",
      "X-Request-Timestamp",
      "X-Request-Nonce",
      "X-Request-Signature",
      "X-Request-Key-Id",
    ],
  })
);
registerPublicCatalogRoutes("/api");
registerPublicCatalogRoutes("/api/v1");
app.use(
  createRateLimiter({
    windowMs: env.rateLimitWindowMs,
    maxRequests: Math.max(env.rateLimitMaxRequests, env.globalRateLimitFloor),
    keyPrefix: "api",
    skip: shouldSkipGlobalRateLimit,
    // This high-ceiling guard protects each process from bursts without adding
    // a Redis round trip to every app request. Sensitive routes such as auth
    // keep their dedicated distributed limiter below.
    backend: "local",
  })
);
app.use(activityAuditMiddleware());
// ZainCash webhooks are tiny JWT envelopes. Parse them before the global JSON
// middleware with a strict cap, so an unauthenticated sender cannot make the
// process buffer the app-wide upload-sized body limit.
app.use(
  ["/api/payments/zaincash/webhook", "/api/v1/payments/zaincash/webhook"],
  createRateLimiter({
    windowMs: 60 * 1000,
    maxRequests: 120,
    keyPrefix: "zaincash-webhook-preparse",
  }),
  express.json({ limit: "64kb", verify: captureJsonRawBody }),
);
app.use(
  express.json({
    limit: env.jsonBodyLimit,
    verify: captureJsonRawBody,
  })
);
app.use(express.urlencoded({ extended: true, limit: env.jsonBodyLimit }));
app.use(jsonSyntaxErrorHandler);
app.use(
  "/api/auth",
  (req, res, next) => {
    setNoStoreHeaders(res);
    next();
  },
  createRateLimiter({
    windowMs: env.rateLimitWindowMs,
    maxRequests: env.rateLimitAuthMaxRequests,
    keyPrefix: "auth",
  })
);
app.use(sanitizeInputMiddleware);
app.use((req, res, next) => {
  if (req.path.startsWith("/api/")) {
    res.setHeader("Content-Type", "application/json; charset=utf-8");
  }
  next();
});
app.use(
  "/uploads",
  express.static(uploadsDir, {
    fallthrough: true,
    maxAge: "30d",
    immutable: true,
    dotfiles: "ignore",
    setHeaders: setUploadResponseHeaders,
  })
);
app.get("/uploads/:fileName", (req, res) => {
  const filePath = resolveUploadFilePath(req.params.fileName);
  if (fs.existsSync(filePath)) {
    setUploadResponseHeaders(res, filePath);
    res.sendFile(filePath);
    return;
  }

  // Avoid broken image responses when historical files are missing on disk.
  res
    .status(200)
    .set("Content-Type", "image/png")
    .set("Cache-Control", "public, max-age=300")
    .set("X-Content-Type-Options", "nosniff")
    .set("Cross-Origin-Resource-Policy", "cross-origin")
    .send(missingImagePng);
});

app.get("/.well-known/assetlinks.json", (req, res) => {
  const fingerprints = parseAppLinkFingerprints();
  res
    .status(200)
    .set("Content-Type", "application/json; charset=utf-8")
    .set("Cache-Control", "public, max-age=300")
    .json(
      fingerprints.length <= 0
        ? []
        : [
            {
              relation: [
                "delegate_permission/common.handle_all_urls",
              ],
              target: {
                namespace: "android_app",
                package_name: "com.maslaki.user",
                sha256_cert_fingerprints: fingerprints,
              },
            },
          ]
    );
});

app.get("/r/:reelId", sendReelOpenPage);
app.get("/reel/:reelId", sendReelOpenPage);
app.get("/reels/:reelId", sendReelOpenPage);

// Deployment probes must stay independent from external dependencies. Deep
// database, Redis, realtime, and push checks remain available on
// /health/details and /ready for operational monitoring.
function sendLiveness(_req, res) {
  res.status(200).json({
    status: "alive",
    service: "maslaki-api",
    region:
      String(
        process.env.RAILWAY_REPLICA_REGION || process.env.RAILWAY_REGION || ""
      ).trim() || null,
    uptimeSec: Math.round(process.uptime()),
  });
}

app.get("/live", sendLiveness);
app.get("/health", sendLiveness);

app.get("/health/details", async (req, res, next) => {
  try {
    const startedAt = Date.now();
    const dbStartedAt = Date.now();
    await q("SELECT 1");
    const dbResponseMs = Date.now() - dbStartedAt;
    const [redis, realtime, requestSigning] = await Promise.all([
      redisHealthSnapshot(),
      getHealthRealtimeReadiness(),
      getRequestSigningRuntimeStatus(),
    ]);
    res.json({
      status: "ok",
      service: "maslaki-api",
      uptimeSec: Math.round(process.uptime()),
      db: {
        ok: true,
        responseMs: dbResponseMs,
        topology: getDbFailoverState(),
      },
      redis,
      security: {
        requestSigning,
      },
      realtime,
      uploads: getUploadRuntimeStatus(),
      // Config-presence for the media pipeline (no secret values) so the active
      // runtime can be verified from outside.
      stream: streamConfigHealth(),
      streamConfig: classifyStreamConfig(),
      // Firebase/FCM push config-presence (no secrets) so push delivery can be
      // verified from outside without auth. configured:false => backend can't
      // send ANY push (set FIREBASE_SERVICE_ACCOUNT_JSON on the server).
      // anyActiveTokens:false => no device has registered a push token.
      push: { ...getPushConfigStatus(), ...(await getPushTokenPresence()) },
      // TURN presence for call audio. anyTurnConfigured:false => calls are
      // STUN-only and audio fails on mobile CGNAT networks.
      rtc: getRtcConfigStatus(),
      responseMs: Date.now() - startedAt,
      timestamp: new Date().toISOString(),
    });
  } catch (error) {
    next(error);
  }
});

app.get("/ready", async (req, res, next) => {
  try {
    const startedAt = Date.now();
    const dbStartedAt = Date.now();
    await q("SELECT 1");
    const dbResponseMs = Date.now() - dbStartedAt;
    const [redis, realtime, requestSigning] = await Promise.all([
      redisHealthSnapshot(),
      // Readiness must reflect core dependencies immediately. The external
      // Realtime provider is refreshed in the background and any structured,
      // release-blocking result is applied on the next probe.
      getHealthRealtimeReadiness({ waitForInitial: false }),
      getRequestSigningRuntimeStatus(),
    ]);
    const reasons = [];
    if (realtime.releaseBlocking) {
      reasons.push(realtime.reason || "realtime_blocked");
    }
    if (env.securityRequestSigningEnabled === true && requestSigning.ok !== true) {
      reasons.push(requestSigning.reason || "request_signing_unavailable");
    }
    if (env.securityRequestSigningEnabled === true && redis.ok !== true) {
      reasons.push(redis.error || "redis_unavailable");
    }

    if (reasons.length > 0) {
      return res.status(503).json({
        status: "not_ready",
        reason: reasons[0],
        reasons,
        db: {
          ok: true,
          responseMs: dbResponseMs,
          topology: getDbFailoverState(),
        },
        redis,
        security: {
          requestSigning,
        },
        realtime,
        uploads: getUploadRuntimeStatus(),
        responseMs: Date.now() - startedAt,
        timestamp: new Date().toISOString(),
      });
    }
    return res.json({
      status: "ready",
      db: {
        ok: true,
        responseMs: dbResponseMs,
        topology: getDbFailoverState(),
      },
      redis,
      security: {
        requestSigning,
      },
      realtime,
      uploads: getUploadRuntimeStatus(),
      responseMs: Date.now() - startedAt,
      timestamp: new Date().toISOString(),
    });
  } catch (error) {
    return next(error);
  }
});

app.get("/version", (req, res) => {
  res.json({
    appVersion: env.appVersion || "unknown",
    appEnv: env.appEnv || env.nodeEnv || "development",
    gitCommitSha: env.gitCommitSha || "unknown",
    gitCommitSource: env.gitCommitSource || "unknown",
    gitDirty: env.gitDirty,
    buildTime: env.buildTime,
    timestamp: new Date().toISOString(),
  });
});

mountApiSurface("/api/v1");
mountApiSurface("/api");
app.use("/ops", createOpsRouter());
app.use("/ops/webhooks", createOpsWebhooksRouter());
app.use("/api/admin/ops", createOpsRouter());
app.use("/api/admin/ops/webhooks", createOpsWebhooksRouter());
app.use("/api/v1/admin/ops", createOpsRouter());
app.use("/api/v1/admin/ops/webhooks", createOpsWebhooksRouter());

app.use(notFoundHandler);
app.use(errorHandler);
