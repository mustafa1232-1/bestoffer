import {
  createUserSession,
  createUser,
  createCustomerAddress,
  deactivateCustomerAddress,
  findRefreshSessionForUpdate,
  findRecoverableSessionByDeviceSessionForUpdate,
  findUserByIdWithAuthFields,
  findUserByPhone,
  getCustomerDefaultAddress,
  getCustomerAddressById,
  listCustomerAddresses,
  listUserActiveSessions,
  pruneUserSessions,
  registerFailedLoginAttempt,
  resetLoginProtection,
  revokeAllUserSessionsDetailed,
  revokeUserSession,
  recoverUserSessionTx,
  rotateUserSessionTokensTx,
  setCustomerDefaultAddress,
  touchRefreshSessionTx,
  upsertUserResidenceInfo,
  withAuthTransaction,
  isUsernameTaken,
  updateCustomerAddress,
  updateUserAccount,
  markUserPhoneVerified,
  restorePendingAccountDeletion,
  createPinResetRequest,
  findOtherActiveDeviceSession,
  findDeviceRejectionBlock,
  createDeviceLoginApproval,
  getDeviceLoginApproval,
  listPendingDeviceLoginApprovals,
  decideDeviceLoginApproval,
  enableDeviceOtpFallback,
  completeDeviceLoginApproval,
} from "./auth.repo.js";
import { hashPin, verifyPinDetailed } from "../../shared/utils/hash.js";
import { signAccessToken } from "../../shared/utils/jwt.js";
import { env } from "../../config/env.js";
import crypto from "crypto";
import { normalizeIraqiMobilePhone } from "../../shared/utils/phone.js";
import { isReviewDemoAccount } from "../../shared/utils/review-accounts.js";
import { AppError } from "../../shared/utils/errors.js";
import { isDatabaseUniqueViolation } from "../../shared/utils/errors.js";
import { assertPointInsideServiceArea } from "../../shared/utils/service-area.js";
import {
  deactivatePushTokensForSession,
  deactivatePushTokensForUser,
  createNotification,
} from "../notifications/notifications.repo.js";
import {
  isRoleAllowedForSurface,
  resolveRoleAppSurface,
} from "../../shared/utils/app-surface.js";
import {
  invalidateSessionAccessCacheForSession,
  invalidateSessionAccessCacheForUser,
  markSessionRevoked,
} from "../../shared/middleware/access-auth.js";
import { extractResidenceCardText } from "./residence-card/ocr.provider.js";
import { parseResidenceCardText } from "./residence-card/parser.service.js";
import { validateResidenceCardExtraction } from "./residence-card/validation.service.js";
import { claimInfluencerCode } from "../coupons/coupons.service.js";
import * as otpSecurity from "./otp.service.js";

const APP_USER_USERNAME_MAX_LENGTH = 24;
const USERNAME_SUFFIX_LENGTH = 4;
const APP_USER_USERNAME_MIN_LENGTH = 4;
const APP_USER_USERNAME_FORMAT_RE = /^[a-z0-9](?:[a-z0-9._]{2,22})[a-z0-9]$/;
// Mobile Safari and iOS PWAs can suspend the app between receiving a rotated
// refresh token and durably committing it. Keep the immediately previous token
// usable for one hour; device binding still prevents it from being replayed on
// another device.
const REFRESH_PREVIOUS_TOKEN_GRACE_MS = 60 * 60 * 1000;

export function isRegistrationOtpRequired() {
  return env.otpRegistrationRequired === true;
}

function normalizeDigits(value) {
  return String(value || "")
    .replace(/[\u0660-\u0669]/g, (d) => String(d.charCodeAt(0) - 0x0660))
    .replace(/[\u06F0-\u06F9]/g, (d) => String(d.charCodeAt(0) - 0x06f0));
}

function normalizePhone(value) {
  const digits = normalizeDigits(value).replace(/[^\d]/g, "");
  return normalizeIraqiMobilePhone(value) || digits;
}

function normalizePin(value) {
  return normalizeDigits(value).replace(/[^\d]/g, "");
}

function normalizeUsernameBase(fullName, phone) {
  const fullNamePart = String(fullName || "")
    .trim()
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, "_")
    .replace(/^_+|_+$/g, "");
  const phoneDigits = normalizePhone(phone || "");
  const phoneTail = phoneDigits.length >= 4 ? phoneDigits.slice(-4) : "";
  const fallback = "user";
  const base = fullNamePart || fallback;
  const withPhone = phoneTail ? `${base}_${phoneTail}` : base;
  return withPhone.slice(0, APP_USER_USERNAME_MAX_LENGTH);
}

function randomUsernameSuffix() {
  return crypto.randomBytes(2).toString("hex");
}

function normalizeUsernameForConstraint(value) {
  let out = String(value || "")
    .trim()
    .toLowerCase()
    .replace(/[^a-z0-9._]+/g, "_")
    .replace(/\.{2,}/g, ".")
    .replace(/_{2,}/g, "_");

  if (out.length > APP_USER_USERNAME_MAX_LENGTH) {
    out = out.slice(0, APP_USER_USERNAME_MAX_LENGTH);
  }

  out = out.replace(/^[._]+/, "").replace(/[._]+$/, "");

  if (!out) out = "user";
  if (!/^[a-z0-9]/.test(out)) out = `u${out}`;
  if (!/[a-z0-9]$/.test(out)) out = `${out}0`;

  if (out.length < APP_USER_USERNAME_MIN_LENGTH) {
    out = `${out}${"0".repeat(APP_USER_USERNAME_MIN_LENGTH)}`.slice(
      0,
      APP_USER_USERNAME_MIN_LENGTH,
    );
  }

  if (out.length > APP_USER_USERNAME_MAX_LENGTH) {
    out = out.slice(0, APP_USER_USERNAME_MAX_LENGTH);
    out = out.replace(/[._]+$/, "");
    if (out.length < APP_USER_USERNAME_MIN_LENGTH) {
      out = `${out}${"0".repeat(APP_USER_USERNAME_MIN_LENGTH)}`.slice(
        0,
        APP_USER_USERNAME_MIN_LENGTH,
      );
    }
  }

  if (
    !APP_USER_USERNAME_FORMAT_RE.test(out) ||
    out.includes("..") ||
    out.includes("__")
  ) {
    out = out
      .replace(/\.{2,}/g, ".")
      .replace(/_{2,}/g, "_")
      .replace(/^[^a-z0-9]+/, "u")
      .replace(/[^a-z0-9]+$/, "0");
    if (out.length < APP_USER_USERNAME_MIN_LENGTH) {
      out = `${out}0000`.slice(0, APP_USER_USERNAME_MIN_LENGTH);
    }
    if (out.length > APP_USER_USERNAME_MAX_LENGTH) {
      out = out.slice(0, APP_USER_USERNAME_MAX_LENGTH).replace(/[._]+$/, "0");
    }
  }

  return out;
}

