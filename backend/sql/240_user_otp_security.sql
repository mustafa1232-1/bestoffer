BEGIN;

ALTER TABLE app_user
  ADD COLUMN IF NOT EXISTS phone_verified_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS phone_verification_version INTEGER NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS phone_verification_device_fingerprint VARCHAR(128),
  ADD COLUMN IF NOT EXISTS account_deletion_scheduled_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS account_deletion_cancelled_at TIMESTAMPTZ;

CREATE TABLE IF NOT EXISTS otp_security_proof (
  id BIGSERIAL PRIMARY KEY,
  proof_jti VARCHAR(80) NOT NULL UNIQUE,
  user_id BIGINT REFERENCES app_user(id) ON DELETE CASCADE,
  phone VARCHAR(32) NOT NULL,
  purpose VARCHAR(40) NOT NULL,
  request_id VARCHAR(160),
  device_fingerprint VARCHAR(128),
  issued_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  expires_at TIMESTAMPTZ NOT NULL,
  consumed_at TIMESTAMPTZ,
  consumed_action VARCHAR(80),
  metadata JSONB NOT NULL DEFAULT '{}'::jsonb
);

CREATE INDEX IF NOT EXISTS idx_otp_security_proof_user_purpose
  ON otp_security_proof(user_id, purpose, issued_at DESC);
CREATE INDEX IF NOT EXISTS idx_otp_security_proof_expiry
  ON otp_security_proof(expires_at) WHERE consumed_at IS NULL;

CREATE TABLE IF NOT EXISTS device_login_approval (
  id BIGSERIAL PRIMARY KEY,
  public_token VARCHAR(96) NOT NULL UNIQUE,
  user_id BIGINT NOT NULL REFERENCES app_user(id) ON DELETE CASCADE,
  phone VARCHAR(32) NOT NULL,
  new_device_fingerprint VARCHAR(128) NOT NULL,
  new_device_label VARCHAR(240),
  new_device_ip VARCHAR(96),
  status VARCHAR(24) NOT NULL DEFAULT 'pending',
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  expires_at TIMESTAMPTZ NOT NULL,
  decided_at TIMESTAMPTZ,
  decided_by_session_id BIGINT REFERENCES user_session(id) ON DELETE SET NULL,
  otp_fallback_allowed BOOLEAN NOT NULL DEFAULT FALSE,
  rejection_block_until TIMESTAMPTZ,
  CHECK (status IN ('pending','approved','rejected','expired','completed'))
);

CREATE INDEX IF NOT EXISTS idx_device_login_approval_user_status
  ON device_login_approval(user_id, status, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_device_login_approval_token_status
  ON device_login_approval(public_token, status);

COMMIT;
