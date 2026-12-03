import { pool, q } from "../config/db.js";
import { env } from "../config/env.js";
import { createNotificationAndAwaitDelivery } from "../modules/notifications/notifications.repo.js";

const shouldSend = process.argv.includes("--send");
const suppliedKey = process.argv.find((arg) => arg.startsWith("--key="))?.slice(6);
const reminderKey = String(
  suppliedKey || `phone-verification-v${env.otpUserVerificationVersion}-${new Date().toISOString().slice(0, 16)}`
).replace(/[^a-zA-Z0-9:_-]/g, "-").slice(0, 120);

const title = "أكّد حسابك الآن";
const body = "يمكنك الآن تأكيد حسابك من القائمة الجانبية في مسلكي: افتح القائمة واضغط «تأكيد الحساب»، ثم اختر واتساب أو SMS وأدخل رمز OTP. لا تشارك الرمز مع أي شخص.";

function addDelivery(total, delivery = {}) {
  for (const key of ["totalTokens", "acceptedTokens", "failedTokens", "deadTokens", "retryableFailures", "permanentFailures"]) {
    total[key] += Number(delivery[key] || 0);
  }
}

try {
  const targets = await q(
    `SELECT u.id,
            EXISTS (
              SELECT 1 FROM user_push_token t
              WHERE t.user_id=u.id
                AND t.is_active=TRUE
                AND COALESCE(NULLIF(LOWER(t.app_surface), ''), 'user')='user'
            ) AS has_push
       FROM app_user u
      WHERE u.role='user'
        AND COALESCE(u.account_deleted, FALSE)=FALSE
        AND COALESCE(u.is_account_disabled, FALSE)=FALSE
        AND (
          u.phone_verified_at IS NULL
          OR COALESCE(u.phone_verification_version, 0) < $1::int
        )
      ORDER BY u.id`,
    [Number(env.otpUserVerificationVersion || 1)]
  );
  const rows = targets.rows;
  console.log(JSON.stringify({
    mode: shouldSend ? "send" : "dry-run",
    reminderKey,
    verificationVersion: env.otpUserVerificationVersion,
    eligibleUsers: rows.length,
    usersWithActivePush: rows.filter((row) => row.has_push).length,
  }));

  if (shouldSend) {
    const stats = {
      createdInbox: 0,
      existingInbox: 0,
      totalTokens: 0,
      acceptedTokens: 0,
      failedTokens: 0,
      deadTokens: 0,
      retryableFailures: 0,
      permanentFailures: 0,
      errors: 0,
    };
    const concurrency = 10;
    for (let index = 0; index < rows.length; index += concurrency) {
      const outcomes = await Promise.all(rows.slice(index, index + concurrency).map(async (row) => {
        try {
          return await createNotificationAndAwaitDelivery({
            userId: Number(row.id),
            type: "account.phone_verification.required",
            title,
            body,
            eventId: `${reminderKey}:${row.id}`,
            payload: {
              target: "phone_verification",
              targetModule: "customer",
              roleScope: "customer",
              appSurface: "user",
              reminderKey,
              verificationVersion: Number(env.otpUserVerificationVersion || 1),
              requiresAction: true,
              actionable: true,
            },
          });
        } catch (error) {
          return { error: String(error?.code || error?.message || "notification_failed") };
        }
      }));
      for (const outcome of outcomes) {
        if (outcome?.error) {
          stats.errors += 1;
          continue;
        }
        if (outcome?.created) stats.createdInbox += 1;
        else stats.existingInbox += 1;
        addDelivery(stats, outcome?.delivery);
      }
    }
    console.log(JSON.stringify({ reminderKey, ...stats }));
  }
} finally {
  await pool.end();
}
