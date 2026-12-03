-- «چاي وچذب»: a family bluffing card game. Server-owned tables (`state` holds every
-- hand and every tray's hidden sour glass, and is never sent as is), chat with
-- masked words, reports, watching, profiles with Maslaki looks, and scheduled
-- tournaments of tables of up to 4.
-- Lock order: each part is its own transaction; app_user (referenced by every
-- new table) is taken first, the way 255/256 do, and never waited on for long.

-- @SPLIT
SET LOCAL lock_timeout = '10s';
LOCK TABLE app_user IN SHARE ROW EXCLUSIVE MODE;
-- ---- tournaments
CREATE TABLE IF NOT EXISTS chathab_event (
  id BIGSERIAL PRIMARY KEY,
  title VARCHAR(80) NOT NULL,
  prize VARCHAR(240) NOT NULL DEFAULT '',
  starts_at TIMESTAMPTZ NOT NULL,
  checkin_minutes SMALLINT NOT NULL DEFAULT 15 CHECK (checkin_minutes BETWEEN 5 AND 60),
  max_players SMALLINT NOT NULL DEFAULT 64 CHECK (max_players IN (4,8,16,32,64,128)),
  -- only accounts with a verified phone may register
  require_verified BOOLEAN NOT NULL DEFAULT FALSE,
  match_minutes SMALLINT NOT NULL DEFAULT 15 CHECK (match_minutes BETWEEN 5 AND 60),
  status VARCHAR(12) NOT NULL DEFAULT 'open'
    CHECK (status IN ('open','checkin','active','completed','cancelled')),
  -- players placed in the draw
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
CREATE INDEX IF NOT EXISTS idx_chathab_event_open ON chathab_event (status, starts_at)
  WHERE status IN ('open','checkin','active');
CREATE TABLE IF NOT EXISTS chathab_event_player (
  event_id BIGINT NOT NULL REFERENCES chathab_event(id) ON DELETE CASCADE,
  user_id BIGINT NOT NULL REFERENCES app_user(id) ON DELETE CASCADE,
  registered_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  checked_in_at TIMESTAMPTZ,
  slot SMALLINT,
  out BOOLEAN NOT NULL DEFAULT FALSE,
  PRIMARY KEY (event_id, user_id),
  UNIQUE (event_id, slot)
);
CREATE INDEX IF NOT EXISTS idx_chathab_event_player_user ON chathab_event_player (user_id, event_id);

-- ---- tables (rooms)
CREATE TABLE IF NOT EXISTS chathab_room (
  id BIGSERIAL PRIMARY KEY,
  invite_code VARCHAR(6) UNIQUE,
  host_user_id BIGINT NOT NULL REFERENCES app_user(id) ON DELETE CASCADE,
  visibility VARCHAR(8) NOT NULL CHECK (visibility IN ('solo','private','public','cup')),
  status VARCHAR(12) NOT NULL DEFAULT 'lobby'
    CHECK (status IN ('lobby','active','completed','cancelled')),
  -- seats in the game, fixed when it starts
  players SMALLINT NOT NULL DEFAULT 4 CHECK (players BETWEEN 2 AND 4),
  state JSONB NOT NULL,
  state_version INTEGER NOT NULL DEFAULT 1,
  winner_seat SMALLINT,
  -- next moment the worker must act: bot move, turn timeout, next deal, autostart
  due_at TIMESTAMPTZ,
  event_id BIGINT REFERENCES chathab_event(id) ON DELETE SET NULL,
  event_round SMALLINT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  started_at TIMESTAMPTZ,
  completed_at TIMESTAMPTZ,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_chathab_room_due
  ON chathab_room (due_at) WHERE status IN ('lobby','active') AND due_at IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_chathab_room_open
  ON chathab_room (created_at) WHERE status = 'lobby' AND visibility = 'public';
CREATE INDEX IF NOT EXISTS idx_chathab_room_live
  ON chathab_room (started_at DESC) WHERE status = 'active' AND visibility IN ('public','cup');

CREATE TABLE IF NOT EXISTS chathab_seat (
  room_id BIGINT NOT NULL REFERENCES chathab_room(id) ON DELETE CASCADE,
  seat SMALLINT NOT NULL CHECK (seat BETWEEN 0 AND 3),
  -- NULL = bot. A player who leaves an ordinary game is replaced by a bot.
  user_id BIGINT REFERENCES app_user(id) ON DELETE SET NULL,
  bot_name VARCHAR(40),
  look JSONB NOT NULL DEFAULT '{}'::jsonb,
  last_seen_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  missed_turns SMALLINT NOT NULL DEFAULT 0,
  -- walked out of a tournament table (out of the game, free to go)
  gone BOOLEAN NOT NULL DEFAULT FALSE,
  PRIMARY KEY (room_id, seat)
);
CREATE UNIQUE INDEX IF NOT EXISTS uq_chathab_seat_user
  ON chathab_seat (room_id, user_id) WHERE user_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_chathab_seat_user_room
  ON chathab_seat (user_id, room_id) WHERE user_id IS NOT NULL;

CREATE TABLE IF NOT EXISTS chathab_event_table (
  event_id BIGINT NOT NULL REFERENCES chathab_event(id) ON DELETE CASCADE,
  round SMALLINT NOT NULL CHECK (round BETWEEN 1 AND 8),
  idx SMALLINT NOT NULL CHECK (idx BETWEEN 0 AND 31),
  -- event slots in seat order
  slots SMALLINT[] NOT NULL,
  winner_slot SMALLINT,
  -- a single player: through without playing
  bye BOOLEAN NOT NULL DEFAULT FALSE,
  room_id BIGINT REFERENCES chathab_room(id) ON DELETE SET NULL,
  starts_at TIMESTAMPTZ,
  started_at TIMESTAMPTZ,
  -- after it the next call ends the game
  deadline_at TIMESTAMPTZ,
  PRIMARY KEY (event_id, round, idx)
);
CREATE INDEX IF NOT EXISTS idx_chathab_event_table_room
  ON chathab_event_table (room_id) WHERE room_id IS NOT NULL;

-- A retried tap is answered with the current state, never played twice.
CREATE TABLE IF NOT EXISTS chathab_command (
  room_id BIGINT NOT NULL REFERENCES chathab_room(id) ON DELETE CASCADE,
  user_id BIGINT NOT NULL REFERENCES app_user(id) ON DELETE CASCADE,
  command_id VARCHAR(64) NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  PRIMARY KEY (room_id, user_id, command_id)
);

CREATE TABLE IF NOT EXISTS chathab_profile (
  user_id BIGINT PRIMARY KEY REFERENCES app_user(id) ON DELETE CASCADE,
  games INTEGER NOT NULL DEFAULT 0,
  wins INTEGER NOT NULL DEFAULT 0,
  xp INTEGER NOT NULL DEFAULT 0 CHECK (xp >= 0),
  -- {person, frame, hat, scarf, crown}
  look JSONB NOT NULL DEFAULT '{}'::jsonb,
  stats JSONB NOT NULL DEFAULT '{}'::jsonb,
  badges JSONB NOT NULL DEFAULT '[]'::jsonb,
  bot_xp_day DATE,
  bot_xp_today INTEGER NOT NULL DEFAULT 0,
  chat_muted_until TIMESTAMPTZ,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- @SPLIT
SET LOCAL lock_timeout = '10s';
LOCK TABLE app_user IN SHARE ROW EXCLUSIVE MODE;
-- ---- chat, reports, watching
CREATE TABLE IF NOT EXISTS chathab_message (
  id BIGSERIAL PRIMARY KEY,
  room_id BIGINT NOT NULL REFERENCES chathab_room(id) ON DELETE CASCADE,
  user_id BIGINT REFERENCES app_user(id) ON DELETE SET NULL,
  -- always the masked text
  body VARCHAR(240) NOT NULL,
  flagged BOOLEAN NOT NULL DEFAULT FALSE,
  -- what was typed, kept only when flagged and shown only to moderators
  original VARCHAR(240),
  kind VARCHAR(8) NOT NULL DEFAULT 'text' CHECK (kind IN ('text','phrase')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_chathab_message_room ON chathab_message (room_id, id DESC);
CREATE INDEX IF NOT EXISTS idx_chathab_message_user ON chathab_message (user_id, created_at DESC);

-- Deleting people can reach one report through several keys at once (host's
-- room cascades; reporter, reported and message are set NULL). The room and
-- message checks wait for commit so a row the cascade removes is not checked.
CREATE TABLE IF NOT EXISTS chathab_report (
  id BIGSERIAL PRIMARY KEY,
  room_id BIGINT NOT NULL REFERENCES chathab_room(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
  message_id BIGINT REFERENCES chathab_message(id) ON DELETE SET NULL DEFERRABLE INITIALLY DEFERRED,
  reporter_id BIGINT REFERENCES app_user(id) ON DELETE SET NULL,
  reported_user_id BIGINT REFERENCES app_user(id) ON DELETE SET NULL,
  reason VARCHAR(200) NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  resolved_at TIMESTAMPTZ
);
CREATE INDEX IF NOT EXISTS idx_chathab_report_room ON chathab_report (room_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_chathab_report_open ON chathab_report (created_at DESC) WHERE resolved_at IS NULL;
CREATE INDEX IF NOT EXISTS idx_chathab_report_reporter ON chathab_report (reporter_id, created_at DESC);

CREATE TABLE IF NOT EXISTS chathab_watch (
  room_id BIGINT NOT NULL REFERENCES chathab_room(id) ON DELETE CASCADE,
  user_id BIGINT NOT NULL REFERENCES app_user(id) ON DELETE CASCADE,
  seen_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  PRIMARY KEY (room_id, user_id)
);
