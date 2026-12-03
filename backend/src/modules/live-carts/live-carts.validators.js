import { LIVE_CART_LIMITS, LIVE_CART_SIGNALS, keyLines } from "./live-carts.logic.js";

function positiveInt(value) {
  const n = Number(value);
  return Number.isSafeInteger(n) && n > 0 ? n : null;
}

function text(value, max) {
  const out = String(value ?? "").replace(/\s+/g, " ").trim();
  return out ? out.slice(0, max) : null;
}

export function validateSync(body) {
  const errors = [];
  const raw = body && typeof body === "object" ? body : {};
  const clientId = text(raw.clientId, 64);
  if (!clientId) errors.push("clientId");
  const seq = positiveInt(raw.seq);
  if (!seq) errors.push("seq");
  const signal = raw.signal == null ? "cart" : String(raw.signal);
  if (!LIVE_CART_SIGNALS.includes(signal)) errors.push("signal");
  if (!Array.isArray(raw.items) || raw.items.length > LIVE_CART_LIMITS.maxLines) {
    errors.push("items");
  }
  if (errors.length) return { ok: false, errors };

  const lines = [];
  for (const item of raw.items) {
    const merchantId = positiveInt(item?.merchantId);
    const productId = positiveInt(item?.productId);
    const quantity = positiveInt(item?.quantity);
    if (!merchantId || !productId || !quantity) {
      return { ok: false, errors: ["items"] };
    }
    const price = Number(item.unitPrice);
    lines.push({
      merchantId,
      productId,
      quantity: Math.min(quantity, LIVE_CART_LIMITS.maxQuantity),
      variantId: positiveInt(item.variantId),
      // Display only. Money is always computed by checkout, never from here.
      unitPrice:
        Number.isFinite(price) && price >= 0
          ? Math.min(price, LIVE_CART_LIMITS.maxUnitPrice)
          : 0,
      optionsKey: text(item.optionsKey, 400) || "",
      optionsLabel: text(item.optionsLabel, 160),
    });
  }
  if (new Set(lines.map((l) => l.merchantId)).size > LIVE_CART_LIMITS.maxStores) {
    return { ok: false, errors: ["items"] };
  }
  return { ok: true, value: { clientId, seq, signal, lines: keyLines(lines) } };
}

export function validateAdminList(query = {}) {
  const scope = query.scope === "closed" ? "closed" : "active";
  const stage = ["browsing", "serious", "checkout"].includes(query.stage)
    ? query.stage
    : null;
  const limit = Math.max(1, Math.min(100, positiveInt(query.limit) || 50));
  return { scope, stage, limit };
}

export const parseId = positiveInt;
