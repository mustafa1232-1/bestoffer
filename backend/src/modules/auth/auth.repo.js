import { pool, q } from "../../config/db.js";
import { getRedisClient } from "../../config/redis.js";

const USER_PUBLIC_TTL = 300; // 5 minutes

async function cachedGet(key, ttlSec, fetcher) {
  const redis = await getRedisClient().catch(() => null);
  if (redis) {
    try {
      const hit = await redis.get(key);
      if (hit !== null) return JSON.parse(hit);
    } catch (_) {
      /* cache miss — fall through */
    }
  }
  const value = await fetcher();
  if (redis && value !== null && value !== undefined) {
    redis.set(key, JSON.stringify(value), "EX", ttlSec).catch(() => {});
  }
  return value;
}

export async function invalidateUserPublicCache(userId) {
  const redis = await getRedisClient().catch(() => null);
  if (redis) redis.del(`user:pub:${userId}`).catch(() => {});
}

export async function findUserByPhone(phone) {
  const r = await q(
    `SELECT
       u.id,
       u.username,
       u.full_name,
       u.phone,
       u.preferred_locale,
       u.pin_hash,
       u.role,
       u.block,
       u.building_number,
       u.apartment,
       u.image_url,
       u.must_change_pin,
       u.work_title,
       u.work_company,
       u.is_super_admin,
       u.permission_version,
       u.is_account_disabled,
       u.account_disabled_note,
       u.delivery_account_approved,
       u.taxi_account_approved,
       u.failed_login_attempts,
       u.locked_until,
       u.last_failed_login_at,
       u.last_login_at,
       u.phone_verified_at,
       u.phone_verification_version,
       u.phone_verification_device_fingerprint,
       u.account_deletion_scheduled_at,
       (EXISTS (
         SELECT 1
         FROM taxi_captain_profile tcp
         WHERE tcp.user_id = u.id
       ) AND u.role = 'taxi_captain') AS is_taxi_captain
     FROM app_user u
     WHERE u.phone_normalized = $1
     LIMIT 1`,
    [phone],
  );

  return r.rows[0] || null;
}

export async function findUserByIdWithAuthFields(id) {
  const r = await q(
    `SELECT
       u.id,
       u.username,
       u.full_name,
       u.phone,
       u.preferred_locale,
       u.pin_hash,
       u.role,
       u.block,
       u.building_number,
       u.apartment,
       u.image_url,
       u.must_change_pin,
       u.work_title,
       u.work_company,
       u.is_super_admin,
       u.permission_version,
       u.is_account_disabled,
       u.account_disabled_note,
       u.delivery_account_approved,
       u.taxi_account_approved,
       u.failed_login_attempts,
       u.locked_until,
       u.last_failed_login_at,
       u.last_login_at,
       u.phone_verified_at,
       u.phone_verification_version,
       u.phone_verification_device_fingerprint,
       u.account_deletion_scheduled_at,
       (EXISTS (
         SELECT 1
         FROM taxi_captain_profile tcp
         WHERE tcp.user_id = u.id
       ) AND u.role = 'taxi_captain') AS is_taxi_captain
     FROM app_user u
     WHERE u.id = $1
     LIMIT 1`,
    [id],
  );

  return r.rows[0] || null;
}

export async function createUser({
  fullName,
  username,
  phone,
  pinHash,
  block,
  buildingNumber,
  apartment,
  imageUrl = null,
  workTitle = null,
  workCompany = null,
  role = "user",
  analyticsConsentGranted = false,
  analyticsConsentVersion = null,
  analyticsConsentGrantedAt = null,
  chatQualityReviewConsent = false,
  transactionClient = null,
}) {
  const query = transactionClient
    ? transactionClient.query.bind(transactionClient)
    : q;
  const r = await query(
    `INSERT INTO app_user
      (
        full_name,
        username,
        phone,
        pin_hash,
        block,
        building_number,
        apartment,
        image_url,
        work_title,
        work_company,
        role,
        analytics_consent_granted,
        analytics_consent_version,
        analytics_consent_granted_at,
        chat_quality_review_consent
      )
     VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15)
     RETURNING id, username, full_name, phone, preferred_locale, role, block, building_number, apartment, image_url, work_title, work_company, is_super_admin`,
    [
      fullName,
      username,
      phone,
      pinHash,
      block,
      buildingNumber,
      apartment,
      imageUrl,
      workTitle,
      workCompany,
      role,
      analyticsConsentGranted === true,
      analyticsConsentVersion,
      analyticsConsentGrantedAt,
      chatQualityReviewConsent === true,
    ],
  );

  return r.rows[0];
}

export async function isUsernameTaken(username) {
  const normalized = String(username || "")
    .trim()
    .toLowerCase();
  if (!normalized) return false;
  const r = await q(
    `SELECT 1
     FROM app_user
     WHERE LOWER(username) = $1
     LIMIT 1`,
    [normalized],
  );
  return Boolean(r.rows[0]);
}

