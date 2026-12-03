/**
 * «توصيل الأغراض» (parcel delivery). A customer sends an item to someone:
 * photo, item name, their own address and the recipient's address and phone.
 * Every approved courier sees the open requests in the delivery app; the first
 * to accept carries it: accepted -> picked_up -> delivered. A customer may
 * cancel while nobody has accepted yet.
 *
 * Flat price: 1000 IQD delivery + 500 IQD service = 1500, paid in cash to the
 * courier at pickup. Each step is one guarded UPDATE, so two couriers pressing
 * «قبول» together can never both get the same parcel.
 *
 * Mounted at /api/parcels (customers), /api/delivery/parcels (couriers, the
 * delivery surface) and /api/admin/parcels (back office, read only).
 */
import { Router } from "express";

import { q } from "../../config/db.js";
import { requireAuth } from "../../shared/middleware/auth.middleware.js";
import { requireBackoffice } from "../../shared/middleware/backoffice.middleware.js";
import { requireCustomer } from "../../shared/middleware/customer.middleware.js";
import { requireDeliveryAgent } from "../../shared/middleware/delivery-agent.middleware.js";
import { createRateLimiter } from "../../shared/middleware/rate-limit.middleware.js";
import { AppError } from "../../shared/utils/errors.js";
import { buildUploadedFileUrl, imageUpload } from "../../shared/utils/upload.js";
import { createManyNotifications, createNotification } from "../notifications/notifications.repo.js";

export const PARCEL_DELIVERY_FEE = 1000;
export const PARCEL_SERVICE_FEE = 500;
export const PARCEL_STATUSES = Object.freeze(["pending", "accepted", "picked_up", "delivered", "cancelled"]);
/** Open requests one customer may have at once. */
export const MAX_OPEN_PER_CUSTOMER = 3;
/** Parcels one courier may carry at once. */
export const MAX_ACTIVE_PER_COURIER = 3;

const STATUS_TEXT = {
  pending: "بانتظار مندوب",
  accepted: "المندوب بالطريق لاستلام الغرض",
  picked_up: "تم استلام الغرض وهو بالطريق",
  delivered: "تم التوصيل",
  cancelled: "ملغي",
};

const bad = (field) => {
  throw new AppError("VALIDATION_ERROR", { status: 400, details: { field } });
};
const text = (value, max) => String(value ?? "").replace(/\s+/g, " ").trim().slice(0, max);

/** Iraqi mobile numbers as people type them: 07xxxxxxxxx, +9647…, 9647…. */
export function normalizeParcelPhone(value) {
  const digits = String(value ?? "").replace(/[^\d]/g, "");
  if (/^9647\d{9}$/.test(digits)) return `0${digits.slice(3)}`;
  if (/^07\d{9}$/.test(digits)) return digits;
  if (/^7\d{9}$/.test(digits)) return `0${digits}`;
  return null;
}

/** A clean request body, or VALIDATION_ERROR naming the first bad field. */
export function validateParcelInput(body = {}) {
  const src = body && typeof body === "object" ? body : {};
  const itemName = text(src.itemName, 120);
  if (itemName.length < 2) bad("itemName");
  const pickupAddress = text(src.pickupAddress, 300);
  if (pickupAddress.length < 4) bad("pickupAddress");
  const dropoffAddress = text(src.dropoffAddress, 300);
  if (dropoffAddress.length < 4) bad("dropoffAddress");
  const recipientName = text(src.recipientName, 80);
  if (recipientName.length < 2) bad("recipientName");
  const recipientPhone = normalizeParcelPhone(src.recipientPhone);
  if (!recipientPhone) bad("recipientPhone");
  let pickupPhone = null;
  if (text(src.pickupPhone, 20)) {
    pickupPhone = normalizeParcelPhone(src.pickupPhone);
    if (!pickupPhone) bad("pickupPhone");
  }
  return {
    itemName,
    itemNote: text(src.itemNote, 300) || null,
    pickupAddress,
    pickupPhone,
    dropoffAddress,
    recipientName,
    recipientPhone,
  };
}

export const parcelPrice = () => ({
  deliveryFee: PARCEL_DELIVERY_FEE,
  serviceFee: PARCEL_SERVICE_FEE,
  total: PARCEL_DELIVERY_FEE + PARCEL_SERVICE_FEE,
});

