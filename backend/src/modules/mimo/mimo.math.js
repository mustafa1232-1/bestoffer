const ARABIC_DIGITS = "٠١٢٣٤٥٦٧٨٩";
const PERSIAN_DIGITS = "۰۱۲۳۴۵۶۷۸۹";

export function parseMimoNumber(value) {
  if (typeof value === "number") return Number.isFinite(value) ? value : null;
  const normalized = String(value ?? "")
    .trim()
    .replace(/[٠-٩]/gu, (digit) => String(ARABIC_DIGITS.indexOf(digit)))
    .replace(/[۰-۹]/gu, (digit) => String(PERSIAN_DIGITS.indexOf(digit)))
    .replace(/[,_\s]/gu, "");
  if (!/^-?\d+(?:\.\d+)?$/u.test(normalized)) return null;
  const number = Number(normalized);
  return Number.isFinite(number) ? number : null;
}

function wholeIqd(value, label, { positive = false } = {}) {
  const number = parseMimoNumber(value);
  if (!Number.isSafeInteger(number) || number < 0 || (positive && number === 0)) {
    throw Object.assign(new Error(`${label} must be ${positive ? "a positive" : "a non-negative"} whole IQD integer`), {
      code: "INVALID_IQD_VALUE",
      field: label,
    });
  }
  return number;
}

export function cartSubtotalIqd(items) {
  if (!Array.isArray(items)) throw Object.assign(new Error("items must be an array"), { code: "INVALID_ITEMS" });
  return items.reduce((total, item, index) => {
    const unitPrice = wholeIqd(item?.unitPrice ?? item?.unit_price, `items[${index}].unitPrice`);
    const quantity = wholeIqd(item?.quantity, `items[${index}].quantity`, { positive: true });
    const line = unitPrice * quantity;
    if (!Number.isSafeInteger(line) || !Number.isSafeInteger(total + line)) {
      throw Object.assign(new Error("cart total exceeds safe integer range"), { code: "IQD_OVERFLOW" });
    }
    return total + line;
  }, 0);
}

export function groupedDeliveryIqd(storeFees, { cap = 2000 } = {}) {
  if (!Array.isArray(storeFees) || storeFees.length === 0 || storeFees.length > 3) {
    throw Object.assign(new Error("storeFees must contain one to three live fees"), { code: "INVALID_STORE_FEES" });
  }
  const maximum = wholeIqd(cap, "cap");
  let total = 0;
  const allocations = storeFees.map((value, index) => {
    const liveFee = wholeIqd(value, `storeFees[${index}]`);
    const discounted = index === 0 ? liveFee : Math.round((liveFee * 0.5 + Number.EPSILON) * 100) / 100;
    const allocated = Math.max(0, Math.min(discounted, maximum - total));
    total += allocated;
    return { liveFee, multiplier: index === 0 ? 1 : 0.5, allocated };
  });
  return { total, cap: maximum, allocations };
}

export function applyCouponIqd({ subtotal, type, value, maximum = null }) {
  const amount = wholeIqd(subtotal, "subtotal");
  const couponValue = parseMimoNumber(value);
  if (couponValue == null || couponValue < 0) {
    throw Object.assign(new Error("coupon value is invalid"), { code: "INVALID_COUPON_VALUE" });
  }
  let discount;
  if (type === "percent") {
    if (couponValue > 100) throw Object.assign(new Error("percentage exceeds 100"), { code: "INVALID_COUPON_VALUE" });
    discount = Math.round(amount * (couponValue / 100));
  } else if (type === "fixed") {
    discount = Math.round(couponValue);
  } else {
    throw Object.assign(new Error("coupon type must be percent or fixed"), { code: "INVALID_COUPON_TYPE" });
  }
  if (maximum != null) discount = Math.min(discount, wholeIqd(maximum, "maximum"));
  discount = Math.min(amount, Math.max(0, discount));
  return { subtotal: amount, discount, total: amount - discount };
}

export function splitIqd(total, people) {
  const amount = wholeIqd(total, "total");
  const count = wholeIqd(people, "people", { positive: true });
  const base = Math.floor(amount / count);
  const remainder = amount % count;
  return {
    total: amount,
    people: count,
    shares: Array.from({ length: count }, (_, index) => base + (index < remainder ? 1 : 0)),
  };
}

