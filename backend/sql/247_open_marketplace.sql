CREATE TABLE IF NOT EXISTS open_market_listing (
  id BIGSERIAL PRIMARY KEY,
  seller_user_id BIGINT NOT NULL REFERENCES app_user(id) ON DELETE CASCADE,
  category_code VARCHAR(40) NOT NULL,
  subcategory_code VARCHAR(60),
  brand_code VARCHAR(60),
  attributes JSONB NOT NULL DEFAULT '{}'::jsonb,
  search_text TEXT NOT NULL DEFAULT '',
  listing_kind VARCHAR(16) NOT NULL DEFAULT 'sale' CHECK (listing_kind IN ('sale','wanted')),
  title VARCHAR(180) NOT NULL,
  description TEXT NOT NULL DEFAULT '',
  condition VARCHAR(16) NOT NULL DEFAULT 'used' CHECK (condition IN ('new','used','like_new')),
  price_iqd BIGINT NOT NULL DEFAULT 0 CHECK (price_iqd >= 0),
  negotiable BOOLEAN NOT NULL DEFAULT FALSE,
  location_label VARCHAR(180),
  phone VARCHAR(32),
  whatsapp_phone VARCHAR(32),
  status VARCHAR(20) NOT NULL DEFAULT 'active' CHECK (status IN ('active','sold','paused','removed')),
  promoted_until TIMESTAMPTZ,
  first_inquiry_at TIMESTAMPTZ,
  next_followup_at TIMESTAMPTZ,
  view_count INTEGER NOT NULL DEFAULT 0,
  inquiry_count INTEGER NOT NULL DEFAULT 0,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS open_market_listing_media (
  id BIGSERIAL PRIMARY KEY,
  listing_id BIGINT NOT NULL REFERENCES open_market_listing(id) ON DELETE CASCADE,
  image_url TEXT NOT NULL,
  sort_order SMALLINT NOT NULL DEFAULT 0,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS open_market_favorite (
  user_id BIGINT NOT NULL REFERENCES app_user(id) ON DELETE CASCADE,
  listing_id BIGINT NOT NULL REFERENCES open_market_listing(id) ON DELETE CASCADE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  PRIMARY KEY (user_id, listing_id)
);

CREATE TABLE IF NOT EXISTS open_market_event (
  id BIGSERIAL PRIMARY KEY,
  user_id BIGINT REFERENCES app_user(id) ON DELETE SET NULL,
  listing_id BIGINT REFERENCES open_market_listing(id) ON DELETE CASCADE,
  category_code VARCHAR(40),
  event_type VARCHAR(24) NOT NULL CHECK (event_type IN ('search','view','message_app','message_whatsapp','call_app','call_phone','call_whatsapp')),
  search_text VARCHAR(180),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS open_market_promotion_request (
  id BIGSERIAL PRIMARY KEY,
  listing_id BIGINT NOT NULL REFERENCES open_market_listing(id) ON DELETE CASCADE,
  requester_user_id BIGINT NOT NULL REFERENCES app_user(id) ON DELETE CASCADE,
  status VARCHAR(20) NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','approved','rejected','cancelled')),
  requested_days SMALLINT NOT NULL DEFAULT 7 CHECK (requested_days BETWEEN 1 AND 30),
  note VARCHAR(500),
  reviewed_by BIGINT REFERENCES app_user(id) ON DELETE SET NULL,
  reviewed_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_open_market_feed
  ON open_market_listing (status, promoted_until DESC NULLS LAST, created_at DESC, id DESC);
CREATE INDEX IF NOT EXISTS idx_open_market_category_feed
  ON open_market_listing (category_code, listing_kind, status, created_at DESC, id DESC);
CREATE INDEX IF NOT EXISTS idx_open_market_taxonomy_feed
  ON open_market_listing (category_code, subcategory_code, brand_code, status, created_at DESC, id DESC);
CREATE INDEX IF NOT EXISTS idx_open_market_attributes
  ON open_market_listing USING GIN (attributes jsonb_path_ops);
CREATE INDEX IF NOT EXISTS idx_open_market_seller
  ON open_market_listing (seller_user_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_open_market_followup
  ON open_market_listing (next_followup_at) WHERE status = 'active' AND next_followup_at IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_open_market_media_listing
  ON open_market_listing_media (listing_id, sort_order, id);
CREATE INDEX IF NOT EXISTS idx_open_market_event_affinity
  ON open_market_event (user_id, category_code, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_open_market_promotion_pending
  ON open_market_promotion_request (status, created_at ASC);
CREATE UNIQUE INDEX IF NOT EXISTS uq_open_market_one_pending_promotion
  ON open_market_promotion_request (listing_id) WHERE status = 'pending';
CREATE INDEX IF NOT EXISTS idx_open_market_search
  ON open_market_listing USING GIN (to_tsvector('simple', COALESCE(title,'') || ' ' || COALESCE(description,'') || ' ' || COALESCE(brand_code,'') || ' ' || COALESCE(subcategory_code,'') || ' ' || COALESCE(search_text,'')));
