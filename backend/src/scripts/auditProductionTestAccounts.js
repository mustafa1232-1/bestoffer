import { pool } from "../config/db.js";

const explicitTestMarker =
  "((^|[^a-z0-9])(test|qa|e2e|fixture|demo|load[_ -]?test)([^a-z0-9]|$)|fixt_|اختبار|تجريبي|وهمي)";

async function main() {
  const client = await pool.connect();
  try {
    const result = await client.query(
      `SELECT
         u.id,
         u.full_name,
         u.phone,
         u.username,
         u.role,
         u.created_at,
         u.is_super_admin,
         COALESCE(u.is_internal_staff, FALSE) AS is_internal_staff,
         COALESCE(u.account_deleted, FALSE) AS account_deleted,
         COALESCE(u.analytics_consent_version, '') AS source_marker,
         (SELECT COUNT(*)::int FROM customer_order o WHERE o.customer_user_id = u.id) AS customer_orders,
         (SELECT COUNT(*)::int FROM merchant m WHERE m.owner_user_id = u.id) AS owned_merchants
       FROM app_user u
       WHERE (
         COALESCE(u.full_name, '') ~* $1
         OR COALESCE(u.username, '') ~* $1
         OR COALESCE(u.analytics_consent_version, '') ~* $1
       )
       AND COALESCE(u.is_super_admin, FALSE) = FALSE
       ORDER BY u.created_at DESC, u.id DESC`,
      [explicitTestMarker],
    );

    console.log(JSON.stringify({
      mode: "read_only_audit",
      marker: explicitTestMarker,
      candidateCount: result.rowCount,
      candidates: result.rows,
    }, null, 2));
  } finally {
    client.release();
    await pool.end();
  }
}

main().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});
