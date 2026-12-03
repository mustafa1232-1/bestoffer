import { auditContextFromReq, recordAudit } from "../security/audit.service.js";
import * as service from "./live-carts.service.js";
import { parseId, validateAdminList, validateSync } from "./live-carts.validators.js";

function invalid(res, fields) {
  return res.status(400).json({ message: "VALIDATION_ERROR", fields });
}

export async function sync(req, res, next) {
  try {
    const v = validateSync(req.body);
    if (!v.ok) return invalid(res, v.errors);
    return res.json(await service.syncCustomerCart(req.userId, v.value));
  } catch (error) {
    return next(error);
  }
}

export async function adminList(req, res, next) {
  try {
    return res.json(await service.listForStaff(validateAdminList(req.query), req.userId));
  } catch (error) {
    return next(error);
  }
}

export async function adminStats(req, res, next) {
  try {
    const days = Math.max(1, Math.min(90, Math.trunc(Number(req.query?.days)) || 14));
    return res.json(await service.statsForStaff(days));
  } catch (error) {
    return next(error);
  }
}

export async function adminDetail(req, res, next) {
  try {
    const cartId = parseId(req.params.cartId);
    if (!cartId) return invalid(res, ["cartId"]);
    return res.json({ cart: await service.getForStaff(cartId, req.userId) });
  } catch (error) {
    return next(error);
  }
}

export async function adminHandle(req, res, next) {
  try {
    const cartId = parseId(req.params.cartId);
    if (!cartId || typeof req.body?.handled !== "boolean") {
      return invalid(res, ["handled"]);
    }
    const handled = req.body.handled;
    const cart = await service.setHandling({
      cartId,
      actorUserId: Number(req.userId),
      isSuperAdmin: req.userIsSuperAdmin === true,
      handled,
    });
    void recordAudit({
      ...auditContextFromReq(req),
      actionKey: handled ? "live_carts.handle" : "live_carts.release",
      summary: handled ? "متابعة سلة مباشرة" : "ترك متابعة سلة مباشرة",
      targetType: "live_cart",
      targetId: cartId,
      permissionKey: "orders.live_carts.read",
    });
    return res.json({ cart });
  } catch (error) {
    return next(error);
  }
}
