import { env } from "../../config/env.js";
import { normalizeDigits, normalizeIraqiMobilePhone } from "./phone.js";

function normalizeReviewPhone(value) {
  const raw = normalizeDigits(value);
  return normalizeIraqiMobilePhone(raw) || raw.replace(/[^\d]/g, "");
}

/**
 * True when [phone] is one of the App Store / Play review demo accounts
 * listed in REVIEW_ACCOUNT_PHONES (comma-separated). Empty list = none.
 */
export function isReviewAccountPhone(phone) {
  const list = Array.isArray(env.reviewAccountPhones)
    ? env.reviewAccountPhones
    : [];
  if (list.length === 0) return false;
  const normalized = normalizeReviewPhone(phone);
  if (!normalized) return false;
  return list.some((entry) => normalizeReviewPhone(entry) === normalized);
}

/** Review demo accounts are plain customer accounts only. */
export function isReviewDemoAccount(user) {
  if (!user || user.role !== "user") return false;
  return isReviewAccountPhone(user.phone);
}
