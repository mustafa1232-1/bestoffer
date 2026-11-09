import "dotenv/config";

import { pool } from "../config/db.js";

const marker =
  "(test|qa|e2e|fixture|demo|load[ _-]?test|اختبار|تجريبي|وهمي)";

try {
  const result = await pool.query(
    `WITH classified AS (
       SELECT u.*,
              (COALESCE(full_name, '') ~* $1
               OR COALESCE(username, '') ~* $1
               OR COALESCE(analytics_consent_version, '') ~* $1) AS test_marker
         FROM app_user u
     )
     SELECT
       COUNT(*) FILTER (WHERE role = 'user')::int AS all_user_role,
       COUNT(*) FILTER (
         WHERE role = 'user'
           AND NOT COALESCE(is_internal_staff, FALSE)
           AND NOT COALESCE(is_super_admin, FALSE)
           AND NOT COALESCE(is_account_disabled, FALSE)
           AND NOT COALESCE(account_deleted, FALSE)
       )::int AS active_customer_accounts,
       COUNT(*) FILTER (
         WHERE role = 'user'
           AND NOT COALESCE(is_internal_staff, FALSE)
           AND NOT COALESCE(is_super_admin, FALSE)
           AND NOT COALESCE(is_account_disabled, FALSE)
           AND NOT COALESCE(account_deleted, FALSE)
           AND NOT test_marker
       )::int AS real_customer_accounts,
       COUNT(*) FILTER (WHERE role = 'user' AND COALESCE(account_deleted, FALSE))::int AS deleted,
       COUNT(*) FILTER (WHERE role = 'user' AND COALESCE(is_account_disabled, FALSE))::int AS disabled,
       COUNT(*) FILTER (WHERE role = 'user' AND test_marker)::int AS test_marked
     FROM classified`,
    [marker],
  );
  console.log(JSON.stringify(result.rows[0], null, 2));
} finally {
  await pool.end();
}
