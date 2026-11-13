DO $$
DECLARE
  target_owner_id BIGINT;
  target_count INTEGER;
  updated_count INTEGER;
BEGIN
  SELECT COUNT(*), MIN(u.id)
  INTO target_count, target_owner_id
  FROM merchant m
  JOIN app_user u ON u.id = m.owner_user_id
  WHERE m.name = 'مائدة الصقر'
    AND u.phone = '07814208373'
    AND u.role = 'owner'
    AND COALESCE(u.is_super_admin, FALSE) = FALSE
    AND COALESCE(u.is_account_disabled, FALSE) = FALSE;

  -- Fresh QA databases do not contain this production merchant. Treat absence
  -- as a safe no-op while still refusing ambiguous production matches.
  IF target_count = 0 THEN
    RETURN;
  END IF;

  IF target_count <> 1 OR target_owner_id IS NULL THEN
    RAISE EXCEPTION
      'Expected exactly one eligible owner for Maedat Al-Saqr/07814208373, found %',
      target_count;
  END IF;

  UPDATE app_user
  SET pin_hash = '$2a$12$YjY5w/U5OQtITQaUvsIP..30wJ0GYVDHagUyASqHcEZp2v9KKx.i2',
      must_change_pin = FALSE,
      failed_login_attempts = 0,
      locked_until = NULL,
      last_failed_login_at = NULL,
      updated_at = NOW()
  WHERE id = target_owner_id;

  GET DIAGNOSTICS updated_count = ROW_COUNT;
  IF updated_count <> 1 THEN
    RAISE EXCEPTION 'Owner PIN reset updated % rows instead of one', updated_count;
  END IF;

  UPDATE user_session
  SET is_revoked = TRUE,
      revoked_at = NOW(),
      revoked_reason = 'merchant_owner_pin_reset',
      updated_at = NOW()
  WHERE user_id = target_owner_id
    AND is_revoked = FALSE;
END $$;
