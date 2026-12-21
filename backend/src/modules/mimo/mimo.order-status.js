import { normalizeMimoText } from "./mimo.normalize.js";

// This fast path is read-only and runs after the normal conversation/security
// guards. Leave disputes, actions, and compound questions to the full agent.
export function isDirectMimoOrderStatus(question, intent, firstTool) {
  if (intent !== "order_status_eta" || firstTool !== "my_recent_orders") return false;
  const n = normalizeMimoText(question);
  if (n.length > 150 || /(?:شكوي|اشتكي|دعم|موظف|الغي|ابطل|استرجاع|ارجع|ناقص|تالف|غلط|خربان|فلوس|مدفوع|طلب ثاني|طلب شخص|غيري|الغاء|cancel|refund|report|(?:^|\s)(?:ضيف|اطلب|اشتري|كرر|كررلي)(?:\s|$))/iu.test(n)) return false;
  // Merchant/date qualifiers need the normal agent or an exact, scoped ID.
  if (/(?:مطعم|ماركت|من محل|من متجر|البارحه|امس|مال اليوم|صباح اليوم|دفعته|زين نقد|سعر|اجور|قسيمه|حساب التوصيل|وايضا|وكذلك|وبعدين|وبعدها)/iu.test(n)) return false;
  return /(?:طلبي|طلباتي|اوردر(?:ي)?|\bmy order\b|طلب رقم|الطلب الاخير)/iu.test(n)
    && /(?:وين|وينه|صار|شصار|حاله|وصل|تاخر|تتبع|بالطريق|اشوكت|ايمته|متي|status|track|late|\beta\b)/iu.test(n);
}

const labels = new Map(Object.entries({
  pending: ["بانتظار قبول المتجر", "waiting for the store to accept"],
  approved: ["المتجر قبل الطلب", "accepted by the store"],
  preparing: ["قيد التحضير", "being prepared"],
  ready_for_delivery: ["جاهز للتوصيل", "ready for delivery"],
  on_the_way: ["بالطريق إلك", "on its way"],
  arrived: ["وصل لمكان التسليم", "arrived at the drop-off"],
  delivered: ["تم تسليمه", "delivered"],
  delivered_by_courier: ["المندوب علّم عليه كمُسلَّم", "marked delivered by the courier"],
  received_by_customer: ["تم تأكيد استلامه", "receipt confirmed"],
  completed: ["مكتمل", "completed"],
  cancelled: ["ملغي", "cancelled"],
  cancelled_by_customer: ["ملغي", "cancelled"],
  cancelled_by_store: ["المتجر لغاه", "cancelled by the store"],
  cancelled_by_admin: ["ملغي من الدعم", "cancelled by support"],
}));
const terminal = new Set(["delivered", "delivered_by_courier", "received_by_customer", "completed", "cancelled", "cancelled_by_customer", "cancelled_by_store", "cancelled_by_admin"]);

export function formatMimoOrderStatus(question, result, lang = "ar") {
  const en = lang === "en";
  const reply = (text, outcome) => ({ text, outcome });
  if (!Array.isArray(result?.orders)) return reply(en ? "I couldn't verify your order status right now. Check My orders for the latest update." : "ما گدرت أتحقق من حالة طلبك هسه. افتح «طلباتي» حتى تشوف آخر تحديث.", "unavailable");
  const rows = result.orders.filter(o => Number.isSafeInteger(o?.id) && o.id > 0);
  const n = normalizeMimoText(question);
  const wantedId = n.match(/(?:طلب\s*(?:رقم|#)|order\s*(?:number|#))\s*(\d+)/iu)?.[1];
  const live = rows.filter(o => !terminal.has(String(o.status || "").toLowerCase()));
  const latest = /(?:الاخير|اخر طلب|last order|latest order)/iu.test(n);
  const options = wantedId ? rows.filter(o => String(o.id) === wantedId) : latest ? rows.slice(0,1) : (live.length ? live : rows.length === 1 ? rows : []);
  if (options.length === 0) {
    if (!wantedId && rows.length > 1) return reply(en ? "No active order showed up. Which previous order do you mean?" : "ما ظهر طلب مفتوح. تقصد أي طلب سابق؟", "none-active");
    return reply(en ? "I couldn't find that order among your recent orders. You can check My orders." : "ما لكيت هالطلب ضمن طلباتك الأخيرة. تگدر تتأكد من «طلباتي».", "not-found");
  }
  if (options.length > 1) {
    const ids = options.slice(0,3).map(o => "#" + o.id).join(en ? " or " : " أو ");
    return reply(en ? "Which order do you mean: " + ids + "?" : "تقصد أي طلب: " + ids + "؟", "ask-order");
  }
  const o = options[0];
  const status = String(o.status || "").toLowerCase();
  const label = labels.get(status)?.[en ? 1 : 0];
  if (!label) return reply(en ? "I couldn't verify the latest status for order #" + o.id + "." : "ما گدرت أتأكد من آخر حالة للطلب #" + o.id + ".", "unknown-status");
  const eta = !terminal.has(status) && /(?:اشوكت|ايمته|متي|موعد|وقت|كم باقي|كم بقي|كم بعد|كم يطول|قبل شكد|بعد شكد|\beta\b|when|how long)/iu.test(n);
  return reply(en ? "Order #" + o.id + ": " + label + "." + (eta ? " There isn't a verified arrival time." : "") : "طلبك #" + o.id + ": " + label + "." + (eta ? " ما عندي وقت وصول مؤكّد." : ""), "status");
}
