import "dotenv/config";
import os from "os";

import { app } from "./app.js";
import { ensureSchema, getDbFailoverState, pool, q } from "./config/db.js";
import { closeMimoStore, ensureMimoStore, mimoDatabaseStatus } from "./config/mimo-db.js";
import {
  startMimoLearningWorker,
  stopMimoLearningWorker,
} from "./modules/mimo/mimo.learning.worker.js";
import { env, validateRuntimeEnv } from "./config/env.js";
import { closeRedisClient } from "./config/redis.js";
import { runSqlMigrations } from "./config/sqlMigrations.js";
import {
  startPaymentsWorker,
  stopPaymentsWorker,
} from "./modules/payments/payments.worker.js";
import {
  startSocialCallLifecycleWorker,
  startSocialScheduledMessageWorker,
  startSocialStreamReconciliationWorker,
  stopSocialStreamReconciliationWorker,
} from "./modules/feed/feed.service.js";
import { logStreamConfigStartup } from "./modules/feed/feed.stream-config.js";
import { getStoryAudienceScopeFeatureState } from "./modules/feed/feed.capabilities.js";
import {
  startOrderAttentionReminderWorker,
  stopOrderAttentionReminderWorker,
} from "./modules/notifications/order-attention.worker.js";
import {
  startMarketingCampaignWorker,
  stopMarketingCampaignWorker,
} from "./modules/notifications/marketing-campaigns.service.js";
import {
  startInventoryReservationWorker,
  stopInventoryReservationWorker,
} from "./modules/orders/inventory-reservation.worker.js";
import {
  startDeliveryAssignmentRecoveryWorker,
  stopDeliveryAssignmentRecoveryWorker,
} from "./modules/orders/delivery-assignment.worker.js";
import {
  startNotificationOutboxWorker,
  stopNotificationOutboxWorker,
} from "./modules/delivery/notification-outbox.worker.js";
import {
  startMerchantHoursWorker,
  stopMerchantHoursWorker,
} from "./modules/merchants/merchant-hours.worker.js";
import {
  startSupportSlaWorker,
  stopSupportSlaWorker,
} from "./modules/support/support.sla.worker.js";
import {
  startPaidUpgradeMaintenanceWorker,
  stopPaidUpgradeMaintenanceWorker,
} from "./modules/paid-upgrades/paid-upgrades.service.js";
import { startDominoWorker, stopDominoWorker } from "./modules/games/domino.worker.js";
import { startChathabWorker, stopChathabWorker } from "./modules/games/chathab.worker.js";
import { startTournamentWorker, stopTournamentWorker } from "./modules/games/tournaments.js";
import {
  startLiveCartWorker,
  stopLiveCartWorker,
} from "./modules/live-carts/live-carts.service.js";
import {
  startOpenMarketFollowupWorker,
  stopOpenMarketFollowupWorker,
} from "./modules/open-market/open-market.service.js";
import { startTaxiLifecycleWorker } from "./modules/taxi/taxi.service.js";
import { startKnowledgeWorker, stopKnowledgeWorker } from "./modules/games/knowledge-rounds.service.js";
import { startMafiaWorker, stopMafiaWorker } from "./modules/games/mafia.worker.js";
import { seedBuiltinStoreActivityDefinitions } from "./modules/merchants/store-activity.registry.js";
import { seedOpsRunbooks } from "./ops/runbooksLoader.js";
import { initDatadogTracing } from "./ops/tools/datadogTool.js";
import { hashPin } from "./shared/utils/hash.js";
import {
  initLiveEventBus,
  shutdownLiveEventBus,
} from "./shared/realtime/live-events.js";
import {
  startRealtimeOutboxPump,
  stopRealtimeOutboxPump,
} from "./shared/realtime/realtime-outbox.js";
import {
  startAccountDeletionWorker,
  stopAccountDeletionWorker,
} from "./modules/users/account-deletion.worker.js";

