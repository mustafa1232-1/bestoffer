import path from "path";
import fs from "fs";

import multer from "multer";
import { env } from "../../config/env.js";
import {
  deleteR2Object,
  isR2UploadsEnabled,
  uploadStreamToR2,
} from "./cloudflare-r2.js";
import { ensureUploadsDir, uploadsDir } from "./uploads.js";

/**
 * Purpose:
 * تعريف سياسات رفع الملفات في النظام كله: الصور العامة، وسائط السوشال،
 * مرفقات الشات، مرفقات الوظائف، وبطاقات السكن.
 *
 * Used by:
 * - auth/company/feed/jobs/taxi وأي route يستخدم multer
 *
 * Depends on:
 * - `cloudflare-r2.js` للتخزين الإنتاجي
 * - `uploads.js` للفولدر المحلي fallback
 * - `env.js` لتحديد ما إذا كان local fallback مسموحاً
 *
 * Critical notes:
 * - هذا الملف حساس أمنياً وتشغيلياً لأنه يحدد MIME policy وأحجام الملفات.
 * - في production يجب ألا يعتمد workflow على local disk إلا أثناء fallback
 *   التطويري غير الإنتاجي.
 *
 * Maintenance notes:
 * - عند فشل upload افحص: نوع الملف، الحجم، R2 health، ثم صلاحية البناء
 *   المحلي للفولدر المؤقت.
 */
const useR2Storage = isR2UploadsEnabled();
const allowLocalUploadFallback = !env.isProduction;
const persistentUploadFallbackEnabled = Boolean(
  env.isProduction &&
    env.uploadsPersistentFallbackEnabled === true &&
    path.isAbsolute(uploadsDir),
);
ensureUploadsDir();
let lastR2UploadError = null;
let lastR2UploadAt = null;
let lastPersistentFallbackAlertAt = 0;

async function notifyPersistentUploadFallback(error) {
  const now = Date.now();
  const cooldownMs = Math.max(
    60_000,
    Number(env.uploadsPersistentFallbackAlertCooldownMinutes || 30) * 60_000,
  );
  if (now - lastPersistentFallbackAlertAt < cooldownMs) return;
  // Set before I/O so a burst of concurrent uploads cannot generate a flood
  // of admin pushes while the storage provider is unavailable.
  lastPersistentFallbackAlertAt = now;
  try {
    const [{ createManyNotifications }, { listBackofficeNotificationUserIds }] =
      await Promise.all([
        import("../../modules/notifications/notifications.repo.js"),
        import("../../modules/admin/admin-notification-recipients.js"),
      ]);
    const userIds = await listBackofficeNotificationUserIds({ limit: 100 });
    if (userIds.length === 0) return;
    await createManyNotifications(
      userIds.map((userId) => ({
        userId,
        type: "ops.storage.r2_fallback_active",
        title: "تنبيه عاجل: تم التحويل إلى تخزين Railway",
        body: "تعطل رفع الملفات إلى Cloudflare R2. تُحفظ الملفات الجديدة مؤقتًا على قرص Railway الدائم؛ فعّل R2 ثم راجع التخزين.",
        payload: {
          target: "admin_ops_alerts",
          targetModule: "admin",
          severity: "critical",
          source: "r2_upload_fallback",
          reason: String(error?.message || "R2_UPLOAD_FAILED").slice(0, 300),
          requiresAction: true,
        },
      })),
    );
  } catch (notificationError) {
    // Upload fallback must never fail just because push delivery is unavailable.
    console.error(
      "[uploads] failed to notify persistent fallback:",
      notificationError?.message || notificationError,
    );
  }
}

function shouldRetainLocalTempForStream(file) {
  return (
    file?._validationProfile === "media" &&
    String(file?.mimetype || "").toLowerCase().startsWith("video/")
  );
}

const allowedMimeTypes = new Set([
  "image/jpeg",
  "image/png",
  "image/webp",
  "image/gif",
]);

