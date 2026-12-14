import { TAXI_RIDE_CATEGORIES, normalizeRideCategory } from "./taxi.categories.js";
function toNumber(value) {
  const n = Number(value);
  return Number.isFinite(n) ? n : null;
}

function toInt(value) {
  const n = Number(value);
  return Number.isInteger(n) ? n : null;
}

function toBool(value) {
  if (typeof value === "boolean") return value;
  if (typeof value === "string") {
    const normalized = value.trim().toLowerCase();
    if (["1", "true", "yes"].includes(normalized)) return true;
    if (["0", "false", "no"].includes(normalized)) return false;
  }
  return null;
}

function hasText(value, max = 240) {
  return typeof value === "string" && value.trim().length > 0 && value.trim().length <= max;
}

function optionalText(value, max = 1000) {
  return (
    value === undefined ||
    value === null ||
    (typeof value === "string" && value.trim().length <= max)
  );
}

function resolveCoordinate(body, keys = []) {
  for (const key of keys) {
    const n = toNumber(body?.[key]);
    if (n != null) return n;
  }
  return null;
}

function resolveNestedCoordinate(body, nestedKey, keys = []) {
  const nested = body?.[nestedKey];
  for (const key of keys) {
    const n = toNumber(nested?.[key]);
    if (n != null) return n;
  }
  return null;
}

const MIN_RIDE_FARE_IQD = 1500;
const MAX_TAXI_RADIUS_M = 15000;

export function validateRideId(paramValue) {
  const rideId = toInt(paramValue);
  if (!rideId || rideId <= 0) {
    return { ok: false, errors: ["rideId"] };
  }
  return { ok: true, value: rideId, errors: [] };
}

export function validateBidId(paramValue) {
  const bidId = toInt(paramValue);
  if (!bidId || bidId <= 0) {
    return { ok: false, errors: ["bidId"] };
  }
  return { ok: true, value: bidId, errors: [] };
}

export function validateCreateRide(body) {
  const errors = {};

  const pickupLatitude =
    resolveCoordinate(body, ["pickupLatitude", "pickupLat"]) ??
    resolveNestedCoordinate(body, "pickup", ["latitude", "lat"]);
  const pickupLongitude =
    resolveCoordinate(body, ["pickupLongitude", "pickupLng", "pickupLongitude"]) ??
    resolveNestedCoordinate(body, "pickup", ["longitude", "lng", "lon"]);

  const dropoffLatitude =
    resolveCoordinate(body, ["dropoffLatitude", "dropoffLat"]) ??
    resolveNestedCoordinate(body, "dropoff", ["latitude", "lat"]);
  const dropoffLongitude =
    resolveCoordinate(body, ["dropoffLongitude", "dropoffLng", "dropoffLongitude"]) ??
    resolveNestedCoordinate(body, "dropoff", ["longitude", "lng", "lon"]);

  const pickupLabel =
    typeof body?.pickupLabel === "string"
      ? body.pickupLabel
      : typeof body?.pickup?.label === "string"
      ? body.pickup.label
      : "";

  const dropoffLabel =
    typeof body?.dropoffLabel === "string"
      ? body.dropoffLabel
      : typeof body?.dropoff?.label === "string"
      ? body.dropoff.label
      : "";

  const proposedFareIqd = toInt(body?.proposedFareIqd);
  const searchRadiusM = toInt(body?.searchRadiusM ?? MAX_TAXI_RADIUS_M);
  const couponCodeRaw =
    body?.couponCode == null ? "" : String(body.couponCode).trim().toUpperCase();
  const scheduleModeRaw = String(body?.scheduleMode || "now")
    .trim()
    .toLowerCase();
  const scheduleMode = scheduleModeRaw === "scheduled" ? "scheduled" : "now";
  const scheduledRideId =
    body?.scheduledRideId == null ? null : toInt(body?.scheduledRideId);
  const scheduledForRaw = body?.scheduledFor;
  const scheduledForDate = scheduledForRaw ? new Date(scheduledForRaw) : null;

  if (pickupLatitude == null || pickupLatitude < -90 || pickupLatitude > 90) {
    errors.pickupLatitude = "SELECT_LOCATION";
  }
  if (pickupLongitude == null || pickupLongitude < -180 || pickupLongitude > 180) {
    errors.pickupLongitude = "SELECT_LOCATION";
  }
  if (dropoffLatitude == null || dropoffLatitude < -90 || dropoffLatitude > 90) {
    errors.dropoffLatitude = "SELECT_LOCATION";
  }
  if (dropoffLongitude == null || dropoffLongitude < -180 || dropoffLongitude > 180) {
    errors.dropoffLongitude = "SELECT_LOCATION";
  }

  if (!hasText(pickupLabel, 240)) errors.pickupLabel = "REQUIRED";
  if (!hasText(dropoffLabel, 240)) errors.dropoffLabel = "REQUIRED";

  if (
    proposedFareIqd == null ||
    proposedFareIqd < MIN_RIDE_FARE_IQD ||
    proposedFareIqd > 5000000
  ) {
    errors.proposedFareIqd = "INVALID_NUMBER";
  }

  if (searchRadiusM == null || searchRadiusM < 500 || searchRadiusM > MAX_TAXI_RADIUS_M) {
    errors.searchRadiusM = "INVALID_NUMBER";
  }

  if (!optionalText(body?.note, 1000)) errors.note = "TOO_LONG";
  if (couponCodeRaw && !hasText(couponCodeRaw, 64)) errors.couponCode = "INVALID_FORMAT";
  if (body?.scheduledRideId != null && (!scheduledRideId || scheduledRideId <= 0)) {
    errors.scheduledRideId = "INVALID_NUMBER";
  }
  const rideCategoryRaw = body?.rideCategory == null ? "regular" : String(body.rideCategory).trim().toLowerCase();
  if (!TAXI_RIDE_CATEGORIES.includes(rideCategoryRaw)) errors.rideCategory = "INVALID_OPTION";
  if (scheduleMode === "scheduled") {
    if (!scheduledForDate || Number.isNaN(scheduledForDate.getTime())) {
      errors.scheduledFor = "INVALID_DATE";
    } else if (scheduledForDate.getTime() <= Date.now()) {
      errors.scheduledFor = "TIME_IN_PAST";
    }
  }

  return {
    ok: Object.keys(errors).length === 0,
    errors,
    value: {
      pickupLatitude,
      pickupLongitude,
      dropoffLatitude,
      dropoffLongitude,
      pickupLabel: String(pickupLabel || "").trim(),
      dropoffLabel: String(dropoffLabel || "").trim(),
      proposedFareIqd,
      searchRadiusM,
      note: body?.note == null ? null : String(body.note).trim(),
      couponCode: couponCodeRaw || null,
      rideCategory: rideCategoryRaw,
      scheduleMode,
      scheduledRideId,
      scheduledFor:
        scheduleMode === "scheduled" && scheduledForDate
          ? scheduledForDate.toISOString()
          : null,
    },
  };
}

