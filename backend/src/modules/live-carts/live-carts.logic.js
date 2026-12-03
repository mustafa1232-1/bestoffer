/**
 * Purpose:
 * Pure rules for live carts (no DB): line identity, diffing two snapshots and
 * stage progression.
 */
import { createHash } from "node:crypto";

export const LIVE_CART_STAGES = Object.freeze(["browsing", "serious", "checkout"]);
export const LIVE_CART_SIGNALS = Object.freeze([
  "cart",
  "dwell",
  "cart_opened",
  "checkout",
]);
export const LIVE_CART_LIMITS = Object.freeze({
  maxLines: 60,
  maxStores: 6,
  maxQuantity: 999,
  maxUnitPrice: 10_000_000,
  // Same customer silent for this long = the cart is over.
  idleMinutes: 30,
  // "Serious" without opening the cart. The app reports 60s after the first
  // local change; started_at is later (debounce, slow network), hence the slack.
  dwellSeconds: 30,
  anonymizeAfterDays: 7,
});

export function stageRank(stage) {
  return Math.max(0, LIVE_CART_STAGES.indexOf(stage));
}

/** A cart only moves forward; going back to browse does not un-alert staff. */
export function nextStage(current, signal, { ageSeconds = 0 } = {}) {
  let wanted = "browsing";
  if (signal === "checkout") wanted = "checkout";
  else if (signal === "cart_opened") wanted = "serious";
  else if (signal === "dwell" && ageSeconds >= LIVE_CART_LIMITS.dwellSeconds) {
    wanted = "serious";
  }
  return stageRank(wanted) > stageRank(current) ? wanted : current;
}

function hash(value) {
  return createHash("sha256").update(value).digest("hex");
}

export function lineKey(line) {
  return hash(
    JSON.stringify([
      Number(line.merchantId),
      Number(line.productId),
      Number(line.variantId || 0),
      String(line.optionsKey || ""),
    ])
  ).slice(0, 40);
}

/** Merges duplicate lines so a key appears once. */
export function keyLines(lines = []) {
  const byKey = new Map();
  for (const line of lines) {
    const key = lineKey(line);
    const existing = byKey.get(key);
    if (existing) {
      existing.quantity = Math.min(
        LIVE_CART_LIMITS.maxQuantity,
        existing.quantity + line.quantity
      );
    } else {
      byKey.set(key, { ...line, key });
    }
  }
  return [...byKey.values()];
}

/** `removedKeys`: lines removed earlier in this same cart ("restored"). */
export function diffLines(before = [], after = [], removedKeys = new Set()) {
  const events = [];
  const oldByKey = new Map(before.map((line) => [line.key, line]));
  const newKeys = new Set(after.map((line) => line.key));
  for (const line of before) {
    if (newKeys.has(line.key)) continue;
    events.push({ action: "removed", line, before: line.quantity, after: 0 });
  }
  for (const line of after) {
    const previous = oldByKey.get(line.key);
    if (!previous) {
      events.push({
        action: removedKeys.has(line.key) ? "restored" : "added",
        line,
        before: 0,
        after: line.quantity,
      });
    } else if (line.quantity !== previous.quantity) {
      events.push({
        action: line.quantity > previous.quantity ? "increased" : "decreased",
        line,
        before: previous.quantity,
        after: line.quantity,
      });
    }
  }
  return events;
}

export function summarize(lines = []) {
  return {
    itemsCount: lines.reduce((sum, line) => sum + line.quantity, 0),
    estimatedSubtotal: lines.reduce(
      (sum, line) => sum + line.quantity * (line.unitPrice || 0),
      0
    ),
    merchantIds: [...new Set(lines.map((line) => Number(line.merchantId)))].sort(
      (a, b) => a - b
    ),
  };
}
