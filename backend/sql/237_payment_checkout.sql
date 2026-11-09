-- 237_payment_checkout.sql
-- Electronic payment at checkout (FIB online payment first).
--
-- A payment_checkout holds the exact cart the customer confirmed and the amount
-- the SERVER computed for it. The real order is created only after the payment
-- provider confirms the money was paid, and exactly once:
-- order_group.payment_checkout_id is UNIQUE, so a retried or concurrent
-- creation can never make a second order for the same payment.
--
-- Status flow:
--   awaiting_payment → paid → creating_order → order_created
--   awaiting_payment → cancelled (customer) | declined (provider, incl. expiry)
--   paid / order_created → refund_pending → refunded   (order could not be made,
--                                                         or the order was fully cancelled)
--   any → needs_review (money-safety cases a human must check; raises an ops alert)

BEGIN;

CREATE TABLE IF NOT EXISTS payment_checkout (
  id                   BIGSERIAL PRIMARY KEY,
  public_id            VARCHAR(40) NOT NULL UNIQUE,
  customer_user_id     BIGINT NOT NULL REFERENCES app_user(id) ON DELETE RESTRICT,
  provider             VARCHAR(16) NOT NULL,
  status               VARCHAR(24) NOT NULL DEFAULT 'awaiting_payment',
  amount_iqd           INTEGER NOT NULL,
  currency             CHAR(3) NOT NULL DEFAULT 'IQD',
  checkout_payload     JSONB NOT NULL,
  preview_totals       JSONB NOT NULL DEFAULT '{}'::jsonb,
  idempotency_key      VARCHAR(80) NOT NULL,
  callback_token       VARCHAR(64) NOT NULL,
  provider_payment_id  VARCHAR(80) UNIQUE,
  provider_status      VARCHAR(24),
  readable_code        VARCHAR(40),
  qr_code              TEXT,
  personal_app_link    TEXT,
  business_app_link    TEXT,
  corporate_app_link   TEXT,
  valid_until          TIMESTAMPTZ,
  declining_reason     VARCHAR(40),
  paid_at              TIMESTAMPTZ,
  paid_by_name         VARCHAR(160),
  paid_by_iban         VARCHAR(40),
  order_group_id       BIGINT REFERENCES order_group(id) ON DELETE SET NULL,
  failure_code         VARCHAR(80),
  refund_reason        VARCHAR(80),
  refund_requested_at  TIMESTAMPTZ,
  refunded_at          TIMESTAMPTZ,
  review_note          TEXT,
  last_checked_at      TIMESTAMPTZ,
  check_attempts       INTEGER NOT NULL DEFAULT 0,
  created_at           TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at           TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  CONSTRAINT payment_checkout_provider_chk CHECK (provider IN ('fib')),
  CONSTRAINT payment_checkout_status_chk CHECK (status IN (
    'awaiting_payment', 'paid', 'creating_order', 'order_created',
    'cancelled', 'declined', 'refund_pending', 'refunded', 'needs_review'
  )),
  CONSTRAINT payment_checkout_amount_chk CHECK (amount_iqd > 0),
  CONSTRAINT payment_checkout_currency_chk CHECK (currency = 'IQD')
);

-- One checkout per (customer, idempotency key): a double tap or a retried
-- request returns the same payment instead of charging twice.
CREATE UNIQUE INDEX IF NOT EXISTS idx_payment_checkout_customer_idem
  ON payment_checkout (customer_user_id, idempotency_key);

CREATE INDEX IF NOT EXISTS idx_payment_checkout_status_created
  ON payment_checkout (status, created_at);

CREATE INDEX IF NOT EXISTS idx_payment_checkout_customer_created
  ON payment_checkout (customer_user_id, created_at DESC);

-- Exactly-once order creation per payment.
ALTER TABLE order_group
  ADD COLUMN IF NOT EXISTS payment_checkout_id BIGINT REFERENCES payment_checkout(id) ON DELETE SET NULL;

CREATE UNIQUE INDEX IF NOT EXISTS idx_order_group_payment_checkout_unique
  ON order_group (payment_checkout_id)
  WHERE payment_checkout_id IS NOT NULL;

COMMIT;
