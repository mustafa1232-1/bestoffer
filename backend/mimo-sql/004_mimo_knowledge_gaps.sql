CREATE TABLE IF NOT EXISTS mimo_ai.knowledge_gap (
  id                   BIGSERIAL PRIMARY KEY,
  lang                 VARCHAR(8) NOT NULL DEFAULT 'ar',
  question_redacted    TEXT NOT NULL,
  normalized_question  TEXT NOT NULL,
  question_hash        CHAR(64) NOT NULL,
  intent               VARCHAR(48),
  concepts             TEXT[] NOT NULL DEFAULT '{}',
  occurrences          INTEGER NOT NULL DEFAULT 1,
  status               VARCHAR(16) NOT NULL DEFAULT 'open'
                         CHECK (status IN ('open', 'candidate', 'resolved', 'ignored')),
  candidate_answer     TEXT,
  candidate_source     VARCHAR(32),
  last_error           VARCHAR(160),
  first_seen_at        TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  last_seen_at         TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  resolved_at          TIMESTAMPTZ,
  updated_at           TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (question_hash, lang)
);

CREATE INDEX IF NOT EXISTS idx_mimo_ai_gap_status_occurrences
  ON mimo_ai.knowledge_gap (status, occurrences DESC, last_seen_at DESC);

CREATE INDEX IF NOT EXISTS idx_mimo_ai_gap_concepts
  ON mimo_ai.knowledge_gap USING GIN (concepts);