export async function upsertUserResidenceInfo({
  userId,
  documentType = "residence_card",
  fullName = null,
  town = null,
  buildingNumber = null,
  issueDate = null,
  contractNumber = null,
  floorNumber = null,
  apartmentNumber = null,
  visibleIdNumber = null,
  imageUrl = null,
  extractionConfidence = 0,
  extractedPayload = {},
}) {
  const r = await q(
    `INSERT INTO user_residence_info
      (
        user_id,
        document_type,
        full_name,
        town,
        building_number,
        issue_date,
        contract_number,
        floor_number,
        apartment_number,
        visible_id_number,
        image_url,
        extraction_confidence,
        extracted_payload,
        created_at,
        updated_at
      )
     VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,NOW(),NOW())
     ON CONFLICT (user_id)
     DO UPDATE SET
       document_type = EXCLUDED.document_type,
       full_name = EXCLUDED.full_name,
       town = EXCLUDED.town,
       building_number = EXCLUDED.building_number,
       issue_date = EXCLUDED.issue_date,
       contract_number = EXCLUDED.contract_number,
       floor_number = EXCLUDED.floor_number,
       apartment_number = EXCLUDED.apartment_number,
       visible_id_number = EXCLUDED.visible_id_number,
       image_url = EXCLUDED.image_url,
       extraction_confidence = EXCLUDED.extraction_confidence,
       extracted_payload = EXCLUDED.extracted_payload,
       updated_at = NOW()
     RETURNING *`,
    [
      Number(userId),
      String(documentType || "residence_card").slice(0, 40),
      fullName,
      town,
      buildingNumber,
      issueDate,
      contractNumber,
      floorNumber,
      apartmentNumber,
      visibleIdNumber,
      imageUrl,
      Number(extractionConfidence) || 0,
      extractedPayload || {},
    ],
  );

  return r.rows[0] || null;
}

export async function getUserPublicById(id) {
  return cachedGet(`user:pub:${id}`, USER_PUBLIC_TTL, async () => {
    const r = await q(
      `SELECT
         u.id,
         u.username,
         u.full_name,
         u.phone,
         u.role,
         u.block,
         u.building_number,
         u.apartment,
         u.image_url,
         u.work_title,
         u.work_company,
         u.is_super_admin,
         u.must_change_pin,
         (EXISTS (
           SELECT 1
           FROM taxi_captain_profile tcp
           WHERE tcp.user_id = u.id
         ) AND u.role = 'taxi_captain') AS is_taxi_captain
       FROM app_user u
       WHERE u.id = $1`,
      [id],
    );
    return r.rows[0] || null;
  });
}

export async function updateUserAccount({ id, phone, pinHash, mustChangePin = null }) {
  const fields = [];
  const values = [];
  let idx = 1;

  if (typeof phone === "string" && phone.trim()) {
    fields.push(`phone = $${idx++}`);
    values.push(phone.trim());
  }

  if (typeof pinHash === "string" && pinHash.trim()) {
    fields.push(`pin_hash = $${idx++}`);
    values.push(pinHash.trim());
  }

  if (typeof mustChangePin === "boolean") {
    fields.push(`must_change_pin = $${idx++}`);
    values.push(mustChangePin);
  }

  if (fields.length === 0) return getUserPublicById(id);

  invalidateUserPublicCache(id);

  values.push(id);
  const r = await q(
    `UPDATE app_user
     SET ${fields.join(", ")}
     WHERE id = $${idx}
     RETURNING id, full_name, phone, preferred_locale, role, block,
       building_number, apartment, image_url, work_title, work_company,
       is_super_admin, must_change_pin, phone_verified_at,
       phone_verification_version, phone_verification_device_fingerprint`,
    values,
  );

  return r.rows[0] || null;
}

export async function markUserPhoneVerified({
  userId,
  version,
  deviceFingerprint = null,
}) {
  invalidateUserPublicCache(userId);
  const result = await q(
    `UPDATE app_user
     SET phone_verified_at=NOW(),
         phone_verification_version=$2,
         phone_verification_device_fingerprint=$3
     WHERE id=$1
     RETURNING id, phone, phone_verified_at, phone_verification_version`,
    [Number(userId), Number(version), deviceFingerprint || null],
  );
  return result.rows[0] || null;
}

export async function restorePendingAccountDeletion(userId) {
  const result = await q(
    `UPDATE app_user
     SET account_deletion_status='none',
         account_deletion_scheduled_at=NULL,
         account_deletion_cancelled_at=NOW(),
         is_account_disabled=FALSE,
         account_disabled_note=NULL,
         account_disabled_at=NULL,
         account_disabled_by_user_id=NULL
     WHERE id=$1
       AND account_deletion_status='pending'
       AND account_deletion_scheduled_at > NOW()
     RETURNING *`,
    [Number(userId)],
  );
  return result.rows[0] || null;
}

export async function setMustChangePin(userId, mustChangePin) {
  const r = await q(
    `UPDATE app_user SET must_change_pin = $2 WHERE id = $1
     RETURNING id, full_name, phone, preferred_locale, role, block,
       building_number, apartment, image_url, work_title, work_company,
       is_super_admin, must_change_pin`,
    [Number(userId), mustChangePin === true],
  );
  return r.rows[0] || null;
}

export async function createPinResetRequest(userId) {
  const r = await q(
    `INSERT INTO internal_pin_reset_request (user_id)
     VALUES ($1)
     ON CONFLICT (user_id) WHERE status = 'pending'
     DO UPDATE SET requested_at = NOW(), rejection_reason = NULL
     RETURNING id, user_id, status, requested_at`,
    [Number(userId)],
  );
  return r.rows[0];
}