const allowedMediaMimeTypes = new Set([
  ...allowedMimeTypes,
  "video/mp4",
  "video/quicktime",
  "video/webm",
  "video/x-matroska",
  "video/3gpp",
]);

const allowedChatAttachmentMimeTypes = new Set([
  ...allowedMediaMimeTypes,
  "audio/mp4",
  "audio/x-m4a",
  "audio/aac",
  "audio/mpeg",
  "audio/wav",
  "audio/x-wav",
  "audio/ogg",
  "audio/webm",
  "audio/opus",
  "application/pdf",
  "text/plain",
  "application/msword",
  "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
  "application/vnd.ms-excel",
  "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
  "application/zip",
  "application/x-rar-compressed",
  "application/vnd.rar",
  "application/octet-stream",
]);

const allowedResidenceCardMimeTypes = new Set([
  "image/jpeg",
  "image/png",
  "image/webp",
]);

const allowedJobApplicationAttachmentMimeTypes = new Set([
  ...allowedMimeTypes,
  "application/pdf",
]);

const allowedJobApplicationAttachmentExtensions = new Set([
  ".jpg",
  ".jpeg",
  ".png",
  ".webp",
  ".gif",
  ".pdf",
]);

const allowedChatAttachmentExtensions = new Set([
  ".jpg",
  ".jpeg",
  ".png",
  ".webp",
  ".gif",
  ".mp4",
  ".mov",
  ".webm",
  ".mkv",
  ".3gp",
  ".m4a",
  ".aac",
  ".mp3",
  ".wav",
  ".ogg",
  ".opus",
  ".pdf",
  ".txt",
  ".doc",
  ".docx",
  ".xls",
  ".xlsx",
  ".zip",
  ".rar",
]);

const UPLOAD_VALIDATION_PROFILES = Object.freeze({
  image: {
    allowedMimeTypes,
    allowedExtensions: new Set([".jpg", ".jpeg", ".png", ".webp", ".gif"]),
    errorCode: "INVALID_IMAGE_TYPE",
  },
  media: {
    allowedMimeTypes: allowedMediaMimeTypes,
    allowedExtensions: new Set([
      ".jpg",
      ".jpeg",
      ".png",
      ".webp",
      ".gif",
      ".mp4",
      ".mov",
      ".webm",
      ".mkv",
      ".3gp",
    ]),
    errorCode: "INVALID_MEDIA_TYPE",
  },
  residence_card: {
    allowedMimeTypes: allowedResidenceCardMimeTypes,
    allowedExtensions: new Set([".jpg", ".jpeg", ".png", ".webp"]),
    errorCode: "INVALID_RESIDENCE_CARD_IMAGE_TYPE",
  },
  chat_attachment: {
    allowedMimeTypes: allowedChatAttachmentMimeTypes,
    allowedExtensions: allowedChatAttachmentExtensions,
    errorCode: "INVALID_CHAT_ATTACHMENT_TYPE",
  },
  job_application_attachment: {
    allowedMimeTypes: allowedJobApplicationAttachmentMimeTypes,
    allowedExtensions: allowedJobApplicationAttachmentExtensions,
    errorCode: "INVALID_JOB_APPLICATION_ATTACHMENT_TYPE",
  },
});

const MAGIC_SNIFF_LIMIT_BYTES = 4096;

function isAsciiText(buffer) {
  if (!buffer || buffer.length === 0) return false;
  let printable = 0;
  for (const byte of buffer) {
    if (byte === 9 || byte === 10 || byte === 13) {
      printable += 1;
      continue;
    }
    if (byte >= 32 && byte <= 126) {
      printable += 1;
    }
  }
  return printable / buffer.length >= 0.92;
}

