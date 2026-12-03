import fs from "fs";
import path from "path";
import { env } from "../../config/env.js";

// Production fallback storage is configured as an absolute mounted-volume
// path (for example /data/uploads). Local development keeps the repo uploads
// directory as its default.
export const uploadsDir = path.resolve(process.cwd(), env.uploadsDir || "uploads");

export const missingImagePng = Buffer.from(
  "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO0LxYQAAAAASUVORK5CYII=",
  "base64"
);

export function ensureUploadsDir() {
  if (!fs.existsSync(uploadsDir)) {
    fs.mkdirSync(uploadsDir, { recursive: true });
  }
}

export function resolveUploadFilePath(fileName) {
  return path.resolve(uploadsDir, path.basename(fileName || ""));
}
