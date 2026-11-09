import { pool, q } from "../../config/db.js";
import { createManyNotifications } from "./notifications.repo.js";

const TARGETS = new Set([
  "customer_home",
  "customer_shopping",
  "customer_offers",
  "customer_orders",
  "social_home",
  "social_reels",
  "taxi_map",
  "services_marketplace",
  "jobs_my_applications",
  "customer_merchant",
  "customer_product",
  "notice_only",
]);
const CADENCES = new Set(["once", "daily", "every_4_hours"]);
const RECIPIENT_BATCH_SIZE = 250;
const WORKER_INTERVAL_MS = 30_000;
const LOCK_KEY = 842193;
let timer = null;
let running = false;

function requiredText(value, max, code) {
  const text = String(value || "").trim();
  if (!text || text.length > max) throw Object.assign(new Error(code), { status: 400 });
  return text;
}

function parseDate(value) {
  const date = value ? new Date(value) : new Date();
  if (Number.isNaN(date.getTime())) {
    throw Object.assign(new Error("NOTIFICATION_SCHEDULE_INVALID"), { status: 400 });
  }
  return date;
}

function normalizeInput(input = {}) {
  const target = String(input.target || "customer_home").trim().toLowerCase();
  const cadence = String(input.cadence || "once").trim().toLowerCase();
  if (!TARGETS.has(target)) throw Object.assign(new Error("NOTIFICATION_TARGET_INVALID"), { status: 400 });
  if (!CADENCES.has(cadence)) throw Object.assign(new Error("NOTIFICATION_CADENCE_INVALID"), { status: 400 });
  return {
    title: requiredText(input.title, 120, "NOTIFICATION_TITLE_INVALID"),
    body: requiredText(input.body, 500, "NOTIFICATION_BODY_INVALID"),
    target,
    cadence,
    scheduledAt: parseDate(input.scheduledAt),
    merchantId: Number(input.merchantId || 0),
    productId: Number(input.productId || 0),
  };
}

async function validateDestination(value) {
  if (value.target === "customer_merchant") {
    if (!Number.isInteger(value.merchantId) || value.merchantId <= 0) {
      throw Object.assign(new Error("NOTIFICATION_MERCHANT_REQUIRED"), { status: 400 });
    }
    const merchant = await q(
      `SELECT id FROM merchant WHERE id=$1 AND COALESCE(is_disabled,FALSE)=FALSE LIMIT 1`,
      [value.merchantId],
    );
    if (!merchant.rows[0]) {
      throw Object.assign(new Error("NOTIFICATION_MERCHANT_NOT_FOUND"), { status: 404 });
    }
  }
  if (value.target === "customer_product") {
    if (!Number.isInteger(value.merchantId) || value.merchantId <= 0) {
      throw Object.assign(new Error("NOTIFICATION_MERCHANT_REQUIRED"), { status: 400 });
    }
    if (!Number.isInteger(value.productId) || value.productId <= 0) {
      throw Object.assign(new Error("NOTIFICATION_PRODUCT_REQUIRED"), { status: 400 });
    }
    const product = await q(
      `SELECT p.id
         FROM product p
         JOIN merchant m ON m.id=p.merchant_id
        WHERE p.id=$1 AND p.merchant_id=$2
          AND COALESCE(m.is_disabled,FALSE)=FALSE
        LIMIT 1`,
      [value.productId, value.merchantId],
    );
    if (!product.rows[0]) {
      throw Object.assign(new Error("NOTIFICATION_PRODUCT_NOT_FOUND"), { status: 404 });
    }
  }
}

