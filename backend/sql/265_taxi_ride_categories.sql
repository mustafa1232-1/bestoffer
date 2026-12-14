-- Taxi ride categories: regular, women-only and junior (children) rides, and
-- the matching service category of each captain. A ride is offered only to
-- captains whose service category serves that ride category.
BEGIN;

ALTER TABLE taxi_ride_request
  ADD COLUMN IF NOT EXISTS ride_category TEXT NOT NULL DEFAULT 'regular';

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'taxi_ride_request_ride_category_check'
  ) THEN
    ALTER TABLE taxi_ride_request
      ADD CONSTRAINT taxi_ride_request_ride_category_check
      CHECK (ride_category IN ('regular', 'women', 'junior'));
  END IF;
END
$$;

ALTER TABLE taxi_captain_profile
  ADD COLUMN IF NOT EXISTS service_category TEXT NOT NULL DEFAULT 'general';

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'taxi_captain_profile_service_category_check'
  ) THEN
    ALTER TABLE taxi_captain_profile
      ADD CONSTRAINT taxi_captain_profile_service_category_check
      CHECK (service_category IN ('general', 'women_only', 'kids', 'men_only'));
  END IF;
END
$$;

COMMIT;