/**
 * Purpose:
 * ملف الإقلاع الرئيسي للسيرفر. يرتب التحقق من البيئة، تشغيل migrations
 * الخفيفة، تجهيز الحسابات الإدارية الأساسية، ثم تشغيل العمال الدوريين
 * وبدء الاستماع على المنفذ الفعلي.
 *
 * Used by:
 * - `npm start`
 * - `npm run dev`
 * - فحوص الصحة والتشغيل التي تعتمد على boot sequence المكتمل
 *
 * Depends on:
 * - `app.js` لتركيب Express
 * - `config/env.js` و`config/db.js`
 * - services الخاصة بالـ workers (taxi/feed/notifications/paid-upgrades)
 *
 * Critical notes:
 * - أي فشل هنا يمنع التطبيق كله من العمل.
 * - مشاكل boot غالباً تكون من env ناقص، DB غير متاحة، أو migration/schema
 *   guard لا يستطيع التنفيذ.
 *
 * Maintenance notes:
 * - عند فشل التشغيل افحص أولاً `validateRuntimeEnv()` ثم `runSqlMigrations()`
 *   ثم `ensureSchema()` ثم صلاحية الاتصال بـ PostgreSQL وRedis/R2.
 * - لا تنقل منطق business ثقيل إلى هذا الملف؛ المطلوب هنا orchestration فقط.
 */
const port = env.port;
const host = env.host;
let activeServer = null;
let shutdownInProgress = false;
let sentryModulePromise = null;

async function captureProcessErrorToSentry(error) {
  if (!String(process.env.SENTRY_DSN || "").trim()) return;
  try {
    if (!sentryModulePromise) {
      sentryModulePromise = import("@sentry/node")
        .then((mod) => mod.default || mod)
        .catch(() => null);
    }
    const sentry = await sentryModulePromise;
    if (!sentry || typeof sentry.captureException !== "function") return;
    sentry.captureException(error);
  } catch (_) {
    // best effort
  }
}

/**
 * يبني username آمن ومحدد الطول لاستخدامه أثناء seeding للحسابات الإدارية.
 *
 * نحتاجه لأن جدول `app_user.username` يفرض قيود طول/صيغة، وبعض البيئات
 * القديمة كانت تتعطل عند إدخال قيمة seed غير صالحة أو متصادمة.
 */
function buildSeedUsername(prefix, phone) {
  const digits = String(phone || "").replace(/\D+/g, "");
  const suffix = digits.slice(-6) || "000000";
  let username = `${prefix}.${suffix}`
    .toLowerCase()
    .replace(/[^a-z0-9._]+/g, ".")
    .replace(/[._]{2,}/g, ".")
    .replace(/^[._]+|[._]+$/g, "");

  if (username.length < 4) {
    username = `user.${suffix}`.slice(0, 24);
  }

  if (username.length > 24) {
    username = username.slice(0, 24).replace(/[._]+$/g, "");
  }

  if (!/^[a-z0-9]/.test(username)) {
    username = `u${username}`.slice(0, 24);
  }
  if (!/[a-z0-9]$/.test(username)) {
    username = `${username}0`.slice(0, 24);
  }
  if (username.length < 4) {
    username = username.padEnd(4, "0");
  }

  return username;
}

/**
 * يضمن وجود super admin واحد صالح بعد اكتمال boot.
 *
 * Side effects:
 * - يكتب إلى `app_user`
 * - يصفر أي علامة `is_super_admin` سابقة قبل إعادة تثبيت الحساب المعتمد
 *
 * Maintenance notes:
 * - إذا فشل seed هنا فافحص `SUPER_ADMIN_*` في env، ثم قيود `app_user`
 *   خصوصاً `phone` و`username` و`is_super_admin`.
 */