export async function createMarketingCampaign(actorUserId, input) {
  const value = normalizeInput(input);
  await validateDestination(value);
  const payload = {
    target: value.target,
    targetModule: "customer",
    appSurface: "user",
    roleScope: "customer",
    notificationType: "marketing.campaign",
    ...(value.target === "customer_merchant"
      ? { targetEntity: "merchant", entityId: value.merchantId }
      : {}),
    ...(value.target === "customer_product"
      ? {
          targetEntity: "product",
          entityId: value.productId,
          scopeType: "merchant",
          scopeCode: String(value.merchantId),
        }
      : {}),
  };
  const r = await q(
    `INSERT INTO marketing_notification_campaign
      (title, body, target, payload, cadence, next_run_at, created_by)
     VALUES ($1,$2,$3,$4::jsonb,$5,$6,$7)
     RETURNING *`,
    [value.title, value.body, value.target, JSON.stringify(payload), value.cadence, value.scheduledAt, Number(actorUserId)]
  );
  if (value.scheduledAt.getTime() <= Date.now() + 2_000) void processMarketingCampaigns();
  return r.rows[0];
}

export async function listMarketingCampaigns({ limit = 100 } = {}) {
  const r = await q(
    `SELECT id, title, body, target, payload, cadence, next_run_at, status, is_system,
            last_run_at, sent_count, run_count, created_at
       FROM marketing_notification_campaign
      ORDER BY created_at DESC
      LIMIT $1`,
    [Math.max(1, Math.min(200, Number(limit) || 100))]
  );
  return r.rows;
}

export async function updateMarketingCampaignStatus(id, status) {
  const normalized = String(status || "").trim().toLowerCase();
  if (!new Set(["active", "paused", "cancelled"]).has(normalized)) {
    throw Object.assign(new Error("NOTIFICATION_CAMPAIGN_STATUS_INVALID"), { status: 400 });
  }
  const r = await q(
    `UPDATE marketing_notification_campaign SET status=$2, updated_at=NOW()
      WHERE id=$1 RETURNING *`,
    [Number(id), normalized]
  );
  if (!r.rows[0]) throw Object.assign(new Error("NOTIFICATION_CAMPAIGN_NOT_FOUND"), { status: 404 });
  return r.rows[0];
}

function variantFor(campaign) {
  const variants = Array.isArray(campaign.variants) ? campaign.variants : [];
  const item = variants.length ? variants[Number(campaign.run_count || 0) % variants.length] : null;
  return {
    title: String(item?.title || campaign.title),
    body: String(item?.body || campaign.body),
  };
}

async function recipientIdsAfter(afterUserId = 0, campaignRunId = 0) {
  const r = await q(
    `SELECT u.id
       FROM app_user u
      WHERE u.role::text='user'
        AND u.id > $1
        AND COALESCE(u.is_account_disabled,FALSE)=FALSE
        AND COALESCE(u.account_deleted,FALSE)=FALSE
        AND NOT EXISTS (
          SELECT 1
            FROM app_notification n
           WHERE n.user_id=u.id
             AND n.type='marketing.campaign'
             AND n.payload->>'campaignRunId'=$3
        )
        AND EXISTS (
          SELECT 1
            FROM user_session s
            JOIN user_push_token t
              ON t.user_id=u.id
             AND t.auth_session_id=s.id
             AND t.is_active=TRUE
             AND t.app_surface='user'
           WHERE s.user_id=u.id
             AND s.revoked_at IS NULL
             AND s.expires_at > NOW()
        )
      ORDER BY u.id
      LIMIT $2`,
    [
      Number(afterUserId) || 0,
      RECIPIENT_BATCH_SIZE,
      String(Number(campaignRunId) || 0),
    ],
  );
  return r.rows.map((row) => Number(row.id)).filter((id) => id > 0);
}

function nextRunSql(cadence) {
  if (cadence === "daily") return "GREATEST(next_run_at + INTERVAL '1 day', NOW() + INTERVAL '1 day')";
  if (cadence === "every_4_hours") return "GREATEST(next_run_at + INTERVAL '4 hours', NOW() + INTERVAL '4 hours')";
  return "next_run_at";
}