function detectMimeFromMagicBytes(buffer, originalName = "") {
  if (!buffer || buffer.length === 0) return null;
  const ext = path.extname(originalName || "").toLowerCase();
  const safeSlice = (start, end) => buffer.subarray(start, end).toString("ascii");
  const safeHex = (start, end) => buffer.subarray(start, end).toString("hex");

  if (safeHex(0, 3) === "ffd8ff") return "image/jpeg";
  if (safeHex(0, 8) === "89504e470d0a1a0a") return "image/png";
  if (safeSlice(0, 6) === "GIF87a" || safeSlice(0, 6) === "GIF89a") {
    return "image/gif";
  }
  if (safeSlice(0, 4) === "RIFF" && safeSlice(8, 12) === "WEBP") {
    return "image/webp";
  }
  if (safeSlice(0, 5) === "%PDF-") return "application/pdf";
  if (
    safeHex(0, 8) === "d0cf11e0a1b11ae1" &&
    [".doc", ".xls"].includes(ext)
  ) {
    return ext === ".doc" ? "application/msword" : "application/vnd.ms-excel";
  }
  if (safeSlice(0, 4) === "PK\u0003\u0004" || safeSlice(0, 4) === "PK\u0005\u0006") {
    if (ext === ".docx") {
      return "application/vnd.openxmlformats-officedocument.wordprocessingml.document";
    }
    if (ext === ".xlsx") {
      return "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet";
    }
    return "application/zip";
  }
  if (safeSlice(0, 4) === "Rar!") {
    return "application/x-rar-compressed";
  }
  if (safeHex(0, 4).startsWith("494433") || (buffer[0] === 0xff && (buffer[1] & 0xe0) === 0xe0)) {
    return "audio/mpeg";
  }
  if (safeSlice(0, 4) === "RIFF" && safeSlice(8, 12) === "WAVE") {
    return "audio/wav";
  }
  if (safeSlice(0, 4) === "OggS") {
    const ascii = buffer.toString("ascii");
    if (ascii.includes("OpusHead")) return "audio/opus";
    return ext === ".oga" ? "audio/ogg" : "audio/ogg";
  }
  if (buffer.length >= 12 && safeSlice(4, 8) === "ftyp") {
    const brand = safeSlice(8, 12).trim().toLowerCase();
    if (brand.startsWith("m4a")) return "audio/x-m4a";
    if (brand.startsWith("qt")) return "video/quicktime";
    if (brand.startsWith("3g")) return "video/3gpp";
    if (["mp4", "mp41", "mp42", "isom", "iso2", "avc1"].some((x) => brand.startsWith(x))) {
      return ext === ".m4a" ? "audio/mp4" : "video/mp4";
    }
  }
  if (safeHex(0, 4) === "1a45dfa3") {
    if (ext === ".webm") return "video/webm";
    if (ext === ".mka") return "audio/webm";
    return "video/x-matroska";
  }
  if (isAsciiText(buffer)) {
    return "text/plain";
  }
  return null;
}

function normalizeMimeAlias(mime, originalName = "") {
  const normalized = String(mime || "").trim().toLowerCase();
  const ext = path.extname(originalName || "").toLowerCase();
  if (!normalized) return "";
  if (normalized === "application/octet-stream") {
    if (ext === ".docx") {
      return "application/vnd.openxmlformats-officedocument.wordprocessingml.document";
    }
    if (ext === ".xlsx") {
      return "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet";
    }
    if (ext === ".doc") return "application/msword";
    if (ext === ".xls") return "application/vnd.ms-excel";
    if (ext === ".rar") return "application/x-rar-compressed";
  }
  if (normalized === "audio/mp4" && ext === ".m4a") return "audio/x-m4a";
  if (normalized === "audio/x-wav") return "audio/wav";
  if (normalized === "application/vnd.rar") return "application/x-rar-compressed";
  return normalized;
}