export function validateCaptainPresence(body) {
  const errors = [];

  const isOnline = toBool(body?.isOnline);
  const latitude = resolveCoordinate(body, ["latitude", "lat"]);
  const longitude = resolveCoordinate(body, ["longitude", "lng", "lon"]);
  const headingDeg = resolveCoordinate(body, ["headingDeg", "heading"]);
  const speedKmh = resolveCoordinate(body, ["speedKmh", "speed"]);
  const accuracyM = resolveCoordinate(body, ["accuracyM", "accuracy"]);
  const radiusM = toInt(body?.radiusM ?? MAX_TAXI_RADIUS_M);

  if (isOnline == null) errors.push("isOnline");

  if (isOnline === true) {
    if (latitude == null || latitude < -90 || latitude > 90) errors.push("latitude");
    if (longitude == null || longitude < -180 || longitude > 180) errors.push("longitude");
  }

  if (headingDeg != null && (headingDeg < 0 || headingDeg > 360)) errors.push("headingDeg");
  if (speedKmh != null && (speedKmh < 0 || speedKmh > 300)) errors.push("speedKmh");
  if (accuracyM != null && (accuracyM < 0 || accuracyM > 5000)) errors.push("accuracyM");

  if (radiusM == null || radiusM < 500 || radiusM > MAX_TAXI_RADIUS_M) errors.push("radiusM");

  return {
    ok: errors.length === 0,
    errors,
    value: {
      isOnline,
      latitude,
      longitude,
      headingDeg,
      speedKmh,
      accuracyM,
      radiusM,
    },
  };
}

export function validateNearbyQuery(query) {
  const errors = [];

  const radiusM = toInt(query?.radiusM ?? MAX_TAXI_RADIUS_M);
  const limit = toInt(query?.limit ?? 40);

  if (radiusM == null || radiusM < 500 || radiusM > MAX_TAXI_RADIUS_M) errors.push("radiusM");
  if (limit == null || limit < 1 || limit > 200) errors.push("limit");

  return {
    ok: errors.length === 0,
    errors,
    value: {
      radiusM,
      limit,
    },
  };
}

