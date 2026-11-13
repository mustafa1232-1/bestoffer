DO $$
BEGIN
  IF EXISTS (
    SELECT 1
    FROM merchant
    WHERE type::text = 'restaurant'
      AND name ILIKE '%شيف%'
      AND name ILIKE '%علا%'
  ) AND NOT EXISTS (
    SELECT 1
    FROM merchant
    WHERE type::text = 'restaurant'
      AND name ILIKE '%شيف%'
      AND name ILIKE '%علا%'
      AND is_open = FALSE
      AND is_disabled = TRUE
  ) THEN
    RAISE EXCEPTION 'Chef Alaa was not found in the manually disabled state';
  END IF;
END $$;
