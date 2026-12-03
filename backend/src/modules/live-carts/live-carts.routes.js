import { Router } from "express";
import { requireAuth } from "../../shared/middleware/auth.middleware.js";
import { requireCustomer } from "../../shared/middleware/customer.middleware.js";
import { createRateLimiter } from "../../shared/middleware/rate-limit.middleware.js";
import * as c from "./live-carts.controller.js";

export const liveCartsRouter = Router();

liveCartsRouter.put(
  "/me",
  requireAuth,
  requireCustomer,
  createRateLimiter({ windowMs: 60_000, maxRequests: 60, keyPrefix: "live-cart" }),
  c.sync
);
