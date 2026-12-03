-- Domino: characters, invites, weekly league, watching and the eight-player cup.
-- Lock order: each part is its own transaction and holds one table of a running
-- game at a time (games lock domino_room, then seats and profiles). Where
-- app_user is needed too it comes first, as when an account is deleted.

-- ---- cup
CREATE TABLE IF NOT EXISTS domino_cup (
  id BIGSERIAL PRIMARY KEY,
  status VARCHAR(12) NOT NULL DEFAULT 'lobby'
    CHECK (status IN ('lobby','active','completed','cancelled')),
  due_at TIMESTAMPTZ,
  winner_slot SMALLINT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  started_at TIMESTAMPTZ,
  completed_at TIMESTAMPTZ
);
CREATE INDEX IF NOT EXISTS idx_domino_cup_open ON domino_cup (status, due_at)
  WHERE status IN ('lobby','active');
ALTER TABLE domino_room
  ADD COLUMN IF NOT EXISTS cup_id BIGINT REFERENCES domino_cup(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS cup_round SMALLINT;
ALTER TABLE domino_room DROP CONSTRAINT IF EXISTS domino_room_visibility_check;
ALTER TABLE domino_room ADD CONSTRAINT domino_room_visibility_check
  CHECK (visibility IN ('solo','private','public','cup'));
CREATE INDEX IF NOT EXISTS idx_domino_room_live
  ON domino_room (started_at DESC) WHERE status = 'active' AND visibility IN ('public','cup');
CREATE TABLE IF NOT EXISTS domino_cup_match (
  cup_id BIGINT NOT NULL REFERENCES domino_cup(id) ON DELETE CASCADE,
  round SMALLINT NOT NULL CHECK (round BETWEEN 1 AND 3),
  idx SMALLINT NOT NULL CHECK (idx BETWEEN 0 AND 3),
  slot_a SMALLINT,
  slot_b SMALLINT,
  score_a SMALLINT NOT NULL DEFAULT 0,
  score_b SMALLINT NOT NULL DEFAULT 0,
  winner_slot SMALLINT,
  room_id BIGINT REFERENCES domino_room(id) ON DELETE SET NULL,
  starts_at TIMESTAMPTZ,
  started_at TIMESTAMPTZ,
  PRIMARY KEY (cup_id, round, idx)
);
CREATE INDEX IF NOT EXISTS idx_domino_cup_match_room
  ON domino_cup_match (room_id) WHERE room_id IS NOT NULL;

-- @SPLIT
CREATE INDEX IF NOT EXISTS idx_domino_seat_user_room
  ON domino_seat (user_id, room_id) WHERE user_id IS NOT NULL;

-- @SPLIT
ALTER TABLE domino_profile
  ADD COLUMN IF NOT EXISTS person VARCHAR(16) NOT NULL DEFAULT 'shab',
  ADD COLUMN IF NOT EXISTS tier SMALLINT NOT NULL DEFAULT 1,
  -- {week, tier, rank, result, prizeXp} of the last settled week played
  ADD COLUMN IF NOT EXISTS league_last JSONB;

-- @SPLIT
LOCK TABLE app_user IN SHARE ROW EXCLUSIVE MODE;
LOCK TABLE domino_room IN SHARE ROW EXCLUSIVE MODE;
-- ---- invites
CREATE TABLE IF NOT EXISTS domino_invite (
  id BIGSERIAL PRIMARY KEY,
  room_id BIGINT NOT NULL REFERENCES domino_room(id) ON DELETE CASCADE,
  from_user_id BIGINT NOT NULL REFERENCES app_user(id) ON DELETE CASCADE,
  to_user_id BIGINT NOT NULL REFERENCES app_user(id) ON DELETE CASCADE,
  dismissed_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_domino_invite_to ON domino_invite (to_user_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_domino_invite_from ON domino_invite (from_user_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_domino_invite_room ON domino_invite (room_id, to_user_id);

-- ---- league. `week` is its first day, a Saturday in Baghdad.
CREATE TABLE IF NOT EXISTS domino_league_week (
  week DATE NOT NULL,
  user_id BIGINT NOT NULL REFERENCES app_user(id) ON DELETE CASCADE,
  tier SMALLINT NOT NULL CHECK (tier BETWEEN 1 AND 4),
  points INTEGER NOT NULL DEFAULT 0,
  games INTEGER NOT NULL DEFAULT 0,
  reached_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  PRIMARY KEY (week, user_id)
);
CREATE INDEX IF NOT EXISTS idx_domino_league_rank
  ON domino_league_week (week, tier, points DESC, reached_at, user_id);
CREATE TABLE IF NOT EXISTS domino_league_settled (
  week DATE PRIMARY KEY,
  settled_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
-- Rated games today between two people (a < b).
CREATE TABLE IF NOT EXISTS domino_pair_day (
  day DATE NOT NULL,
  user_a_id BIGINT NOT NULL REFERENCES app_user(id) ON DELETE CASCADE,
  user_b_id BIGINT NOT NULL REFERENCES app_user(id) ON DELETE CASCADE,
  games SMALLINT NOT NULL DEFAULT 0,
  PRIMARY KEY (day, user_a_id, user_b_id)
);

-- ---- watching
CREATE TABLE IF NOT EXISTS domino_watch (
  room_id BIGINT NOT NULL REFERENCES domino_room(id) ON DELETE CASCADE,
  user_id BIGINT NOT NULL REFERENCES app_user(id) ON DELETE CASCADE,
  seen_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  PRIMARY KEY (room_id, user_id)
);

-- ---- cup players
CREATE TABLE IF NOT EXISTS domino_cup_player (
  cup_id BIGINT NOT NULL REFERENCES domino_cup(id) ON DELETE CASCADE,
  slot SMALLINT NOT NULL CHECK (slot BETWEEN 0 AND 7),
  -- NULL = bot; someone who leaves is replaced by one.
  user_id BIGINT REFERENCES app_user(id) ON DELETE SET NULL,
  bot_name VARCHAR(40),
  look JSONB NOT NULL DEFAULT '{}'::jsonb,
  out BOOLEAN NOT NULL DEFAULT FALSE,
  -- free to play elsewhere: eliminated, replaced, or the cup is over
  done BOOLEAN NOT NULL DEFAULT FALSE,
  PRIMARY KEY (cup_id, slot)
);
CREATE UNIQUE INDEX IF NOT EXISTS uq_domino_cup_player_open
  ON domino_cup_player (user_id) WHERE user_id IS NOT NULL AND NOT done;
