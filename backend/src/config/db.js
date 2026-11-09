import pg from "pg";
import { env } from "./env.js";
import { classifyServiceConnection } from "../shared/utils/connection-transport.js";
import { postgresSslOptions } from "./postgres-ssl.js";

function resolvePoolMax() {
  if (env.dbPoolMax > 0) return env.dbPoolMax;
  const workers = Math.max(1, Number(env.appWorkersTotal) || 1);
  return Math.max(4, Math.ceil(env.dbPoolTotalMax / workers));
}

const poolMax = resolvePoolMax();
const poolMin = Math.max(0, Math.min(env.dbPoolMin, poolMax));

export const pool = new pg.Pool({
  connectionString: env.databaseUrl,
  max: poolMax,
  min: poolMin,
  idleTimeoutMillis: env.dbIdleTimeoutMs,
  connectionTimeoutMillis: env.dbConnectionTimeoutMs,
  statement_timeout: env.dbStatementTimeoutMs,
  query_timeout: env.dbQueryTimeoutMs,
  keepAlive: true,
  application_name: `maslaki-backend:w${env.appWorkerSlot || 0}:pid${process.pid}`,
  ssl: postgresSslOptions(env.databaseUrl, { isProduction: env.isProduction }),
});

export const migrationPool = new pg.Pool({
  connectionString: env.migrationDatabaseUrl,
  max: 2,
  min: 0,
  idleTimeoutMillis: env.dbIdleTimeoutMs,
  connectionTimeoutMillis: env.dbConnectionTimeoutMs,
  statement_timeout: 120_000,
  query_timeout: 120_000,
  keepAlive: true,
  application_name: `maslaki-migrations:pid${process.pid}`,
  allowExitOnIdle: true,
  ssl: postgresSslOptions(env.migrationDatabaseUrl, {
    isProduction: env.isProduction,
  }),
});

migrationPool.on("error", (err) => {
  console.error("[migration-pool] unexpected error on idle client:", err?.message || err);
});

export async function migrationQ(text, params) {
  return migrationPool.query(text, params);
}

pool.on("error", (err) => {
  console.error("[pool] unexpected error on idle client:", err?.message || err);
});

export async function q(text, params) {
  return pool.query(text, params);
}

export function getDbFailoverState() {
  return {
    configured: Boolean(env.databaseUrl),
    transport: classifyServiceConnection(env.databaseUrl),
    strategy: "single",
    writeTarget: "primary",
    readTarget: "primary",
    failoverEnabled: false,
  };
}

let ensureSchemaPromise = null;

