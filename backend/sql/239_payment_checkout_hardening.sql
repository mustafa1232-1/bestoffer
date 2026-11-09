-- Prevent duplicate operations alerts when several payment workers observe the
-- same terminal problem concurrently.

BEGIN;

WITH ranked AS (
  SELECT id,
         ROW_NUMBER() OVER (PARTITION BY dedupe_key ORDER BY id) AS rn
    FROM ops_alert
   WHERE source = 'payments'
     AND dedupe_key IS NOT NULL
)
UPDATE ops_alert a
   SET dedupe_key = NULL,
       updated_at = NOW()
  FROM ranked r
 WHERE a.id = r.id
   AND r.rn > 1;

CREATE UNIQUE INDEX IF NOT EXISTS idx_ops_alert_payment_dedupe_unique
  ON ops_alert (dedupe_key)
  WHERE source = 'payments' AND dedupe_key IS NOT NULL;

-- The payment worker follows cancellations through the order group even after
-- the provider's automatic-refund window has passed (then it raises a manual
-- review instead of silently missing the customer's money).
CREATE INDEX IF NOT EXISTS idx_payment_checkout_open_order_group
  ON payment_checkout (order_group_id)
  WHERE status = 'order_created' AND order_group_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_customer_order_group_cancelled_payment
  ON customer_order (order_group_id)
  WHERE status IN (
    'cancelled', 'cancelled_by_customer', 'cancelled_by_store',
    'cancelled_by_admin'
  );

COMMIT;
