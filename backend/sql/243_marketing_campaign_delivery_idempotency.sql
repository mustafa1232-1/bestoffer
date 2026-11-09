CREATE INDEX IF NOT EXISTS idx_app_notification_marketing_run_user
  ON app_notification ((payload->>'campaignRunId'), user_id)
  WHERE type = 'marketing.campaign'
    AND payload ? 'campaignRunId';
