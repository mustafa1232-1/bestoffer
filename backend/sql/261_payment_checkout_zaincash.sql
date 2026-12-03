-- 261_payment_checkout_zaincash.sql
-- ZainCash wallet payments (Payment Gateway v2): redirect to ZainCash's hosted
-- page (wallet number + OTP), then confirm with the inquiry API.
--  provider_payment_id : ZainCash transactionId
--  provider_order_ref  : our externalReferenceId (UUID, unique per attempt)
--  redirect_url        : ZainCash-hosted payment page
--  paid_by_iban        : the payer's wallet number, masked (e.g. 9647…3237)
-- Refunds use ZainCash's reverse API (full amount).

BEGIN;

ALTER TABLE payment_checkout DROP CONSTRAINT IF EXISTS payment_checkout_provider_chk;
ALTER TABLE payment_checkout
  ADD CONSTRAINT payment_checkout_provider_chk CHECK (provider IN ('fib', 'fib_card', 'zaincash'));

COMMIT;