export function validateNearbyCaptainsQuery(query) {
  const errors = {};
  const latitude = toNumber(query?.latitude ?? query?.lat);
  const longitude = toNumber(query?.longitude ?? query?.lng ?? query?.lon);
  const radiusM = toInt(query?.radiusM ?? MAX_TAXI_RADIUS_M);
  const limit = toInt(query?.limit ?? 60);

  if (latitude == null || latitude < -90 || latitude > 90) {
    errors.latitude = "SELECT_LOCATION";
  }
  if (longitude == null || longitude < -180 || longitude > 180) {
    errors.longitude = "SELECT_LOCATION";
  }
  if (radiusM == null || radiusM < 500 || radiusM > MAX_TAXI_RADIUS_M) {
    errors.radiusM = "INVALID_NUMBER";
  }
  if (limit == null || limit < 1 || limit > 200) {
    errors.limit = "INVALID_NUMBER";
  }

  return {
    ok: Object.keys(errors).length === 0,
    errors,
    value: {
      latitude,
      longitude,
      radiusM,
      limit,
      rideCategory:
        query?.rideCategory == null || query.rideCategory === ""
          ? null
          : normalizeRideCategory(query.rideCategory),
    },
  };
}

export function validateCreateBid(body) {
  const errors = {};
  const offeredFareIqd = toInt(body?.offeredFareIqd);
  const etaMinutes = body?.etaMinutes == null ? null : toInt(body?.etaMinutes);

  if (offeredFareIqd == null || offeredFareIqd <= 0 || offeredFareIqd > 5000000) {
    errors.offeredFareIqd = "INVALID_NUMBER";
  }

  if (etaMinutes != null && (etaMinutes < 1 || etaMinutes > 180)) {
    errors.etaMinutes = "INVALID_NUMBER";
  }

  if (!optionalText(body?.note, 500)) errors.note = "TOO_LONG";

  return {
    ok: Object.keys(errors).length === 0,
    errors,
    value: {
      offeredFareIqd,
      etaMinutes,
      note: body?.note == null ? null : String(body.note).trim(),
    },
  };
}

export function validateRaiseRideFare(body) {
  const errors = {};
  const proposedFareIqd = toInt(
    body?.proposedFareIqd ?? body?.fareIqd ?? body?.raisedFareIqd
  );

  if (
    proposedFareIqd == null ||
    proposedFareIqd < MIN_RIDE_FARE_IQD ||
    proposedFareIqd > 5000000
  ) {
    errors.proposedFareIqd = "INVALID_NUMBER";
  }

  return {
    ok: Object.keys(errors).length === 0,
    errors,
    value: {
      proposedFareIqd,
    },
  };
}

export function validateLocationUpdate(body) {
  const errors = [];

  const latitude = resolveCoordinate(body, ["latitude", "lat"]);
  const longitude = resolveCoordinate(body, ["longitude", "lng", "lon"]);
  const headingDeg = resolveCoordinate(body, ["headingDeg", "heading"]);
  const speedKmh = resolveCoordinate(body, ["speedKmh", "speed"]);
  const accuracyM = resolveCoordinate(body, ["accuracyM", "accuracy"]);

  if (latitude == null || latitude < -90 || latitude > 90) errors.push("latitude");
  if (longitude == null || longitude < -180 || longitude > 180) errors.push("longitude");

  if (headingDeg != null && (headingDeg < 0 || headingDeg > 360)) errors.push("headingDeg");
  if (speedKmh != null && (speedKmh < 0 || speedKmh > 300)) errors.push("speedKmh");
  if (accuracyM != null && (accuracyM < 0 || accuracyM > 5000)) errors.push("accuracyM");

  return {
    ok: errors.length === 0,
    errors,
    value: {
      latitude,
      longitude,
      headingDeg,
      speedKmh,
      accuracyM,
    },
  };
}

export function validateHistoryQuery(query) {
  const errors = [];
  const limit = toInt(query?.limit ?? 20);
  const periodRaw = String(query?.period ?? "month").trim().toLowerCase();
  const period = ["day", "week", "month", "all"].includes(periodRaw)
    ? periodRaw
    : "month";

  if (limit == null || limit < 1 || limit > 200) {
    errors.push("limit");
  }

  return {
    ok: errors.length === 0,
    errors,
    value: {
      period,
      limit,
    },
  };
}