async function dispatchCampaign(campaign) {
  const runKey = new Date(campaign.next_run_at).toISOString();
  const claimed = await q(
    `INSERT INTO marketing_notification_campaign_run (campaign_id, run_key)
     VALUES ($1,$2)
     ON CONFLICT (campaign_id, run_key) DO UPDATE
       SET started_at=NOW(), completed_at=NULL, status='running', error_code=NULL
       WHERE marketing_notification_campaign_run.status='failed'
     RETURNING id`,
    [Number(campaign.id), runKey]
  );
  if (!claimed.rows[0]) return;
  const runId = Number(claimed.rows[0].id);
  try {
    const copy = variantFor(campaign);
    const payload = {
      ...(campaign.payload && typeof campaign.payload === "object" ? campaign.payload : {}),
      target: campaign.target,
      targetModule: "customer",
      campaignId: Number(campaign.id),
      campaignRunId: runId,
      appSurface: "user",
      roleScope: "customer",
    };
    let sentCount = 0;
    let afterUserId = 0;
    while (true) {
      const ids = await recipientIdsAfter(afterUserId, runId);
      if (ids.length === 0) break;
      await createManyNotifications(ids.map((userId) => ({
        userId,
        type: "marketing.campaign",
        title: copy.title,
        body: copy.body,
        payload,
      })));
      sentCount += ids.length;
      afterUserId = ids[ids.length - 1];
      if (ids.length < RECIPIENT_BATCH_SIZE) break;
      await new Promise((resolve) => setImmediate(resolve));
    }
    const completed = campaign.cadence === "once";
    await q(
      `UPDATE marketing_notification_campaign
          SET status=CASE WHEN $2 THEN 'completed' ELSE status END,
              last_run_at=NOW(), sent_count=sent_count+$3, run_count=run_count+1,
              next_run_at=${nextRunSql(campaign.cadence)}, updated_at=NOW()
        WHERE id=$1`,
      [Number(campaign.id), completed, sentCount]
    );
    await q(
      `UPDATE marketing_notification_campaign_run
          SET completed_at=NOW(), recipient_count=$2, status='completed'
        WHERE id=$1`,
      [runId, sentCount]
    );
  } catch (error) {
    await q(
      `UPDATE marketing_notification_campaign_run
          SET completed_at=NOW(), status='failed', error_code=$2 WHERE id=$1`,
      [runId, String(error?.code || error?.message || "CAMPAIGN_FAILED").slice(0, 160)]
    );
    throw error;
  }
}

export async function processMarketingCampaigns() {
  if (running) return;
  running = true;
  const client = await pool.connect();
  let locked = false;
  try {
    const lock = await client.query(`SELECT pg_try_advisory_lock($1) AS locked`, [LOCK_KEY]);
    locked = lock.rows[0]?.locked === true;
    if (!locked) return;
    // Respect Baghdad quiet hours for promotional pushes (22:00–09:00).
    const localHour = Number(new Intl.DateTimeFormat("en-GB", {
      timeZone: "Asia/Baghdad", hour: "2-digit", hourCycle: "h23",
    }).format(new Date()));
    const isQuietHours = localHour >= 22 || localHour < 9;
    const due = await q(
      `SELECT * FROM marketing_notification_campaign
        WHERE status='active' AND next_run_at <= NOW()
        ORDER BY next_run_at, id LIMIT 10`
    );
    for (const campaign of due.rows) {
      // Only the built-in promotional rotation observes quiet hours. An admin
      // who explicitly chooses "send now" or a night schedule gets that exact
      // behavior.
      if (isQuietHours && campaign.is_system === true) continue;
      await dispatchCampaign(campaign);
    }
  } finally {
    try {
      if (locked) await client.query(`SELECT pg_advisory_unlock($1)`, [LOCK_KEY]);
    } finally {
      client.release();
      running = false;
    }
  }
}

export function startMarketingCampaignWorker() {
  if (timer) return;
  void processMarketingCampaigns().catch((error) => console.error("[marketing-notifications] tick failed", error));
  timer = setInterval(() => {
    void processMarketingCampaigns().catch((error) => console.error("[marketing-notifications] tick failed", error));
  }, WORKER_INTERVAL_MS);
  timer.unref?.();
}

export function stopMarketingCampaignWorker() {
  if (timer) clearInterval(timer);
  timer = null;
}
