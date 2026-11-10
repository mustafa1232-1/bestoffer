import {
  normalizeRiskLevel,
  normalizeSeverity,
} from "./types.js";

function toLowerText(value) {
  return String(value || "").trim().toLowerCase();
}

function inferSeverity(text) {
  if (
    text.includes("sev1") ||
    text.includes("critical") ||
    text.includes("database down") ||
    text.includes("payment failed") ||
    text.includes("fatal")
  ) {
    return "SEV1";
  }
  if (
    text.includes("sev2") ||
    text.includes("major") ||
    text.includes("error rate") ||
    text.includes("timeout") ||
    text.includes("latency")
  ) {
    return "SEV2";
  }
  if (
    text.includes("sev4") ||
    text.includes("warning") ||
    text.includes("notice")
  ) {
    return "SEV4";
  }
  return "SEV3";
}

function inferRisk(severity, text) {
  const sev = normalizeSeverity(severity, "SEV3");
  if (sev === "SEV1") return "critical";

  const sensitiveTokens = [
    "payment",
    "wallet",
    "settlement",
    "refund",
    "commission",
    "database",
    "migration",
    "auth",
    "authorization",
    "permission",
    "secret",
    "production",
  ];

  if (sensitiveTokens.some((token) => text.includes(token))) {
    return sev === "SEV2" ? "high" : "critical";
  }

  if (sev === "SEV2") return "high";
  if (sev === "SEV3") return "medium";
  return "low";
}

function inferModule(text, source) {
  const normalizedSource = toLowerText(source);
  const dictionary = [
    ["payment", "payments"],
    ["wallet", "wallets"],
    ["settlement", "settlements"],
    ["order", "orders"],
    ["taxi", "taxi"],
    ["driver", "delivery"],
    ["merchant", "merchants"],
    ["notification", "notifications"],
    ["database", "database"],
    ["auth", "authentication"],
    ["social", "social"],
    ["build", "ci_cd"],
    ["deploy", "deployment"],
  ];

  for (const [token, moduleName] of dictionary) {
    if (text.includes(token) || normalizedSource.includes(token)) {
      return moduleName;
    }
  }

  if (normalizedSource.includes("sentry")) return "application";
  if (normalizedSource.includes("datadog")) return "infrastructure";
  if (normalizedSource.includes("railway")) return "platform";
  if (normalizedSource.includes("github")) return "ci_cd";
  return "general";
}

function inferService(source, payload = {}) {
  const normalizedSource = toLowerText(source);
  if (normalizedSource.includes("sentry")) return "flutter_app";
  if (normalizedSource.includes("datadog")) return "backend_api";
  if (normalizedSource.includes("railway")) return "railway_service";
  if (normalizedSource.includes("github")) return "github_actions";
  if (payload?.service) return String(payload.service);
  return "maslaki";
}

function defaultMitigation(moduleName) {
  switch (moduleName) {
    case "payments":
      return "راجع بوابة الدفع وسجل المعاملة ثم أوقف المحاولات المتكررة إلى حين تحديد السبب.";
    case "database":
      return "راجع اتصال قاعدة البيانات والاستعلامات البطيئة وأي ترحيل حديث قبل إعادة المحاولة.";
    case "ci_cd":
      return "راجع آخر تغييرات النشر وسجل البناء وحدد أول خطوة فاشلة قبل أي تراجع.";
    case "notifications":
      return "راجع مزود الإشعارات والرموز غير الصالحة ومعدل أخطاء الإرسال قبل إعادة المحاولة.";
    default:
      return "راجع السجلات المرتبطة واتبع دليل التشغيل المخصص للخدمة مع إبقاء التغيير قابلاً للتراجع.";
  }
}

function defaultLongFix(moduleName) {
  switch (moduleName) {
    case "payments":
      return "أضف مراقبة للمعاملات وحدوداً واضحة لإعادة المحاولة مع حماية عدم تكرار التنفيذ.";
    case "database":
      return "حسّن فهارس واستعلامات قاعدة البيانات واربطها بفحوصات الجاهزية والصحة.";
    case "ci_cd":
      return "أضف بوابات تحقق قبل النشر واختبارات إصدار واضحة وسياسة تراجع آمنة.";
    default:
      return "أصلح السبب الجذري وأضف مراقبة واختبار منع تكرار ومعالجة واضحة لحالات الفشل.";
  }
}

export function classifyIncident({
  source = "unknown",
  title = "",
  summary = "",
  payload = {},
  logs = [],
} = {}) {
  const text = [
    source,
    title,
    summary,
    JSON.stringify(payload || {}),
    Array.isArray(logs) ? logs.join("\n") : "",
  ]
    .join("\n")
    .toLowerCase();

  const severity = normalizeSeverity(inferSeverity(text));
  const riskLevel = normalizeRiskLevel(inferRisk(severity, text));
  const affectedModule = inferModule(text, source);
  const affectedService = inferService(source, payload);

  const symptoms = [];
  if (text.includes("timeout") || text.includes("latency")) symptoms.push("بطء أو انتهاء مهلة الاستجابة");
  if (text.includes("error") || text.includes("exception")) symptoms.push("ارتفاع معدل الأخطاء");
  if (text.includes("payment")) symptoms.push("تعطل أو فشل في عملية الدفع");
  if (text.includes("database")) symptoms.push("مشكلة في قاعدة البيانات أو الاتصال");
  if (symptoms.length === 0) symptoms.push("سلوك غير طبيعي يحتاج إلى مراجعة");

  const evidence = [
    `source:${source || "unknown"}`,
    `module:${affectedModule}`,
    `service:${affectedService}`,
  ];

  return {
    severity,
    affected_service: affectedService,
    affected_module: affectedModule,
    symptoms,
    evidence,
    probable_root_cause:
      "السبب المرجح يحتاج إلى تأكيد من السجلات والقياسات المرتبطة قبل تنفيذ أي إجراء.",
    immediate_mitigation: defaultMitigation(affectedModule),
    long_term_fix: defaultLongFix(affectedModule),
    safe_auto_actions: ["create_github_issue", "notify_admin"],
    requires_human_approval:
      riskLevel === "low"
        ? []
        : ["restart_service", "rollback_service", "disable_feature_flag"],
    recommended_github_issue_title: `[${severity}] ${title || "Incident in Maslaki"}`,
    recommended_github_issue_body:
      "Auto-generated incident issue from AI DEV SUPPORT with redacted evidence.",
    recommended_code_fix_prompt:
      "Diagnose the redacted incident, propose the safest low-risk fix, add tests, open PR without merge/deploy.",
    customer_message_ar:
      "نعمل على معالجة الخلل ومراقبة الخدمة، ولا يلزم المستخدم اتخاذ إجراء حالياً.",
    admin_message_ar:
      "تم اكتشاف حادثة تشغيلية. راجع AI DEV SUPPORT للتفاصيل والإجراء الآمن المقترح.",
    risk_level: riskLevel,
  };
}