export async function listPinResetRequests() {
  const r = await q(
    `SELECT r.id, r.user_id, r.status, r.requested_at, r.reviewed_at,
       r.reviewed_by_user_id, r.rejection_reason,
       u.full_name, u.phone, u.role, u.block, u.building_number, u.apartment
     FROM internal_pin_reset_request r
     JOIN app_user u ON u.id = r.user_id
     ORDER BY CASE WHEN r.status = 'pending' THEN 0 ELSE 1 END,
       r.requested_at DESC
     LIMIT 200`,
  );
  return r.rows;
}

export async function approvePinResetRequest(requestId, reviewerUserId, pinHash) {
  const r = await q(
    `WITH target AS (
       SELECT id, user_id FROM internal_pin_reset_request
       WHERE id = $1 AND status = 'pending' FOR UPDATE
     ), updated_user AS (
       UPDATE app_user u SET pin_hash = $3, must_change_pin = TRUE
       FROM target t WHERE u.id = t.user_id RETURNING u.id
     )
     UPDATE internal_pin_reset_request r
     SET status = 'approved', reviewed_at = NOW(), reviewed_by_user_id = $2,
         approved_temporary_pin_set_at = NOW()
     FROM target t WHERE r.id = t.id
     RETURNING r.id, r.user_id, r.status`,
    [Number(requestId), Number(reviewerUserId), pinHash],
  );
  return r.rows[0] || null;
}

export async function rejectPinResetRequest(requestId, reviewerUserId, reason = null) {
  const r = await q(
    `UPDATE internal_pin_reset_request
     SET status = 'rejected', reviewed_at = NOW(), reviewed_by_user_id = $2,
         rejection_reason = $3
     WHERE id = $1 AND status = 'pending'
     RETURNING id, user_id, status`,
    [Number(requestId), Number(reviewerUserId), reason ? String(reason).trim() : null],
  );
  return r.rows[0] || null;
}

export async function registerFailedLoginAttempt(
  userId,
  { maxAttempts, lockMinutes },
) {
  const max = Math.max(1, Number(maxAttempts) || 1);
  const lock = Math.max(1, Number(lockMinutes) || 1);
  const r = await q(
    `UPDATE app_user
     SET
       failed_login_attempts = COALESCE(failed_login_attempts, 0) + 1,
       last_failed_login_at = NOW(),
       locked_until = CASE
         WHEN COALESCE(locked_until, NOW() - INTERVAL '1 second') > NOW() THEN locked_until
         WHEN COALESCE(failed_login_attempts, 0) + 1 >= $2
           THEN NOW() + ($3::text || ' minutes')::interval
         ELSE NULL
       END
     WHERE id = $1
     RETURNING failed_login_attempts, locked_until`,
    [Number(userId), max, lock],
  );
  return r.rows[0] || null;
}

export async function resetLoginProtection(userId) {
  await q(
    `UPDATE app_user
     SET failed_login_attempts = 0,
         locked_until = NULL,
         last_login_at = NOW()
     WHERE id = $1`,
    [Number(userId)],
  );
}

export async function createUserSession({
  userId,
  refreshToken,
  tokenJti,
  deviceFingerprint,
  userAgent,
  ipAddress,
  expiresAt,
  accessExpiresAt,
  deviceSessionId = null,
  recoverySecretHash = null,
  appSurface = null,
}) {
  const r = await q(
    `INSERT INTO user_session
      (
        user_id,
        refresh_token,
        token_jti,
        device_fingerprint,
        user_agent,
        ip,
        created_at,
        updated_at,
        last_seen_at,
        expires_at,
        access_expires_at,
        device_session_id,
        recovery_secret_hash,
        app_surface,
        is_revoked
      )
     VALUES ($1,$2,$3,$4,$5,$6,NOW(),NOW(),NOW(),$7,$8,$9,$10,$11,FALSE)
     RETURNING id, user_id, token_jti, device_fingerprint, is_revoked, expires_at, access_expires_at, last_seen_at, device_session_id, recovery_secret_hash, app_surface, refresh_generation, previous_refresh_token_hash, previous_refresh_valid_until, last_recovered_at`,
    [
      Number(userId),
      String(refreshToken || ""),
      tokenJti || null,
      deviceFingerprint || null,
      userAgent || null,
      ipAddress || null,
      expiresAt,
      accessExpiresAt || null,
      deviceSessionId || null,
      recoverySecretHash || null,
      appSurface || null,
    ],
  );
  return r.rows[0] || null;
}

export async function findActiveSessionByRefreshToken(refreshToken) {
  const token = String(refreshToken || "").trim();
  if (!token) return null;
  const r = await q(
    `SELECT
       s.id AS session_id,
       s.user_id AS session_user_id,
       s.refresh_token,
       s.token_jti,
       s.device_fingerprint,
       s.device_session_id,
       s.recovery_secret_hash,
       s.app_surface,
       s.refresh_generation,
       s.previous_refresh_token_hash,
       s.previous_refresh_valid_until,
       s.last_recovered_at,
       s.expires_at AS session_expires_at,
       s.is_revoked,
       u.id,
       u.username,
       u.full_name,
       u.phone,
       u.preferred_locale,
       u.role,
       u.block,
       u.building_number,
       u.apartment,
       u.image_url,
       u.work_title,
       u.work_company,
       u.is_super_admin,
       u.permission_version,
       u.is_account_disabled,
       u.account_disabled_note,
       u.delivery_account_approved,
       u.taxi_account_approved,
       (EXISTS (
         SELECT 1
         FROM taxi_captain_profile tcp
         WHERE tcp.user_id = u.id
       ) AND u.role = 'taxi_captain') AS is_taxi_captain
     FROM user_session s
     JOIN app_user u ON u.id = s.user_id
     WHERE s.refresh_token = $1
       AND s.is_revoked = FALSE
       AND COALESCE(u.is_account_disabled, FALSE) = FALSE
     LIMIT 1`,
    [token],
  );
  return r.rows[0] || null;
}