/** What a parcel looks like on the wire. Couriers see phones only once it is theirs. */
export function presentParcel(row, { viewer = "customer" } = {}) {
  if (!row) return null;
  const mineAsCourier = viewer === "courier-own";
  const showContacts = viewer === "customer" || viewer === "admin" || mineAsCourier;
  return {
    id: Number(row.id),
    status: row.status,
    statusText: STATUS_TEXT[row.status] || row.status,
    itemName: row.item_name,
    itemNote: row.item_note || null,
    imageUrl: row.image_url || null,
    pickupAddress: row.pickup_address,
    dropoffAddress: row.dropoff_address,
    recipientName: row.recipient_name,
    ...(showContacts
      ? {
          recipientPhone: row.recipient_phone,
          pickupPhone: row.pickup_phone || row.customer_phone || null,
        }
      : {}),
    customerName: row.customer_name || null,
    courier: row.courier_user_id
      ? {
          userId: Number(row.courier_user_id),
          name: row.courier_name || null,
          ...(viewer === "customer" || viewer === "admin" ? { phone: row.courier_phone || null } : {}),
        }
      : null,
    deliveryFee: Number(row.delivery_fee),
    serviceFee: Number(row.service_fee),
    total: Number(row.total),
    paymentMethod: "cash",
    createdAt: row.created_at,
    acceptedAt: row.accepted_at,
    pickedUpAt: row.picked_up_at,
    deliveredAt: row.delivered_at,
    cancelledAt: row.cancelled_at,
  };
}

const SELECT = `
  SELECT p.*, cu.full_name AS customer_name, cu.phone AS customer_phone,
         co.full_name AS courier_name, co.phone AS courier_phone
    FROM parcel_request p
    JOIN app_user cu ON cu.id = p.customer_user_id
    LEFT JOIN app_user co ON co.id = p.courier_user_id`;

async function readParcel(id) {
  const r = await q(`${SELECT} WHERE p.id = $1`, [id]);
  return r.rows[0] || null;
}

const idOf = (value) => {
  const n = Number(value);
  if (!Number.isSafeInteger(n) || n <= 0) throw new AppError("PARCEL_NOT_FOUND", { status: 404 });
  return n;
};

function notify(row) {
  return createNotification(row).catch((error) => {
    console.warn(JSON.stringify({ event: "parcel_notify_failed", code: error?.code || error?.message }));
  });
}

/** Approved, enabled couriers; the online ones when there are any. */
async function couriersToAlert() {
  const r = await q(
    `SELECT u.id,
            EXISTS (SELECT 1 FROM courier_presence cp
                     WHERE cp.courier_user_id = u.id AND cp.is_online = TRUE) AS online
       FROM app_user u
      WHERE u.role = 'delivery'
        AND u.delivery_account_approved = TRUE
        AND u.is_account_disabled = FALSE
        AND NOT EXISTS (SELECT 1 FROM taxi_captain_profile t WHERE t.user_id = u.id)
      LIMIT 500`
  );
  const online = r.rows.filter((x) => x.online);
  return (online.length ? online : r.rows).map((x) => Number(x.id));
}

// ---- customers

export async function createParcel(customerUserId, input, imageUrl = null) {
  const open = await q(
    `SELECT COUNT(*)::int AS n FROM parcel_request
      WHERE customer_user_id = $1 AND status IN ('pending','accepted','picked_up')`,
    [customerUserId]
  );
  if (open.rows[0].n >= MAX_OPEN_PER_CUSTOMER) {
    throw new AppError("PARCEL_TOO_MANY_OPEN", { status: 409 });
  }
  const price = parcelPrice();
  const r = await q(
    `INSERT INTO parcel_request
       (customer_user_id, item_name, item_note, image_url, pickup_address, pickup_phone,
        dropoff_address, recipient_name, recipient_phone, delivery_fee, service_fee, total)
     VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12) RETURNING id`,
    [
      customerUserId, input.itemName, input.itemNote, imageUrl, input.pickupAddress, input.pickupPhone,
      input.dropoffAddress, input.recipientName, input.recipientPhone,
      price.deliveryFee, price.serviceFee, price.total,
    ]
  );
  const row = await readParcel(Number(r.rows[0].id));
  const couriers = await couriersToAlert();
  if (couriers.length) {
    void createManyNotifications(
      couriers.map((userId) => ({
        userId,
        type: "parcel.request.created",
        title: "طلب توصيل أغراض جديد 📦",
        body: `${row.item_name}: ${row.pickup_address} ← ${row.dropoff_address} • ${price.total} د.ع`,
        payload: { parcelId: Number(row.id), entityId: Number(row.id), targetEntity: "parcel", target: "delivery_parcels", requiresAction: true },
      }))
    ).catch(() => {});
  }
  return presentParcel(row);
}