export async function ensureSchema() {
  if (ensureSchemaPromise) return ensureSchemaPromise;

  ensureSchemaPromise = (async () => {
    const q = migrationQ;
    await q(`SELECT pg_advisory_lock($1)`, [719_244_381]);
    try {
      await q(`
      DO $$
      BEGIN
        IF EXISTS (SELECT 1 FROM pg_type WHERE typname = 'user_role') THEN
          IF NOT EXISTS (
            SELECT 1
            FROM pg_type t
            JOIN pg_enum e ON t.oid = e.enumtypid
            WHERE t.typname = 'user_role'
              AND e.enumlabel = 'owner'
          ) THEN
            ALTER TYPE user_role ADD VALUE 'owner';
          END IF;

          IF NOT EXISTS (
            SELECT 1
            FROM pg_type t
            JOIN pg_enum e ON t.oid = e.enumtypid
            WHERE t.typname = 'user_role'
              AND e.enumlabel = 'delivery'
          ) THEN
            ALTER TYPE user_role ADD VALUE 'delivery';
          END IF;

          IF NOT EXISTS (
            SELECT 1
            FROM pg_type t
            JOIN pg_enum e ON t.oid = e.enumtypid
            WHERE t.typname = 'user_role'
              AND e.enumlabel = 'deputy_admin'
          ) THEN
            ALTER TYPE user_role ADD VALUE 'deputy_admin';
          END IF;

          IF NOT EXISTS (
            SELECT 1
            FROM pg_type t
            JOIN pg_enum e ON t.oid = e.enumtypid
            WHERE t.typname = 'user_role'
              AND e.enumlabel = 'call_center'
          ) THEN
            ALTER TYPE user_role ADD VALUE 'call_center';
          END IF;

          IF NOT EXISTS (
            SELECT 1
            FROM pg_type t
            JOIN pg_enum e ON t.oid = e.enumtypid
            WHERE t.typname = 'user_role'
              AND e.enumlabel = 'service_provider'
          ) THEN
            ALTER TYPE user_role ADD VALUE 'service_provider';
          END IF;
        END IF;
      END
      $$;
    `);

      await q(`
      ALTER TABLE merchant
      ADD COLUMN IF NOT EXISTS owner_user_id BIGINT REFERENCES app_user(id) ON DELETE SET NULL;
    `);

      await q(`
      ALTER TABLE app_user
      ADD COLUMN IF NOT EXISTS image_url TEXT;
    `);

      await q(`
      ALTER TABLE app_user
      ADD COLUMN IF NOT EXISTS is_super_admin BOOLEAN NOT NULL DEFAULT FALSE;
    `);

      await q(`
      ALTER TABLE app_user
      ADD COLUMN IF NOT EXISTS delivery_account_approved BOOLEAN;
    `);

      await q(`
      UPDATE app_user
      SET delivery_account_approved = TRUE
      WHERE delivery_account_approved IS NULL;
    `);

      await q(`
      ALTER TABLE app_user
      ALTER COLUMN delivery_account_approved SET DEFAULT TRUE;
    `);

      await q(`
      ALTER TABLE app_user
      ALTER COLUMN delivery_account_approved SET NOT NULL;
    `);

      await q(`
      ALTER TABLE app_user
      ADD COLUMN IF NOT EXISTS delivery_approved_by_user_id BIGINT REFERENCES app_user(id) ON DELETE SET NULL;
    `);

      await q(`
      ALTER TABLE app_user
      ADD COLUMN IF NOT EXISTS delivery_approved_at TIMESTAMPTZ;
    `);

      await q(`
      ALTER TABLE app_user
      ADD COLUMN IF NOT EXISTS taxi_account_approved BOOLEAN;
    `);

      await q(`
      ALTER TABLE app_user
      ADD COLUMN IF NOT EXISTS taxi_approved_by_user_id BIGINT REFERENCES app_user(id) ON DELETE SET NULL;
    `);

      await q(`
      ALTER TABLE app_user
      ADD COLUMN IF NOT EXISTS taxi_approved_at TIMESTAMPTZ;
    `);

      await q(`
      UPDATE app_user
      SET taxi_account_approved = delivery_account_approved
      WHERE role = 'taxi_captain'
        AND taxi_account_approved IS NULL;
    `);

      await q(`
      UPDATE app_user
      SET taxi_account_approved = TRUE
      WHERE role <> 'taxi_captain'
        AND taxi_account_approved IS NULL;
    `);

      await q(`
      ALTER TABLE app_user
      ALTER COLUMN taxi_account_approved SET DEFAULT TRUE;
    `);

      await q(`
      ALTER TABLE app_user
      ALTER COLUMN taxi_account_approved SET NOT NULL;
    `);

      await q(`
      CREATE UNIQUE INDEX IF NOT EXISTS idx_app_user_single_super_admin
      ON app_user ((is_super_admin))
      WHERE is_super_admin = TRUE;
    `);

      await q(`
      CREATE INDEX IF NOT EXISTS idx_app_user_taxi_approval
      ON app_user (role, taxi_account_approved)
      WHERE role = 'taxi_captain';
    `);

      await q(`
      ALTER TABLE app_user
      ADD COLUMN IF NOT EXISTS analytics_consent_granted BOOLEAN NOT NULL DEFAULT FALSE;
    `);

      await q(`
      ALTER TABLE app_user
      ADD COLUMN IF NOT EXISTS ai_chat_review_consent BOOLEAN NOT NULL DEFAULT TRUE;
    `);

      await q(`
      CREATE INDEX IF NOT EXISTS idx_app_user_ai_chat_review_consent
      ON app_user (ai_chat_review_consent, id DESC);
    `);

      await q(`
      ALTER TABLE app_user
      ADD COLUMN IF NOT EXISTS analytics_consent_version VARCHAR(32);
    `);

      await q(`
      ALTER TABLE app_user
      ADD COLUMN IF NOT EXISTS analytics_consent_granted_at TIMESTAMPTZ;
    `);

      await q(`
      ALTER TABLE app_user
      ADD COLUMN IF NOT EXISTS failed_login_attempts SMALLINT NOT NULL DEFAULT 0;
    `);

      await q(`
      ALTER TABLE app_user
      ADD COLUMN IF NOT EXISTS locked_until TIMESTAMPTZ;
    `);

      await q(`
      ALTER TABLE app_user
      ADD COLUMN IF NOT EXISTS last_failed_login_at TIMESTAMPTZ;
    `);

      await q(`
      ALTER TABLE app_user
      ADD COLUMN IF NOT EXISTS last_login_at TIMESTAMPTZ;
    `);

      await q(`
      ALTER TABLE app_user
      ADD COLUMN IF NOT EXISTS account_deleted BOOLEAN NOT NULL DEFAULT FALSE;
    `);

      await q(`
      ALTER TABLE app_user
      ADD COLUMN IF NOT EXISTS account_deleted_at TIMESTAMPTZ;
    `);

      await q(`
      ALTER TABLE app_user
      ADD COLUMN IF NOT EXISTS account_deletion_requested_at TIMESTAMPTZ;
    `);

      await q(`
      ALTER TABLE app_user
      ADD COLUMN IF NOT EXISTS account_deletion_completed_at TIMESTAMPTZ;
    `);

      await q(`
      ALTER TABLE app_user
      ADD COLUMN IF NOT EXISTS account_deletion_status VARCHAR(24) NOT NULL DEFAULT 'none';
    `);

      await q(`
      ALTER TABLE app_user
      ADD COLUMN IF NOT EXISTS account_deletion_note TEXT;
    `);

      await q(`
      ALTER TABLE app_user
      ADD COLUMN IF NOT EXISTS account_deletion_retention_policy_version VARCHAR(32);
    `);

      await q(`
      UPDATE app_user
      SET account_deletion_status = 'none'
      WHERE account_deletion_status IS NULL;
    `);

      await q(`
      CREATE INDEX IF NOT EXISTS idx_app_user_account_deleted
      ON app_user (account_deleted, account_deleted_at);
    `);

      await q(`
      CREATE INDEX IF NOT EXISTS idx_app_user_active_not_deleted
      ON app_user (role, is_account_disabled, account_deleted)
      WHERE COALESCE(account_deleted, FALSE) = FALSE;
    `);

      await q(`
      CREATE TABLE IF NOT EXISTS user_session (
        id                 BIGSERIAL PRIMARY KEY,
        user_id            BIGINT NOT NULL REFERENCES app_user(id) ON DELETE CASCADE,
        refresh_token      VARCHAR(255) NOT NULL,
        token_jti          VARCHAR(80),
        device_fingerprint VARCHAR(128),
        user_agent         TEXT,
        ip                 VARCHAR(64),
        is_revoked         BOOLEAN NOT NULL DEFAULT FALSE,
        revoked_reason     VARCHAR(80),
        revoked_at         TIMESTAMPTZ,
        last_seen_at       TIMESTAMPTZ NOT NULL DEFAULT NOW(),
        created_at         TIMESTAMPTZ NOT NULL DEFAULT NOW(),
        updated_at         TIMESTAMPTZ NOT NULL DEFAULT NOW(),
        expires_at         TIMESTAMPTZ NOT NULL,
        access_expires_at  TIMESTAMPTZ,
        device_session_id  VARCHAR(80),
        recovery_secret_hash VARCHAR(255),
        app_surface        VARCHAR(40),
        refresh_generation INTEGER NOT NULL DEFAULT 0,
        previous_refresh_token_hash VARCHAR(128),
        previous_refresh_valid_until TIMESTAMPTZ,
        last_recovered_at TIMESTAMPTZ
      );
    `);

      await q(`
      ALTER TABLE user_session
      ADD COLUMN IF NOT EXISTS token_jti VARCHAR(80);
    `);

      await q(`
      ALTER TABLE user_session
      ADD COLUMN IF NOT EXISTS device_fingerprint VARCHAR(128);
    `);

      await q(`
      ALTER TABLE user_session
      ADD COLUMN IF NOT EXISTS is_revoked BOOLEAN NOT NULL DEFAULT FALSE;
    `);

      await q(`
      ALTER TABLE user_session
      ADD COLUMN IF NOT EXISTS revoked_reason VARCHAR(80);
    `);

      await q(`
      ALTER TABLE user_session
      ADD COLUMN IF NOT EXISTS revoked_at TIMESTAMPTZ;
    `);

      await q(`
      ALTER TABLE user_session
      ADD COLUMN IF NOT EXISTS last_seen_at TIMESTAMPTZ NOT NULL DEFAULT NOW();
    `);

      await q(`
      ALTER TABLE user_session
      ADD COLUMN IF NOT EXISTS access_expires_at TIMESTAMPTZ;
    `);

      await q(`
      ALTER TABLE user_session
      ADD COLUMN IF NOT EXISTS device_session_id VARCHAR(80);
    `);

      await q(`
      ALTER TABLE user_session
      ADD COLUMN IF NOT EXISTS recovery_secret_hash VARCHAR(255);
    `);

      await q(`
      ALTER TABLE user_session
      ADD COLUMN IF NOT EXISTS app_surface VARCHAR(40);
    `);

      await q(`
      ALTER TABLE user_session
      ADD COLUMN IF NOT EXISTS refresh_generation INTEGER NOT NULL DEFAULT 0;
    `);

      await q(`
      ALTER TABLE user_session
      ADD COLUMN IF NOT EXISTS previous_refresh_token_hash VARCHAR(128);
    `);

      await q(`
      ALTER TABLE user_session
      ADD COLUMN IF NOT EXISTS previous_refresh_valid_until TIMESTAMPTZ;
    `);

      await q(`
      ALTER TABLE user_session
      ADD COLUMN IF NOT EXISTS last_recovered_at TIMESTAMPTZ;
    `);

      await q(`
      ALTER TABLE user_session
      ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW();
    `);

      await q(`
      UPDATE user_session
      SET is_revoked = FALSE
      WHERE is_revoked IS NULL;
    `);

      await q(`
      UPDATE user_session
      SET refresh_generation = 0
      WHERE refresh_generation IS NULL;
    `);

      await q(`
      CREATE INDEX IF NOT EXISTS idx_user_session_user_active
      ON user_session (user_id, is_revoked, expires_at DESC);
    `);

      await q(`
      CREATE UNIQUE INDEX IF NOT EXISTS idx_user_session_device_session_unique
      ON user_session (device_session_id)
      WHERE device_session_id IS NOT NULL;
    `);

      await q(`
      CREATE INDEX IF NOT EXISTS idx_user_session_device_recovery_active
      ON user_session (device_session_id, is_revoked);
    `);

      await q(`
      CREATE INDEX IF NOT EXISTS idx_user_session_recovery_lookup
      ON user_session (device_session_id, app_surface, is_revoked)
      WHERE device_session_id IS NOT NULL;
    `);

      await q(`
      CREATE INDEX IF NOT EXISTS idx_user_session_previous_refresh_grace
      ON user_session (previous_refresh_token_hash, previous_refresh_valid_until)
      WHERE previous_refresh_token_hash IS NOT NULL;
    `);

      await q(`
      CREATE INDEX IF NOT EXISTS idx_user_session_user_device
      ON user_session (user_id, device_fingerprint, is_revoked);
    `);

      await q(`
      CREATE UNIQUE INDEX IF NOT EXISTS idx_user_session_token_jti_unique
      ON user_session (token_jti)
      WHERE token_jti IS NOT NULL;
    `);

      await q(`
      DO $$
      BEGIN
        IF NOT EXISTS (
          SELECT 1
          FROM pg_constraint
          WHERE conname = 'merchant_owner_user_id_key'
        ) THEN
          ALTER TABLE merchant
          ADD CONSTRAINT merchant_owner_user_id_key UNIQUE (owner_user_id);
        END IF;
      END
      $$;
    `);

      await q(`
      ALTER TABLE merchant
      ADD COLUMN IF NOT EXISTS is_approved BOOLEAN;
    `);

      await q(`
      UPDATE merchant
      SET is_approved = TRUE
      WHERE is_approved IS NULL;
    `);

      await q(`
      ALTER TABLE merchant
      ALTER COLUMN is_approved SET DEFAULT FALSE;
    `);

      await q(`
      ALTER TABLE merchant
      ADD COLUMN IF NOT EXISTS is_disabled BOOLEAN;
    `);

      await q(`
      UPDATE merchant
      SET is_disabled = FALSE
      WHERE is_disabled IS NULL;
    `);

      await q(`
      ALTER TABLE merchant
      ALTER COLUMN is_disabled SET DEFAULT FALSE;
    `);

      await q(`
      ALTER TABLE merchant
      ADD COLUMN IF NOT EXISTS approved_by_user_id BIGINT REFERENCES app_user(id) ON DELETE SET NULL;
    `);

      await q(`
      ALTER TABLE merchant
      ADD COLUMN IF NOT EXISTS approved_at TIMESTAMPTZ;
    `);

      await q(`
      CREATE TABLE IF NOT EXISTS merchant_category (
        id          BIGSERIAL PRIMARY KEY,
        merchant_id BIGINT NOT NULL REFERENCES merchant(id) ON DELETE CASCADE,
        name        VARCHAR(120) NOT NULL,
        sort_order  INTEGER NOT NULL DEFAULT 0,
        created_at  TIMESTAMPTZ NOT NULL DEFAULT NOW(),
        updated_at  TIMESTAMPTZ NOT NULL DEFAULT NOW(),
        UNIQUE (merchant_id, name)
      );
    `);

      await q(`
      CREATE OR REPLACE FUNCTION set_merchant_category_updated_at()
      RETURNS TRIGGER AS $$
      BEGIN
        NEW.updated_at = NOW();
        RETURN NEW;
      END;
      $$ LANGUAGE plpgsql;
    `);

      await q(`
      DO $$
      BEGIN
        IF NOT EXISTS (
          SELECT 1
          FROM pg_trigger
          WHERE tgname = 'trg_merchant_category_updated'
            AND tgrelid = 'merchant_category'::regclass
            AND NOT tgisinternal
        ) THEN
          CREATE TRIGGER trg_merchant_category_updated
          BEFORE UPDATE ON merchant_category
          FOR EACH ROW
          EXECUTE FUNCTION set_merchant_category_updated_at();
        END IF;
      END
      $$;
    `);

      await q(`
      CREATE INDEX IF NOT EXISTS idx_merchant_category_merchant_sort
      ON merchant_category (merchant_id, sort_order, id);
    `);

      await q(`
      ALTER TABLE product
      ADD COLUMN IF NOT EXISTS category_id BIGINT REFERENCES merchant_category(id) ON DELETE SET NULL;
    `);

      await q(`
      ALTER TABLE product
      ADD COLUMN IF NOT EXISTS free_delivery BOOLEAN;
    `);

      await q(`
      UPDATE product
      SET free_delivery = FALSE
      WHERE free_delivery IS NULL;
    `);

      await q(`
      ALTER TABLE product
      ALTER COLUMN free_delivery SET DEFAULT FALSE;
    `);

      await q(`
      ALTER TABLE product
      ADD COLUMN IF NOT EXISTS offer_label VARCHAR(80);
    `);

      await q(`
      ALTER TABLE product
      ADD COLUMN IF NOT EXISTS metadata_json JSONB NOT NULL DEFAULT '{}'::jsonb;
    `);

      await q(`
      CREATE TABLE IF NOT EXISTS product_attribute (
        id BIGSERIAL PRIMARY KEY,
        product_id BIGINT NOT NULL REFERENCES product(id) ON DELETE CASCADE,
        attribute_code VARCHAR(80) NOT NULL,
        label_ar VARCHAR(120),
        label_en VARCHAR(120),
        value_text VARCHAR(240) NOT NULL,
        value_unit VARCHAR(40),
        show_in_card BOOLEAN NOT NULL DEFAULT FALSE,
        show_in_details BOOLEAN NOT NULL DEFAULT TRUE,
        sort_order INTEGER NOT NULL DEFAULT 0,
        metadata_json JSONB NOT NULL DEFAULT '{}'::jsonb,
        created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
        updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
      );
    `);

      await q(`
      CREATE UNIQUE INDEX IF NOT EXISTS idx_product_attribute_unique_value
      ON product_attribute (product_id, attribute_code, value_text);
    `);

      await q(`
      CREATE INDEX IF NOT EXISTS idx_product_attribute_product_sort
      ON product_attribute (product_id, show_in_card, sort_order, id);
    `);

      await q(`
      CREATE TABLE IF NOT EXISTS product_variant_group (
        id BIGSERIAL PRIMARY KEY,
        product_id BIGINT NOT NULL REFERENCES product(id) ON DELETE CASCADE,
        group_code VARCHAR(80) NOT NULL,
        label_ar VARCHAR(120),
        label_en VARCHAR(120),
        display_mode VARCHAR(32) NOT NULL DEFAULT 'chips',
        selection_mode VARCHAR(32) NOT NULL DEFAULT 'single',
        required BOOLEAN NOT NULL DEFAULT TRUE,
        sort_order INTEGER NOT NULL DEFAULT 0,
        metadata_json JSONB NOT NULL DEFAULT '{}'::jsonb,
        created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
        updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
      );
    `);

      await q(`
      CREATE UNIQUE INDEX IF NOT EXISTS idx_product_variant_group_unique_code
      ON product_variant_group (product_id, group_code);
    `);

      await q(`
      CREATE INDEX IF NOT EXISTS idx_product_variant_group_product_sort
      ON product_variant_group (product_id, sort_order, id);
    `);

      await q(`
      ALTER TABLE IF EXISTS product
      ADD COLUMN IF NOT EXISTS unavailable_reason TEXT;
    `);

      await q(`
      ALTER TABLE IF EXISTS product
      ADD COLUMN IF NOT EXISTS unavailable_until TIMESTAMPTZ;
    `);

      await q(`
      CREATE TABLE IF NOT EXISTS product_variant_option (
        id BIGSERIAL PRIMARY KEY,
        group_id BIGINT NOT NULL REFERENCES product_variant_group(id) ON DELETE CASCADE,
        option_code VARCHAR(80) NOT NULL,
        label_ar VARCHAR(120),
        label_en VARCHAR(120),
        swatch_hex VARCHAR(16),
        price_delta NUMERIC(12,2) NOT NULL DEFAULT 0,
        image_url TEXT,
        is_available BOOLEAN NOT NULL DEFAULT TRUE,
        sort_order INTEGER NOT NULL DEFAULT 0,
        metadata_json JSONB NOT NULL DEFAULT '{}'::jsonb,
        created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
        updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
      );
    `);

      await q(`
      CREATE UNIQUE INDEX IF NOT EXISTS idx_product_variant_option_unique_code
      ON product_variant_option (group_id, option_code);
    `);

      await q(`
      CREATE INDEX IF NOT EXISTS idx_product_variant_option_group_sort
      ON product_variant_option (group_id, is_available, sort_order, id);
    `);

      await q(`
      ALTER TABLE IF EXISTS product_variant
      ADD COLUMN IF NOT EXISTS unavailable_reason TEXT;
    `);

      await q(`
      ALTER TABLE IF EXISTS product_variant
      ADD COLUMN IF NOT EXISTS unavailable_until TIMESTAMPTZ;
    `);

      await q(`
      CREATE TABLE IF NOT EXISTS product_media (
        id BIGSERIAL PRIMARY KEY,
        product_id BIGINT NOT NULL REFERENCES product(id) ON DELETE CASCADE,
        image_url TEXT NOT NULL,
        alt_text VARCHAR(180),
        is_primary BOOLEAN NOT NULL DEFAULT FALSE,
        sort_order INTEGER NOT NULL DEFAULT 0,
        variant_group_code VARCHAR(80),
        variant_option_code VARCHAR(80),
        metadata_json JSONB NOT NULL DEFAULT '{}'::jsonb,
        created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
        updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
      );
    `);

      await q(`
      CREATE UNIQUE INDEX IF NOT EXISTS idx_product_media_unique_image
      ON product_media (product_id, image_url);
    `);

      await q(`
      CREATE UNIQUE INDEX IF NOT EXISTS idx_product_media_single_primary
      ON product_media (product_id)
      WHERE is_primary = TRUE;
    `);

      await q(`
      CREATE INDEX IF NOT EXISTS idx_product_media_product_sort
      ON product_media (product_id, is_primary, sort_order, id);
    `);

      await q(`
      INSERT INTO product_media (product_id, image_url, alt_text, is_primary, sort_order, metadata_json)
      SELECT
        p.id,
        p.image_url,
        p.name,
        TRUE,
        0,
        jsonb_build_object('source', 'legacy_image_url')
      FROM product p
      WHERE p.image_url IS NOT NULL
        AND btrim(p.image_url) <> ''
        AND NOT EXISTS (
          SELECT 1
          FROM product_media pm
          WHERE pm.product_id = p.id
        )
      ON CONFLICT (product_id, image_url) DO NOTHING;
    `);

      await q(`
      ALTER TABLE order_item
      ADD COLUMN IF NOT EXISTS selected_variant_json JSONB NOT NULL DEFAULT '{}'::jsonb;
    `);

      await q(`
      ALTER TABLE order_item
      ADD COLUMN IF NOT EXISTS selected_variant_options_json JSONB NOT NULL DEFAULT '[]'::jsonb;
    `);

      await q(`
      ALTER TABLE order_item
      ADD COLUMN IF NOT EXISTS variant_price_delta_total NUMERIC(12,2) NOT NULL DEFAULT 0;
    `);

      await q(`
      CREATE INDEX IF NOT EXISTS idx_product_merchant_category_available
      ON product (merchant_id, category_id, is_available);
    `);

      await q(`
      DO $$
      BEGIN
        IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'settlement_status') THEN
          CREATE TYPE settlement_status AS ENUM ('pending', 'approved', 'rejected');
        END IF;
      END
      $$;
    `);

      await q(`
      CREATE TABLE IF NOT EXISTS merchant_settlement (
        id                   BIGSERIAL PRIMARY KEY,
        merchant_id          BIGINT NOT NULL REFERENCES merchant(id) ON DELETE CASCADE,
        owner_user_id        BIGINT NOT NULL REFERENCES app_user(id) ON DELETE CASCADE,
        amount               NUMERIC(12,2) NOT NULL CHECK (amount >= 0),
        cutoff_delivered_at  TIMESTAMPTZ,
        status               settlement_status NOT NULL DEFAULT 'pending',
        requested_note       TEXT,
        requested_at         TIMESTAMPTZ NOT NULL DEFAULT NOW(),
        approved_by_user_id  BIGINT REFERENCES app_user(id) ON DELETE SET NULL,
        approved_at          TIMESTAMPTZ,
        admin_note           TEXT
      );
    `);

      await q(`
      ALTER TABLE customer_order
      ADD COLUMN IF NOT EXISTS image_url TEXT;
    `);

      await q(`
      ALTER TABLE customer_order
      ADD COLUMN IF NOT EXISTS approved_at TIMESTAMPTZ;
    `);

      await q(`
      ALTER TABLE customer_order
      ADD COLUMN IF NOT EXISTS preparing_started_at TIMESTAMPTZ;
    `);

      await q(`
      UPDATE customer_order
      SET approved_at = COALESCE(
            approved_at,
            preparing_started_at,
            prepared_at,
            picked_up_at,
            delivered_at,
            customer_confirmed_at,
            created_at
          )
      WHERE status <> 'pending'
        AND approved_at IS NULL;
    `);

      await q(`
      UPDATE customer_order
      SET preparing_started_at = COALESCE(
            preparing_started_at,
            approved_at,
            prepared_at
          )
      WHERE status IN ('preparing','ready_for_delivery','on_the_way','delivered')
        AND preparing_started_at IS NULL;
    `);

      await q(`
      ALTER TABLE customer_order
      ADD COLUMN IF NOT EXISTS customer_city VARCHAR(80);
    `);

      await q(`
      UPDATE customer_order
      SET customer_city = 'مدينة بسماية'
      WHERE customer_city IS NULL OR TRIM(customer_city) = '';
    `);

      await q(`
      ALTER TABLE customer_order
      ALTER COLUMN customer_city SET DEFAULT 'مدينة بسماية';
    `);

      await q(`
      ALTER TABLE customer_order
      ADD COLUMN IF NOT EXISTS merchant_rating SMALLINT;
    `);

      await q(`
      ALTER TABLE customer_order
      ADD COLUMN IF NOT EXISTS merchant_review TEXT;
    `);

      await q(`
      ALTER TABLE customer_order
      ADD COLUMN IF NOT EXISTS merchant_rated_at TIMESTAMPTZ;
    `);

      await q(`
      DO $$
      BEGIN
        IF NOT EXISTS (
          SELECT 1
          FROM pg_constraint
          WHERE conname = 'customer_order_merchant_rating_check'
        ) THEN
          ALTER TABLE customer_order
          ADD CONSTRAINT customer_order_merchant_rating_check
          CHECK (merchant_rating BETWEEN 1 AND 5);
        END IF;
      END
      $$;
    `);

      await q(`
      CREATE TABLE IF NOT EXISTS customer_favorite_product (
        customer_user_id BIGINT NOT NULL REFERENCES app_user(id) ON DELETE CASCADE,
        product_id       BIGINT NOT NULL REFERENCES product(id) ON DELETE CASCADE,
        created_at       TIMESTAMPTZ NOT NULL DEFAULT NOW(),
        PRIMARY KEY (customer_user_id, product_id)
      );
    `);

      await q(`
      CREATE INDEX IF NOT EXISTS idx_customer_favorite_product_customer
      ON customer_favorite_product (customer_user_id);
    `);

      await q(`
      CREATE TABLE IF NOT EXISTS app_notification (
        id          BIGSERIAL PRIMARY KEY,
        user_id     BIGINT NOT NULL REFERENCES app_user(id) ON DELETE CASCADE,
        order_id    BIGINT REFERENCES customer_order(id) ON DELETE SET NULL,
        merchant_id BIGINT REFERENCES merchant(id) ON DELETE SET NULL,
        type        VARCHAR(80) NOT NULL,
        title       VARCHAR(200) NOT NULL,
        body        TEXT,
        payload     JSONB,
        is_read     BOOLEAN NOT NULL DEFAULT FALSE,
        created_at  TIMESTAMPTZ NOT NULL DEFAULT NOW(),
        read_at     TIMESTAMPTZ
      );
    `);

      await q(`
      CREATE INDEX IF NOT EXISTS idx_app_notification_user_created
      ON app_notification (user_id, created_at DESC);
    `);

      await q(`
      CREATE INDEX IF NOT EXISTS idx_app_notification_user_unread
      ON app_notification (user_id, is_read);
    `);

      await q(`
      CREATE TABLE IF NOT EXISTS user_push_token (
        id           BIGSERIAL PRIMARY KEY,
        user_id      BIGINT NOT NULL REFERENCES app_user(id) ON DELETE CASCADE,
        push_token   TEXT NOT NULL UNIQUE,
        platform     VARCHAR(24),
        app_version  VARCHAR(48),
        device_model VARCHAR(120),
        locale       VARCHAR(8),
        auth_session_id BIGINT REFERENCES user_session(id) ON DELETE SET NULL,
        app_surface  VARCHAR(24),
        device_fingerprint TEXT,
        is_active    BOOLEAN NOT NULL DEFAULT TRUE,
        last_seen_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
        created_at   TIMESTAMPTZ NOT NULL DEFAULT NOW(),
        updated_at   TIMESTAMPTZ NOT NULL DEFAULT NOW()
      );
    `);

      await q(`
      ALTER TABLE user_push_token
        ADD COLUMN IF NOT EXISTS locale VARCHAR(8),
        ADD COLUMN IF NOT EXISTS auth_session_id BIGINT NULL REFERENCES user_session(id) ON DELETE SET NULL,
        ADD COLUMN IF NOT EXISTS app_surface VARCHAR(24),
        ADD COLUMN IF NOT EXISTS device_fingerprint TEXT;
    `);

      await q(`
      CREATE INDEX IF NOT EXISTS idx_user_push_token_user_active
      ON user_push_token (user_id, is_active);
    `);

      await q(`
      CREATE INDEX IF NOT EXISTS idx_user_push_token_user_surface_active
      ON user_push_token (user_id, app_surface, is_active);
    `);

      await q(`
      CREATE INDEX IF NOT EXISTS idx_user_push_token_session_active
      ON user_push_token (auth_session_id, is_active);
    `);

      await q(`
      CREATE TABLE IF NOT EXISTS customer_address (
        id               BIGSERIAL PRIMARY KEY,
        customer_user_id BIGINT NOT NULL REFERENCES app_user(id) ON DELETE CASCADE,
        label            VARCHAR(80) NOT NULL,
        city             VARCHAR(80) NOT NULL DEFAULT 'مدينة بسماية',
        block            VARCHAR(20) NOT NULL,
        building_number  VARCHAR(20) NOT NULL,
        apartment        VARCHAR(20) NOT NULL,
        is_default       BOOLEAN NOT NULL DEFAULT FALSE,
        is_active        BOOLEAN NOT NULL DEFAULT TRUE,
        created_at       TIMESTAMPTZ NOT NULL DEFAULT NOW(),
        updated_at       TIMESTAMPTZ NOT NULL DEFAULT NOW()
      );
    `);

      await q(`
      CREATE OR REPLACE FUNCTION set_customer_address_updated_at()
      RETURNS TRIGGER AS $$
      BEGIN
        NEW.updated_at = NOW();
        RETURN NEW;
      END;
      $$ LANGUAGE plpgsql;
    `);

      await q(`
      DO $$
      BEGIN
        IF NOT EXISTS (
          SELECT 1
          FROM pg_trigger
          WHERE tgname = 'trg_customer_address_updated'
            AND tgrelid = 'customer_address'::regclass
            AND NOT tgisinternal
        ) THEN
          CREATE TRIGGER trg_customer_address_updated
          BEFORE UPDATE ON customer_address
          FOR EACH ROW
          EXECUTE FUNCTION set_customer_address_updated_at();
        END IF;
      END
      $$;
    `);

      await q(`
      CREATE INDEX IF NOT EXISTS idx_customer_address_user_active
      ON customer_address (customer_user_id, is_active, is_default, id DESC);
    `);

      await q(`
      CREATE UNIQUE INDEX IF NOT EXISTS idx_customer_address_single_default
      ON customer_address (customer_user_id)
      WHERE is_default = TRUE AND is_active = TRUE;
    `);

      await q(`
      ALTER TABLE customer_order
      ADD COLUMN IF NOT EXISTS address_id BIGINT REFERENCES customer_address(id) ON DELETE SET NULL;
    `);

      await q(`
      CREATE INDEX IF NOT EXISTS idx_customer_order_address_id
      ON customer_order (address_id);
    `);

      await q(`
      INSERT INTO customer_address
        (customer_user_id, label, city, block, building_number, apartment, is_default, is_active)
      SELECT
        u.id,
        'العنوان الأساسي',
        'مدينة بسماية',
        COALESCE(NULLIF(TRIM(u.block), ''), 'A'),
        COALESCE(NULLIF(TRIM(u.building_number), ''), '1'),
        COALESCE(NULLIF(TRIM(u.apartment), ''), '1'),
        TRUE,
        TRUE
      FROM app_user u
      WHERE NOT EXISTS (
        SELECT 1
        FROM customer_address a
        WHERE a.customer_user_id = u.id
          AND a.is_active = TRUE
      );
    `);

      await q(`
      DO $$
      BEGIN
        IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'ai_chat_role') THEN
          CREATE TYPE ai_chat_role AS ENUM ('user', 'assistant', 'system');
        END IF;
      END
      $$;
    `);

      await q(`
      DO $$
      BEGIN
        IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'ai_draft_status') THEN
          CREATE TYPE ai_draft_status AS ENUM ('pending', 'confirmed', 'cancelled', 'expired');
        END IF;
      END
      $$;
    `);

      await q(`
      CREATE TABLE IF NOT EXISTS ai_chat_session (
        id               BIGSERIAL PRIMARY KEY,
        customer_user_id BIGINT NOT NULL REFERENCES app_user(id) ON DELETE CASCADE,
        title            VARCHAR(120),
        last_message_at  TIMESTAMPTZ NOT NULL DEFAULT NOW(),
        created_at       TIMESTAMPTZ NOT NULL DEFAULT NOW(),
        updated_at       TIMESTAMPTZ NOT NULL DEFAULT NOW()
      );
    `);

      await q(`
      CREATE INDEX IF NOT EXISTS idx_ai_chat_session_customer_last
      ON ai_chat_session (customer_user_id, last_message_at DESC);
    `);

      await q(`
      CREATE TABLE IF NOT EXISTS ai_chat_message (
        id          BIGSERIAL PRIMARY KEY,
        session_id  BIGINT NOT NULL REFERENCES ai_chat_session(id) ON DELETE CASCADE,
        role        ai_chat_role NOT NULL,
        text        TEXT NOT NULL,
        metadata    JSONB,
        created_at  TIMESTAMPTZ NOT NULL DEFAULT NOW()
      );
    `);

      await q(`
      CREATE INDEX IF NOT EXISTS idx_ai_chat_message_session_id
      ON ai_chat_message (session_id, id);
    `);

      await q(`
      CREATE TABLE IF NOT EXISTS ai_customer_profile (
        customer_user_id BIGINT PRIMARY KEY REFERENCES app_user(id) ON DELETE CASCADE,
        preference_json  JSONB NOT NULL DEFAULT '{}'::jsonb,
        last_summary     TEXT,
        created_at       TIMESTAMPTZ NOT NULL DEFAULT NOW(),
        updated_at       TIMESTAMPTZ NOT NULL DEFAULT NOW()
      );
    `);

      await q(`
      CREATE TABLE IF NOT EXISTS ai_order_draft (
        id               BIGSERIAL PRIMARY KEY,
        token            VARCHAR(80) NOT NULL UNIQUE,
        customer_user_id BIGINT NOT NULL REFERENCES app_user(id) ON DELETE CASCADE,
        session_id       BIGINT REFERENCES ai_chat_session(id) ON DELETE SET NULL,
        merchant_id      BIGINT NOT NULL REFERENCES merchant(id) ON DELETE CASCADE,
        address_id       BIGINT REFERENCES customer_address(id) ON DELETE SET NULL,
        note             TEXT,
        items_json       JSONB NOT NULL,
        subtotal         NUMERIC(12,2) NOT NULL DEFAULT 0,
        service_fee      NUMERIC(12,2) NOT NULL DEFAULT 500,
        delivery_fee     NUMERIC(12,2) NOT NULL DEFAULT 1000,
        total_amount     NUMERIC(12,2) NOT NULL DEFAULT 0,
        rationale        TEXT,
        status           ai_draft_status NOT NULL DEFAULT 'pending',
        linked_order_id  BIGINT REFERENCES customer_order(id) ON DELETE SET NULL,
        expires_at       TIMESTAMPTZ NOT NULL DEFAULT (NOW() + INTERVAL '30 minutes'),
        created_at       TIMESTAMPTZ NOT NULL DEFAULT NOW(),
        updated_at       TIMESTAMPTZ NOT NULL DEFAULT NOW()
      );
    `);

      await q(`
      CREATE INDEX IF NOT EXISTS idx_ai_order_draft_customer_status
      ON ai_order_draft (customer_user_id, status, created_at DESC);
    `);

      await q(`
      CREATE OR REPLACE FUNCTION set_ai_chat_session_updated_at()
      RETURNS TRIGGER AS $$
      BEGIN
        NEW.updated_at = NOW();
        RETURN NEW;
      END;
      $$ LANGUAGE plpgsql;
    `);

      await q(`
      DO $$
      BEGIN
        IF NOT EXISTS (
          SELECT 1
          FROM pg_trigger
          WHERE tgname = 'trg_ai_chat_session_updated'
            AND tgrelid = 'ai_chat_session'::regclass
            AND NOT tgisinternal
        ) THEN
          CREATE TRIGGER trg_ai_chat_session_updated
          BEFORE UPDATE ON ai_chat_session
          FOR EACH ROW
          EXECUTE FUNCTION set_ai_chat_session_updated_at();
        END IF;
      END
      $$;
    `);

      await q(`
      CREATE OR REPLACE FUNCTION set_ai_customer_profile_updated_at()
      RETURNS TRIGGER AS $$
      BEGIN
        NEW.updated_at = NOW();
        RETURN NEW;
      END;
      $$ LANGUAGE plpgsql;
    `);

      await q(`
      DO $$
      BEGIN
        IF NOT EXISTS (
          SELECT 1
          FROM pg_trigger
          WHERE tgname = 'trg_ai_customer_profile_updated'
            AND tgrelid = 'ai_customer_profile'::regclass
            AND NOT tgisinternal
        ) THEN
          CREATE TRIGGER trg_ai_customer_profile_updated
          BEFORE UPDATE ON ai_customer_profile
          FOR EACH ROW
          EXECUTE FUNCTION set_ai_customer_profile_updated_at();
        END IF;
      END
      $$;
    `);

      await q(`
      CREATE OR REPLACE FUNCTION set_ai_order_draft_updated_at()
      RETURNS TRIGGER AS $$
      BEGIN
        NEW.updated_at = NOW();
        RETURN NEW;
      END;
      $$ LANGUAGE plpgsql;
    `);

      await q(`
      DO $$
      BEGIN
        IF NOT EXISTS (
          SELECT 1
          FROM pg_trigger
          WHERE tgname = 'trg_ai_order_draft_updated'
            AND tgrelid = 'ai_order_draft'::regclass
            AND NOT tgisinternal
        ) THEN
          CREATE TRIGGER trg_ai_order_draft_updated
          BEFORE UPDATE ON ai_order_draft
          FOR EACH ROW
          EXECUTE FUNCTION set_ai_order_draft_updated_at();
        END IF;
      END
      $$;
    `);

      await q(`
      CREATE TABLE IF NOT EXISTS user_activity_event (
        id            BIGSERIAL PRIMARY KEY,
        user_id       BIGINT REFERENCES app_user(id) ON DELETE CASCADE,
        user_role     TEXT,
        event_name    VARCHAR(120) NOT NULL,
        category      VARCHAR(80),
        action        VARCHAR(80),
        source        VARCHAR(80),
        path          TEXT,
        method        VARCHAR(12),
        entity_type   VARCHAR(80),
        entity_id     BIGINT,
        status_code   INTEGER,
        metadata      JSONB,
        ip_address    INET,
        user_agent    TEXT,
        created_at    TIMESTAMPTZ NOT NULL DEFAULT NOW()
      );
    `);

      await q(`
      CREATE INDEX IF NOT EXISTS idx_user_activity_event_user_created
      ON user_activity_event (user_id, created_at DESC);
    `);

      await q(`
      CREATE INDEX IF NOT EXISTS idx_user_activity_event_event_created
      ON user_activity_event (event_name, created_at DESC);
    `);

      await q(`
      CREATE INDEX IF NOT EXISTS idx_user_activity_event_category_created
      ON user_activity_event (category, created_at DESC);
    `);

      await q(`
      ALTER TABLE customer_address
      ADD COLUMN IF NOT EXISTS latitude NUMERIC(9,6);
    `);

      await q(`
      ALTER TABLE customer_address
      ADD COLUMN IF NOT EXISTS longitude NUMERIC(9,6);
    `);

      await q(`
      CREATE TABLE IF NOT EXISTS taxi_captain_presence (
        captain_user_id BIGINT PRIMARY KEY REFERENCES app_user(id) ON DELETE CASCADE,
        is_online       BOOLEAN NOT NULL DEFAULT FALSE,
        latitude        NUMERIC(9,6),
        longitude       NUMERIC(9,6),
        heading_deg     NUMERIC(5,2),
        speed_kmh       NUMERIC(6,2),
        accuracy_m      NUMERIC(6,2),
        last_seen_at    TIMESTAMPTZ,
        updated_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
        CHECK (
          (latitude IS NULL AND longitude IS NULL)
          OR (
            latitude BETWEEN -90 AND 90
            AND longitude BETWEEN -180 AND 180
          )
        )
      );
    `);

      await q(`
      CREATE INDEX IF NOT EXISTS idx_taxi_captain_presence_online
      ON taxi_captain_presence (is_online, last_seen_at DESC);
    `);

      await q(`
      CREATE TABLE IF NOT EXISTS taxi_captain_profile (
        user_id            BIGINT PRIMARY KEY REFERENCES app_user(id) ON DELETE CASCADE,
        profile_image_url  TEXT,
        car_image_url      TEXT,
        vehicle_type       VARCHAR(60) NOT NULL DEFAULT 'sedan',
        car_make           VARCHAR(80) NOT NULL,
        car_model          VARCHAR(80) NOT NULL,
        car_year           INTEGER NOT NULL CHECK (car_year BETWEEN 1980 AND 2035),
        car_color          VARCHAR(40),
        plate_number       VARCHAR(40) NOT NULL,
        is_active          BOOLEAN NOT NULL DEFAULT TRUE,
        rating_avg         NUMERIC(3,2) NOT NULL DEFAULT 0,
        rides_count        INTEGER NOT NULL DEFAULT 0,
        created_at         TIMESTAMPTZ NOT NULL DEFAULT NOW(),
        updated_at         TIMESTAMPTZ NOT NULL DEFAULT NOW()
      );
    `);

      await q(`
      CREATE INDEX IF NOT EXISTS idx_taxi_captain_profile_active
      ON taxi_captain_profile (is_active, car_make, car_model);
    `);

      await q(`
      CREATE TABLE IF NOT EXISTS taxi_ride_request (
        id                       BIGSERIAL PRIMARY KEY,
        customer_user_id         BIGINT NOT NULL REFERENCES app_user(id) ON DELETE CASCADE,
        assigned_captain_user_id BIGINT REFERENCES app_user(id) ON DELETE SET NULL,
        pickup_latitude          NUMERIC(9,6) NOT NULL,
        pickup_longitude         NUMERIC(9,6) NOT NULL,
        dropoff_latitude         NUMERIC(9,6) NOT NULL,
        dropoff_longitude        NUMERIC(9,6) NOT NULL,
        pickup_label             VARCHAR(240) NOT NULL,
        dropoff_label            VARCHAR(240) NOT NULL,
        proposed_fare_iqd        INTEGER NOT NULL CHECK (proposed_fare_iqd >= 0),
        agreed_fare_iqd          INTEGER CHECK (agreed_fare_iqd >= 0),
        search_radius_m          INTEGER NOT NULL DEFAULT 15000 CHECK (search_radius_m BETWEEN 500 AND 15000),
        pricing_round            SMALLINT NOT NULL DEFAULT 1,
        previous_proposed_fare_iqd INTEGER,
        price_raise_required_at  TIMESTAMPTZ,
        fare_version             INTEGER NOT NULL DEFAULT 1,
        note                     TEXT,
        status                   VARCHAR(32) NOT NULL DEFAULT 'searching',
        share_token              VARCHAR(80) UNIQUE,
        accepted_bid_id          BIGINT,
        expires_at               TIMESTAMPTZ NOT NULL DEFAULT (NOW() + INTERVAL '3 minutes'),
        accepted_at              TIMESTAMPTZ,
        captain_arriving_at      TIMESTAMPTZ,
        started_at               TIMESTAMPTZ,
        completed_at             TIMESTAMPTZ,
        cancelled_at             TIMESTAMPTZ,
        created_at               TIMESTAMPTZ NOT NULL DEFAULT NOW(),
        updated_at               TIMESTAMPTZ NOT NULL DEFAULT NOW(),
        CHECK (pickup_latitude BETWEEN -90 AND 90),
        CHECK (dropoff_latitude BETWEEN -90 AND 90),
        CHECK (pickup_longitude BETWEEN -180 AND 180),
        CHECK (dropoff_longitude BETWEEN -180 AND 180),
        CHECK (
          status IN (
            'searching',
            'price_raise_required',
            'captain_assigned',
            'captain_arriving',
            'ride_started',
            'completed',
            'cancelled',
            'expired'
          )
        )
      );
    `);

      await q(`
      CREATE INDEX IF NOT EXISTS idx_taxi_ride_request_customer
      ON taxi_ride_request (customer_user_id, status, created_at DESC);
    `);

      await q(`
      CREATE INDEX IF NOT EXISTS idx_taxi_ride_request_captain
      ON taxi_ride_request (assigned_captain_user_id, status, created_at DESC);
    `);

      await q(`
      CREATE INDEX IF NOT EXISTS idx_taxi_ride_request_status
      ON taxi_ride_request (status, created_at DESC);
    `);

      await q(`
      ALTER TABLE taxi_ride_request
      ADD COLUMN IF NOT EXISTS search_phase SMALLINT NOT NULL DEFAULT 1;
    `);

      await q(`
      ALTER TABLE taxi_ride_request
      ADD COLUMN IF NOT EXISTS pricing_round SMALLINT NOT NULL DEFAULT 1;
    `);

      await q(`
      ALTER TABLE taxi_ride_request
      ADD COLUMN IF NOT EXISTS previous_proposed_fare_iqd INTEGER;
    `);

      await q(`
      ALTER TABLE taxi_ride_request
      ADD COLUMN IF NOT EXISTS price_raise_required_at TIMESTAMPTZ;
    `);

      await q(`
      ALTER TABLE taxi_ride_request
      ADD COLUMN IF NOT EXISTS fare_version INTEGER NOT NULL DEFAULT 1;
    `);

      await q(`
      ALTER TABLE taxi_ride_request
      ADD COLUMN IF NOT EXISTS next_escalation_at TIMESTAMPTZ;
    `);

      await q(`
      ALTER TABLE taxi_ride_request
      ADD COLUMN IF NOT EXISTS no_captain_notified_at TIMESTAMPTZ;
    `);

      await q(`
      ALTER TABLE taxi_ride_request
      ADD COLUMN IF NOT EXISTS current_bid_id BIGINT;
    `);

      await q(`
      ALTER TABLE taxi_ride_request
      DROP CONSTRAINT IF EXISTS taxi_ride_request_search_radius_m_check;
    `);
      await q(`
      ALTER TABLE taxi_ride_request
      DROP CONSTRAINT IF EXISTS taxi_ride_request_status_check;
    `);

      await q(`
      UPDATE taxi_ride_request
      SET next_escalation_at = COALESCE(
        next_escalation_at,
        CASE
          WHEN status = 'searching' AND search_phase IN (1, 2)
            THEN NOW() + INTERVAL '5 minutes'
          ELSE NULL
        END
      )
      WHERE next_escalation_at IS NULL;
    `);

      await q(`
      DO $$
      DECLARE
        constraint_name text;
      BEGIN
        SELECT conname
          INTO constraint_name
        FROM pg_constraint
        WHERE conrelid = 'taxi_ride_request'::regclass
          AND contype = 'c'
          AND pg_get_constraintdef(oid) ILIKE '%status IN (%';

        IF constraint_name IS NOT NULL THEN
          EXECUTE format(
            'ALTER TABLE taxi_ride_request DROP CONSTRAINT %I',
            constraint_name
          );
        END IF;

        SELECT conname
          INTO constraint_name
        FROM pg_constraint
        WHERE conrelid = 'taxi_ride_request'::regclass
          AND contype = 'c'
          AND pg_get_constraintdef(oid) ILIKE '%search_radius_m BETWEEN%';

        IF constraint_name IS NOT NULL THEN
          EXECUTE format(
            'ALTER TABLE taxi_ride_request DROP CONSTRAINT %I',
            constraint_name
          );
        END IF;
      END
      $$;
    `);

      await q(`
      ALTER TABLE taxi_ride_request
      DROP CONSTRAINT IF EXISTS chk_taxi_ride_request_status;
    `);
      await q(`
      ALTER TABLE taxi_ride_request
      ADD CONSTRAINT chk_taxi_ride_request_status
      CHECK (
        status IN (
          'searching',
          'price_raise_required',
          'captain_assigned',
          'captain_arriving',
          'ride_started',
          'completed',
          'cancelled',
          'expired'
        )
      );
    `);

      await q(`
      ALTER TABLE taxi_ride_request
      DROP CONSTRAINT IF EXISTS chk_taxi_ride_request_search_radius_m;
    `);
      await q(`
      ALTER TABLE taxi_ride_request
      ADD CONSTRAINT chk_taxi_ride_request_search_radius_m
      CHECK (search_radius_m BETWEEN 500 AND 15000);
    `);

      await q(`
      ALTER TABLE taxi_ride_decline
      ADD COLUMN IF NOT EXISTS pricing_round SMALLINT NOT NULL DEFAULT 1;
    `);

      await q(`
      UPDATE taxi_ride_decline
      SET pricing_round = COALESCE(pricing_round, 1);
    `);

      await q(`
      ALTER TABLE taxi_ride_decline
      DROP CONSTRAINT IF EXISTS taxi_ride_decline_ride_request_captain_round_key;
    `);

      await q(`
      DO $$
      DECLARE
        constraint_name text;
      BEGIN
        SELECT conname
          INTO constraint_name
        FROM pg_constraint
        WHERE conrelid = 'taxi_ride_decline'::regclass
          AND contype = 'u';

        IF constraint_name IS NOT NULL THEN
          EXECUTE format(
            'ALTER TABLE taxi_ride_decline DROP CONSTRAINT %I',
            constraint_name
          );
        END IF;
      END
      $$;
    `);

      await q(`
      ALTER TABLE taxi_ride_decline
      ADD CONSTRAINT taxi_ride_decline_ride_request_captain_round_key
      UNIQUE (ride_request_id, captain_user_id, pricing_round);
    `);

      await q(`
      CREATE TABLE IF NOT EXISTS taxi_ride_bid (
        id               BIGSERIAL PRIMARY KEY,
        ride_request_id  BIGINT NOT NULL REFERENCES taxi_ride_request(id) ON DELETE CASCADE,
        captain_user_id  BIGINT NOT NULL REFERENCES app_user(id) ON DELETE CASCADE,
        offered_fare_iqd INTEGER NOT NULL CHECK (offered_fare_iqd >= 0),
        eta_minutes      INTEGER CHECK (eta_minutes IS NULL OR eta_minutes BETWEEN 1 AND 180),
        note             TEXT,
        status           VARCHAR(16) NOT NULL DEFAULT 'active',
        created_at       TIMESTAMPTZ NOT NULL DEFAULT NOW(),
        updated_at       TIMESTAMPTZ NOT NULL DEFAULT NOW(),
        CHECK (status IN ('active', 'accepted', 'rejected', 'withdrawn', 'expired')),
        UNIQUE (ride_request_id, captain_user_id)
      );
    `);

      await q(`
      CREATE INDEX IF NOT EXISTS idx_taxi_ride_bid_request
      ON taxi_ride_bid (ride_request_id, status, created_at DESC);
    `);

      await q(`
      CREATE INDEX IF NOT EXISTS idx_taxi_ride_bid_captain
      ON taxi_ride_bid (captain_user_id, status, created_at DESC);
    `);

      await q(`
      DO $$
      BEGIN
        IF NOT EXISTS (
          SELECT 1
          FROM pg_constraint
          WHERE conname = 'taxi_ride_request_accepted_bid_fkey'
        ) THEN
          ALTER TABLE taxi_ride_request
            ADD CONSTRAINT taxi_ride_request_accepted_bid_fkey
            FOREIGN KEY (accepted_bid_id)
            REFERENCES taxi_ride_bid(id)
            ON DELETE SET NULL;
        END IF;
      END
      $$;
    `);

      await q(`
      DO $$
      BEGIN
        IF NOT EXISTS (
          SELECT 1
          FROM pg_constraint
          WHERE conname = 'taxi_ride_request_current_bid_fkey'
        ) THEN
          ALTER TABLE taxi_ride_request
            ADD CONSTRAINT taxi_ride_request_current_bid_fkey
            FOREIGN KEY (current_bid_id)
            REFERENCES taxi_ride_bid(id)
            ON DELETE SET NULL;
        END IF;
      END
      $$;
    `);

      await q(`
      ALTER TABLE taxi_ride_bid
      ADD COLUMN IF NOT EXISTS counter_offer_count SMALLINT NOT NULL DEFAULT 0;
    `);

      await q(`
      ALTER TABLE taxi_ride_bid
      ADD COLUMN IF NOT EXISTS last_offer_iqd INTEGER;
    `);

      await q(`
      ALTER TABLE taxi_ride_bid
      ADD COLUMN IF NOT EXISTS last_offer_by VARCHAR(16);
    `);

      await q(`
      UPDATE taxi_ride_bid
      SET
        last_offer_iqd = COALESCE(last_offer_iqd, offered_fare_iqd),
        last_offer_by = COALESCE(last_offer_by, 'captain')
      WHERE last_offer_iqd IS NULL
         OR last_offer_by IS NULL;
    `);

      await q(`
      ALTER TABLE taxi_ride_bid
      DROP CONSTRAINT IF EXISTS chk_taxi_ride_bid_counter_offer_count;
    `);
      await q(`
      ALTER TABLE taxi_ride_bid
      ADD CONSTRAINT chk_taxi_ride_bid_counter_offer_count
      CHECK (counter_offer_count BETWEEN 0 AND 6);
    `);

      await q(`
      ALTER TABLE taxi_ride_bid
      DROP CONSTRAINT IF EXISTS chk_taxi_ride_bid_last_offer_by;
    `);
      await q(`
      ALTER TABLE taxi_ride_bid
      ADD CONSTRAINT chk_taxi_ride_bid_last_offer_by
      CHECK (last_offer_by IN ('captain', 'customer'));
    `);

      await q(`
      CREATE TABLE IF NOT EXISTS taxi_ride_chat_message (
        id               BIGSERIAL PRIMARY KEY,
        ride_request_id  BIGINT NOT NULL REFERENCES taxi_ride_request(id) ON DELETE CASCADE,
        sender_user_id   BIGINT NOT NULL REFERENCES app_user(id) ON DELETE CASCADE,
        sender_role      VARCHAR(16) NOT NULL CHECK (sender_role IN ('customer', 'captain', 'system')),
        message_type     VARCHAR(16) NOT NULL DEFAULT 'text' CHECK (message_type IN ('text', 'offer', 'system')),
        message_text     TEXT,
        offered_fare_iqd INTEGER CHECK (offered_fare_iqd IS NULL OR offered_fare_iqd >= 0),
        created_at       TIMESTAMPTZ NOT NULL DEFAULT NOW()
      );
    `);

      await q(`
      CREATE INDEX IF NOT EXISTS idx_taxi_ride_chat_message_ride_time
      ON taxi_ride_chat_message (ride_request_id, id DESC);
    `);

      await q(`
      CREATE TABLE IF NOT EXISTS taxi_ride_call_session (
        id                 BIGSERIAL PRIMARY KEY,
        ride_request_id    BIGINT NOT NULL REFERENCES taxi_ride_request(id) ON DELETE CASCADE,
        initiator_user_id  BIGINT NOT NULL REFERENCES app_user(id) ON DELETE CASCADE,
        receiver_user_id   BIGINT NOT NULL REFERENCES app_user(id) ON DELETE CASCADE,
        status             VARCHAR(16) NOT NULL DEFAULT 'ringing',
        started_at         TIMESTAMPTZ NOT NULL DEFAULT NOW(),
        answered_at        TIMESTAMPTZ,
        ended_at           TIMESTAMPTZ,
        ended_by_user_id   BIGINT REFERENCES app_user(id) ON DELETE SET NULL,
        end_reason         VARCHAR(40),
        created_at         TIMESTAMPTZ NOT NULL DEFAULT NOW(),
        updated_at         TIMESTAMPTZ NOT NULL DEFAULT NOW(),
        CHECK (status IN ('ringing', 'active', 'ended', 'declined', 'missed'))
      );
    `);

      await q(`
      CREATE INDEX IF NOT EXISTS idx_taxi_call_session_ride_status
      ON taxi_ride_call_session (ride_request_id, status, created_at DESC);
    `);

      await q(`
      CREATE INDEX IF NOT EXISTS idx_taxi_call_session_users_status
      ON taxi_ride_call_session (initiator_user_id, receiver_user_id, status, created_at DESC);
    `);

      await q(`
      CREATE TABLE IF NOT EXISTS taxi_ride_call_signal (
        id               BIGSERIAL PRIMARY KEY,
        call_session_id  BIGINT NOT NULL REFERENCES taxi_ride_call_session(id) ON DELETE CASCADE,
        ride_request_id  BIGINT NOT NULL REFERENCES taxi_ride_request(id) ON DELETE CASCADE,
        sender_user_id   BIGINT NOT NULL REFERENCES app_user(id) ON DELETE CASCADE,
        signal_type      VARCHAR(16) NOT NULL,
        signal_payload   JSONB,
        created_at       TIMESTAMPTZ NOT NULL DEFAULT NOW(),
        CHECK (signal_type IN ('offer', 'answer', 'ice', 'ringing', 'hangup', 'decline', 'accept'))
      );
    `);

      await q(`
      CREATE INDEX IF NOT EXISTS idx_taxi_call_signal_session_time
      ON taxi_ride_call_signal (call_session_id, id DESC);
    `);

      await q(`
      CREATE TABLE IF NOT EXISTS taxi_ride_location_log (
        id               BIGSERIAL PRIMARY KEY,
        ride_request_id  BIGINT NOT NULL REFERENCES taxi_ride_request(id) ON DELETE CASCADE,
        captain_user_id  BIGINT NOT NULL REFERENCES app_user(id) ON DELETE CASCADE,
        latitude         NUMERIC(9,6) NOT NULL,
        longitude        NUMERIC(9,6) NOT NULL,
        heading_deg      NUMERIC(5,2),
        speed_kmh        NUMERIC(6,2),
        accuracy_m       NUMERIC(6,2),
        source           VARCHAR(24) NOT NULL DEFAULT 'captain_app',
        created_at       TIMESTAMPTZ NOT NULL DEFAULT NOW(),
        CHECK (latitude BETWEEN -90 AND 90),
        CHECK (longitude BETWEEN -180 AND 180)
      );
    `);

      await q(`
      CREATE INDEX IF NOT EXISTS idx_taxi_location_log_ride_time
      ON taxi_ride_location_log (ride_request_id, created_at DESC);
    `);

      await q(`
      CREATE INDEX IF NOT EXISTS idx_taxi_location_log_captain_time
      ON taxi_ride_location_log (captain_user_id, created_at DESC);
    `);

      await q(`
      CREATE TABLE IF NOT EXISTS taxi_ride_event (
        id               BIGSERIAL PRIMARY KEY,
        ride_request_id  BIGINT NOT NULL REFERENCES taxi_ride_request(id) ON DELETE CASCADE,
        actor_user_id    BIGINT REFERENCES app_user(id) ON DELETE SET NULL,
        event_type       VARCHAR(80) NOT NULL,
        message          TEXT,
        payload          JSONB,
        created_at       TIMESTAMPTZ NOT NULL DEFAULT NOW()
      );
    `);

      await q(`
      CREATE INDEX IF NOT EXISTS idx_taxi_ride_event_ride_time
      ON taxi_ride_event (ride_request_id, created_at DESC);
    `);

      await q(`
      CREATE TABLE IF NOT EXISTS taxi_captain_subscription (
        captain_user_id                    BIGINT PRIMARY KEY REFERENCES app_user(id) ON DELETE CASCADE,
        monthly_fee_iqd                    INTEGER NOT NULL DEFAULT 10000 CHECK (monthly_fee_iqd >= 0),
        discount_percent                   SMALLINT NOT NULL DEFAULT 0 CHECK (discount_percent BETWEEN 0 AND 100),
        trial_days                         SMALLINT NOT NULL DEFAULT 30 CHECK (trial_days BETWEEN 0 AND 365),
        trial_started_at                   TIMESTAMPTZ NOT NULL DEFAULT NOW(),
        current_cycle_start_at             TIMESTAMPTZ,
        current_cycle_end_at               TIMESTAMPTZ,
        cash_payment_pending               BOOLEAN NOT NULL DEFAULT FALSE,
        cash_payment_requested_at          TIMESTAMPTZ,
        last_cash_payment_confirmed_at     TIMESTAMPTZ,
        last_payment_approved_by_user_id   BIGINT REFERENCES app_user(id) ON DELETE SET NULL,
        last_discount_set_by_user_id       BIGINT REFERENCES app_user(id) ON DELETE SET NULL,
        last_expiry_reminder_on            DATE,
        created_at                         TIMESTAMPTZ NOT NULL DEFAULT NOW(),
        updated_at                         TIMESTAMPTZ NOT NULL DEFAULT NOW()
      );
    `);

      await q(`
      CREATE INDEX IF NOT EXISTS idx_taxi_captain_subscription_cycle
      ON taxi_captain_subscription (current_cycle_end_at, cash_payment_pending, captain_user_id);
    `);

      await q(`
      CREATE TABLE IF NOT EXISTS taxi_captain_ride_credit_ledger (
        id BIGSERIAL PRIMARY KEY,
        captain_user_id BIGINT NOT NULL REFERENCES app_user(id) ON DELETE CASCADE,
        ride_request_id BIGINT REFERENCES taxi_ride_request(id) ON DELETE SET NULL,
        entry_type VARCHAR(32) NOT NULL
          CHECK (entry_type IN ('top_up', 'ride_debit', 'admin_adjustment', 'migration_grant')),
        rides_delta INTEGER NOT NULL CHECK (rides_delta <> 0),
        amount_iqd INTEGER NOT NULL DEFAULT 0 CHECK (amount_iqd >= 0),
        payment_method VARCHAR(24),
        status VARCHAR(16) NOT NULL DEFAULT 'approved'
          CHECK (status IN ('pending', 'approved', 'rejected', 'cancelled')),
        reference_kind VARCHAR(64),
        reference_id BIGINT,
        note TEXT,
        meta JSONB NOT NULL DEFAULT '{}'::jsonb,
        created_by_user_id BIGINT REFERENCES app_user(id) ON DELETE SET NULL,
        approved_by_user_id BIGINT REFERENCES app_user(id) ON DELETE SET NULL,
        approved_at TIMESTAMPTZ,
        created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
        updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
      );
    `);

      await q(`
      CREATE INDEX IF NOT EXISTS idx_taxi_captain_ride_credit_captain
      ON taxi_captain_ride_credit_ledger(captain_user_id, status, created_at DESC);
    `);

      await q(`
      CREATE UNIQUE INDEX IF NOT EXISTS uq_taxi_captain_ride_credit_ride_debit
      ON taxi_captain_ride_credit_ledger(captain_user_id, ride_request_id, entry_type)
      WHERE entry_type = 'ride_debit' AND ride_request_id IS NOT NULL;
    `);

      await q(`
      CREATE UNIQUE INDEX IF NOT EXISTS uq_taxi_captain_ride_credit_reference
      ON taxi_captain_ride_credit_ledger(captain_user_id, entry_type, reference_kind, reference_id)
      WHERE reference_kind IS NOT NULL AND reference_id IS NOT NULL;
    `);

      await q(`
      CREATE TABLE IF NOT EXISTS taxi_captain_profile_edit_request (
        id                  BIGSERIAL PRIMARY KEY,
        captain_user_id     BIGINT NOT NULL REFERENCES app_user(id) ON DELETE CASCADE,
        requested_changes   JSONB NOT NULL,
        captain_note        TEXT,
        status              VARCHAR(16) NOT NULL DEFAULT 'pending',
        admin_note          TEXT,
        reviewed_by_user_id BIGINT REFERENCES app_user(id) ON DELETE SET NULL,
        requested_at        TIMESTAMPTZ NOT NULL DEFAULT NOW(),
        reviewed_at         TIMESTAMPTZ,
        CHECK (status IN ('pending', 'approved', 'rejected'))
      );
    `);

      await q(`
      CREATE INDEX IF NOT EXISTS idx_taxi_captain_profile_edit_request_status
      ON taxi_captain_profile_edit_request (captain_user_id, status, requested_at DESC);
    `);

      await q(`
      ALTER TABLE merchant_billing_profile
      ADD COLUMN IF NOT EXISTS commission_model VARCHAR(32),
      ADD COLUMN IF NOT EXISTS monthly_subscription_amount NUMERIC(12,2);
    `);

      await q(`
      UPDATE merchant_billing_profile
      SET commission_model = COALESCE(
            commission_model,
            CASE
              WHEN COALESCE(monthly_subscription_amount, 0) > 0 THEN 'monthly_subscription'
              ELSE 'percentage'
            END
          ),
          monthly_subscription_amount = COALESCE(monthly_subscription_amount, 0)
      WHERE commission_model IS NULL
         OR monthly_subscription_amount IS NULL;
    `);

      await q(`
      ALTER TABLE merchant_billing_profile
      ALTER COLUMN commission_model SET DEFAULT 'percentage',
      ALTER COLUMN commission_model SET NOT NULL,
      ALTER COLUMN monthly_subscription_amount SET DEFAULT 0,
      ALTER COLUMN monthly_subscription_amount SET NOT NULL;
    `);

      await q(`
      DO $$
      BEGIN
        IF NOT EXISTS (
          SELECT 1
          FROM pg_constraint
          WHERE conname = 'merchant_billing_profile_commission_model_check'
        ) THEN
          ALTER TABLE merchant_billing_profile
            ADD CONSTRAINT merchant_billing_profile_commission_model_check
            CHECK (commission_model IN ('percentage', 'monthly_subscription'));
        END IF;
      END
      $$;
    `);

      await q(`
      ALTER TABLE customer_order
      ADD COLUMN IF NOT EXISTS store_net_received_amount NUMERIC(12,2),
      ADD COLUMN IF NOT EXISTS app_due_from_delivery NUMERIC(12,2),
      ADD COLUMN IF NOT EXISTS store_cash_confirmed BOOLEAN,
      ADD COLUMN IF NOT EXISTS store_cash_confirmed_at TIMESTAMPTZ,
      ADD COLUMN IF NOT EXISTS store_cash_confirmed_by_user_id BIGINT REFERENCES app_user(id) ON DELETE SET NULL,
      ADD COLUMN IF NOT EXISTS amount_received_actual NUMERIC(12,2),
      ADD COLUMN IF NOT EXISTS difference_amount NUMERIC(12,2),
      ADD COLUMN IF NOT EXISTS difference_reason TEXT,
      ADD COLUMN IF NOT EXISTS settlement_status VARCHAR(40);
    `);

      await q(`
      UPDATE customer_order
      SET store_net_received_amount = COALESCE(store_net_received_amount, total_amount),
          app_due_from_delivery = COALESCE(app_due_from_delivery, total_amount),
          store_cash_confirmed = COALESCE(store_cash_confirmed, FALSE),
          amount_received_actual = COALESCE(amount_received_actual, 0),
          difference_amount = COALESCE(difference_amount, 0),
          settlement_status = COALESCE(settlement_status, 'pending_store_confirmation')
      WHERE store_net_received_amount IS NULL
         OR app_due_from_delivery IS NULL
         OR store_cash_confirmed IS NULL
         OR amount_received_actual IS NULL
         OR difference_amount IS NULL
         OR settlement_status IS NULL;
    `);

      await q(`
      ALTER TABLE customer_order
      ALTER COLUMN store_net_received_amount SET DEFAULT 0,
      ALTER COLUMN store_net_received_amount SET NOT NULL,
      ALTER COLUMN app_due_from_delivery SET DEFAULT 0,
      ALTER COLUMN app_due_from_delivery SET NOT NULL,
      ALTER COLUMN store_cash_confirmed SET DEFAULT FALSE,
      ALTER COLUMN store_cash_confirmed SET NOT NULL,
      ALTER COLUMN amount_received_actual SET DEFAULT 0,
      ALTER COLUMN amount_received_actual SET NOT NULL,
      ALTER COLUMN difference_amount SET DEFAULT 0,
      ALTER COLUMN difference_amount SET NOT NULL,
      ALTER COLUMN settlement_status SET DEFAULT 'pending_store_confirmation',
      ALTER COLUMN settlement_status SET NOT NULL;
    `);

      await q(`
      ALTER TABLE delivery_cash_settlement
      ADD COLUMN IF NOT EXISTS store_net_received_amount NUMERIC(12,2),
      ADD COLUMN IF NOT EXISTS app_due_from_delivery NUMERIC(12,2),
      ADD COLUMN IF NOT EXISTS store_cash_confirmed BOOLEAN,
      ADD COLUMN IF NOT EXISTS store_cash_confirmed_at TIMESTAMPTZ,
      ADD COLUMN IF NOT EXISTS store_cash_confirmed_by_user_id BIGINT REFERENCES app_user(id) ON DELETE SET NULL,
      ADD COLUMN IF NOT EXISTS amount_received_actual NUMERIC(12,2),
      ADD COLUMN IF NOT EXISTS difference_amount NUMERIC(12,2),
      ADD COLUMN IF NOT EXISTS difference_reason TEXT,
      ADD COLUMN IF NOT EXISTS settlement_status VARCHAR(40);
    `);

      await q(`
      UPDATE delivery_cash_settlement
      SET store_net_received_amount = COALESCE(store_net_received_amount, total_amount),
          app_due_from_delivery = COALESCE(app_due_from_delivery, total_amount),
          store_cash_confirmed = COALESCE(store_cash_confirmed, FALSE),
          amount_received_actual = COALESCE(amount_received_actual, 0),
          difference_amount = COALESCE(difference_amount, 0),
          settlement_status = COALESCE(settlement_status, 'pending_store_confirmation')
      WHERE store_net_received_amount IS NULL
         OR app_due_from_delivery IS NULL
         OR store_cash_confirmed IS NULL
         OR amount_received_actual IS NULL
         OR difference_amount IS NULL
         OR settlement_status IS NULL;
    `);

      await q(`
      ALTER TABLE delivery_cash_settlement
      ALTER COLUMN store_net_received_amount SET DEFAULT 0,
      ALTER COLUMN store_net_received_amount SET NOT NULL,
      ALTER COLUMN app_due_from_delivery SET DEFAULT 0,
      ALTER COLUMN app_due_from_delivery SET NOT NULL,
      ALTER COLUMN store_cash_confirmed SET DEFAULT FALSE,
      ALTER COLUMN store_cash_confirmed SET NOT NULL,
      ALTER COLUMN amount_received_actual SET DEFAULT 0,
      ALTER COLUMN amount_received_actual SET NOT NULL,
      ALTER COLUMN difference_amount SET DEFAULT 0,
      ALTER COLUMN difference_amount SET NOT NULL,
      ALTER COLUMN settlement_status SET DEFAULT 'pending_store_confirmation',
      ALTER COLUMN settlement_status SET NOT NULL;
    `);

      await q(`
      ALTER TABLE merchant_receivable_invoice
      ADD COLUMN IF NOT EXISTS store_net_received_amount NUMERIC(12,2),
      ADD COLUMN IF NOT EXISTS app_due_from_delivery NUMERIC(12,2),
      ADD COLUMN IF NOT EXISTS difference_amount NUMERIC(12,2),
      ADD COLUMN IF NOT EXISTS difference_reason TEXT;
    `);

      await q(`
      UPDATE merchant_receivable_invoice
      SET store_net_received_amount = COALESCE(store_net_received_amount, store_net_amount),
          app_due_from_delivery = COALESCE(app_due_from_delivery, app_receivable_amount),
          difference_amount = COALESCE(difference_amount, 0)
      WHERE store_net_received_amount IS NULL
         OR app_due_from_delivery IS NULL
         OR difference_amount IS NULL;
    `);

      await q(`
      ALTER TABLE merchant_receivable_invoice
      ALTER COLUMN store_net_received_amount SET DEFAULT 0,
      ALTER COLUMN store_net_received_amount SET NOT NULL,
      ALTER COLUMN app_due_from_delivery SET DEFAULT 0,
      ALTER COLUMN app_due_from_delivery SET NOT NULL,
      ALTER COLUMN difference_amount SET DEFAULT 0,
      ALTER COLUMN difference_amount SET NOT NULL;
    `);
    } finally {
      try {
        await q(`SELECT pg_advisory_unlock($1)`, [719_244_381]);
      } catch (unlockError) {
        console.error(
          "[db] ensureSchema advisory unlock failed:",
          unlockError?.message || unlockError,
        );
      }
    }
  })();

  return ensureSchemaPromise;
}