function sessionAuthSelect() {
  return `SELECT
       s.id AS session_id,
       s.user_id AS session_user_id,
       s.refresh_token,
       s.token_jti,
       s.device_fingerprint,
       s.device_session_id,
       s.recovery_secret_hash,
       s.app_surface,
       s.refresh_generation,
       s.previous_refresh_token_hash,
       s.previous_refresh_valid_until,
       s.last_recovered_at,
       s.expires_at AS session_expires_at,
       s.is_revoked,
       u.id,
       u.username,
       u.full_name,
       u.phone,
       u.preferred_locale,
       u.role,
       u.block,
       u.building_number,
       u.apartment,
       u.image_url,
       u.work_title,
       u.work_company,
       u.is_super_admin,
       u.permission_version,
       u.is_account_disabled,
       u.account_disabled_note,
       u.delivery_account_approved,
       u.taxi_account_approved,
       (EXISTS (
         SELECT 1
         FROM taxi_captain_profile tcp
         WHERE tcp.user_id = u.id
       ) AND u.role = 'taxi_captain') AS is_taxi_captain
     FROM user_session s
     JOIN app_user u ON u.id = s.user_id`;
}

export async function withAuthTransaction(callback) {
  const client = await pool.connect();
  try {
    await client.query("BEGIN");
    const result = await callback(client);
    await client.query("COMMIT");
    return result;
  } catch (error) {
    await client.query("ROLLBACK").catch(() => {});
    throw error;
  } finally {
    client.release();
  }
}

export async function findRefreshSessionForUpdate(
  client,
  { refreshToken, refreshTokenHash },
) {
  const token = String(refreshToken || "").trim();
  const tokenHash = String(refreshTokenHash || "").trim();
  if (!token || !tokenHash) return null;
  const r = await client.query(
    `${sessionAuthSelect()}
     WHERE (
         s.refresh_token = $1
         OR (
           s.previous_refresh_token_hash = $2
           AND s.previous_refresh_valid_until IS NOT NULL
           AND s.previous_refresh_valid_until >= NOW()
         )
       )
       AND s.is_revoked = FALSE
       AND COALESCE(u.is_account_disabled, FALSE) = FALSE
     ORDER BY CASE WHEN s.refresh_token = $1 THEN 0 ELSE 1 END
     LIMIT 1
     FOR UPDATE OF s`,
    [token, tokenHash],
  );
  return r.rows[0] || null;
}

export async function rotateUserSessionTokensTx(
  client,
  {
    sessionId,
    userId,
    oldRefreshToken,
    oldRefreshGeneration,
    previousRefreshTokenHash,
    previousRefreshValidUntil,
    refreshToken,
    tokenJti,
    ipAddress = null,
    userAgent = null,
    deviceFingerprint = null,
    expiresAt = null,
    deviceSessionId = null,
    recoverySecretHash = null,
    appSurface = null,
  },
) {
  const r = await client.query(
    `UPDATE user_session
     SET refresh_token = $5,
         token_jti = $6,
         ip = COALESCE($7, ip),
         user_agent = COALESCE($8, user_agent),
         device_fingerprint = COALESCE($9, device_fingerprint),
         expires_at = COALESCE($10, expires_at),
         device_session_id = COALESCE($11, device_session_id),
         recovery_secret_hash = COALESCE($12, recovery_secret_hash),
         app_surface = COALESCE($13, app_surface),
         previous_refresh_token_hash = $14,
         previous_refresh_valid_until = $15,
         refresh_generation = COALESCE(refresh_generation, 0) + 1,
         last_seen_at = NOW(),
         updated_at = NOW()
     WHERE id = $1
       AND user_id = $2
       AND refresh_token = $3
       AND COALESCE(refresh_generation, 0) = $4
       AND is_revoked = FALSE
     RETURNING id, user_id, token_jti, device_fingerprint, is_revoked, expires_at, access_expires_at, last_seen_at, device_session_id, recovery_secret_hash, app_surface, refresh_generation, previous_refresh_token_hash, previous_refresh_valid_until, last_recovered_at`,
    [
      Number(sessionId),
      Number(userId),
      String(oldRefreshToken || ""),
      Number(oldRefreshGeneration) || 0,
      String(refreshToken || ""),
      tokenJti || null,
      ipAddress || null,
      userAgent || null,
      deviceFingerprint || null,
      expiresAt || null,
      deviceSessionId || null,
      recoverySecretHash || null,
      appSurface || null,
      previousRefreshTokenHash || null,
      previousRefreshValidUntil || null,
    ],
  );
  return r.rows[0] || null;
}

export async function touchRefreshSessionTx(
  client,
  sessionId,
  { ipAddress, userAgent } = {},
) {
  const r = await client.query(
    `UPDATE user_session
     SET ip = COALESCE($2, ip),
         user_agent = COALESCE($3, user_agent),
         last_seen_at = NOW(),
         updated_at = NOW()
     WHERE id = $1
       AND is_revoked = FALSE
     RETURNING id, user_id, token_jti, device_fingerprint, is_revoked, expires_at, access_expires_at, last_seen_at, device_session_id, recovery_secret_hash, app_surface, refresh_generation, previous_refresh_token_hash, previous_refresh_valid_until, last_recovered_at`,
    [Number(sessionId), ipAddress || null, userAgent || null],
  );
  return r.rows[0] || null;
}

