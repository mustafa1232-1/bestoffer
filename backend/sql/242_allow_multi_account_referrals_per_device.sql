BEGIN;

-- Multiple legitimate customers may register from one family/shared device.
-- Attribution remains immutable and unique per user. Influencer payout remains
-- governed by the profile qualification rule (normally first completed order).
ALTER TABLE influencer_referral_attribution
  DROP CONSTRAINT IF EXISTS influencer_referral_attribution_device_unique;

-- Keep device fingerprint searchable for fraud review without rejecting a
-- second account from the same installation.
CREATE INDEX IF NOT EXISTS idx_influencer_referral_attribution_device
  ON influencer_referral_attribution (device_fingerprint, claimed_at DESC);

COMMIT;
