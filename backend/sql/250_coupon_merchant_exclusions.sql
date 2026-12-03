CREATE TABLE IF NOT EXISTS coupon_merchant_exclusion (
  coupon_id BIGINT NOT NULL REFERENCES coupon(id) ON DELETE CASCADE,
  merchant_id BIGINT NOT NULL REFERENCES merchant(id) ON DELETE CASCADE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  PRIMARY KEY (coupon_id, merchant_id)
);

CREATE INDEX IF NOT EXISTS idx_coupon_merchant_exclusion_merchant
  ON coupon_merchant_exclusion (merchant_id, coupon_id);