export async function rotateUserSessionTokens({
  sessionId,
  userId,
  refreshToken,
  tokenJti,
  ipAddress = null,
  userAgent = null,
  deviceFingerprint = null,
  expiresAt = null,
  deviceSessionId = null,
  recoverySecretHash = null,
  appSurface = null,
}) {
  const r = await q(
    `UPDATE user_session
     SET refresh_token = $3,
         token_jti = $4,
         ip = COALESCE($5, ip),
         user_agent = COALESCE($6, user_agent),
         device_fingerprint = COALESCE($7, device_fingerprint),
         expires_at = COALESCE($8, expires_at),
         device_session_id = COALESCE($9, device_session_id),
         recovery_secret_hash = COALESCE($10, recovery_secret_hash),
         app_surface = COALESCE($11, app_surface),
         last_seen_at = NOW(),
         updated_at = NOW()
     WHERE id = $1
       AND user_id = $2
       AND is_revoked = FALSE
     RETURNING id, user_id, token_jti, device_fingerprint, is_revoked, expires_at, access_expires_at, last_seen_at, device_session_id, recovery_secret_hash, app_surface, refresh_generation, previous_refresh_token_hash, previous_refresh_valid_until, last_recovered_at`,
    [
      Number(sessionId),
      Number(userId),
      String(refreshToken || ""),
      tokenJti || null,
      ipAddress || null,
      userAgent || null,
      deviceFingerprint || null,
      expiresAt || null,
      deviceSessionId || null,
      recoverySecretHash || null,
      appSurface || null,
    ],
  );
  return r.rows[0] || null;
}

export async function findRecoverableSessionByDeviceSession(deviceSessionId) {
  const id = String(deviceSessionId || "").trim();
  if (!id) return null;
  const r = await q(
    `SELECT
       s.id AS session_id,
       s.user_id AS session_user_id,
       s.refresh_token,
       s.token_jti,
       s.device_fingerprint,
       s.device_session_id,
       s.recovery_secret_hash,
       s.app_surface,
       s.refresh_generation,
       s.previous_refresh_token_hash,
       s.previous_refresh_valid_until,
       s.last_recovered_at,
       s.expires_at AS session_expires_at,
       s.is_revoked,
       u.id,
       u.username,
       u.full_name,
       u.phone,
       u.preferred_locale,
       u.role,
       u.block,
       u.building_number,
       u.apartment,
       u.image_url,
       u.work_title,
       u.work_company,
       u.is_super_admin,
       u.permission_version,
       u.is_account_disabled,
       u.account_disabled_note,
       u.delivery_account_approved,
       u.taxi_account_approved,
       (EXISTS (
         SELECT 1
         FROM taxi_captain_profile tcp
         WHERE tcp.user_id = u.id
       ) AND u.role = 'taxi_captain') AS is_taxi_captain
     FROM user_session s
     JOIN app_user u ON u.id = s.user_id
     WHERE s.device_session_id = $1
       AND s.is_revoked = FALSE
     LIMIT 1`,
    [id],
  );
  return r.rows[0] || null;
}

export async function findRecoverableSessionByDeviceSessionForUpdate(
  client,
  deviceSessionId,
) {
  const id = String(deviceSessionId || "").trim();
  if (!id) return null;
  const r = await client.query(
    `${sessionAuthSelect()}
     WHERE s.device_session_id = $1
       AND s.is_revoked = FALSE
       AND COALESCE(u.is_account_disabled, FALSE) = FALSE
     LIMIT 1
     FOR UPDATE OF s`,
    [id],
  );
  return r.rows[0] || null;
}

export async function recoverUserSessionTx(
  client,
  {
    sessionId,
    userId,
    tokenJti,
    ipAddress = null,
    userAgent = null,
    deviceFingerprint = null,
    deviceFingerprintSet = false,
    appSurface = null,
  },
) {
  const r = await client.query(
    `UPDATE user_session
     SET token_jti = COALESCE($3, token_jti),
         ip = COALESCE($4, ip),
         user_agent = COALESCE($5, user_agent),
         device_fingerprint = CASE WHEN $6::boolean THEN $7 ELSE device_fingerprint END,
         app_surface = COALESCE($8, app_surface),
         last_recovered_at = NOW(),
         last_seen_at = NOW(),
         updated_at = NOW()
     WHERE id = $1
       AND user_id = $2
       AND is_revoked = FALSE
     RETURNING id, user_id, refresh_token, token_jti, device_fingerprint, is_revoked, expires_at, access_expires_at, last_seen_at, device_session_id, recovery_secret_hash, app_surface, refresh_generation, previous_refresh_token_hash, previous_refresh_valid_until, last_recovered_at`,
    [
      Number(sessionId),
      Number(userId),
      tokenJti || null,
      ipAddress || null,
      userAgent || null,
      deviceFingerprintSet === true,
      deviceFingerprint || null,
      appSurface || null,
    ],
  );
  return r.rows[0] || null;
}

export async function pruneUserSessions(userId, { maxActive }) {
  return {
    revokedCount: 0,
    revokedSessionIds: [],
  };
}

