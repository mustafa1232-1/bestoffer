UPDATE merchant
SET is_open = FALSE,
    is_disabled = TRUE,
    updated_at = NOW()
WHERE LOWER(COALESCE(type, '')) = 'restaurant'
  AND name ILIKE '%شيف%'
  AND name ILIKE '%علا%';