function validateSignatureProfile(profileKey, file) {
  const profile = UPLOAD_VALIDATION_PROFILES[profileKey];
  if (!profile) return { ok: true, detectedMime: null };
  const buffer = Buffer.isBuffer(file?.buffer)
    ? file.buffer
    : Buffer.from(file?.buffer || []);
  const detectedMime = normalizeMimeAlias(
    detectMimeFromMagicBytes(buffer, file?.originalname || ""),
    file?.originalname || ""
  );
  const ext = path.extname(file?.originalname || "").toLowerCase();
  const detectedAllowed =
    detectedMime &&
    profile.allowedMimeTypes.has(detectedMime) &&
    (!profile.allowedExtensions || profile.allowedExtensions.has(ext));
  const fallbackExtAllowed =
    detectedMime === "application/zip" &&
    profile.allowedExtensions?.has(ext) === true &&
    [".zip", ".docx", ".xlsx"].includes(ext);

  if (detectedAllowed || fallbackExtAllowed) {
    return { ok: true, detectedMime: detectedMime || null };
  }

  return {
    ok: false,
    detectedMime: detectedMime || null,
    errorCode: profile.errorCode,
  };
}

export function assertUploadedFileSignature(file, profileKey) {
  const result = validateSignatureProfile(profileKey, file);
  if (result.ok) return result;
  const error = new Error(result.errorCode || "INVALID_UPLOAD_SIGNATURE");
  error.status = 400;
  error.details = {
    detectedMime: result.detectedMime,
    profile: profileKey,
  };
  throw error;
}

function sanitizeBaseName(originalName = "image", ext = "") {
  return path
    .basename(originalName || "image", ext)
    .replace(/[^\w.-]/g, "_")
    .slice(0, 40);
}

function buildSafeFileName(originalName = "image") {
  const ext = path.extname(originalName || "").toLowerCase();
  const base = sanitizeBaseName(originalName || "image", ext);
  const uniq = `${Date.now()}_${Math.round(Math.random() * 1e9)}`;
  return `${base || "image"}_${uniq}${ext || ".jpg"}`;
}

function safeUnlink(filePath) {
  if (!filePath) return;
  try {
    if (fs.existsSync(filePath)) fs.unlinkSync(filePath);
  } catch (_) {
    // ignore cleanup errors
  }
}