export async function getActiveSessionByAccess({
  sessionId,
  userId,
  tokenJti,
}) {
  const r = await q(
    `SELECT
       s.id,
       s.user_id,
       s.token_jti,
       s.device_fingerprint,
       s.expires_at,
       s.access_expires_at,
       s.is_revoked,
       s.revoked_at,
       u.role,
       u.is_super_admin,
       u.admin_role_key,
       u.permission_version
     FROM user_session s
     JOIN app_user u ON u.id = s.user_id
     WHERE s.id = $1
       AND s.user_id = $2
       AND s.is_revoked = FALSE
       AND COALESCE(u.is_account_disabled, FALSE) = FALSE
       AND (s.token_jti IS NULL OR s.token_jti = $3)
     LIMIT 1`,
    [Number(sessionId), Number(userId), tokenJti || null],
  );
  return r.rows[0] || null;
}

export async function touchUserSession(
  sessionId,
  { ipAddress, userAgent } = {},
) {
  await q(
    `UPDATE user_session
     SET last_seen_at = NOW(),
         ip = COALESCE($2, ip),
         user_agent = COALESCE($3, user_agent),
         updated_at = NOW()
     WHERE id = $1
       AND is_revoked = FALSE`,
    [Number(sessionId), ipAddress || null, userAgent || null],
  );
}

export async function revokeUserSession({
  userId,
  sessionId,
  reason = "logout",
}) {
  const r = await q(
    `UPDATE user_session
     SET is_revoked = TRUE,
         revoked_at = NOW(),
         revoked_reason = $3,
         updated_at = NOW()
     WHERE id = $2
       AND user_id = $1
       AND is_revoked = FALSE
     RETURNING id`,
    [
      Number(userId),
      Number(sessionId),
      String(reason || "logout").slice(0, 80),
    ],
  );
  return r.rows[0] || null;
}

export async function revokeAllUserSessionsDetailed({
  userId,
  exceptSessionId = null,
  reason = "logout_all",
}) {
  const params = [Number(userId), String(reason || "logout_all").slice(0, 80)];
  let sql = `UPDATE user_session
    SET is_revoked = TRUE,
        revoked_at = NOW(),
        revoked_reason = $2,
        updated_at = NOW()
    WHERE user_id = $1
      AND is_revoked = FALSE`;
  if (exceptSessionId != null) {
    params.push(Number(exceptSessionId));
    sql += ` AND id <> $3`;
  }
  sql += ` RETURNING id`;
  const r = await q(sql, params);
  return {
    revokedCount: r.rowCount || 0,
    revokedSessionIds: r.rows
      .map((row) => Number(row.id))
      .filter((id) => id > 0),
  };
}

export async function revokeAllUserSessions(options) {
  const out = await revokeAllUserSessionsDetailed(options);
  return out.revokedCount;
}

export async function listUserActiveSessions(userId) {
  const r = await q(
    `SELECT
       id,
       user_id,
       user_agent,
       ip,
       device_fingerprint,
       created_at,
       last_seen_at,
       expires_at,
       access_expires_at
     FROM user_session
     WHERE user_id = $1
       AND is_revoked = FALSE
     ORDER BY last_seen_at DESC NULLS LAST, id DESC`,
    [Number(userId)],
  );
  return r.rows;
}

export async function findOtherActiveDeviceSession(userId, deviceFingerprint) {
  const result = await q(
    `SELECT id, device_fingerprint, user_agent, last_seen_at
     FROM user_session
     WHERE user_id=$1 AND is_revoked=FALSE AND expires_at > NOW()
       AND COALESCE(device_fingerprint,'') <> $2
       AND NOT EXISTS (
         SELECT 1 FROM user_session trusted
         WHERE trusted.user_id=$1 AND trusted.is_revoked=FALSE
           AND trusted.expires_at > NOW()
           AND trusted.device_fingerprint=$2
       )
     ORDER BY last_seen_at DESC NULLS LAST LIMIT 1`,
    [Number(userId), String(deviceFingerprint || "")],
  );
  return result.rows[0] || null;
}

export async function findDeviceRejectionBlock(userId, deviceFingerprint) {
  const result = await q(
    `SELECT rejection_block_until
     FROM device_login_approval
     WHERE user_id=$1 AND new_device_fingerprint=$2
       AND status='rejected' AND rejection_block_until > NOW()
     ORDER BY rejection_block_until DESC LIMIT 1`,
    [Number(userId), String(deviceFingerprint || "")],
  );
  return result.rows[0] || null;
}

export async function createDeviceLoginApproval({
  publicToken, userId, phone, deviceFingerprint, deviceLabel, ipAddress,
  otpFallbackAllowed = false,
}) {
  await q(
    `UPDATE device_login_approval SET status='expired'
     WHERE user_id=$1 AND new_device_fingerprint=$2 AND status='pending'`,
    [Number(userId), deviceFingerprint],
  );
  const result = await q(
    `INSERT INTO device_login_approval
       (public_token,user_id,phone,new_device_fingerprint,new_device_label,
        new_device_ip,status,expires_at,otp_fallback_allowed)
     VALUES ($1,$2,$3,$4,$5,$6,'pending',NOW()+INTERVAL '10 minutes',$7)
     RETURNING *`,
    [publicToken, Number(userId), phone, deviceFingerprint, deviceLabel,
      ipAddress, otpFallbackAllowed === true],
  );
  return result.rows[0];
}

