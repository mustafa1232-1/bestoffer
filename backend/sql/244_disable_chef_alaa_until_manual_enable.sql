DO $$
DECLARE
  matched_count INTEGER;
BEGIN
  SELECT COUNT(*)::INTEGER
    INTO matched_count
  FROM merchant
  WHERE name ILIKE '%الشيف%'
    AND name ILIKE '%علاء%';

  IF matched_count <> 1 THEN
    RAISE EXCEPTION
      'Expected exactly one Chef Alaa merchant, found %', matched_count;
  END IF;

  UPDATE merchant
  SET is_open = FALSE,
      is_disabled = TRUE,
      updated_at = NOW()
  WHERE name ILIKE '%الشيف%'
    AND name ILIKE '%علاء%';
END $$;