const r2Storage = {
  _handleFile(req, file, cb) {
    const filename = buildSafeFileName(file.originalname || "image");
    const localPath = path.resolve(uploadsDir, filename);
    const out = fs.createWriteStream(localPath);
    let size = 0;
    let settled = false;
    const sniffChunks = [];
    let sniffBytesCollected = 0;

    const done = (error, info) => {
      if (settled) return;
      settled = true;
      if (error) {
        safeUnlink(localPath);
        cb(error);
        return;
      }
      cb(null, info);
    };

    out.on("error", (error) => done(error));
    file.stream.on("error", (error) => done(error));
    file.stream.on("data", (chunk) => {
      size += chunk.length;
      if (sniffBytesCollected < MAGIC_SNIFF_LIMIT_BYTES) {
        const remaining = MAGIC_SNIFF_LIMIT_BYTES - sniffBytesCollected;
        const slice =
          chunk.length <= remaining ? chunk : chunk.subarray(0, remaining);
        sniffChunks.push(slice);
        sniffBytesCollected += slice.length;
      }
    });

    out.on("finish", async () => {
      const signatureProbe = {
        originalname: file.originalname || filename,
        buffer: Buffer.concat(sniffChunks),
      };
      try {
        const validation = assertUploadedFileSignature(
          signatureProbe,
          file._validationProfile
        );
        if (validation?.detectedMime) {
          file.mimetype = validation.detectedMime;
        }
      } catch (error) {
        safeUnlink(localPath);
        done(error);
        return;
      }

      if (useR2Storage) {
        try {
          const readStream = fs.createReadStream(localPath);
          const uploaded = await uploadStreamToR2({
            inputStream: readStream,
            originalName: file.originalname,
            mimeType: file.mimetype,
            contentLength: size,
            prefix: "uploads",
          });
          const retainLocalTemp = shouldRetainLocalTempForStream(file);
          if (!retainLocalTemp) {
            safeUnlink(localPath);
          }

          done(null, {
            filename: path.basename(uploaded.key),
            key: uploaded.key,
            r2Key: uploaded.key,
            location: uploaded.publicUrl,
            path: retainLocalTemp ? localPath : null,
            isTemporaryLocalPath: retainLocalTemp,
            size,
            mimetype: file.mimetype,
            storageProvider: "r2",
          });
          lastR2UploadError = null;
          lastR2UploadAt = new Date().toISOString();
          return;
        } catch (error) {
          lastR2UploadError = String(error?.message || "R2_UPLOAD_FAILED");
          lastR2UploadAt = new Date().toISOString();
          if (persistentUploadFallbackEnabled) {
            await notifyPersistentUploadFallback(error);
            done(null, {
              destination: uploadsDir,
              filename,
              path: localPath,
              location: `${req.protocol}://${req.get("host")}/uploads/${filename}`,
              size,
              mimetype: file.mimetype,
              storageProvider: "railway_persistent_fallback",
              r2FallbackActive: true,
            });
            return;
          }
          safeUnlink(localPath);
          const r2Error = new Error("R2_UPLOAD_FAILED");
          r2Error.status = 503;
          r2Error.details = {
            reason: String(error?.message || "unknown error"),
          };
          done(r2Error);
          return;
        }
      }

      if (!allowLocalUploadFallback) {
        const storageError = new Error("R2_UPLOADS_REQUIRED");
        storageError.status = 503;
        done(storageError);
        return;
      }

      done(null, {
        destination: uploadsDir,
        filename,
        path: localPath,
        size,
        mimetype: file.mimetype,
        storageProvider: "local",
      });
    });

    file.stream.pipe(out);
  },
  _removeFile(req, file, cb) {
    if (file?.r2Key || file?.storageProvider === "r2") {
      deleteR2Object(file?.r2Key || file?.key)
        .then(() => cb(null))
        .catch(() => cb(null));
      return;
    }
    safeUnlink(file?.path);
    cb(null);
  },
};

const storage = r2Storage;

function imageFilter(req, file, cb) {
  file._validationProfile = "image";
  const ext = path.extname(file.originalname || "").toLowerCase();
  const mime = normalizeMimeAlias(file.mimetype, file.originalname || "");
  if (
    allowedMimeTypes.has(mime) ||
    (mime === "application/octet-stream" &&
      UPLOAD_VALIDATION_PROFILES.image.allowedExtensions.has(ext))
  ) {
    cb(null, true);
    return;
  }

  const err = new Error("INVALID_IMAGE_TYPE");
  err.status = 400;
  cb(err);
}

export const imageUpload = multer({
  storage,
  fileFilter: imageFilter,
  limits: {
    fileSize: 8 * 1024 * 1024,
  },
});

function mediaFilter(req, file, cb) {
  file._validationProfile = "media";
  const ext = path.extname(file.originalname || "").toLowerCase();
  const mime = normalizeMimeAlias(file.mimetype, file.originalname || "");
  if (
    allowedMediaMimeTypes.has(mime) ||
    (mime === "application/octet-stream" &&
      UPLOAD_VALIDATION_PROFILES.media.allowedExtensions.has(ext))
  ) {
    cb(null, true);
    return;
  }

  const err = new Error("INVALID_MEDIA_TYPE");
  err.status = 400;
  cb(err);
}

export const mediaUpload = multer({
  storage,
  fileFilter: mediaFilter,
  limits: {
    // Story/reel videos (up to ~180s) routinely exceed the old 28MB cap, which
    // tripped Multer's LIMIT_FILE_SIZE and surfaced as a 500. Allow short social
    // video while keeping a sane ceiling.
    fileSize: 100 * 1024 * 1024,
  },
});

