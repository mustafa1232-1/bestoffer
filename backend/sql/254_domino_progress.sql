-- Domino: daily gift and tasks, achievements, and four more kinds of looks.
ALTER TABLE domino_profile
  ADD COLUMN IF NOT EXISTS back VARCHAR(16) NOT NULL DEFAULT 'plain',
  ADD COLUMN IF NOT EXISTS sleeve VARCHAR(16) NOT NULL DEFAULT 'navy',
  ADD COLUMN IF NOT EXISTS room VARCHAR(16) NOT NULL DEFAULT 'cafe',
  ADD COLUMN IF NOT EXISTS finish VARCHAR(16) NOT NULL DEFAULT 'confetti',
  ADD COLUMN IF NOT EXISTS stats JSONB NOT NULL DEFAULT '{}'::jsonb,
  ADD COLUMN IF NOT EXISTS badges JSONB NOT NULL DEFAULT '[]'::jsonb,
  -- {day, m:{metric:count}, claimed:[taskId]} ; a new Baghdad day starts empty
  ADD COLUMN IF NOT EXISTS daily JSONB NOT NULL DEFAULT '{}'::jsonb,
  ADD COLUMN IF NOT EXISTS gift_day VARCHAR(10),
  ADD COLUMN IF NOT EXISTS gift_streak INTEGER NOT NULL DEFAULT 0;
