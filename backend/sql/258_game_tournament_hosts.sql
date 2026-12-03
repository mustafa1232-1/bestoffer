-- Hosted tournaments for domino, «چاي وچذب» and the knowledge game.
-- * game_tournament_host: accounts an admin allowed to organise tournaments.
-- * game_tournament_invite: a host's invitation to one person (accept/decline).
-- * events get a host and may be invite-only (players added or invited only).
-- * domino events may be played by teams of two (2 v 2): both partners share
--   a slot, told apart by team_seat.
-- * domino_profile.always_ready: skip the talk minute before/between hands.
-- Lock order: as in 255-257, app_user first, then the game tables.

-- @SPLIT
SET LOCAL lock_timeout = '10s';
LOCK TABLE app_user IN SHARE ROW EXCLUSIVE MODE;
CREATE TABLE IF NOT EXISTS game_tournament_host (
  user_id BIGINT PRIMARY KEY REFERENCES app_user(id) ON DELETE CASCADE,
  granted_by BIGINT REFERENCES app_user(id) ON DELETE SET NULL,
  granted_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  note VARCHAR(120) NOT NULL DEFAULT ''
);
CREATE TABLE IF NOT EXISTS game_tournament_invite (
  id BIGSERIAL PRIMARY KEY,
  game VARCHAR(12) NOT NULL CHECK (game IN ('domino','chathab','knowledge')),
  event_id BIGINT NOT NULL,
  user_id BIGINT NOT NULL REFERENCES app_user(id) ON DELETE CASCADE,
  invited_by BIGINT REFERENCES app_user(id) ON DELETE SET NULL,
  status VARCHAR(10) NOT NULL DEFAULT 'pending'
    CHECK (status IN ('pending','accepted','declined','cancelled')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  responded_at TIMESTAMPTZ,
  UNIQUE (game, event_id, user_id)
);
CREATE INDEX IF NOT EXISTS idx_game_tournament_invite_user
  ON game_tournament_invite (user_id, status, created_at DESC);

-- @SPLIT
SET LOCAL lock_timeout = '10s';
ALTER TABLE domino_event
  ADD COLUMN IF NOT EXISTS host_user_id BIGINT REFERENCES app_user(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS invite_only BOOLEAN NOT NULL DEFAULT FALSE,
  ADD COLUMN IF NOT EXISTS team_size SMALLINT NOT NULL DEFAULT 1;
ALTER TABLE domino_event DROP CONSTRAINT IF EXISTS domino_event_max_players_check;
ALTER TABLE domino_event DROP CONSTRAINT IF EXISTS domino_event_max_players_range;
ALTER TABLE domino_event ADD CONSTRAINT domino_event_max_players_range CHECK (max_players BETWEEN 4 AND 128);
ALTER TABLE domino_event DROP CONSTRAINT IF EXISTS domino_event_team_size_check;
ALTER TABLE domino_event ADD CONSTRAINT domino_event_team_size_check CHECK (team_size IN (1,2));
ALTER TABLE domino_event_player
  ADD COLUMN IF NOT EXISTS team_seat SMALLINT NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS partner_user_id BIGINT REFERENCES app_user(id) ON DELETE SET NULL;
ALTER TABLE domino_event_player DROP CONSTRAINT IF EXISTS domino_event_player_event_id_slot_key;
ALTER TABLE domino_event_player DROP CONSTRAINT IF EXISTS domino_event_player_slot_seat_key;
ALTER TABLE domino_event_player ADD CONSTRAINT domino_event_player_slot_seat_key UNIQUE (event_id, slot, team_seat);
CREATE INDEX IF NOT EXISTS idx_domino_event_host ON domino_event (host_user_id) WHERE host_user_id IS NOT NULL;

-- @SPLIT
SET LOCAL lock_timeout = '10s';
ALTER TABLE chathab_event
  ADD COLUMN IF NOT EXISTS host_user_id BIGINT REFERENCES app_user(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS invite_only BOOLEAN NOT NULL DEFAULT FALSE;
ALTER TABLE chathab_event DROP CONSTRAINT IF EXISTS chathab_event_max_players_check;
ALTER TABLE chathab_event DROP CONSTRAINT IF EXISTS chathab_event_max_players_range;
ALTER TABLE chathab_event ADD CONSTRAINT chathab_event_max_players_range CHECK (max_players BETWEEN 4 AND 128);
CREATE INDEX IF NOT EXISTS idx_chathab_event_host ON chathab_event (host_user_id) WHERE host_user_id IS NOT NULL;

-- @SPLIT
SET LOCAL lock_timeout = '10s';
ALTER TABLE maslaki_quiz_event
  ADD COLUMN IF NOT EXISTS host_user_id BIGINT REFERENCES app_user(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS invite_only BOOLEAN NOT NULL DEFAULT FALSE;
CREATE INDEX IF NOT EXISTS idx_quiz_event_host ON maslaki_quiz_event (host_user_id) WHERE host_user_id IS NOT NULL;

-- @SPLIT
SET LOCAL lock_timeout = '10s';
ALTER TABLE domino_profile ADD COLUMN IF NOT EXISTS always_ready BOOLEAN NOT NULL DEFAULT FALSE;
