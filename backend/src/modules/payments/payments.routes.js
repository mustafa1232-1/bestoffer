import { Router } from "express";

import { requireAdmin } from "../../shared/middleware/admin.middleware.js";
import { requireAuth } from "../../shared/middleware/auth.middleware.js";
import { requireCustomer } from "../../shared/middleware/customer.middleware.js";
import { createRateLimiter } from "../../shared/middleware/rate-limit.middleware.js";
import * as c from "./payments.controller.js";

export const paymentsRouter = Router();

const startLimit = createRateLimiter({ windowMs: 60 * 1000, maxRequests: 10, keyPrefix: "payments-start" });
const readLimit = createRateLimiter({ windowMs: 60 * 1000, maxRequests: 90, keyPrefix: "payments-read" });
const callbackLimit = createRateLimiter({ windowMs: 60 * 1000, maxRequests: 300, keyPrefix: "payments-fib-callback" });

// FIB server-to-server callback (no user session; gated by the per-payment token).
paymentsRouter.post("/fib/callback/:publicId/:token", callbackLimit, c.fibCallback);
// Where FIB's card page sends the customer back (public, shows "return to the app").
paymentsRouter.get("/card/return/:publicId", callbackLimit, c.cardReturn);
// ZainCash: where its hosted page sends the customer back (?token=JWT), and the
// production webhook ({ webhook_token }). Both only trigger a re-check.
paymentsRouter.get("/zaincash/return/:publicId", callbackLimit, c.zaincashReturn);
paymentsRouter.post("/zaincash/webhook", callbackLimit, c.zaincashWebhook);

paymentsRouter.get("/methods", requireAuth, c.methods);
paymentsRouter.post("/checkout", requireAuth, requireCustomer, startLimit, c.startCheckout);
paymentsRouter.get("/checkout/:publicId", requireAuth, requireCustomer, readLimit, c.getCheckout);
paymentsRouter.post("/checkout/:publicId/cancel", requireAuth, requireCustomer, readLimit, c.cancelCheckout);

paymentsRouter.get("/admin/checkouts", requireAuth, requireAdmin, c.adminList);
paymentsRouter.post("/admin/checkouts/:publicId/sync", requireAuth, requireAdmin, c.adminSync);
