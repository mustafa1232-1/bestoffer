-- 238_payment_checkout_card.sql
-- Card payments (Visa/Mastercard) through FIB's card gateway: redirect to a
-- FIB-hosted card + 3-D Secure page, then confirm with the status API.
--  provider_order_ref : our orderId at the gateway (token + status are bound to it)
--  redirect_url       : FIB-hosted card page the customer opens
--  card_masked / authorization_code / provider_reference : receipt details
-- The card gateway has no refund API: refunds for card payments are manual
-- (the payment goes to needs_review with an ops alert).

BEGIN;

ALTER TABLE payment_checkout
  ADD COLUMN IF NOT EXISTS provider_order_ref  VARCHAR(64),
  ADD COLUMN IF NOT EXISTS redirect_url        TEXT,
  ADD COLUMN IF NOT EXISTS card_masked         VARCHAR(32),
  ADD COLUMN IF NOT EXISTS authorization_code  VARCHAR(32),
  ADD COLUMN IF NOT EXISTS provider_reference  VARCHAR(64);

ALTER TABLE payment_checkout DROP CONSTRAINT IF EXISTS payment_checkout_provider_chk;
ALTER TABLE payment_checkout
  ADD CONSTRAINT payment_checkout_provider_chk CHECK (provider IN ('fib', 'fib_card'));

CREATE UNIQUE INDEX IF NOT EXISTS idx_payment_checkout_provider_order_ref
  ON payment_checkout (provider_order_ref)
  WHERE provider_order_ref IS NOT NULL;

COMMIT;