export function validateCaptainProfileEditRequest(body) {
  const errors = {};
  const requestedChanges =
    body?.requestedChanges && typeof body.requestedChanges === "object"
      ? body.requestedChanges
      : {};
  const captainNote = body?.captainNote;

  if (
    requestedChanges == null ||
    typeof requestedChanges !== "object" ||
    Array.isArray(requestedChanges)
  ) {
    errors.requestedChanges = "REQUIRED";
  } else if (Object.keys(requestedChanges).length === 0) {
    errors.requestedChanges = "REQUIRED";
  }

  if (
    captainNote !== undefined &&
    captainNote !== null &&
    (typeof captainNote !== "string" || captainNote.trim().length > 1200)
  ) {
    errors.captainNote = "TOO_LONG";
  }

  return {
    ok: Object.keys(errors).length === 0,
    errors,
    value: {
      requestedChanges,
      captainNote:
        typeof captainNote === "string" ? captainNote.trim() : null,
    },
  };
}

export function validateFriendRideShareBody(body) {
  const raw = Array.isArray(body?.friendUserIds) ? body.friendUserIds : null;
  if (!raw || raw.length > 30) {
    return { ok: false, errors: ["friendUserIds"] };
  }

  const ids = [...new Set(raw.map((item) => toInt(item)).filter((item) => item && item > 0))];
  if (ids.length !== raw.length) {
    return { ok: false, errors: ["friendUserIds"] };
  }

  return {
    ok: true,
    errors: [],
    value: {
      friendUserIds: ids,
    },
  };
}

export function validateCounterOffer(body) {
  const errors = {};
  const offeredFareIqd = toInt(body?.offeredFareIqd);

  if (offeredFareIqd == null || offeredFareIqd <= 0 || offeredFareIqd > 5000000) {
    errors.offeredFareIqd = "INVALID_NUMBER";
  }
  if (!optionalText(body?.note, 500)) {
    errors.note = "TOO_LONG";
  }

  return {
    ok: Object.keys(errors).length === 0,
    errors,
    value: {
      offeredFareIqd,
      note: body?.note == null ? null : String(body.note).trim(),
    },
  };
}

export function validateRideRating(body) {
  const errors = {};
  const rating = toInt(body?.rating);
  const review = body?.review;

  if (rating == null || rating < 1 || rating > 5) {
    errors.rating = "SELECT_OPTION";
  }

  if (
    review !== undefined &&
    review !== null &&
    (typeof review !== "string" || review.trim().length > 1000)
  ) {
    errors.review = "TOO_LONG";
  }

  return {
    ok: Object.keys(errors).length === 0,
    errors,
    value: {
      rating,
      review: typeof review === "string" ? review.trim() : null,
    },
  };
}

export function validateRideChatMessage(body) {
  const errors = {};
  const messageText = typeof body?.messageText === "string" ? body.messageText.trim() : "";

  if (!messageText) {
    errors.messageText = "MESSAGE_REQUIRED";
  } else if (messageText.length > 1200) {
    errors.messageText = "TOO_LONG";
  }

  return {
    ok: Object.keys(errors).length === 0,
    errors,
    value: { messageText },
  };
}

export function validateRideChatQuery(query) {
  const errors = [];
  const limit = toInt(query?.limit ?? 120);
  if (limit == null || limit < 1 || limit > 400) {
    errors.push("limit");
  }
  return {
    ok: errors.length === 0,
    errors,
    value: {
      limit: limit ?? 120,
    },
  };
}

export function validateRideCallSignal(body) {
  const errors = [];
  const sessionId =
    body?.sessionId == null ? null : toInt(body?.sessionId);
  const signalType = String(body?.signalType || "").trim().toLowerCase();
  const signalPayload =
    body?.signalPayload && typeof body.signalPayload === "object"
      ? body.signalPayload
      : null;

  const allowedTypes = new Set([
    "offer",
    "answer",
    "ice",
    "ringing",
    "accept",
    "hangup",
    "decline",
  ]);

  if (!allowedTypes.has(signalType)) {
    errors.push("signalType");
  }

  if (sessionId != null && sessionId <= 0) {
    errors.push("sessionId");
  }

  if (["offer", "answer"].includes(signalType)) {
    const sdp = String(signalPayload?.sdp || "").trim();
    const sdpType = String(signalPayload?.type || "").trim().toLowerCase();
    if (!sdp || sdp.length < 10) errors.push("signalPayload.sdp");
    if (!["offer", "answer"].includes(sdpType)) errors.push("signalPayload.type");
  }

  if (signalType === "ice") {
    const candidate = String(signalPayload?.candidate || "").trim();
    if (!candidate) errors.push("signalPayload.candidate");
  }

  return {
    ok: errors.length === 0,
    errors,
    value: {
      sessionId,
      signalType,
      signalPayload,
    },
  };
}