async function ensureSuperAdminAccount() {
  const superPhone = String(env.superAdminPhone || "").trim();
  const superPin = String(env.superAdminPin || "").trim();
  const superName = String(env.superAdminName || "Super Admin").trim();
  const superUsername = buildSeedUsername("maslaki.admin", superPhone);

  if (!/^\d{8,20}$/.test(superPhone) || !/^\d{4,8}$/.test(superPin)) {
    console.warn(
      "[seed] skipped super admin seeding due to invalid phone/pin.",
    );
    return;
  }

  const pinHash = await hashPin(superPin);
  const client = await pool.connect();
  try {
    await client.query("BEGIN");
    // Advisory lock prevents race condition when multiple instances boot simultaneously
    await client.query(`SELECT pg_advisory_xact_lock(9876543210)`);
    await client.query(
      `UPDATE app_user
       SET is_super_admin = FALSE
       WHERE is_super_admin = TRUE`,
    );

    await client.query(
      `INSERT INTO app_user
        (
          full_name,
          username,
          phone,
          pin_hash,
          block,
          building_number,
          apartment,
          role,
          is_super_admin,
          analytics_consent_granted,
          analytics_consent_version,
          analytics_consent_granted_at
        )
       VALUES ($1,$2,$3,$4,'A','1','1','admin',TRUE,TRUE,'system_seed_v1',NOW())
       ON CONFLICT (phone)
       DO UPDATE SET
         full_name = EXCLUDED.full_name,
         username = COALESCE(NULLIF(app_user.username, ''), EXCLUDED.username),
         role = 'admin',
         is_super_admin = TRUE,
         analytics_consent_granted = TRUE,
         analytics_consent_version = 'system_seed_v1',
         analytics_consent_granted_at = COALESCE(
           app_user.analytics_consent_granted_at,
           NOW()
         )`,
      [superName, superUsername, superPhone, pinHash],
    );

    await client.query("COMMIT");
  } catch (error) {
    await client.query("ROLLBACK");
    throw error;
  } finally {
    client.release();
  }

  const seeded = await q(
    `SELECT id
     FROM app_user
     WHERE phone = $1
     LIMIT 1`,
    [superPhone],
  );

  const superAdminUserId = seeded.rows[0]?.id;
  if (superAdminUserId) {
    console.log(`[seed] Super admin ready -> userId: ${superAdminUserId}`);
  }
}

/**
 * يزرع حساب admin تطويري محلي غير مستخدم في production.
 *
 * الهدف منه تسريع QA المحلي عندما لا تكون قاعدة البيانات مهيأة مسبقاً.
 * أي تغيير في هذا المسار يجب أن يبقى محصوراً ببيئات غير production.
 */
