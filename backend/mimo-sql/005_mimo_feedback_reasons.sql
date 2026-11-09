ALTER TABLE mimo_ai.answer_cache
  ADD COLUMN IF NOT EXISTS feedback_reasons JSONB NOT NULL DEFAULT '{}'::jsonb;

CREATE INDEX IF NOT EXISTS idx_mimo_ai_answer_feedback_reasons
  ON mimo_ai.answer_cache USING GIN (feedback_reasons);
