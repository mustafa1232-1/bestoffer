CREATE TABLE IF NOT EXISTS mimo_ai.place (
  id BIGSERIAL PRIMARY KEY,
  source TEXT NOT NULL,
  source_id TEXT NOT NULL,
  kind TEXT NOT NULL,
  name TEXT NOT NULL,
  name_ar TEXT,
  name_en TEXT,
  official_name TEXT,
  aliases TEXT[] NOT NULL DEFAULT '{}',
  address_text TEXT,
  latitude DOUBLE PRECISION NOT NULL,
  longitude DOUBLE PRECISION NOT NULL,
  tags JSONB NOT NULL DEFAULT '{}'::jsonb,
  confidence NUMERIC(4,3) NOT NULL DEFAULT 0.800,
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  source_updated_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (source, source_id)
);

CREATE INDEX IF NOT EXISTS idx_mimo_place_active_kind
  ON mimo_ai.place (is_active, kind);
CREATE INDEX IF NOT EXISTS idx_mimo_place_source
  ON mimo_ai.place (source, source_id);
CREATE INDEX IF NOT EXISTS idx_mimo_place_aliases_gin
  ON mimo_ai.place USING GIN (aliases);

CREATE TABLE IF NOT EXISTS mimo_ai.place_alias (
  id BIGSERIAL PRIMARY KEY,
  place_id BIGINT NOT NULL REFERENCES mimo_ai.place(id) ON DELETE CASCADE,
  alias TEXT NOT NULL,
  normalized_alias TEXT NOT NULL,
  source TEXT NOT NULL DEFAULT 'community',
  status TEXT NOT NULL DEFAULT 'pending'
    CHECK (status IN ('pending', 'verified', 'rejected')),
  confirmations INTEGER NOT NULL DEFAULT 0,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (place_id, normalized_alias)
);

CREATE INDEX IF NOT EXISTS idx_mimo_place_alias_verified
  ON mimo_ai.place_alias (status, normalized_alias);

CREATE TABLE IF NOT EXISTS mimo_ai.place_sync_run (
  id BIGSERIAL PRIMARY KEY,
  source TEXT NOT NULL,
  scope TEXT NOT NULL,
  status TEXT NOT NULL,
  imported_count INTEGER NOT NULL DEFAULT 0,
  error_text TEXT,
  started_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  finished_at TIMESTAMPTZ
);
