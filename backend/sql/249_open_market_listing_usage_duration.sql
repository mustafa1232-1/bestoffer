ALTER TABLE open_market_listing
  ADD COLUMN IF NOT EXISTS usage_duration VARCHAR(80);