async function ensureMaslakiServicesOperatorAccount() {
  const servicesPhone = String(env.servicesOperatorPhone || "").trim();
  const servicesPin = String(env.servicesOperatorPin || "").trim();
  const servicesName = String(
    env.servicesOperatorName || "Maslaki Services Operations",
  ).trim();
  if (!/^\d{8,20}$/.test(servicesPhone) || !/^\d{4,8}$/.test(servicesPin)) {
    console.warn(
      "[seed] skipped services operator seeding due to invalid deployment secrets.",
    );
    return;
  }
  const servicesUsername = buildSeedUsername("maslaki.services", servicesPhone);
  const pinHash = await hashPin(servicesPin);
  const client = await pool.connect();
  try {
    await client.query("BEGIN");
    await client.query(`SELECT pg_advisory_xact_lock(9876543211)`);
    const userResult = await client.query(
      `INSERT INTO app_user
        (
          full_name,
          username,
          phone,
          pin_hash,
          block,
          building_number,
          apartment,
          role,
          analytics_consent_granted,
          analytics_consent_version,
          analytics_consent_granted_at
        )
       VALUES ($1,$2,$3,$4,'A','1','1','service_provider',TRUE,'services_ops_seed_v1',NOW())
       ON CONFLICT (phone)
       DO UPDATE SET
         full_name = EXCLUDED.full_name,
         username = COALESCE(NULLIF(app_user.username, ''), EXCLUDED.username),
         pin_hash = EXCLUDED.pin_hash,
         role = 'service_provider',
         analytics_consent_granted = TRUE,
         analytics_consent_version = 'services_ops_seed_v1',
         analytics_consent_granted_at = COALESCE(app_user.analytics_consent_granted_at, NOW())
       RETURNING id`,
      [servicesName, servicesUsername, servicesPhone, pinHash],
    );
    const userId = Number(userResult.rows[0]?.id || 0);
    if (!userId) {
      throw new Error("Failed to seed Maslaki services operator user.");
    }

    const categoryResult = await client.query(
      `SELECT id
       FROM service_categories
       WHERE level = 1
         AND parent_id IS NULL
         AND is_active = TRUE
       ORDER BY
         CASE
           WHEN name ILIKE '%صيانة%' THEN 0
           WHEN name ILIKE '%خدمات%' THEN 1
           ELSE 2
         END,
         sort_order ASC,
         id ASC
       LIMIT 1`,
    );
    const mainCategoryId =
      categoryResult.rows[0]?.id == null
        ? null
        : Number(categoryResult.rows[0].id);

    await client.query(
      `INSERT INTO service_provider_profiles (
         user_id,
         business_name,
         main_category_id,
         bio,
         phone,
         whatsapp_phone,
         city,
         area,
         address_line,
         serves_at_home,
         serves_at_shop,
         serves_remote,
         has_emergency_service,
         booking_policy,
         pricing_mode,
         provider_approval_status,
         approval_note,
         approved_at,
         years_experience,
         is_verified,
         has_team,
         team_size,
         accepts_cash,
         accepts_electronic,
         average_response_minutes,
         is_available_24_7,
         provider_gender,
         languages_json,
         search_text,
         is_active,
         is_temporarily_paused,
         created_at,
         updated_at
       )
       VALUES (
         $1,
         'خدمات مسلكي',
         $2,
         'حساب تشغيل مركزي لاستقبال طلبات خدمات مسلكي وتوجيهها لمقدمي الخدمة المناسبين.',
         $3,
         $3,
         'بسماية',
         'بسماية',
         'مكتب خدمات مسلكي',
         TRUE,
         TRUE,
         TRUE,
         TRUE,
         'approval_required',
         'mixed',
         'approved',
         'system_seed_services_operator',
         NOW(),
         1,
         TRUE,
         TRUE,
         1,
         TRUE,
         FALSE,
         5,
         TRUE,
         'mixed',
         '["ar"]'::jsonb,
         'خدمات مسلكي قانونية طبية صيانة تنظيف رفاهية طوارئ SOS',
         TRUE,
         FALSE,
         NOW(),
         NOW()
       )
       ON CONFLICT (user_id)
       DO UPDATE SET
         business_name = EXCLUDED.business_name,
         main_category_id = COALESCE(service_provider_profiles.main_category_id, EXCLUDED.main_category_id),
         bio = EXCLUDED.bio,
         phone = EXCLUDED.phone,
         whatsapp_phone = EXCLUDED.whatsapp_phone,
         city = EXCLUDED.city,
         area = EXCLUDED.area,
         address_line = EXCLUDED.address_line,
         serves_at_home = TRUE,
         serves_at_shop = TRUE,
         serves_remote = TRUE,
         has_emergency_service = TRUE,
         booking_policy = 'approval_required',
         pricing_mode = 'mixed',
         provider_approval_status = 'approved',
         approval_note = 'system_seed_services_operator',
         approved_at = COALESCE(service_provider_profiles.approved_at, NOW()),
         is_verified = TRUE,
         has_team = TRUE,
         team_size = GREATEST(COALESCE(service_provider_profiles.team_size, 1), 1),
         accepts_cash = TRUE,
         accepts_electronic = FALSE,
         average_response_minutes = 5,
         is_available_24_7 = TRUE,
         provider_gender = 'mixed',
         languages_json = '["ar"]'::jsonb,
         search_text = EXCLUDED.search_text,
         is_active = TRUE,
         is_temporarily_paused = FALSE,
         updated_at = NOW()`,
      [userId, mainCategoryId, servicesPhone],
    );
    await client.query("COMMIT");
    console.log(`[seed] Maslaki services operator ready -> userId: ${userId}`);
  } catch (error) {
    await client.query("ROLLBACK");
    throw error;
  } finally {
    client.release();
  }
}

