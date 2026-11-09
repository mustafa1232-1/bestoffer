CREATE TABLE IF NOT EXISTS marketing_notification_campaign (
  id BIGSERIAL PRIMARY KEY,
  title TEXT NOT NULL,
  body TEXT NOT NULL,
  target TEXT NOT NULL DEFAULT 'customer_home',
  payload JSONB NOT NULL DEFAULT '{}'::jsonb,
  variants JSONB NOT NULL DEFAULT '[]'::jsonb,
  cadence TEXT NOT NULL DEFAULT 'once'
    CHECK (cadence IN ('once', 'daily', 'every_4_hours')),
  next_run_at TIMESTAMPTZ NOT NULL,
  time_zone TEXT NOT NULL DEFAULT 'Asia/Baghdad',
  quiet_start SMALLINT NOT NULL DEFAULT 22 CHECK (quiet_start BETWEEN 0 AND 23),
  quiet_end SMALLINT NOT NULL DEFAULT 9 CHECK (quiet_end BETWEEN 0 AND 23),
  status TEXT NOT NULL DEFAULT 'active'
    CHECK (status IN ('active', 'paused', 'completed', 'cancelled')),
  created_by BIGINT REFERENCES app_user(id) ON DELETE SET NULL,
  is_system BOOLEAN NOT NULL DEFAULT FALSE,
  last_run_at TIMESTAMPTZ,
  sent_count BIGINT NOT NULL DEFAULT 0,
  run_count INTEGER NOT NULL DEFAULT 0,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_marketing_campaign_due
  ON marketing_notification_campaign (next_run_at, id)
  WHERE status = 'active';

CREATE TABLE IF NOT EXISTS marketing_notification_campaign_run (
  id BIGSERIAL PRIMARY KEY,
  campaign_id BIGINT NOT NULL REFERENCES marketing_notification_campaign(id) ON DELETE CASCADE,
  run_key TEXT NOT NULL,
  started_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  completed_at TIMESTAMPTZ,
  recipient_count INTEGER NOT NULL DEFAULT 0,
  status TEXT NOT NULL DEFAULT 'running'
    CHECK (status IN ('running', 'completed', 'failed')),
  error_code TEXT,
  UNIQUE (campaign_id, run_key)
);

INSERT INTO marketing_notification_campaign
  (title, body, target, payload, variants, cadence, next_run_at, is_system)
SELECT
  'شنو مشتهي اليوم؟',
  'خلّي مسلكي يختار لك وجبة الغدة ويوصلها لبابك.',
  'customer_shopping',
  '{"target":"customer_shopping","targetModule":"customer","appSurface":"user","roleScope":"customer","notificationType":"marketing.campaign"}'::jsonb,
  '[
    {"title":"شنو مشتهي اليوم؟","body":"خلّي مسلكي يختار لك وجبة الغدة ويوصلها لبابك."},
    {"title":"حلي يومك بشي طيب 🍰","body":"شنو رأيك تطلب حلويات من مسلكي؟ افتح وشوف الأقرب إلك."},
    {"title":"العروض تنتظرك","body":"افتح مسلكي وشوف أحدث العروض والأسعار القريبة منك."},
    {"title":"ناقصك شي للبيت؟","body":"تسوّق احتياجاتك من أكثر من متجر بسلة واحدة."}
  ]'::jsonb,
  'every_4_hours',
  date_trunc('hour', NOW() AT TIME ZONE 'Asia/Baghdad') AT TIME ZONE 'Asia/Baghdad' + INTERVAL '4 hours',
  TRUE
WHERE NOT EXISTS (
  SELECT 1 FROM marketing_notification_campaign WHERE is_system = TRUE
);