function buildUsernameCandidate(fullName, phone) {
  const maxBaseLength = Math.max(
    1,
    APP_USER_USERNAME_MAX_LENGTH - USERNAME_SUFFIX_LENGTH - 1,
  );
  const base = normalizeUsernameForConstraint(
    normalizeUsernameBase(fullName, phone).slice(0, maxBaseLength),
  ).replace(/[._]+$/, "");
  const suffix = randomUsernameSuffix();
  return normalizeUsernameForConstraint(
    `${base || "user"}_${suffix}`.slice(0, APP_USER_USERNAME_MAX_LENGTH),
  );
}

function isDuplicateUsernameError(error) {
  if (!error) return false;
  const code = String(error.code || "");
  if (code !== "23505") return false;
  const constraint = String(error.constraint || "").toLowerCase();
  return constraint.includes("username");
}

function normalizeConsentAccepted(value) {
  if (value === true) return true;
  if (typeof value !== "string") return false;
  const normalized = value.trim().toLowerCase();
  return normalized === "true" || normalized === "1" || normalized === "yes";
}

function normalizeEnvPhone(value) {
  return String(value || "").replace(/[^\d]/g, "");
}

function resolveSuperAdmin(user) {
  if (!user) return false;
  if (user.is_super_admin === true) return true;

  const envUserId = Number(env.superAdminUserId || 0);
  if (
    Number.isFinite(envUserId) &&
    envUserId > 0 &&
    Number(user.id) === envUserId
  ) {
    return true;
  }

  return false;
}

function resolveServicesOperator(user) {
  if (!user) return false;
  const configuredPhone = normalizeEnvPhone(env.servicesOperatorPhone);
  const userPhone = normalizeEnvPhone(user.phone);
  return configuredPhone.length > 0 && userPhone === configuredPhone;
}

function isRequestedSurfaceAllowedForUser(user, requestedSurface) {
  if (!requestedSurface) return true;
  if (requestedSurface === "user") {
    // Staff accounts temporarily use the user app shell until the dedicated
    // employee app is released. They still land on the permission-gated
    // staff dashboard, never on the customer workspace.
    return (
      resolveSuperAdmin(user) ||
      user?.role === "staff" ||
      resolveRoleAppSurface(user?.role) === "user"
    );
  }
  return isRoleAllowedForSurface(user?.role, requestedSurface);
}

function mapUser(u) {
  return {
    id: u.id,
    fullName: u.full_name,
    phone: u.phone,
    preferredLocale: u.preferred_locale || "ar",
    role: u.role,
    isSuperAdmin: resolveSuperAdmin(u),
    isServicesOperator: resolveServicesOperator(u),
    block: u.block,
    buildingNumber: u.building_number,
    apartment: u.apartment,
    imageUrl: u.image_url,
    mustChangePin: u.must_change_pin === true,
    phoneVerified:
      u.phone_verified_at != null &&
      Number(u.phone_verification_version || 0) >=
        Number(env.otpUserVerificationVersion || 1),
    phoneVerifiedAt: u.phone_verified_at || null,
    phoneVerificationVersion: Number(u.phone_verification_version || 0),
    // This field is consumed by clients as an actionable gate, not merely as
    // an indicator that the feature is enabled. A verified customer must not
    // be sent back to OTP after every login/session refresh.
    phoneVerificationRequired:
      env.otpUserVerificationRequired === true &&
      u.role === "user" &&
      !isReviewDemoAccount(u) &&
      !(
        u.phone_verified_at != null &&
        Number(u.phone_verification_version || 0) >=
          Number(env.otpUserVerificationVersion || 1)
      ),
  };
}

export async function markPhoneVerified(userId, { deviceFingerprint = null } = {}) {
  return markUserPhoneVerified({
    userId,
    version: env.otpUserVerificationVersion,
    deviceFingerprint,
  });
}

export async function getPhoneVerificationStatus(userId) {
  const user = await findUserByIdWithAuthFields(userId);
  if (!user) throw new AppError("USER_NOT_FOUND", { status: 404 });
  const required =
    env.otpUserVerificationRequired === true &&
    user.role === "user" &&
    !isReviewDemoAccount(user);
  const verified =
    user.phone_verified_at != null &&
    Number(user.phone_verification_version || 0) >=
      Number(env.otpUserVerificationVersion || 1);
  return {
    required,
    verified,
    needsVerification: required && !verified,
    phone: user.phone,
    version: Number(env.otpUserVerificationVersion || 1),
    verifiedAt: user.phone_verified_at || null,
  };
}

