-- Domino: server-owned rounds. `state` holds every hand and is never sent as is.
CREATE TABLE IF NOT EXISTS domino_room (
  id BIGSERIAL PRIMARY KEY,
  invite_code VARCHAR(6) UNIQUE,
  host_user_id BIGINT NOT NULL REFERENCES app_user(id) ON DELETE CASCADE,
  mode VARCHAR(8) NOT NULL CHECK (mode IN ('duel','trio','pairs')),
  visibility VARCHAR(8) NOT NULL CHECK (visibility IN ('solo','private','public')),
  status VARCHAR(12) NOT NULL DEFAULT 'lobby'
    CHECK (status IN ('lobby','active','completed','cancelled')),
  target SMALLINT NOT NULL DEFAULT 101 CHECK (target BETWEEN 11 AND 501),
  bot_level SMALLINT NOT NULL DEFAULT 2 CHECK (bot_level BETWEEN 1 AND 3),
  state JSONB NOT NULL,
  state_version INTEGER NOT NULL DEFAULT 1,
  winner_side SMALLINT,
  -- next moment the worker must act: bot move, turn timeout, next deal, autostart
  due_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  started_at TIMESTAMPTZ,
  completed_at TIMESTAMPTZ,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_domino_room_due
  ON domino_room (due_at) WHERE status IN ('lobby','active') AND due_at IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_domino_room_open
  ON domino_room (mode, created_at) WHERE status = 'lobby' AND visibility = 'public';

CREATE TABLE IF NOT EXISTS domino_seat (
  room_id BIGINT NOT NULL REFERENCES domino_room(id) ON DELETE CASCADE,
  seat SMALLINT NOT NULL CHECK (seat BETWEEN 0 AND 3),
  -- NULL = bot. A player who leaves mid-game is replaced by a bot.
  user_id BIGINT REFERENCES app_user(id) ON DELETE SET NULL,
  bot_name VARCHAR(40),
  look JSONB NOT NULL DEFAULT '{}'::jsonb,
  last_seen_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  missed_turns SMALLINT NOT NULL DEFAULT 0,
  PRIMARY KEY (room_id, seat)
);
CREATE UNIQUE INDEX IF NOT EXISTS uq_domino_seat_user
  ON domino_seat (room_id, user_id) WHERE user_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_domino_seat_user ON domino_seat (user_id) WHERE user_id IS NOT NULL;

CREATE TABLE IF NOT EXISTS domino_profile (
  user_id BIGINT PRIMARY KEY REFERENCES app_user(id) ON DELETE CASCADE,
  xp INTEGER NOT NULL DEFAULT 0 CHECK (xp >= 0),
  games INTEGER NOT NULL DEFAULT 0,
  wins INTEGER NOT NULL DEFAULT 0,
  rounds_won INTEGER NOT NULL DEFAULT 0,
  bot_xp_day DATE,
  bot_xp_today INTEGER NOT NULL DEFAULT 0,
  tiles VARCHAR(16) NOT NULL DEFAULT 'ivory',
  table_skin VARCHAR(16) NOT NULL DEFAULT 'walnut',
  hand VARCHAR(16) NOT NULL DEFAULT 'bare',
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- A retried tap is answered with the current state, never played twice.
CREATE TABLE IF NOT EXISTS domino_command (
  room_id BIGINT NOT NULL REFERENCES domino_room(id) ON DELETE CASCADE,
  user_id BIGINT NOT NULL REFERENCES app_user(id) ON DELETE CASCADE,
  command_id VARCHAR(64) NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  PRIMARY KEY (room_id, user_id, command_id)
);