export function validateRideCallEnd(body) {
  const errors = [];
  const reasonRaw = body?.reason;
  const statusRaw = String(body?.status || "ended").trim().toLowerCase();
  const status = ["ended", "declined", "missed"].includes(statusRaw)
    ? statusRaw
    : "ended";

  if (
    reasonRaw !== undefined &&
    reasonRaw !== null &&
    (typeof reasonRaw !== "string" || reasonRaw.trim().length > 200)
  ) {
    errors.push("reason");
  }

  if (!["ended", "declined", "missed"].includes(status)) {
    errors.push("status");
  }

  return {
    ok: errors.length === 0,
    errors,
    value: {
      reason: typeof reasonRaw === "string" ? reasonRaw.trim() : null,
      status,
    },
  };
}

export function validateRideCallStateQuery(query) {
  const errors = [];
  const signalLimit = toInt(query?.signalLimit ?? 160);
  if (signalLimit == null || signalLimit < 1 || signalLimit > 800) {
    errors.push("signalLimit");
  }
  return {
    ok: errors.length === 0,
    errors,
    value: {
      signalLimit: signalLimit ?? 160,
    },
  };
}

/**
 * سبب الإلغاء إلزامي (المرحلة 1): يجب اختيار reasonCode. عند اختيار "other"
 * يصبح reasonText إلزامياً. لا نفرض قائمة أكواد صلبة في الخادم حتى يبقى التطبيق
 * حراً في تصنيفاته، لكن نضمن اختيار سبب فعلي.
 */
export function validateCancelReason(body) {
  const errors = {};
  const reasonCode =
    typeof body?.reasonCode === "string" ? body.reasonCode.trim() : "";
  const reasonText =
    typeof body?.reasonText === "string" ? body.reasonText.trim() : "";

  if (!reasonCode) {
    errors.reasonCode = "SELECT_OPTION";
  } else if (reasonCode.length > 64) {
    errors.reasonCode = "TOO_LONG";
  }

  if (reasonText.length > 500) {
    errors.reasonText = "TOO_LONG";
  }

  if (reasonCode.toLowerCase() === "other" && !reasonText) {
    errors.reasonText = "REQUIRED";
  }

  return {
    ok: Object.keys(errors).length === 0,
    errors,
    value: {
      reasonCode: reasonCode || null,
      reasonText: reasonText || null,
    },
  };
}

/**
 * فتح حالة طارئة/طلب مساعدة على الرحلة. category اختياري (افتراضي safety)
 * والرسالة اختيارية.
 */
export function validateRideEmergency(body) {
  const errors = {};
  const category =
    typeof body?.category === "string" && body.category.trim()
      ? body.category.trim()
      : "safety";
  const message =
    typeof body?.message === "string" ? body.message.trim() : "";

  if (category.length > 48) {
    errors.category = "TOO_LONG";
  }
  if (message.length > 1000) {
    errors.message = "TOO_LONG";
  }

  return {
    ok: Object.keys(errors).length === 0,
    errors,
    value: {
      category,
      message: message || null,
    },
  };
}

/**
 * إلغاء طارئ إداري: السبب إلزامي، ودعم اختياري لمُوافِق ثانٍ.
 */
export function validateEmergencyCancel(body) {
  const errors = {};
  const reasonText =
    typeof body?.reasonText === "string" ? body.reasonText.trim() : "";
  const secondApproverUserId =
    body?.secondApproverUserId === undefined ||
    body?.secondApproverUserId === null ||
    body?.secondApproverUserId === ""
      ? null
      : toInt(body.secondApproverUserId);

  if (!reasonText) {
    errors.reasonText = "REQUIRED";
  } else if (reasonText.length < 3) {
    errors.reasonText = "TOO_SHORT";
  } else if (reasonText.length > 1000) {
    errors.reasonText = "TOO_LONG";
  }

  if (
    body?.secondApproverUserId !== undefined &&
    body?.secondApproverUserId !== null &&
    body?.secondApproverUserId !== "" &&
    (secondApproverUserId == null || secondApproverUserId <= 0)
  ) {
    errors.secondApproverUserId = "INVALID";
  }

  return {
    ok: Object.keys(errors).length === 0,
    errors,
    value: {
      reasonText: reasonText || null,
      secondApproverUserId,
    },
  };
}

