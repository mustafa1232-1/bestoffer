ALTER TABLE mimo_ai.answer_cache
  ADD COLUMN IF NOT EXISTS canonical_question TEXT,
  ADD COLUMN IF NOT EXISTS intent VARCHAR(48),
  ADD COLUMN IF NOT EXISTS concepts TEXT[] NOT NULL DEFAULT '{}',
  ADD COLUMN IF NOT EXISTS answer_parts JSONB NOT NULL DEFAULT '[]'::jsonb,
  ADD COLUMN IF NOT EXISTS rationale TEXT,
  ADD COLUMN IF NOT EXISTS source_kind VARCHAR(32),
  ADD COLUMN IF NOT EXISTS learning_metadata JSONB NOT NULL DEFAULT '{}'::jsonb;

CREATE INDEX IF NOT EXISTS idx_mimo_ai_answer_concepts
  ON mimo_ai.answer_cache USING GIN (concepts);

CREATE INDEX IF NOT EXISTS idx_mimo_ai_answer_intent_active
  ON mimo_ai.answer_cache (intent, status, updated_at DESC);
