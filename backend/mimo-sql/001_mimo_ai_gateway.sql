CREATE TABLE IF NOT EXISTS mimo_ai.conversation (
  id              VARCHAR(96) PRIMARY KEY,
  actor_ref       CHAR(64) NOT NULL,
  lang            VARCHAR(8) NOT NULL DEFAULT 'ar',
  platform        VARCHAR(24),
  app_version     VARCHAR(48),
  message_count   INTEGER NOT NULL DEFAULT 0,
  created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_mimo_ai_conversation_actor_time
  ON mimo_ai.conversation (actor_ref, updated_at DESC);

CREATE TABLE IF NOT EXISTS mimo_ai.message (
  id               BIGSERIAL PRIMARY KEY,
  conversation_id  VARCHAR(96) NOT NULL REFERENCES mimo_ai.conversation(id) ON DELETE CASCADE,
  turn_id           VARCHAR(96) NOT NULL,
  actor_ref         CHAR(64) NOT NULL,
  role              VARCHAR(12) NOT NULL CHECK (role IN ('user', 'assistant')),
  content_redacted  TEXT NOT NULL,
  content_hash      CHAR(64) NOT NULL,
  source            VARCHAR(24) NOT NULL DEFAULT 'live',
  provider          VARCHAR(32),
  model             VARCHAR(120),
  metadata          JSONB NOT NULL DEFAULT '{}'::jsonb,
  created_at        TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (conversation_id, turn_id, role)
);

CREATE INDEX IF NOT EXISTS idx_mimo_ai_message_actor_time
  ON mimo_ai.message (actor_ref, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_mimo_ai_message_content_hash
  ON mimo_ai.message (content_hash);

CREATE TABLE IF NOT EXISTS mimo_ai.answer_cache (
  id                   BIGSERIAL PRIMARY KEY,
  actor_ref            CHAR(64),
  lang                 VARCHAR(8) NOT NULL DEFAULT 'ar',
  question_redacted    TEXT NOT NULL,
  normalized_question  TEXT NOT NULL,
  question_hash        CHAR(64) NOT NULL,
  keywords             TEXT[] NOT NULL DEFAULT '{}',
  answer_redacted      TEXT NOT NULL,
  ui                   JSONB NOT NULL DEFAULT '[]'::jsonb,
  provider             VARCHAR(32),
  model                VARCHAR(120),
  confidence           NUMERIC(5,4) NOT NULL DEFAULT 0.9000,
  status               VARCHAR(16) NOT NULL DEFAULT 'active'
                         CHECK (status IN ('active', 'review', 'rejected')),
  embedding            JSONB,
  embedding_model      VARCHAR(120),
  hits                 INTEGER NOT NULL DEFAULT 0,
  feedback_up          INTEGER NOT NULL DEFAULT 0,
  feedback_down        INTEGER NOT NULL DEFAULT 0,
  expires_at           TIMESTAMPTZ,
  created_at           TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at           TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_mimo_ai_answer_global_unique
  ON mimo_ai.answer_cache (question_hash, lang)
  WHERE actor_ref IS NULL;

CREATE UNIQUE INDEX IF NOT EXISTS idx_mimo_ai_answer_user_unique
  ON mimo_ai.answer_cache (actor_ref, question_hash, lang)
  WHERE actor_ref IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_mimo_ai_answer_active_time
  ON mimo_ai.answer_cache (status, updated_at DESC);

CREATE INDEX IF NOT EXISTS idx_mimo_ai_answer_keywords
  ON mimo_ai.answer_cache USING GIN (keywords);

CREATE TABLE IF NOT EXISTS mimo_ai.provider_call (
  id              BIGSERIAL PRIMARY KEY,
  provider        VARCHAR(32) NOT NULL,
  model           VARCHAR(120),
  operation       VARCHAR(24) NOT NULL,
  ok              BOOLEAN NOT NULL,
  latency_ms      INTEGER,
  error_code      VARCHAR(160),
  input_tokens    INTEGER NOT NULL DEFAULT 0,
  output_tokens   INTEGER NOT NULL DEFAULT 0,
  created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_mimo_ai_provider_call_time
  ON mimo_ai.provider_call (provider, created_at DESC);

CREATE TABLE IF NOT EXISTS mimo_ai.provider_health (
  provider          VARCHAR(32) PRIMARY KEY,
  available         BOOLEAN NOT NULL DEFAULT TRUE,
  consecutive_failures INTEGER NOT NULL DEFAULT 0,
  last_error        VARCHAR(160),
  last_latency_ms   INTEGER,
  last_success_at   TIMESTAMPTZ,
  cooldown_until    TIMESTAMPTZ,
  updated_at        TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

