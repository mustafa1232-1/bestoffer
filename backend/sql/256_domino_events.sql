-- Domino: scheduled public tournaments (events). Up to 128 real players, no
-- bots, a timed knockout of duels, a live final everyone can watch.
-- Lock order: as in 255, app_user comes before any table of a running game.

-- @SPLIT
LOCK TABLE app_user IN SHARE ROW EXCLUSIVE MODE;
CREATE TABLE IF NOT EXISTS domino_event (
  id BIGSERIAL PRIMARY KEY,
  title VARCHAR(80) NOT NULL,
  prize VARCHAR(240) NOT NULL DEFAULT '',
  starts_at TIMESTAMPTZ NOT NULL,
  checkin_minutes SMALLINT NOT NULL DEFAULT 15 CHECK (checkin_minutes BETWEEN 5 AND 60),
  max_players SMALLINT NOT NULL DEFAULT 64 CHECK (max_players IN (4,8,16,32,64,128)),
  target SMALLINT NOT NULL DEFAULT 51,
  final_target SMALLINT NOT NULL DEFAULT 101,
  -- only accounts with a verified phone may register
  require_verified BOOLEAN NOT NULL DEFAULT FALSE,
  match_minutes SMALLINT NOT NULL DEFAULT 20 CHECK (match_minutes BETWEEN 5 AND 60),
  status VARCHAR(12) NOT NULL DEFAULT 'open'
    CHECK (status IN ('open','checkin','active','completed','cancelled')),
  size SMALLINT,
  winner_slot SMALLINT,
  winner_user_id BIGINT REFERENCES app_user(id) ON DELETE SET NULL,
  announced_at TIMESTAMPTZ,
  final_announced BOOLEAN NOT NULL DEFAULT FALSE,
  created_by BIGINT REFERENCES app_user(id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  started_at TIMESTAMPTZ,
  completed_at TIMESTAMPTZ
);
CREATE INDEX IF NOT EXISTS idx_domino_event_open ON domino_event (status, starts_at)
  WHERE status IN ('open','checkin','active');
CREATE TABLE IF NOT EXISTS domino_event_player (
  event_id BIGINT NOT NULL REFERENCES domino_event(id) ON DELETE CASCADE,
  user_id BIGINT NOT NULL REFERENCES app_user(id) ON DELETE CASCADE,
  registered_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  checked_in_at TIMESTAMPTZ,
  slot SMALLINT,
  out BOOLEAN NOT NULL DEFAULT FALSE,
  PRIMARY KEY (event_id, user_id),
  UNIQUE (event_id, slot)
);
CREATE INDEX IF NOT EXISTS idx_domino_event_player_user ON domino_event_player (user_id, event_id);

-- @SPLIT
-- The strongest lock on domino_room first (ALTER), never an upgrade from a
-- weaker one, and never a long wait behind running games.
SET LOCAL lock_timeout = '10s';
ALTER TABLE domino_room
  ADD COLUMN IF NOT EXISTS event_id BIGINT REFERENCES domino_event(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS event_round SMALLINT;
CREATE TABLE IF NOT EXISTS domino_event_match (
  event_id BIGINT NOT NULL REFERENCES domino_event(id) ON DELETE CASCADE,
  round SMALLINT NOT NULL CHECK (round BETWEEN 1 AND 7),
  idx SMALLINT NOT NULL CHECK (idx BETWEEN 0 AND 63),
  slot_a SMALLINT,
  slot_b SMALLINT,
  score_a SMALLINT NOT NULL DEFAULT 0,
  score_b SMALLINT NOT NULL DEFAULT 0,
  winner_slot SMALLINT,
  -- walkover: one side had nobody, or did not turn up
  walkover BOOLEAN NOT NULL DEFAULT FALSE,
  room_id BIGINT REFERENCES domino_room(id) ON DELETE SET NULL,
  starts_at TIMESTAMPTZ,
  started_at TIMESTAMPTZ,
  -- after it the next round that leaves someone ahead ends the match
  deadline_at TIMESTAMPTZ,
  PRIMARY KEY (event_id, round, idx)
);
CREATE INDEX IF NOT EXISTS idx_domino_event_match_room
  ON domino_event_match (room_id) WHERE room_id IS NOT NULL;