function residenceCardFilter(req, file, cb) {
  file._validationProfile = "residence_card";
  const ext = path.extname(file.originalname || "").toLowerCase();
  const mime = normalizeMimeAlias(file.mimetype, file.originalname || "");
  if (
    allowedResidenceCardMimeTypes.has(mime) ||
    (mime === "application/octet-stream" &&
      UPLOAD_VALIDATION_PROFILES.residence_card.allowedExtensions.has(ext))
  ) {
    cb(null, true);
    return;
  }

  const err = new Error("INVALID_RESIDENCE_CARD_IMAGE_TYPE");
  err.status = 400;
  cb(err);
}

export const residenceCardUpload = multer({
  storage: multer.memoryStorage(),
  fileFilter: residenceCardFilter,
  limits: {
    fileSize: 10 * 1024 * 1024,
  },
});

function registerWithCardFilter(req, file, cb) {
  const field = String(file.fieldname || "").trim();
  if (field === "cardImageFile") {
    return residenceCardFilter(req, file, cb);
  }
  return imageFilter(req, file, cb);
}

export const registerWithCardUpload = multer({
  storage,
  fileFilter: registerWithCardFilter,
  limits: {
    fileSize: 10 * 1024 * 1024,
  },
});

function chatAttachmentFilter(req, file, cb) {
  const ext = path.extname(file.originalname || "").toLowerCase();
  const mime = normalizeMimeAlias(file.mimetype, file.originalname || "");
  file._validationProfile = "chat_attachment";

  const mimeAllowed = allowedChatAttachmentMimeTypes.has(mime);
  const extAllowed = allowedChatAttachmentExtensions.has(ext);

  if (mimeAllowed && (mime !== "application/octet-stream" || extAllowed)) {
    cb(null, true);
    return;
  }

  const err = new Error("INVALID_CHAT_ATTACHMENT_TYPE");
  err.status = 400;
  cb(err);
}

export const chatAttachmentUpload = multer({
  storage,
  fileFilter: chatAttachmentFilter,
  limits: {
    fileSize: 32 * 1024 * 1024,
  },
});

function jobApplicationAttachmentFilter(req, file, cb) {
  const ext = path.extname(file.originalname || "").toLowerCase();
  const mime = normalizeMimeAlias(file.mimetype, file.originalname || "");
  file._validationProfile = "job_application_attachment";

  const mimeAllowed = allowedJobApplicationAttachmentMimeTypes.has(mime);
  const extAllowed = allowedJobApplicationAttachmentExtensions.has(ext);

  if (mimeAllowed && (mime !== "application/octet-stream" || extAllowed)) {
    cb(null, true);
    return;
  }

  const err = new Error("INVALID_JOB_APPLICATION_ATTACHMENT_TYPE");
  err.status = 400;
  cb(err);
}

export const jobApplicationAttachmentUpload = multer({
  storage,
  fileFilter: jobApplicationAttachmentFilter,
  limits: {
    fileSize: 20 * 1024 * 1024,
  },
});

/**
 * يحول ناتج multer إلى URL عام مستقر للواجهة.
 *
 * Return value:
 * - رابط R2 مباشر إن كان الرفع على R2
 * - رابط `/uploads/...` محلي في بيئات fallback المحلية
 */
export function buildUploadedFileUrl(req, file) {
  if (!file) return null;
  if (typeof file.location === "string" && file.location.trim()) {
    return file.location.trim();
  }
  return `${req.protocol}://${req.get("host")}/uploads/${file.filename}`;
}

/**
 * يعرض حالة runtime الحالية لطبقة الرفع لتظهر في `/health`.
 */
export function getUploadRuntimeStatus() {
  return {
    provider: useR2Storage ? "r2" : "local",
    r2Enabled: useR2Storage,
    localFallbackAllowed: allowLocalUploadFallback,
    persistentFallbackEnabled: persistentUploadFallbackEnabled,
    persistentFallbackPath: persistentUploadFallbackEnabled ? uploadsDir : null,
    contentValidation: "magic-bytes",
    lastR2UploadError,
    lastR2UploadAt,
  };
}