async function ensureDevAdmin() {
  if (process.env.NODE_ENV === "production") return;
  if (process.env.DEV_SEED_ADMIN === "false") return;

  const adminPhone = String(
    process.env.DEV_ADMIN_PHONE || "07701234567",
  ).trim();
  const adminPin = String(process.env.DEV_ADMIN_PIN || "1234").trim();
  const adminName = String(process.env.DEV_ADMIN_NAME || "Admin").trim();
  const adminUsername = buildSeedUsername("dev.admin", adminPhone);

  if (!/^\d{4,20}$/.test(adminPhone) || !/^\d{4,8}$/.test(adminPin)) {
    console.warn("[seed] skipped DEV admin seeding due to invalid phone/pin.");
    return;
  }

  const pinHash = await hashPin(adminPin);

  await q(
    `INSERT INTO app_user
      (full_name, username, phone, pin_hash, block, building_number, apartment, role)
     VALUES ($1,$2,$3,$4,'A','1','1','admin')
     ON CONFLICT (phone)
     DO UPDATE
       SET full_name = EXCLUDED.full_name,
           username = COALESCE(NULLIF(app_user.username, ''), EXCLUDED.username),
           pin_hash = EXCLUDED.pin_hash,
           role = 'admin'`,
    [adminName, adminUsername, adminPhone, pinHash],
  );

  console.log(
    `[seed] Dev admin ready -> phone: ${adminPhone}, pin: ${adminPin}`,
  );
}

/**
 * ترتيب الإقلاع الرسمي للتطبيق.
 *
 * Return value:
 * - يعيد كائن `server` بعد بدء الاستماع.
 *
 * Critical notes:
 * - لا يبدأ listen قبل اكتمال env validation وschema guards والworkers.
 * - أي خطأ غير ملتقط هنا يعتبر failure تشغيلي كامل وليس failure جزئي.
 */
async function start() {
  validateRuntimeEnv();
  await initDatadogTracing({ env });
  await runSqlMigrations();
  await ensureSchema();
  try {
    await ensureMimoStore();
    const mimoDb = mimoDatabaseStatus();
    console.log(
      `[mimo-db] ready schema=${mimoDb.schema} physicallySeparate=${mimoDb.physicallySeparate}`
    );
  } catch (error) {
    // Mimo storage is isolated and must not stop shopping, orders or auth.
    console.warn("[mimo-db] startup unavailable; Mimo will continue without persistent cache:", error?.message || error);
  }
  try {
    await seedBuiltinStoreActivityDefinitions();
  } catch (error) {
    // Best-effort self-heal of the activity taxonomy; never block boot.
    console.warn(
      "[seed] built-in store activity seeding failed:",
      error?.message || error,
    );
  }
  await seedOpsRunbooks();
  await ensureSuperAdminAccount();
  await ensureMaslakiServicesOperatorAccount();
  await ensureDevAdmin();
  await initLiveEventBus();
  startRealtimeOutboxPump();
  startSocialCallLifecycleWorker();
  startSocialScheduledMessageWorker();
  startSocialStreamReconciliationWorker();
  logStreamConfigStartup();
  {
    const s = getStoryAudienceScopeFeatureState();
    if (s.requestedEnabled && !s.implementationReady) {
      console.warn(
        "Story audience scope requested by configuration but blocked because implementation is incomplete.",
      );
    }
    console.log(
      `Social story audience scope: effectiveEnabled=${s.effectiveEnabled} reason=${s.reason}`,
    );
  }
  startTaxiLifecycleWorker();
  startKnowledgeWorker();
  startMafiaWorker();
  startDominoWorker();
  startChathabWorker();
  startTournamentWorker();
  startOrderAttentionReminderWorker();
  startMarketingCampaignWorker();
  startInventoryReservationWorker();
  startDeliveryAssignmentRecoveryWorker();
  startNotificationOutboxWorker();
  startMerchantHoursWorker();
  startSupportSlaWorker();
  startPaidUpgradeMaintenanceWorker();
  startOpenMarketFollowupWorker();
  startLiveCartWorker();
  startPaymentsWorker();
  startMimoLearningWorker();
  startAccountDeletionWorker();

  const server = app.listen(port, host, () => {
    console.log(`Server running on http://${host}:${port}`);
    const dbTopology = getDbFailoverState();
    console.log(
      `[db] strategy=${dbTopology.strategy} writeTarget=${dbTopology.writeTarget} readTarget=${dbTopology.readTarget}`,
    );
    console.log(
      `[runtime] workerSlot=${env.appWorkerSlot || 0} workersTotal=${env.appWorkersTotal || 1} pid=${process.pid}`,
    );

    const ifaces = os.networkInterfaces();
    const ipv4 = [];
    for (const entries of Object.values(ifaces)) {
      for (const entry of entries || []) {
        if (entry.family === "IPv4" && !entry.internal) {
          ipv4.push(entry.address);
        }
      }
    }
    if (ipv4.length) {
      console.log(`[net] LAN IPv4: ${ipv4.join(", ")}`);
    }
  });

  server.requestTimeout = env.requestTimeoutMs;
  server.headersTimeout = env.requestTimeoutMs + 1000;
  activeServer = server;
  return server;
}

