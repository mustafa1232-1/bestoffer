INSERT INTO app_section_availability (
  section_key,
  display_name,
  parent_section_key,
  surface_scope,
  status,
  is_visible,
  user_message,
  sort_order,
  allow_existing_active_access,
  metadata_json
)
VALUES (
  'open_market',
  'سوق بسماية المفتوح',
  NULL,
  'user',
  'open',
  TRUE,
  NULL,
  90,
  TRUE,
  '{"module":"open_market"}'::jsonb
)
ON CONFLICT (surface_scope, section_key) DO UPDATE SET
  display_name = EXCLUDED.display_name,
  sort_order = EXCLUDED.sort_order,
  metadata_json = COALESCE(app_section_availability.metadata_json, '{}'::jsonb) || EXCLUDED.metadata_json,
  updated_at = NOW();