export function compareIqd(options) {
  if (!Array.isArray(options) || options.length < 2 || options.length > 10) {
    throw Object.assign(new Error("options must contain two to ten amounts"), { code: "INVALID_OPTIONS" });
  }
  const amounts = options.map((value, index) => wholeIqd(value, `options[${index}]`));
  const cheapest = Math.min(...amounts);
  const mostExpensive = Math.max(...amounts);
  return {
    amounts,
    cheapest,
    cheapestIndexes: amounts.flatMap((amount, index) => amount === cheapest ? [index] : []),
    mostExpensive,
    difference: mostExpensive - cheapest,
  };
}

export function calculateMimoIqd(input = {}) {
  switch (input.operation) {
    case "cart_subtotal": return { operation: input.operation, subtotal: cartSubtotalIqd(input.items || []) };
    case "grouped_delivery": return { operation: input.operation, ...groupedDeliveryIqd(input.store_delivery_fees, { cap: input.cap ?? 2000 }) };
    case "coupon": return { operation: input.operation, ...applyCouponIqd({ subtotal: input.subtotal, type: input.coupon_type, value: input.coupon_value, maximum: input.maximum }) };
    case "split": return { operation: input.operation, ...splitIqd(input.total, input.people) };
    case "compare": return { operation: input.operation, ...compareIqd(input.options) };
    default: throw Object.assign(new Error("unknown IQD calculation operation"), { code: "INVALID_OPERATION" });
  }
}

const localizeDigits = (value) => String(value ?? "")
  .replace(/[٠-٩]/gu, (digit) => String(ARABIC_DIGITS.indexOf(digit)))
  .replace(/[۰-۹]/gu, (digit) => String(PERSIAN_DIGITS.indexOf(digit)));

const formatNumber = (value) => new Intl.NumberFormat("en-US", {
  maximumFractionDigits: 6,
}).format(value);

function evaluateBasicExpression(expression) {
  const source = String(expression || "").replace(/,/g, "").replace(/×/g, "*").replace(/÷/g, "/").trim();
  if (!source || source.length > 160 || !/^[\d+\-*/().\s]+$/u.test(source)) return null;
  if (/\*\*|\/\*|\/\/|\.\./u.test(source)) return null;
  try {
    // The strict allow-list excludes identifiers, strings and statements.
    const result = Function(`"use strict"; return (${source});`)(); // eslint-disable-line no-new-func
    return Number.isFinite(result) && Math.abs(result) <= Number.MAX_SAFE_INTEGER ? result : null;
  } catch {
    return null;
  }
}

/** Deterministic provider-free arithmetic for one self-contained query. */
export function resolveMimoMathLocally(question) {
  const text = localizeDigits(question).trim();
  // Live commerce totals must use quote_order and the backend fee rules.
  if (/(?:سله|سلة|طلب|توصيل|كوبون|خصم التطبيق|متجر|مطعم|اجور|أجور|cart|order|delivery|coupon)/iu.test(text)) return null;

  const percent = text.match(/(?:شكد|كم|احسب)?\s*([+-]?\d[\d,]*(?:\.\d+)?)\s*%\s*(?:من|of)\s*([+-]?\d[\d,]*(?:\.\d+)?)/iu);
  if (percent) {
    const rate = Number(percent[1].replace(/,/g, ""));
    const base = Number(percent[2].replace(/,/g, ""));
    if (!Number.isFinite(rate) || !Number.isFinite(base) || Math.abs(rate) > 1_000_000 || Math.abs(base) > Number.MAX_SAFE_INTEGER) return null;
    const result = base * rate / 100;
    if (!Number.isFinite(result)) return null;
    return {
      text: `${formatNumber(rate)}% من ${formatNumber(base)} تساوي ${formatNumber(result)}.`,
      operation: "percentage",
      result,
    };
  }

  if (!/(?:شكد|كم|احسب|ناتج|يساوي|calculate|what is)/iu.test(text)) return null;
  const expression = text
    .replace(/^.*?(?:شكد|كم|احسب|ناتج|يساوي|calculate|what is)\s*/iu, "")
    .replace(/[؟?]/gu, "")
    .trim();
  if (!expression) return null;
  const result = evaluateBasicExpression(expression);
  if (result == null) return null;
  return { text: `الناتج ${formatNumber(result)}.`, operation: "arithmetic", result };
}

