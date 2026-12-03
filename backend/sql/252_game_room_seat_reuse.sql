-- A departed player keeps a history row (left_at) but no longer owns the seat.
DO $$
DECLARE c TEXT;
BEGIN
  SELECT conname INTO c FROM pg_constraint
   WHERE conrelid = 'game_membership'::regclass AND contype = 'u'
     AND pg_get_constraintdef(oid) = 'UNIQUE (room_id, seat_number)';
  IF c IS NOT NULL THEN
    EXECUTE format('ALTER TABLE game_membership DROP CONSTRAINT %I', c);
  END IF;
END $$;
CREATE UNIQUE INDEX IF NOT EXISTS uq_game_membership_live_seat
  ON game_membership (room_id, seat_number) WHERE left_at IS NULL;

-- Stale rooms are closed by a periodic sweep.
CREATE INDEX IF NOT EXISTS idx_mafia_room_open
  ON mafia_room (id) WHERE status NOT IN ('completed','cancelled');
CREATE INDEX IF NOT EXISTS idx_game_room_lobby ON game_room (id) WHERE status = 'lobby';
