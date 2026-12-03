-- 260_parcel_delivery.sql
-- «توصيل الأغراض»: a customer asks Maslaki to carry an item from their address
-- to someone else's; any approved courier accepts it, picks it up and delivers.
-- Flat price: 1000 IQD delivery + 500 IQD service, paid in cash to the courier.
-- Forward-only.

BEGIN;

CREATE TABLE IF NOT EXISTS parcel_request (
  id               BIGSERIAL PRIMARY KEY,
  customer_user_id BIGINT NOT NULL REFERENCES app_user(id) ON DELETE CASCADE,
  courier_user_id  BIGINT REFERENCES app_user(id) ON DELETE SET NULL,
  item_name        VARCHAR(120) NOT NULL,
  item_note        VARCHAR(300),
  image_url        TEXT,
  pickup_address   VARCHAR(300) NOT NULL,
  pickup_phone     VARCHAR(20),
  dropoff_address  VARCHAR(300) NOT NULL,
  recipient_name   VARCHAR(80) NOT NULL,
  recipient_phone  VARCHAR(20) NOT NULL,
  delivery_fee     INTEGER NOT NULL DEFAULT 1000 CHECK (delivery_fee >= 0),
  service_fee      INTEGER NOT NULL DEFAULT 500 CHECK (service_fee >= 0),
  total            INTEGER NOT NULL CHECK (total >= 0),
  status           VARCHAR(20) NOT NULL DEFAULT 'pending'
                   CHECK (status IN ('pending', 'accepted', 'picked_up', 'delivered', 'cancelled')),
  cancel_reason    VARCHAR(200),
  created_at       TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  accepted_at      TIMESTAMPTZ,
  picked_up_at     TIMESTAMPTZ,
  delivered_at     TIMESTAMPTZ,
  cancelled_at     TIMESTAMPTZ,
  updated_at       TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  CHECK (status = 'pending' OR status = 'cancelled' OR courier_user_id IS NOT NULL)
);

CREATE INDEX IF NOT EXISTS parcel_request_open_idx
  ON parcel_request (created_at) WHERE status = 'pending';
CREATE INDEX IF NOT EXISTS parcel_request_customer_idx
  ON parcel_request (customer_user_id, created_at DESC);
CREATE INDEX IF NOT EXISTS parcel_request_courier_idx
  ON parcel_request (courier_user_id, created_at DESC) WHERE courier_user_id IS NOT NULL;

COMMIT;
