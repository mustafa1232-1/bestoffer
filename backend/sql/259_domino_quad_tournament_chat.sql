-- * domino_room.mode 'quad': four players, each for themselves (no teams).
-- * game_tournament_chat: one public text chat per tournament (no voice), for
--   its players, its host and moderators. Bodies are always masked; what was
--   typed is kept only when flagged, for moderators.
-- Lock order: as in 255-258, app_user first, then the game tables.

-- @SPLIT
SET LOCAL lock_timeout = '10s';
ALTER TABLE domino_room DROP CONSTRAINT IF EXISTS domino_room_mode_check;
ALTER TABLE domino_room ADD CONSTRAINT domino_room_mode_check
  CHECK (mode IN ('duel','trio','pairs','quad'));

-- @SPLIT
SET LOCAL lock_timeout = '10s';
LOCK TABLE app_user IN SHARE ROW EXCLUSIVE MODE;
CREATE TABLE IF NOT EXISTS game_tournament_chat (
  id BIGSERIAL PRIMARY KEY,
  game VARCHAR(12) NOT NULL CHECK (game IN ('domino','chathab','knowledge')),
  event_id BIGINT NOT NULL,
  user_id BIGINT REFERENCES app_user(id) ON DELETE SET NULL,
  body VARCHAR(300) NOT NULL,
  flagged BOOLEAN NOT NULL DEFAULT FALSE,
  original VARCHAR(300),
  hidden BOOLEAN NOT NULL DEFAULT FALSE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_game_tournament_chat_event
  ON game_tournament_chat (game, event_id, id DESC);
CREATE INDEX IF NOT EXISTS idx_game_tournament_chat_user
  ON game_tournament_chat (user_id, created_at DESC);