export async function listMyParcels(customerUserId) {
  const r = await q(`${SELECT} WHERE p.customer_user_id = $1 ORDER BY p.created_at DESC LIMIT 50`, [customerUserId]);
  return r.rows.map((row) => presentParcel(row));
}

export async function getMyParcel(customerUserId, parcelId) {
  const row = await readParcel(idOf(parcelId));
  if (!row || Number(row.customer_user_id) !== Number(customerUserId)) {
    throw new AppError("PARCEL_NOT_FOUND", { status: 404 });
  }
  return presentParcel(row);
}

export async function cancelMyParcel(customerUserId, parcelId, reason = "") {
  const id = idOf(parcelId);
  const r = await q(
    `UPDATE parcel_request
        SET status='cancelled', cancelled_at=NOW(), updated_at=NOW(), cancel_reason=NULLIF($3,'')
      WHERE id=$1 AND customer_user_id=$2 AND status='pending' RETURNING id`,
    [id, customerUserId, text(reason, 200)]
  );
  if (!r.rows[0]) {
    const row = await readParcel(id);
    if (!row || Number(row.customer_user_id) !== Number(customerUserId)) {
      throw new AppError("PARCEL_NOT_FOUND", { status: 404 });
    }
    throw new AppError("PARCEL_CANNOT_CANCEL", { status: 409 });
  }
  return presentParcel(await readParcel(id));
}

// ---- couriers

/** Open requests anyone may take, and the parcels this courier is carrying. */
export async function courierBoard(courierUserId) {
  const [open, mine] = await Promise.all([
    q(`${SELECT} WHERE p.status='pending' ORDER BY p.created_at ASC LIMIT 50`),
    q(`${SELECT} WHERE p.courier_user_id=$1 AND p.status IN ('accepted','picked_up') ORDER BY p.accepted_at ASC`, [courierUserId]),
  ]);
  return {
    open: open.rows.map((row) => presentParcel(row, { viewer: "courier" })),
    mine: mine.rows.map((row) => presentParcel(row, { viewer: "courier-own" })),
  };
}

export async function courierHistory(courierUserId) {
  const r = await q(
    `${SELECT} WHERE p.courier_user_id=$1 AND p.status='delivered' ORDER BY p.delivered_at DESC LIMIT 50`,
    [courierUserId]
  );
  return r.rows.map((row) => presentParcel(row, { viewer: "courier-own" }));
}

const NEXT = {
  accept: { from: "pending", to: "accepted", at: "accepted_at" },
  pickup: { from: "accepted", to: "picked_up", at: "picked_up_at" },
  deliver: { from: "picked_up", to: "delivered", at: "delivered_at" },
};

const CUSTOMER_TEXT = {
  accepted: (row) => ({
    title: "تم قبول طلب التوصيل 🛵",
    body: `${row.courier_name || "المندوب"} بالطريق لاستلام «${row.item_name}».`,
  }),
  picked_up: (row) => ({
    title: "استلم المندوب غرضك 📦",
    body: `«${row.item_name}» بالطريق إلى ${row.recipient_name}.`,
  }),
  delivered: (row) => ({
    title: "تم توصيل غرضك ✅",
    body: `وصل «${row.item_name}» إلى ${row.recipient_name}. شكراً لاستخدامك مسلكي.`,
  }),
};

