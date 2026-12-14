-- Admin fare control on a live taxi ride: the admin may set a new fare and/or
-- grant a discount. The ride's fare columns carry the net price so the
-- customer and captain apps show it right away; these columns keep the record.
BEGIN;

ALTER TABLE taxi_ride_request
  ADD COLUMN IF NOT EXISTS admin_discount_iqd INTEGER NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS fare_before_admin_change_iqd INTEGER NULL,
  ADD COLUMN IF NOT EXISTS admin_fare_changed_at TIMESTAMPTZ NULL,
  ADD COLUMN IF NOT EXISTS admin_fare_changed_by BIGINT NULL;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'taxi_ride_request_admin_discount_check'
  ) THEN
    ALTER TABLE taxi_ride_request
      ADD CONSTRAINT taxi_ride_request_admin_discount_check
      CHECK (admin_discount_iqd >= 0);
  END IF;
END
$$;

COMMIT;
