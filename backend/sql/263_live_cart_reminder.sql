-- 263_live_cart_reminder.sql
-- One "your cart is waiting" push per abandoned cart (live-carts worker).

BEGIN;

ALTER TABLE live_cart ADD COLUMN IF NOT EXISTS reminder_sent_at TIMESTAMPTZ;

CREATE INDEX IF NOT EXISTS idx_live_cart_reminder_due
  ON live_cart (closed_at)
  WHERE status = 'abandoned' AND reminder_sent_at IS NULL;

COMMIT;