export async function courierStep(courierUserId, parcelId, step) {
  const id = idOf(parcelId);
  const move = NEXT[step];
  if (!move) throw new AppError("PARCEL_STEP_INVALID", { status: 400 });
  let r;
  if (step === "accept") {
    r = await q(
      `UPDATE parcel_request
          SET status='accepted', courier_user_id=$2, accepted_at=NOW(), updated_at=NOW()
        WHERE id=$1 AND status='pending'
          AND (SELECT COUNT(*) FROM parcel_request x
                WHERE x.courier_user_id=$2 AND x.status IN ('accepted','picked_up')) < $3
        RETURNING id`,
      [id, courierUserId, MAX_ACTIVE_PER_COURIER]
    );
  } else {
    r = await q(
      `UPDATE parcel_request SET status=$3, ${move.at}=NOW(), updated_at=NOW()
        WHERE id=$1 AND courier_user_id=$2 AND status=$4 RETURNING id`,
      [id, courierUserId, move.to, move.from]
    );
  }
  if (!r.rows[0]) {
    const row = await readParcel(id);
    if (!row) throw new AppError("PARCEL_NOT_FOUND", { status: 404 });
    if (step === "accept" && row.status === "pending") throw new AppError("PARCEL_COURIER_BUSY", { status: 409 });
    if (step === "accept") throw new AppError("PARCEL_ALREADY_TAKEN", { status: 409 });
    if (Number(row.courier_user_id) !== Number(courierUserId)) throw new AppError("PARCEL_NOT_FOUND", { status: 404 });
    throw new AppError("PARCEL_STEP_INVALID", { status: 409 });
  }
  const row = await readParcel(id);
  const msg = CUSTOMER_TEXT[row.status]?.(row);
  if (msg) {
    void notify({
      userId: Number(row.customer_user_id),
      type: `parcel.request.${row.status}`,
      ...msg,
      payload: { parcelId: id, entityId: id, targetEntity: "parcel", target: "customer_parcel" },
    });
  }
  return presentParcel(row, { viewer: "courier-own" });
}

// ---- back office

export async function adminList({ status } = {}) {
  const filter = PARCEL_STATUSES.includes(status) ? status : null;
  const r = await q(
    `${SELECT} WHERE ($1::text IS NULL OR p.status = $1) ORDER BY p.created_at DESC LIMIT 200`,
    [filter]
  );
  return r.rows.map((row) => presentParcel(row, { viewer: "admin" }));
}

// ---- routes

const handle = (fn, status = 200) => async (req, res, next) => {
  try {
    return res.status(status).json(await fn(req));
  } catch (error) {
    return next(error);
  }
};

const createLimiter = createRateLimiter({ windowMs: 60 * 60 * 1000, maxRequests: 20, keyPrefix: "parcel-create" });

export const parcelsRouter = Router();
parcelsRouter.get("/price", (_req, res) => res.json(parcelPrice()));
parcelsRouter.use(requireAuth, requireCustomer);
parcelsRouter.get("/", handle(async (req) => ({ parcels: await listMyParcels(Number(req.userId)) })));
parcelsRouter.post(
  "/",
  createLimiter,
  imageUpload.single("imageFile"),
  handle(async (req) => {
    const input = validateParcelInput(req.body);
    const imageUrl = req.file ? buildUploadedFileUrl(req, req.file) : null;
    return { parcel: await createParcel(Number(req.userId), input, imageUrl) };
  }, 201)
);
parcelsRouter.get("/:parcelId(\\d+)", handle(async (req) => ({ parcel: await getMyParcel(Number(req.userId), req.params.parcelId) })));
parcelsRouter.post(
  "/:parcelId(\\d+)/cancel",
  handle(async (req) => ({ parcel: await cancelMyParcel(Number(req.userId), req.params.parcelId, req.body?.reason) }))
);

export const parcelsCourierRouter = Router();
parcelsCourierRouter.use(requireAuth, requireDeliveryAgent);
parcelsCourierRouter.get("/", handle((req) => courierBoard(Number(req.userId))));
parcelsCourierRouter.get("/history", handle(async (req) => ({ parcels: await courierHistory(Number(req.userId)) })));
for (const step of Object.keys(NEXT)) {
  const path = step === "pickup" ? "picked-up" : step === "deliver" ? "delivered" : "accept";
  parcelsCourierRouter.post(
    `/:parcelId(\\d+)/${path}`,
    handle(async (req) => ({ parcel: await courierStep(Number(req.userId), req.params.parcelId, step) }))
  );
}

export const parcelsAdminRouter = Router();
parcelsAdminRouter.use(requireAuth, requireBackoffice);
parcelsAdminRouter.get("/", handle(async (req) => ({ parcels: await adminList({ status: req.query.status }) })));