/**
 * يغلق التطبيق بشكل متدرج ويحاول تحرير server/redis/db قبل الخروج النهائي.
 *
 * Maintenance notes:
 * - عند تعليق عملية الإغلاق راقب `activeServer.close` ثم Redis ثم pool.end`.
 * - وجود force-exit بعد timeout مقصود لمنع العمليات المعلقة من إبقاء الحاوية حية.
 */
async function shutdown(reason, exitCode = 0) {
  if (shutdownInProgress) return;
  shutdownInProgress = true;
  console.warn(`[shutdown] reason=${reason}`);

  const forceExitTimer = setTimeout(() => {
    console.error("[shutdown] force exit after timeout");
    process.exit(exitCode || 1);
  }, 12_000);
  forceExitTimer.unref();

  // Stop background workers first to prevent new DB activity
  stopOrderAttentionReminderWorker();
  stopMarketingCampaignWorker();
  await stopKnowledgeWorker();
  await stopMafiaWorker();
  await stopDominoWorker();
  await stopChathabWorker();
  await stopTournamentWorker();
  stopInventoryReservationWorker();
  await stopDeliveryAssignmentRecoveryWorker();
  await stopNotificationOutboxWorker();
  await stopMerchantHoursWorker();
  await stopSupportSlaWorker();
  stopSocialStreamReconciliationWorker();
  stopPaidUpgradeMaintenanceWorker();
  stopOpenMarketFollowupWorker();
  await stopLiveCartWorker();
  await stopPaymentsWorker();
  await stopMimoLearningWorker();
  await stopAccountDeletionWorker();

  try {
    if (activeServer) {
      await new Promise((resolve) => activeServer.close(resolve));
    }
  } catch (error) {
    console.error("[shutdown] server close failed:", error);
    exitCode = 1;
  }

  try {
    await stopRealtimeOutboxPump();
  } catch (error) {
    console.error("[shutdown] realtime outbox close failed:", error);
    exitCode = 1;
  }

  try {
    await closeMimoStore();
  } catch (error) {
    console.error("[shutdown] mimo db pool close failed:", error);
    exitCode = 1;
  }

  try {
    await pool.end();
  } catch (error) {
    console.error("[shutdown] db pool close failed:", error);
    exitCode = 1;
  }

  try {
    await closeRedisClient();
  } catch (error) {
    console.error("[shutdown] redis close failed:", error);
    exitCode = 1;
  }

  try {
    await shutdownLiveEventBus();
  } catch (error) {
    console.error("[shutdown] live event bus close failed:", error);
    exitCode = 1;
  }

  clearTimeout(forceExitTimer);
  process.exit(exitCode);
}

/**
 * يربط إشارات النظام الحرجة بآلية shutdown الموحدة.
 *
 * يشمل SIGTERM/SIGINT والأخطاء غير الملتقطة كي تبقى طريقة الإغلاق واحدة
 * ويمكن تتبعها بسهولة من logs الإنتاج.
 */
function registerProcessHandlers() {
  process.on("SIGINT", () => {
    void shutdown("SIGINT", 0);
  });
  process.on("SIGTERM", () => {
    void shutdown("SIGTERM", 0);
  });
  process.on("unhandledRejection", (reason) => {
    console.error("[process] unhandledRejection:", reason);
    void captureProcessErrorToSentry(reason);
    void shutdown("unhandledRejection", 1);
  });
  process.on("uncaughtException", (error) => {
    console.error("[process] uncaughtException:", error);
    void captureProcessErrorToSentry(error);
    void shutdown("uncaughtException", 1);
  });
}

registerProcessHandlers();

start().catch((err) => {
  console.error("Failed to start server:", err);
  process.exit(1);
});