function sleep(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

async function applyCredentialFailureDelay() {
  const jitter = 120 + Math.floor(Math.random() * 180);
  await sleep(jitter);
}

function isLockedNow(user) {
  if (!user?.locked_until) return false;
  return new Date(user.locked_until).getTime() > Date.now();
}

function lockRetrySeconds(user) {
  if (!user?.locked_until) return 0;
  const ms = new Date(user.locked_until).getTime() - Date.now();
  return ms > 0 ? Math.ceil(ms / 1000) : 0;
}

function buildSessionTimestamps() {
  const now = new Date();
  const expiresAt = new Date(
    now.getTime() +
      Math.max(1, Number(env.authSessionTtlDays || 30)) * 24 * 60 * 60 * 1000,
  );
  return {
    createdAt: now,
    expiresAt,
  };
}

function createRefreshToken() {
  return crypto.randomBytes(32).toString("base64url");
}

function createTokenJti() {
  return crypto.randomBytes(18).toString("base64url");
}

function createDeviceSessionId() {
  return crypto.randomBytes(24).toString("base64url");
}

function createDeviceRecoverySecret() {
  return crypto.randomBytes(32).toString("base64url");
}

function hashRecoverySecret(secret) {
  const value = String(secret || "").trim();
  if (!value) return null;
  return crypto.createHash("sha256").update(value).digest("hex");
}

function hashRefreshToken(token) {
  const value = String(token || "").trim();
  if (!value) return null;
  return crypto.createHash("sha256").update(value).digest("hex");
}

function recoverySecretMatches(candidate, storedHash) {
  const candidateHash = hashRecoverySecret(candidate);
  const stored = String(storedHash || "").trim();
  if (!candidateHash || !stored) return false;
  const left = Buffer.from(candidateHash, "utf8");
  const right = Buffer.from(stored, "utf8");
  return left.length === right.length && crypto.timingSafeEqual(left, right);
}

async function markRevokedSessionsInCache(sessionIds = []) {
  const ids = Array.isArray(sessionIds)
    ? sessionIds
        .map((id) => Number(id))
        .filter((id) => Number.isInteger(id) && id > 0)
    : [];
  if (ids.length === 0) return;
  await Promise.all(ids.map((sessionId) => markSessionRevoked(sessionId)));
}

async function issueSessionToken(user, deviceContext = {}) {
  const tokenJti = createTokenJti();
  const refreshToken = createRefreshToken();
  const deviceSessionId = createDeviceSessionId();
  const deviceRecoverySecret = createDeviceRecoverySecret();
  const { expiresAt } = buildSessionTimestamps();
  const appSurface = resolveRoleAppSurface(user.role);

  const session = await createUserSession({
    userId: user.id,
    refreshToken,
    tokenJti,
    deviceFingerprint: deviceContext.deviceFingerprint || null,
    userAgent: deviceContext.userAgent || null,
    ipAddress: deviceContext.ipAddress || null,
    expiresAt,
    accessExpiresAt: null,
    deviceSessionId,
    recoverySecretHash: hashRecoverySecret(deviceRecoverySecret),
    appSurface,
  });

  const token = signAccessToken(
    {
      id: user.id,
      role: user.role || "user",
      isSuperAdmin: resolveSuperAdmin(user),
      appSurface,
      permissionVersion: user.permission_version,
    },
    {
      sessionId: session?.id || null,
      tokenJti,
      deviceFingerprint: deviceContext.deviceFingerprint || null,
    },
  );

  const pruned = await pruneUserSessions(user.id, {
    maxActive: env.authMaxActiveSessionsPerUser,
  });
  if (
    Array.isArray(pruned?.revokedSessionIds) &&
    pruned.revokedSessionIds.length > 0
  ) {
    await Promise.all(
      pruned.revokedSessionIds.map((revokedSessionId) =>
        markSessionRevoked(revokedSessionId),
      ),
    );
  }

  return {
    token,
    refreshToken,
    sessionId: session?.id || null,
    deviceSessionId,
    deviceRecoverySecret,
  };
}

export async function register(dto, deviceContext = {}) {
  const phone = normalizePhone(dto.phone);
  const pin = normalizePin(dto.pin);
  const fullName = String(dto.fullName || "").trim();
  const requestedSurface = deviceContext.appFlavor || null;
  if (requestedSurface && !isRoleAllowedForSurface("user", requestedSurface)) {
    const err = new AppError("FORBIDDEN_APP_SURFACE", { status: 403 });
    err.details = { appSurface: requestedSurface };
    throw err;
  }
  const analyticsConsentAccepted = normalizeConsentAccepted(
    dto.analyticsConsentAccepted,
  );
  const analyticsConsentVersion =
    typeof dto.analyticsConsentVersion === "string" &&
    dto.analyticsConsentVersion.trim().length > 0
      ? dto.analyticsConsentVersion.trim().slice(0, 32)
      : "analytics_v1";
  const referralCode = String(dto.referralCode || "")
    .trim()
    .toUpperCase();

  const exists = await findUserByPhone(phone);
  if (exists) {
    const err = new Error("PHONE_EXISTS");
    err.status = 409;
    throw err;
  }

  if (!analyticsConsentAccepted) {
    const err = new Error("ANALYTICS_CONSENT_REQUIRED");
    err.status = 400;
    throw err;
  }

  // Account creation is location-independent. Location-dependent actions such
  // as checkout and taxi validate GPS when they are actually used. Older
  // clients may still send coordinates, so validate those when present.
  if (dto.latitude != null || dto.longitude != null) {
    assertPointInsideServiceArea({
      latitude: dto.latitude,
      longitude: dto.longitude,
    });
  }

  const pinHash = await hashPin(pin);
  let registration;
  try {
    registration = await runWithGeneratedAppUserUsername({
      fullName,
      phone,
      execute: (username) =>
        withAuthTransaction(async (client) => {
          const created = await createUser({
            fullName,
            username,
            phone,
            pinHash,
            block: dto.block.trim(),
            buildingNumber: dto.buildingNumber.trim(),
            apartment: dto.apartment.trim(),
            imageUrl: dto.imageUrl || null,
            workTitle: String(dto.workTitle || "").trim() || null,
            workCompany: String(dto.workCompany || "").trim() || null,
            analyticsConsentGranted: true,
            analyticsConsentVersion,
            analyticsConsentGrantedAt: new Date(),
            transactionClient: client,
          });

          await createCustomerAddress(
            created.id,
            {
              label: "home",
              city: "Basmaya",
              block: dto.block.trim(),
              buildingNumber: dto.buildingNumber.trim(),
              apartment: dto.apartment.trim(),
              latitude: dto.latitude == null ? null : Number(dto.latitude),
              longitude: dto.longitude == null ? null : Number(dto.longitude),
              isDefault: true,
            },
            client,
          );

          const referral = referralCode
            ? await claimInfluencerCode({
                code: referralCode,
                userId: created.id,
                deviceContext,
                authSessionId: null,
                transactionClient: client,
              })
            : null;

          return { created, referral };
        }),
    });
  } catch (error) {
    if (isDatabaseUniqueViolation(error, "app_user_phone_key")) {
      throw new AppError("PHONE_EXISTS", { status: 409 });
    }
    throw error;
  }

  const { created, referral } = registration;

  const session = await issueSessionToken(created, deviceContext);

  return {
    token: session.token,
    refreshToken: session.refreshToken,
    sessionId: session.sessionId,
    deviceSessionId: session.deviceSessionId,
    deviceRecoverySecret: session.deviceRecoverySecret,
    user: mapUser(created),
    referral: referral?.referral || null,
  };
}

export async function extractResidenceCard({
  imageBuffer,
  mimeType = null,
  fileName = "",
}) {
  const rawText = await extractResidenceCardText({
    imageBuffer,
    mimeType,
    fileName,
  });
  const parsed = parseResidenceCardText(rawText);
  const validated = validateResidenceCardExtraction(parsed);
  return {
    ...validated,
    rawText,
  };
}

export async function registerWithResidenceCard(
  dto,
  { cardImageUrl = null } = {},
  deviceContext = {}
) {
  const out = await register(dto, deviceContext);
  const extracted =
    dto.extractedPayload && typeof dto.extractedPayload === "object"
      ? dto.extractedPayload
      : {};
  const extractedData =
    extracted.extractedData && typeof extracted.extractedData === "object"
      ? extracted.extractedData
      : {};

  await upsertUserResidenceInfo({
    userId: out.user.id,
    documentType: dto.documentType || extracted.documentType || "residence_card",
    fullName: dto.full_name || dto.fullName || extractedData.full_name || null,
    town: dto.town || extractedData.town || null,
    buildingNumber:
      dto.building_number || dto.buildingNumber || extractedData.building_number || null,
    issueDate: dto.issue_date || dto.issueDate || extractedData.issue_date || null,
    contractNumber:
      dto.contract_number || dto.contractNumber || extractedData.contract_number || null,
    floorNumber:
      dto.floor_number || dto.floorNumber || extractedData.floor_number || null,
    apartmentNumber:
      dto.apartment_number || dto.apartmentNumber || extractedData.apartment_number || null,
    visibleIdNumber:
      dto.visible_id_number ||
      dto.visibleIdNumber ||
      extractedData.visible_id_number ||
      null,
    imageUrl: cardImageUrl || dto.cardImageUrl || null,
    extractionConfidence: Number(dto.extractionConfidence || extracted.confidence || 0),
    extractedPayload: extracted,
  });

  return out;
}

export async function login({ phone, pin }, deviceContext = {}) {
  const normalizedPhone = normalizePhone(phone);
  const normalizedPin = normalizePin(pin);

  const user = await findUserByPhone(normalizedPhone);
  if (!user) {
    await applyCredentialFailureDelay();
    const err = new Error("INVALID_CREDENTIALS");
    err.status = 401;
    throw err;
  }

  const pendingDeletion =
    user.is_account_disabled === true &&
    user.account_deletion_scheduled_at &&
    new Date(user.account_deletion_scheduled_at).getTime() > Date.now();
  if (user.is_account_disabled === true && !pendingDeletion) {
    const err = new Error("ACCOUNT_DISABLED");
    err.status = 403;
    const note = String(user.account_disabled_note || "").trim();
    err.details = {
      note: note || null,
    };
    throw err;
  }

  const reviewDemoAccount = isReviewDemoAccount(user);

  if (isLockedNow(user) && !reviewDemoAccount) {
    const err = new Error("ACCOUNT_LOCKED");
    err.status = 423;
    err.details = { retryAfterSeconds: lockRetrySeconds(user) };
    throw err;
  }

  const pinVerification = await verifyPinDetailed(normalizedPin, user.pin_hash);
  if (!pinVerification.ok) {
    if (!reviewDemoAccount) {
      await registerFailedLoginAttempt(user.id, {
        maxAttempts: env.authMaxFailedAttempts,
        lockMinutes: env.authLockMinutes,
      });
    }
    await applyCredentialFailureDelay();
    const err = new Error("INVALID_CREDENTIALS");
    err.status = 401;
    throw err;
  }

  if (pendingDeletion) {
    const pending = new AppError("ACCOUNT_PENDING_DELETION", { status: 403 });
    pending.details = { recoverableUntil: user.account_deletion_scheduled_at };
    throw pending;
  }

  if (pinVerification.needsUpgrade) {
    const upgradedPinHash = await hashPin(normalizedPin);
    await updateUserAccount({
      id: user.id,
      pinHash: upgradedPinHash,
    }).catch(() => null);
  }

  if (user.role === "delivery" && user.delivery_account_approved !== true) {
    const err = new Error("DELIVERY_ACCOUNT_PENDING_APPROVAL");
    err.status = 403;
    throw err;
  }

  if (user.role === "taxi_captain" && user.taxi_account_approved !== true) {
    const err = new Error("TAXI_CAPTAIN_ACCOUNT_PENDING_APPROVAL");
    err.status = 403;
    throw err;
  }

  const requestedSurface = deviceContext.appFlavor || null;
  if (
    requestedSurface &&
    !isRequestedSurfaceAllowedForUser(user, requestedSurface)
  ) {
    const err = new AppError("FORBIDDEN_APP_SURFACE", { status: 403 });
    err.details = { appSurface: requestedSurface };
    throw err;
  }

  if (
    env.otpNewDeviceApprovalRequired === true &&
    user.role === "user" &&
    !reviewDemoAccount &&
    deviceContext.deviceFingerprint
  ) {
    const rejection = await findDeviceRejectionBlock(
      user.id,
      deviceContext.deviceFingerprint,
    );
    if (rejection) {
      const error = new AppError("DEVICE_LOGIN_REJECTED_BLOCKED", { status: 423 });
      error.details = { blockedUntil: rejection.rejection_block_until };
      throw error;
    }
    const trustedSession = await findOtherActiveDeviceSession(
      user.id,
      deviceContext.deviceFingerprint,
    );
    const verifiedDevice = String(
      user.phone_verification_device_fingerprint || "",
    ).trim();
    const knownDeviceMismatch =
      !trustedSession &&
      verifiedDevice.length > 0 &&
      verifiedDevice !== String(deviceContext.deviceFingerprint);
    if (trustedSession || knownDeviceMismatch) {
      const publicToken = crypto.randomBytes(36).toString("base64url");
      const approval = await createDeviceLoginApproval({
        publicToken,
        userId: user.id,
        phone: user.phone,
        deviceFingerprint: deviceContext.deviceFingerprint,
        deviceLabel:
          [deviceContext.model, deviceContext.platform]
            .filter(Boolean)
            .join(" - ") || deviceContext.userAgent || "جهاز جديد",
        ipAddress: deviceContext.ipAddress || null,
        otpFallbackAllowed: knownDeviceMismatch,
      });
      if (trustedSession) {
        await createNotification({
          userId: user.id,
          type: "device_login_approval",
          title: "محاولة تسجيل دخول من جهاز جديد",
          body: "هل تحاول تسجيل الدخول إلى حسابك من جهاز جديد؟",
          payload: {
            target: "device_login_approval",
            approvalToken: publicToken,
          },
        }).catch(() => null);
      }
      return {
        deviceApprovalRequired: true,
        approvalToken: publicToken,
        expiresAt: approval.expires_at,
        otpFallbackAvailable: knownDeviceMismatch,
      };
    }
  }

  await resetLoginProtection(user.id);
  const session = await issueSessionToken(user, deviceContext);

  return {
    token: session.token,
    refreshToken: session.refreshToken,
    sessionId: session.sessionId,
    deviceSessionId: session.deviceSessionId,
    deviceRecoverySecret: session.deviceRecoverySecret,
    user: mapUser(user),
  };
}

export async function getPendingDeviceApprovals(userId) {
  return { approvals: await listPendingDeviceLoginApprovals(userId) };
}

export async function decidePendingDeviceApproval({
  userId, sessionId, approvalToken, approve,
}) {
  const row = await decideDeviceLoginApproval({
    publicToken: approvalToken,
    userId,
    approve,
    sessionId,
    blockMinutes: env.otpDeviceRejectionBlockMinutes,
  });
  if (!row) throw new AppError("DEVICE_APPROVAL_NOT_FOUND", { status: 404 });
  return { status: row.status, blockedUntil: row.rejection_block_until || null };
}

export async function deviceApprovalStatus(approvalToken) {
  const row = await getDeviceLoginApproval(approvalToken);
  if (!row) throw new AppError("DEVICE_APPROVAL_NOT_FOUND", { status: 404 });
  if (row.status === "pending" && new Date(row.expires_at).getTime() <= Date.now()) {
    return { status: "expired" };
  }
  return {
    status: row.status,
    expiresAt: row.expires_at,
    otpFallbackAllowed: row.otp_fallback_allowed === true,
    blockedUntil: row.rejection_block_until || null,
  };
}

export async function requestDeviceOtpFallback(approvalToken) {
  const current = await getDeviceLoginApproval(approvalToken);
  if (!current) throw new AppError("DEVICE_APPROVAL_NOT_FOUND", { status: 404 });
  if (current.status === "rejected" && current.rejection_block_until &&
      new Date(current.rejection_block_until).getTime() > Date.now()) {
    const error = new AppError("DEVICE_LOGIN_REJECTED_BLOCKED", { status: 423 });
    error.details = { blockedUntil: current.rejection_block_until };
    throw error;
  }
  const row = await enableDeviceOtpFallback(approvalToken);
  if (!row) throw new AppError("DEVICE_OTP_FALLBACK_NOT_AVAILABLE", { status: 409 });
  return { allowed: true, phone: row.phone };
}

export async function completeApprovedDeviceLogin({
  approvalToken, otpProof = null, deviceContext = {},
}) {
  const row = await getDeviceLoginApproval(approvalToken);
  if (!row) throw new AppError("DEVICE_APPROVAL_NOT_FOUND", { status: 404 });
  if (String(row.new_device_fingerprint) !== String(deviceContext.deviceFingerprint)) {
    throw new AppError("DEVICE_APPROVAL_FINGERPRINT_MISMATCH", { status: 403 });
  }
  let proofPayload = null;
  const approved = row.status === "approved";
  if (!approved) {
    if (row.status === "rejected" && row.rejection_block_until &&
        new Date(row.rejection_block_until).getTime() > Date.now()) {
      throw new AppError("DEVICE_LOGIN_REJECTED_BLOCKED", { status: 423 });
    }
    if (row.status !== "pending" || row.otp_fallback_allowed !== true) {
      throw new AppError("DEVICE_APPROVAL_PENDING", { status: 409 });
    }
    proofPayload = await otpSecurity.assertOtpProof({
      proof: otpProof,
      phone: row.phone,
      purpose: "new_device",
      userId: row.user_id,
      deviceFingerprint: deviceContext.deviceFingerprint,
    });
  }
  const completed = await completeDeviceLoginApproval(approvalToken);
  if (!completed) throw new AppError("DEVICE_APPROVAL_ALREADY_USED", { status: 409 });
  if (proofPayload) await otpSecurity.consumeOtpProof(proofPayload, "new_device");
  const user = await findUserByIdWithAuthFields(row.user_id);
  if (!user || user.role !== "user" || user.is_account_disabled === true) {
    throw new AppError("ACCOUNT_DISABLED", { status: 403 });
  }
  await resetLoginProtection(user.id);
  const session = await issueSessionToken(user, deviceContext);
  return {
    token: session.token,
    refreshToken: session.refreshToken,
    sessionId: session.sessionId,
    deviceSessionId: session.deviceSessionId,
    deviceRecoverySecret: session.deviceRecoverySecret,
    user: mapUser(user),
  };
}

export async function restoreAccountWithVerifiedOtp(
  phone,
  proof,
  { deviceFingerprint = null } = {},
) {
  const normalizedPhone = normalizePhone(phone);
  const user = await findUserByPhone(normalizedPhone);
  if (
    !user ||
    !user.account_deletion_scheduled_at ||
    new Date(user.account_deletion_scheduled_at).getTime() <= Date.now()
  ) {
    throw new AppError("ACCOUNT_RESTORE_NOT_AVAILABLE", { status: 404 });
  }
  const payload = await otpSecurity.assertOtpProof({
    proof,
    phone: normalizedPhone,
    purpose: "restore_account",
    deviceFingerprint,
  });
  const restored = await restorePendingAccountDeletion(user.id);
  if (!restored) {
    throw new AppError("ACCOUNT_RESTORE_NOT_AVAILABLE", { status: 409 });
  }
  await otpSecurity.consumeOtpProof(payload, "restore_account");
  return { restored: true };
}

export async function requestPinReset(phone) {
  const normalizedPhone = normalizePhone(phone);
  const user = await findUserByPhone(normalizedPhone);
  // Keep this response indistinguishable for unknown numbers.
  if (!user || user.is_account_disabled === true) {
    return { accepted: true };
  }
  await createPinResetRequest(user.id);
  return { accepted: true };
}

export async function completeTemporaryPinChange(
  userId,
  currentPin,
  nextPin,
  currentSessionId = null,
) {
  const user = await findUserByIdWithAuthFields(userId);
  if (!user || user.must_change_pin !== true) {
    const err = new Error("PIN_CHANGE_NOT_REQUIRED");
    err.status = 400;
    throw err;
  }
  const current = normalizePin(currentPin);
  const next = normalizePin(nextPin);
  const verification = await verifyPinDetailed(current, user.pin_hash);
  if (!verification.ok) {
    const err = new Error("INVALID_TEMPORARY_PIN");
    err.status = 401;
    throw err;
  }
  if (!/^\d{4,8}$/.test(next) || next === "1234" || next === current) {
    const err = new Error("INVALID_NEW_PIN");
    err.status = 400;
    throw err;
  }
  const updated = await updateUserAccount({
    id: user.id,
    pinHash: await hashPin(next),
    mustChangePin: false,
  });
  const revoked = await revokeAllUserSessionsDetailed({
    userId: user.id,
    exceptSessionId: currentSessionId,
    reason: "pin_reset_completed",
  });
  await markRevokedSessionsInCache(revoked.revokedSessionIds);
  await deactivatePushTokensForUser(user.id);
  invalidateSessionAccessCacheForUser({
    userId: user.id,
    exceptSessionId: currentSessionId,
  });
  return { user: mapUser(updated || user) };
}

export async function resetPinWithVerifiedOtp(phone, nextPin) {
  const normalizedPhone = normalizePhone(phone);
  const normalizedNextPin = normalizePin(nextPin);
  if (!/^\d{4,8}$/.test(normalizedNextPin) || normalizedNextPin === "1234") {
    throw new AppError("INVALID_NEW_PIN", { status: 400 });
  }
  const user = await findUserByPhone(normalizedPhone);
  if (!user || user.is_account_disabled === true) {
    throw new AppError("ACCOUNT_NOT_FOUND", { status: 404 });
  }
  await updateUserAccount({
    id: user.id,
    pinHash: await hashPin(normalizedNextPin),
    mustChangePin: false,
  });
  await markPhoneVerified(user.id);
  await resetLoginProtection(user.id);
  const revoked = await revokeAllUserSessionsDetailed({
    userId: user.id,
    reason: "pin_reset_by_verified_otp",
  });
  await markRevokedSessionsInCache(revoked.revokedSessionIds);
  await deactivatePushTokensForUser(user.id);
  invalidateSessionAccessCacheForUser({ userId: user.id });
  return { changed: true };
}

export async function refreshSession(refreshToken, deviceContext = {}) {
  const normalizedRefreshToken = String(refreshToken || "").trim();
  if (
    normalizedRefreshToken.length < 24 ||
    normalizedRefreshToken.length > 256
  ) {
    const err = new Error("SESSION_RECOVERY_REQUIRED");
    err.status = 401;
    throw err;
  }

  const refreshTokenHash = hashRefreshToken(normalizedRefreshToken);
  const outcome = await withAuthTransaction(async (client) => {
    const row = await findRefreshSessionForUpdate(client, {
      refreshToken: normalizedRefreshToken,
      refreshTokenHash,
    });
    if (!row) {
      const err = new Error("SESSION_RECOVERY_REQUIRED");
      err.status = 401;
      throw err;
    }

    const requestedSurface = deviceContext.appFlavor || null;
    if (
      requestedSurface &&
      !isRequestedSurfaceAllowedForUser(row, requestedSurface)
    ) {
      const err = new AppError("FORBIDDEN_APP_SURFACE", { status: 403 });
      err.details = { appSurface: requestedSurface };
      throw err;
    }

    const expectedDevice = String(row.device_fingerprint || "").trim();
    const currentDevice = String(deviceContext.deviceFingerprint || "").trim();
    if (env.authDeviceBindingRequired) {
      if (
        !expectedDevice ||
        !currentDevice ||
        expectedDevice !== currentDevice
      ) {
        const err = new Error("SESSION_RECOVERY_REQUIRED");
        err.status = 401;
        throw err;
      }
    } else if (
      expectedDevice &&
      currentDevice &&
      expectedDevice !== currentDevice
    ) {
      const err = new Error("SESSION_RECOVERY_REQUIRED");
      err.status = 401;
      throw err;
    }

    const matchedCurrent = row.refresh_token === normalizedRefreshToken;
    if (!matchedCurrent) {
      const touched = await touchRefreshSessionTx(client, row.session_id, {
        ipAddress: deviceContext.ipAddress || null,
        userAgent: deviceContext.userAgent || null,
      });
      return {
        row,
        session: touched || row,
        refreshToken: row.refresh_token,
        tokenJti: row.token_jti,
        deviceSessionId: row.device_session_id,
        recoverySecret: null,
        deviceFingerprint: expectedDevice || currentDevice || null,
      };
    }

    const nextRefreshToken = createRefreshToken();
    const nextTokenJti = createTokenJti();
    const needsRecoverySeed =
      !row.device_session_id || !row.recovery_secret_hash;
    const nextDeviceSessionId =
      row.device_session_id || createDeviceSessionId();
    const nextRecoverySecret = needsRecoverySeed
      ? createDeviceRecoverySecret()
      : null;
    const { expiresAt } = buildSessionTimestamps();
    const session = await rotateUserSessionTokensTx(client, {
      sessionId: row.session_id,
      userId: row.id,
      oldRefreshToken: normalizedRefreshToken,
      oldRefreshGeneration: row.refresh_generation,
      previousRefreshTokenHash: refreshTokenHash,
      previousRefreshValidUntil: new Date(
        Date.now() + REFRESH_PREVIOUS_TOKEN_GRACE_MS,
      ),
      refreshToken: nextRefreshToken,
      tokenJti: nextTokenJti,
      ipAddress: deviceContext.ipAddress || null,
      userAgent: deviceContext.userAgent || null,
      deviceFingerprint: currentDevice || expectedDevice || null,
      expiresAt,
      deviceSessionId: needsRecoverySeed ? nextDeviceSessionId : null,
      recoverySecretHash: nextRecoverySecret
        ? hashRecoverySecret(nextRecoverySecret)
        : null,
      appSurface: resolveRoleAppSurface(row.role),
    });
    if (!session) {
      const err = new Error("SESSION_RECOVERY_REQUIRED");
      err.status = 401;
      throw err;
    }
    return {
      row,
      session,
      refreshToken: nextRefreshToken,
      tokenJti: nextTokenJti,
      deviceSessionId: session.device_session_id || nextDeviceSessionId,
      recoverySecret: nextRecoverySecret,
      deviceFingerprint: expectedDevice || currentDevice || null,
    };
  });

  const { row, session, tokenJti } = outcome;

  invalidateSessionAccessCacheForSession({
    sessionId: row.session_id,
    userId: row.id,
  });

  const user = {
    id: row.id,
    username: row.username,
    full_name: row.full_name,
    phone: row.phone,
    preferred_locale: row.preferred_locale,
    role: row.role,
    block: row.block,
    building_number: row.building_number,
    apartment: row.apartment,
    image_url: row.image_url,
    work_title: row.work_title,
    work_company: row.work_company,
    is_super_admin: row.is_super_admin,
    is_taxi_captain: row.is_taxi_captain,
    taxi_account_approved: row.taxi_account_approved,
  };

  const token = signAccessToken(
    {
      id: row.id,
      role: row.role || "user",
      isSuperAdmin: resolveSuperAdmin(row),
      isTaxiCaptain: row.is_taxi_captain === true,
      appSurface: resolveRoleAppSurface(row.role),
      permissionVersion: row.permission_version,
    },
    {
      sessionId: session.id,
      tokenJti,
      deviceFingerprint: outcome.deviceFingerprint || null,
    },
  );

  return {
    token,
    refreshToken: outcome.refreshToken,
    sessionId: session.id,
    deviceSessionId: session.device_session_id || outcome.deviceSessionId,
    ...(outcome.recoverySecret
      ? { deviceRecoverySecret: outcome.recoverySecret }
      : {}),
    user: mapUser(user),
  };
}

export async function recoverSession(dto = {}, deviceContext = {}) {
  const deviceSessionId = String(
    dto.deviceSessionId || dto.device_session_id || "",
  ).trim();
  const deviceRecoverySecret = String(
    dto.deviceRecoverySecret || dto.device_recovery_secret || "",
  ).trim();

  if (
    deviceSessionId.length < 16 ||
    deviceSessionId.length > 120 ||
    deviceRecoverySecret.length < 24 ||
    deviceRecoverySecret.length > 256
  ) {
    const err = new Error("SESSION_RECOVERY_REQUIRED");
    err.status = 401;
    throw err;
  }

  const requestedSurface =
    String(
      dto.appFlavor || dto.app_flavor || deviceContext.appFlavor || "",
    ).trim() || null;
  const outcome = await withAuthTransaction(async (client) => {
    const row = await findRecoverableSessionByDeviceSessionForUpdate(
      client,
      deviceSessionId,
    );
    if (
      !row ||
      !recoverySecretMatches(deviceRecoverySecret, row.recovery_secret_hash)
    ) {
      const err = new Error("SESSION_RECOVERY_REQUIRED");
      err.status = 401;
      throw err;
    }

    if (row.is_account_disabled === true) {
      const err = new Error("ACCOUNT_DISABLED");
      err.status = 403;
      const note = String(row.account_disabled_note || "").trim();
      err.details = { note: note || null };
      throw err;
    }

    if (
      requestedSurface &&
      !isRequestedSurfaceAllowedForUser(row, requestedSurface)
    ) {
      const err = new AppError("FORBIDDEN_APP_SURFACE", { status: 403 });
      err.details = { appSurface: requestedSurface };
      throw err;
    }

    const currentDevice = String(deviceContext.deviceFingerprint || "").trim();
    const existingDevice = String(row.device_fingerprint || "").trim();
    // Possession of the per-session recovery secret is the durable device
    // credential. Browser-generated fingerprints are not secrets and Safari
    // may regenerate them after an OS/PWA update. When the recovery credential
    // is valid, rotate the fingerprint in-place instead of logging the user
    // out. A missing current fingerprint remains invalid in strict mode.
    if (env.authDeviceBindingRequired && !currentDevice) {
      const err = new Error("DEVICE_REVERIFICATION_REQUIRED");
      err.status = 403;
      throw err;
    }
    const shouldUpdateDeviceFingerprint =
      Boolean(currentDevice) && existingDevice !== currentDevice;

    const nextTokenJti = row.token_jti || createTokenJti();
    const appSurface = resolveRoleAppSurface(row.role);
    const session = await recoverUserSessionTx(client, {
      sessionId: row.session_id,
      userId: row.id,
      tokenJti: row.token_jti ? null : nextTokenJti,
      ipAddress: deviceContext.ipAddress || null,
      userAgent: deviceContext.userAgent || null,
      deviceFingerprint: shouldUpdateDeviceFingerprint ? currentDevice : null,
      deviceFingerprintSet: shouldUpdateDeviceFingerprint,
      appSurface,
    });

    if (!session) {
      const err = new Error("SESSION_RECOVERY_REQUIRED");
      err.status = 401;
      throw err;
    }

    return {
      row,
      session,
      tokenJti: nextTokenJti,
      deviceFingerprint: existingDevice || currentDevice || null,
      appSurface,
    };
  });

  const { row, session, tokenJti, appSurface } = outcome;

  invalidateSessionAccessCacheForSession({
    sessionId: row.session_id,
    userId: row.id,
  });

  const token = signAccessToken(
    {
      id: row.id,
      role: row.role || "user",
      isSuperAdmin: resolveSuperAdmin(row),
      isTaxiCaptain: row.is_taxi_captain === true,
      appSurface,
      permissionVersion: row.permission_version,
    },
    {
      sessionId: session.id,
      tokenJti,
      deviceFingerprint: outcome.deviceFingerprint || null,
    },
  );

  return {
    token,
    refreshToken: session.refresh_token,
    sessionId: session.id,
    deviceSessionId: session.device_session_id || deviceSessionId,
    user: mapUser(row),
  };
}

export async function updateAccount(
  userId,
  dto,
  { currentSessionId = null, deviceFingerprint = null } = {},
) {
  const user = await findUserByIdWithAuthFields(userId);
  if (!user) {
    const err = new Error("USER_NOT_FOUND");
    err.status = 404;
    throw err;
  }

  const currentPin = normalizePin(dto.currentPin);
  const currentPinVerification = await verifyPinDetailed(
    currentPin,
    user.pin_hash,
  );
  if (!currentPinVerification.ok) {
    const err = new Error("INVALID_CURRENT_PIN");
    err.status = 401;
    throw err;
  }

  const nextPhoneRaw =
    dto.newPhone == null ? null : normalizePhone(dto.newPhone);
  const nextPinRaw = dto.newPin == null ? null : normalizePin(dto.newPin);

  const normalizedCurrentPhone = normalizePhone(user.phone);
  const nextPhone =
    typeof nextPhoneRaw === "string" && nextPhoneRaw.length > 0
      ? nextPhoneRaw
      : null;
  const nextPin =
    typeof nextPinRaw === "string" && nextPinRaw.length > 0 ? nextPinRaw : null;

  if (!nextPhone && !nextPin) {
    const err = new Error("NO_CHANGES");
    err.status = 400;
    throw err;
  }

  if (nextPhone && nextPhone !== normalizedCurrentPhone) {
    const exists = await findUserByPhone(nextPhone);
    if (exists && exists.id !== user.id) {
      const err = new Error("PHONE_EXISTS");
      err.status = 409;
      throw err;
    }
  }

  if (nextPin && nextPin === currentPin) {
    const err = new Error("PIN_UNCHANGED");
    err.status = 400;
    throw err;
  }

  const otpPayloads = [];
  if (user.role === "user" && nextPin) {
    otpPayloads.push({
      payload: await otpSecurity.assertOtpProof({
        proof: dto.otpProof,
        phone: normalizedCurrentPhone,
        purpose: "change_pin",
        userId: user.id,
        deviceFingerprint,
      }),
      action: "change_pin",
    });
  }
  if (
    user.role === "user" &&
    nextPhone &&
    nextPhone !== normalizedCurrentPhone
  ) {
    otpPayloads.push(
      {
        payload: await otpSecurity.assertOtpProof({
          proof: dto.oldPhoneOtpProof,
          phone: normalizedCurrentPhone,
          purpose: "change_phone_old",
          userId: user.id,
          deviceFingerprint,
        }),
        action: "change_phone_old",
      },
      {
        payload: await otpSecurity.assertOtpProof({
          proof: dto.newPhoneOtpProof,
          phone: nextPhone,
          purpose: "change_phone_new",
          userId: user.id,
          deviceFingerprint,
        }),
        action: "change_phone_new",
      },
    );
  }

  const pinHash = nextPin
    ? await hashPin(nextPin)
    : currentPinVerification.needsUpgrade
      ? await hashPin(currentPin)
      : null;
  const updated = await updateUserAccount({
    id: user.id,
    phone: nextPhone && nextPhone !== normalizedCurrentPhone ? nextPhone : null,
    pinHash,
  });

  for (const entry of otpPayloads) {
    await otpSecurity.consumeOtpProof(entry.payload, entry.action);
  }
  if (nextPhone && nextPhone !== normalizedCurrentPhone) {
    await markPhoneVerified(user.id, { deviceFingerprint });
    const revoked = await revokeAllUserSessionsDetailed({
      userId: user.id,
      exceptSessionId: currentSessionId,
      reason: "phone_changed_after_dual_otp",
    });
    await markRevokedSessionsInCache(revoked.revokedSessionIds);
    invalidateSessionAccessCacheForUser({
      userId: user.id,
      exceptSessionId: currentSessionId,
    });
  }

  return { user: mapUser(updated || user) };
}

export async function completePhoneVerification(
  userId,
  proof,
  { deviceFingerprint = null } = {},
) {
  let user = Number(userId) > 0
    ? await findUserByIdWithAuthFields(userId)
    : null;
  let payload;

  if (user) {
    payload = await otpSecurity.assertOtpProof({
      proof,
      phone: user.phone,
      purpose: "phone_verify",
      userId: user.id,
      deviceFingerprint,
    });
  } else {
    // The OTP proof itself is the authentication factor for this narrowly
    // scoped action. This keeps old clients working when their access token
    // expires between OTP verification and this completion request.
    payload = await otpSecurity.assertPhoneVerificationProof({
      proof,
      deviceFingerprint,
    });
    user = await findUserByPhone(normalizePhone(payload.sub));
  }
  if (!user || user.role !== "user") {
    throw new AppError("USER_NOT_FOUND", { status: 404 });
  }
  await markPhoneVerified(user.id, { deviceFingerprint });
  await otpSecurity.consumeOtpProof(payload, "phone_verify");
  return {
    userId: Number(user.id),
    status: await getPhoneVerificationStatus(user.id),
  };
}

export async function logout(userId, sessionId) {
  if (!sessionId) return { revoked: false };
  const revoked = await revokeUserSession({
    userId,
    sessionId,
    reason: "logout",
  });
  await markSessionRevoked(sessionId);
  invalidateSessionAccessCacheForSession({ userId, sessionId });
  if (revoked) {
    await deactivatePushTokensForSession(userId, sessionId);
  }
  return { revoked: !!revoked };
}

export async function logoutAll(userId, currentSessionId = null) {
  const revoked = await revokeAllUserSessionsDetailed({
    userId,
    exceptSessionId: currentSessionId,
    reason: "logout_all",
  });
  await markRevokedSessionsInCache(revoked.revokedSessionIds);
  await deactivatePushTokensForUser(userId);
  invalidateSessionAccessCacheForUser({
    userId,
    exceptSessionId: currentSessionId,
  });
  return { revokedCount: revoked.revokedCount };
}

export async function listSessions(userId) {
  const rows = await listUserActiveSessions(userId);
  return rows.map((row) => ({
    id: Number(row.id),
    userAgent: row.user_agent || null,
    ipAddress: row.ip || null,
    deviceFingerprint: row.device_fingerprint || null,
    createdAt: row.created_at,
    lastSeenAt: row.last_seen_at,
    expiresAt: row.expires_at,
    accessExpiresAt: row.access_expires_at,
  }));
}

function mapAddress(a) {
  return {
    id: a.id,
    customerUserId: a.customer_user_id,
    label: a.label,
    city: a.city,
    block: a.block,
    buildingNumber: a.building_number,
    apartment: a.apartment,
    latitude: a.latitude == null ? null : Number(a.latitude),
    longitude: a.longitude == null ? null : Number(a.longitude),
    isDefault: a.is_default,
    isActive: a.is_active,
    createdAt: a.created_at,
    updatedAt: a.updated_at,
  };
}

function normalizeCity(city) {
  if (typeof city !== "string") return "مدينة بسماية";
  const out = city.trim();
  return out.length ? out : "مدينة بسماية";
}

export async function getAddresses(userId) {
  const rows = await listCustomerAddresses(userId);
  return rows.map(mapAddress);
}

export async function createAddress(userId, dto) {
  if (dto.latitude != null || dto.longitude != null) {
    assertPointInsideServiceArea({
      latitude: dto.latitude,
      longitude: dto.longitude,
    });
  }
  const created = await createCustomerAddress(userId, {
    label: dto.label.trim(),
    city: normalizeCity(dto.city),
    block: dto.block.trim(),
    buildingNumber: dto.buildingNumber.trim(),
    apartment: dto.apartment.trim(),
    latitude: dto.latitude == null ? null : Number(dto.latitude),
    longitude: dto.longitude == null ? null : Number(dto.longitude),
    isDefault: dto.isDefault === true,
  });

  if (!created) {
    const err = new Error("ADDRESS_CREATE_FAILED");
    err.status = 500;
    throw err;
  }

  return mapAddress(created);
}

export async function updateAddress(userId, addressId, dto) {
  const patch = {};
  if (dto.label !== undefined) patch.label = dto.label.trim();
  if (dto.city !== undefined) patch.city = normalizeCity(dto.city);
  if (dto.block !== undefined) patch.block = dto.block.trim();
  if (dto.buildingNumber !== undefined)
    patch.buildingNumber = dto.buildingNumber.trim();
  if (dto.apartment !== undefined) patch.apartment = dto.apartment.trim();
  if (dto.latitude !== undefined) {
    patch.latitude =
      dto.latitude == null || dto.latitude === "" ? null : Number(dto.latitude);
  }
  if (dto.longitude !== undefined) {
    patch.longitude =
      dto.longitude == null || dto.longitude === ""
        ? null
        : Number(dto.longitude);
  }
  if (patch.latitude != null || patch.longitude != null) {
    assertPointInsideServiceArea({
      latitude: patch.latitude,
      longitude: patch.longitude,
    });
  }
  if (dto.isDefault !== undefined) patch.isDefault = dto.isDefault === true;

  const updated = await updateCustomerAddress(userId, Number(addressId), patch);
  if (!updated) {
    const err = new Error("ADDRESS_NOT_FOUND");
    err.status = 404;
    throw err;
  }

  return mapAddress(updated);
}

export async function setDefaultAddress(userId, addressId) {
  const updated = await setCustomerDefaultAddress(userId, Number(addressId));
  if (!updated) {
    const err = new Error("ADDRESS_NOT_FOUND");
    err.status = 404;
    throw err;
  }
  return mapAddress(updated);
}

export async function deleteAddress(userId, addressId) {
  const ok = await deactivateCustomerAddress(userId, Number(addressId));
  if (!ok) {
    const err = new Error("ADDRESS_NOT_FOUND");
    err.status = 404;
    throw err;
  }
}

export async function resolveOrderAddress(userId, addressId) {
  if (addressId !== undefined && addressId !== null) {
    const selected = await getCustomerAddressById(userId, Number(addressId));
    if (!selected) {
      const err = new Error("ADDRESS_NOT_FOUND");
      err.status = 404;
      throw err;
    }
    return selected;
  }

  return getCustomerDefaultAddress(userId);
}

export async function runWithGeneratedAppUserUsername({
  fullName,
  phone,
  execute,
  maxAttempts = 8,
}) {
  if (typeof execute !== "function") {
    const err = new Error("USERNAME_EXECUTOR_REQUIRED");
    err.status = 500;
    throw err;
  }

  const attempts = Math.max(1, Number(maxAttempts) || 1);
  let lastError = null;
  for (let index = 0; index < attempts; index += 1) {
    const username = buildUsernameCandidate(fullName, phone);
    try {
      return await execute(username);
    } catch (error) {
      lastError = error;
      if (isDuplicateUsernameError(error)) {
        continue;
      }
      throw error;
    }
  }

  throw lastError || new Error("USERNAME_GENERATION_FAILED");
}

export async function allocateRegistrationUsername({
  fullName,
  phone,
  maxAttempts = 12,
}) {
  const attempts = Math.max(1, Number(maxAttempts) || 1);
  for (let index = 0; index < attempts; index += 1) {
    const candidate = buildUsernameCandidate(fullName, phone);
    const taken = await isUsernameTaken(candidate);
    if (!taken) return candidate;
  }

  const fallbackBase = normalizeUsernameBase(fullName, phone);
  const fallbackSuffix = Date.now().toString(36).slice(-4);
  const maxBaseLength = Math.max(
    1,
    APP_USER_USERNAME_MAX_LENGTH - fallbackSuffix.length - 1,
  );
  return normalizeUsernameForConstraint(
    `${fallbackBase.slice(0, maxBaseLength)}_${fallbackSuffix}`.slice(
      0,
      APP_USER_USERNAME_MAX_LENGTH,
    ),
  );
}
