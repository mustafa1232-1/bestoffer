-- Live carts: what signed-in customers are adding right now, so order staff can
-- get ready before checkout. A cart is a signal, never an order or a promise.
CREATE TABLE IF NOT EXISTS live_cart (
  id BIGSERIAL PRIMARY KEY,
  -- NULL after anonymization (closed carts keep statistics without a person).
  customer_user_id BIGINT REFERENCES app_user(id) ON DELETE SET NULL,
  status VARCHAR(16) NOT NULL DEFAULT 'active'
    CHECK (status IN ('active','emptied','converted','abandoned')),
  stage VARCHAR(16) NOT NULL DEFAULT 'browsing'
    CHECK (stage IN ('browsing','serious','checkout')),
  client_id VARCHAR(64),
  client_seq BIGINT NOT NULL DEFAULT 0,
  items JSONB NOT NULL DEFAULT '[]'::jsonb,
  merchant_ids BIGINT[] NOT NULL DEFAULT '{}',
  items_count INTEGER NOT NULL DEFAULT 0,
  estimated_subtotal NUMERIC(14,2) NOT NULL DEFAULT 0,
  change_count INTEGER NOT NULL DEFAULT 0,
  started_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  last_activity_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  serious_at TIMESTAMPTZ,
  -- why it is serious: stayed a minute (weak, silent) / opened the cart (alerts)
  dwelled_at TIMESTAMPTZ,
  opened_at TIMESTAMPTZ,
  checkout_at TIMESTAMPTZ,
  alerted_at TIMESTAMPTZ,
  checkout_alerted_at TIMESTAMPTZ,
  closed_at TIMESTAMPTZ,
  -- the staff member following this cart
  handled_by_user_id BIGINT REFERENCES app_user(id) ON DELETE SET NULL,
  handled_at TIMESTAMPTZ,
  converted_order_ids BIGINT[] NOT NULL DEFAULT '{}',
  -- the app confirmed it emptied this basket after the order was placed
  cleared_at TIMESTAMPTZ,
  anonymized_at TIMESTAMPTZ
);

CREATE UNIQUE INDEX IF NOT EXISTS uq_live_cart_one_active
  ON live_cart (customer_user_id) WHERE status = 'active' AND customer_user_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_live_cart_customer_recent
  ON live_cart (customer_user_id, last_activity_at DESC);
CREATE INDEX IF NOT EXISTS idx_live_cart_active
  ON live_cart (last_activity_at DESC) WHERE status = 'active';
CREATE INDEX IF NOT EXISTS idx_live_cart_started
  ON live_cart (started_at DESC);
CREATE INDEX IF NOT EXISTS idx_live_cart_pending_anonymize
  ON live_cart (closed_at) WHERE anonymized_at IS NULL AND closed_at IS NOT NULL;

CREATE TABLE IF NOT EXISTS live_cart_event (
  id BIGSERIAL PRIMARY KEY,
  cart_id BIGINT NOT NULL REFERENCES live_cart(id) ON DELETE CASCADE,
  action VARCHAR(16) NOT NULL
    CHECK (action IN ('added','removed','increased','decreased','restored')),
  line_key VARCHAR(80) NOT NULL,
  merchant_id BIGINT NOT NULL,
  product_id BIGINT NOT NULL,
  product_name TEXT NOT NULL,
  options_label TEXT,
  quantity_before INTEGER NOT NULL DEFAULT 0,
  quantity_after INTEGER NOT NULL DEFAULT 0,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_live_cart_event_cart ON live_cart_event (cart_id, id DESC);
