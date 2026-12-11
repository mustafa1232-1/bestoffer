-- 262_merchant_display_priority.sql
-- Admin pin for customer store lists: lower display_priority shows first;
-- NULL = not pinned (normal sort). The app sorts pinned stores ahead of any
-- sort mode the customer picks.
-- Initial order (owner's request 2026-12-11): أسواق مسلكي, علوة مسلكي,
-- مجزرة مسلكي, then the bakeries (افران مسلكي, مخبز النجوم).

BEGIN;

ALTER TABLE merchant ADD COLUMN IF NOT EXISTS display_priority INTEGER;

UPDATE merchant SET display_priority = CASE id
  WHEN 265 THEN 1
  WHEN 52 THEN 2
  WHEN 53 THEN 3
  WHEN 54 THEN 4
  WHEN 266 THEN 5
END
WHERE id IN (265, 52, 53, 54, 266);

COMMIT;
