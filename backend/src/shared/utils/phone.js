/**
 * Shared phone / PIN normalisation helpers.
 *
 * Converts Arabic-Indic (٠١٢…) and Extended-Arabic-Indic (۰۱۲…) digits to
 * ASCII, then strips every non-digit character.
 */

/**
 * Replace Arabic-Indic / Extended-Arabic-Indic digit code-points with ASCII.
 * @param {string} value
 * @returns {string}
 */
export function normalizeDigits(value) {
  return String(value || "")
    .replace(/[\u0660-\u0669]/g, (d) => String(d.charCodeAt(0) - 0x0660))
    .replace(/[\u06F0-\u06F9]/g, (d) => String(d.charCodeAt(0) - 0x06f0));
}

/**
 * Normalize a phone number: convert Arabic digits → ASCII, keep only digits.
 * @param {string} value
 * @returns {string}
 */
export function normalizePhone(value) {
  return normalizeDigits(value).replace(/[^\d]/g, "");
}

export function normalizeIraqiMobilePhone(value) {
  let digits = normalizePhone(value);
  if (digits.startsWith("00964")) digits = digits.slice(5);
  else if (digits.startsWith("964")) digits = digits.slice(3);
  // Users commonly paste the local trunk zero after +964. Accept it, even
  // though the official international form omits it.
  if (digits.startsWith("0")) digits = digits.slice(1);
  return /^7\d{9}$/.test(digits) ? `0${digits}` : null;
}

export function iraqiMobilePhoneError(value) {
  let digits = normalizePhone(value);
  if (!digits) return "PHONE_REQUIRED";
  if (digits.startsWith("00964")) digits = digits.slice(5);
  else if (digits.startsWith("964")) digits = digits.slice(3);
  if (digits.startsWith("0")) digits = digits.slice(1);
  if (digits.length < 10) return "PHONE_NUMBER_INCOMPLETE";
  if (digits.length > 10) return "PHONE_NUMBER_TOO_LONG";
  if (!digits.startsWith("7")) return "PHONE_NUMBER_INVALID_PREFIX";
  return /^7\d{9}$/.test(digits) ? null : "INVALID_PHONE";
}

/**
 * Normalize a PIN: same as normalizePhone but semantically for PIN codes.
 * @param {string} value
 * @returns {string}
 */
export function normalizePin(value) {
  return normalizeDigits(value).replace(/[^\d]/g, "");
}