export async function getDeviceLoginApproval(publicToken) {
  const result = await q(
    `SELECT a.*,u.full_name,u.role,u.is_super_admin,u.permission_version,
       u.phone_verified_at,u.phone_verification_version,u.preferred_locale,
       u.block,u.building_number,u.apartment,u.image_url,u.must_change_pin
     FROM device_login_approval a JOIN app_user u ON u.id=a.user_id
     WHERE a.public_token=$1 LIMIT 1`,
    [String(publicToken || "")],
  );
  return result.rows[0] || null;
}

export async function listPendingDeviceLoginApprovals(userId) {
  const result = await q(
    `UPDATE device_login_approval SET status='expired'
     WHERE user_id=$1 AND status='pending' AND expires_at <= NOW()
     RETURNING id`,
    [Number(userId)],
  );
  void result;
  return (
    await q(
      `SELECT public_token,new_device_label,new_device_ip,created_at,expires_at
       FROM device_login_approval
       WHERE user_id=$1 AND status='pending' AND expires_at > NOW()
       ORDER BY created_at DESC`,
      [Number(userId)],
    )
  ).rows;
}

export async function decideDeviceLoginApproval({
  publicToken, userId, approve, sessionId, blockMinutes,
}) {
  const result = await q(
    `UPDATE device_login_approval
     SET status=$3,decided_at=NOW(),decided_by_session_id=$4,
       rejection_block_until=CASE WHEN $3='rejected'
         THEN NOW()+($5::text||' minutes')::interval ELSE NULL END
     WHERE public_token=$1 AND user_id=$2 AND status='pending'
       AND expires_at > NOW()
     RETURNING *`,
    [publicToken, Number(userId), approve ? "approved" : "rejected",
      Number(sessionId) || null, Number(blockMinutes) || 60],
  );
  return result.rows[0] || null;
}

export async function enableDeviceOtpFallback(publicToken) {
  const result = await q(
    `UPDATE device_login_approval SET otp_fallback_allowed=TRUE
     WHERE public_token=$1 AND status='pending' AND expires_at > NOW()
       AND (rejection_block_until IS NULL OR rejection_block_until <= NOW())
     RETURNING *`,
    [publicToken],
  );
  return result.rows[0] || null;
}

export async function completeDeviceLoginApproval(publicToken) {
  const result = await q(
    `UPDATE device_login_approval SET status='completed'
     WHERE public_token=$1 AND status IN ('approved','pending')
       AND expires_at > NOW() RETURNING *`,
    [publicToken],
  );
  return result.rows[0] || null;
}

export async function listCustomerAddresses(customerUserId) {
  const r = await q(
    `SELECT
       id,
       customer_user_id,
       label,
       city,
       block,
       building_number,
       apartment,
       latitude,
       longitude,
       is_default,
       is_active,
       created_at,
       updated_at
     FROM customer_address
     WHERE customer_user_id = $1
       AND is_active = TRUE
     ORDER BY is_default DESC, id DESC`,
    [Number(customerUserId)],
  );
  return r.rows;
}

export async function getCustomerAddressById(customerUserId, addressId) {
  const r = await q(
    `SELECT
       id,
       customer_user_id,
       label,
       city,
       block,
       building_number,
       apartment,
       latitude,
       longitude,
       is_default,
       is_active,
       created_at,
       updated_at
     FROM customer_address
     WHERE customer_user_id = $1
       AND id = $2
       AND is_active = TRUE
     LIMIT 1`,
    [Number(customerUserId), Number(addressId)],
  );
  return r.rows[0] || null;
}

export async function getCustomerDefaultAddress(customerUserId) {
  const r = await q(
    `SELECT
       id,
       customer_user_id,
       label,
       city,
       block,
       building_number,
       apartment,
       latitude,
       longitude,
       is_default,
       is_active,
       created_at,
       updated_at
     FROM customer_address
     WHERE customer_user_id = $1
       AND is_active = TRUE
     ORDER BY is_default DESC, id DESC
     LIMIT 1`,
    [Number(customerUserId)],
  );
  return r.rows[0] || null;
}

export async function createCustomerAddress(
  customerUserId,
  dto,
  transactionClient = null,
) {
  const ownsTransaction = transactionClient == null;
  const client = transactionClient || (await pool.connect());
  try {
    if (ownsTransaction) await client.query("BEGIN");

    const countResult = await client.query(
      `SELECT COUNT(*)::int AS count
       FROM customer_address
       WHERE customer_user_id = $1
         AND is_active = TRUE`,
      [Number(customerUserId)],
    );
    const activeCount = Number(countResult.rows[0]?.count || 0);
    const makeDefault = dto.isDefault === true || activeCount === 0;

    if (makeDefault) {
      await client.query(
        `UPDATE customer_address
         SET is_default = FALSE
         WHERE customer_user_id = $1
           AND is_active = TRUE`,
        [Number(customerUserId)],
      );
    }

    const insertResult = await client.query(
      `INSERT INTO customer_address
        (
          customer_user_id,
          label,
          city,
          block,
          building_number,
          apartment,
          latitude,
          longitude,
          is_default,
          is_active
        )
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,TRUE)
       RETURNING
         id,
         customer_user_id,
         label,
         city,
         block,
          building_number,
          apartment,
          latitude,
          longitude,
          is_default,
         is_active,
         created_at,
         updated_at`,
      [
        Number(customerUserId),
        dto.label,
        dto.city,
        dto.block,
        dto.buildingNumber,
        dto.apartment,
        dto.latitude == null ? null : Number(dto.latitude),
        dto.longitude == null ? null : Number(dto.longitude),
        makeDefault,
      ],
    );

    if (ownsTransaction) await client.query("COMMIT");
    return insertResult.rows[0] || null;
  } catch (e) {
    if (ownsTransaction) await client.query("ROLLBACK").catch(() => {});
    throw e;
  } finally {
    if (ownsTransaction) client.release();
  }
}

export async function updateCustomerAddress(customerUserId, addressId, dto) {
  const client = await pool.connect();
  try {
    await client.query("BEGIN");

    const targetResult = await client.query(
      `SELECT id
       FROM customer_address
       WHERE customer_user_id = $1
         AND id = $2
         AND is_active = TRUE
       LIMIT 1`,
      [Number(customerUserId), Number(addressId)],
    );
    if (!targetResult.rows[0]) {
      await client.query("ROLLBACK");
      return null;
    }

    if (dto.isDefault === true) {
      await client.query(
        `UPDATE customer_address
         SET is_default = FALSE
         WHERE customer_user_id = $1
           AND is_active = TRUE`,
        [Number(customerUserId)],
      );
    }

    const fields = [];
    const values = [];
    let idx = 1;

    const map = {
      label: "label",
      city: "city",
      block: "block",
      buildingNumber: "building_number",
      apartment: "apartment",
      latitude: "latitude",
      longitude: "longitude",
      isDefault: "is_default",
    };

    for (const [key, column] of Object.entries(map)) {
      if (dto[key] !== undefined) {
        fields.push(`${column} = $${idx++}`);
        values.push(dto[key]);
      }
    }

    if (fields.length === 0) {
      const currentResult = await client.query(
        `SELECT
           id,
           customer_user_id,
           label,
           city,
           block,
            building_number,
            apartment,
            latitude,
            longitude,
            is_default,
           is_active,
           created_at,
           updated_at
         FROM customer_address
         WHERE customer_user_id = $1
           AND id = $2
           AND is_active = TRUE
         LIMIT 1`,
        [Number(customerUserId), Number(addressId)],
      );
      await client.query("COMMIT");
      return currentResult.rows[0] || null;
    }

    values.push(Number(customerUserId), Number(addressId));
    const updateResult = await client.query(
      `UPDATE customer_address
       SET ${fields.join(", ")}
       WHERE customer_user_id = $${idx++}
         AND id = $${idx}
         AND is_active = TRUE
       RETURNING
         id,
         customer_user_id,
         label,
         city,
         block,
         building_number,
          apartment,
          latitude,
          longitude,
          is_default,
         is_active,
         created_at,
         updated_at`,
      values,
    );

    await client.query("COMMIT");
    return updateResult.rows[0] || null;
  } catch (e) {
    await client.query("ROLLBACK");
    throw e;
  } finally {
    client.release();
  }
}

export async function setCustomerDefaultAddress(customerUserId, addressId) {
  const client = await pool.connect();
  try {
    await client.query("BEGIN");

    const targetResult = await client.query(
      `SELECT id
       FROM customer_address
       WHERE customer_user_id = $1
         AND id = $2
         AND is_active = TRUE
       LIMIT 1`,
      [Number(customerUserId), Number(addressId)],
    );
    if (!targetResult.rows[0]) {
      await client.query("ROLLBACK");
      return null;
    }

    await client.query(
      `UPDATE customer_address
       SET is_default = FALSE
       WHERE customer_user_id = $1
         AND is_active = TRUE`,
      [Number(customerUserId)],
    );

    const updateResult = await client.query(
      `UPDATE customer_address
       SET is_default = TRUE
       WHERE customer_user_id = $1
         AND id = $2
         AND is_active = TRUE
       RETURNING
         id,
         customer_user_id,
         label,
         city,
         block,
         building_number,
         apartment,
         is_default,
         is_active,
         created_at,
         updated_at`,
      [Number(customerUserId), Number(addressId)],
    );

    await client.query("COMMIT");
    return updateResult.rows[0] || null;
  } catch (e) {
    await client.query("ROLLBACK");
    throw e;
  } finally {
    client.release();
  }
}

export async function deactivateCustomerAddress(customerUserId, addressId) {
  const client = await pool.connect();
  try {
    await client.query("BEGIN");

    const targetResult = await client.query(
      `SELECT id, is_default
       FROM customer_address
       WHERE customer_user_id = $1
         AND id = $2
         AND is_active = TRUE
       LIMIT 1`,
      [Number(customerUserId), Number(addressId)],
    );
    const target = targetResult.rows[0];
    if (!target) {
      await client.query("ROLLBACK");
      return false;
    }

    await client.query(
      `UPDATE customer_address
       SET is_active = FALSE,
           is_default = FALSE
       WHERE customer_user_id = $1
         AND id = $2`,
      [Number(customerUserId), Number(addressId)],
    );

    if (target.is_default) {
      const nextDefaultResult = await client.query(
        `SELECT id
         FROM customer_address
         WHERE customer_user_id = $1
           AND is_active = TRUE
         ORDER BY id DESC
         LIMIT 1`,
        [Number(customerUserId)],
      );
      const nextId = nextDefaultResult.rows[0]?.id;
      if (nextId) {
        await client.query(
          `UPDATE customer_address
           SET is_default = TRUE
           WHERE id = $1`,
          [Number(nextId)],
        );
      }
    }

    await client.query("COMMIT");
    return true;
  } catch (e) {
    await client.query("ROLLBACK");
    throw e;
  } finally {
    client.release();
  }
}
