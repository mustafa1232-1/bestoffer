/**
 * The «ألعاب مسلكي» banner on the customer home screen. Admins with
 * competitions.manage edit it (show/hide, texts, date, colour, which game it
 * opens, optionally a tournament); every signed-in user reads it.
 *
 * Stored as one platform_setting row (key below), merged over DEFAULTS so a
 * missing or partial row still renders the shipped banner.
 */
import { Router } from "express";

import { AppError } from "../../shared/utils/errors.js";
import { checkPermission } from "../security/permissions.service.js";
import { getSetting, upsertSetting } from "../settings/settings.repo.js";

export const HOME_BANNER_KEY = "games_home_banner";
export const HOME_BANNER_COLORS = Object.freeze(["emerald", "navy", "burgundy", "purple", "gold", "black"]);
export const HOME_BANNER_GAMES = Object.freeze(["all", "domino", "chathab", "knowledge"]);

export const HOME_BANNER_DEFAULTS = Object.freeze({
  enabled: true,
  title: "ألعاب مسلكي",
  subtitle: "تحدّ أصدقائك وعيش المنافسة",
  badge: "بطولة",
  date: "2026-11-30",
  color: "emerald",
  game: "all",
  eventId: null,
});

const text = (value, max) => String(value ?? "").replace(/\s+/g, " ").trim().slice(0, max);

/** A clean banner from any input; throws VALIDATION_ERROR on bad values. */
export function normalizeHomeBanner(input = {}, base = HOME_BANNER_DEFAULTS) {
  const src = input && typeof input === "object" ? input : {};
  const out = { ...HOME_BANNER_DEFAULTS, ...base };
  const bad = (field) => {
    throw new AppError("VALIDATION_ERROR", { status: 400, details: { field } });
  };
  if ("enabled" in src) out.enabled = src.enabled === true;
  if ("title" in src) {
    out.title = text(src.title, 40);
    if (out.title.length < 2) bad("title");
  }
  if ("subtitle" in src) out.subtitle = text(src.subtitle, 70);
  if ("badge" in src) out.badge = text(src.badge, 24);
  if ("date" in src) {
    if (src.date == null || src.date === "") out.date = null;
    else {
      const d = String(src.date).slice(0, 10);
      const parsed = new Date(`${d}T00:00:00Z`);
      if (!/^\d{4}-\d{2}-\d{2}$/.test(d) || Number.isNaN(parsed.getTime())) bad("date");
      out.date = d;
    }
  }
  if ("color" in src) {
    if (!HOME_BANNER_COLORS.includes(src.color)) bad("color");
    out.color = src.color;
  }
  if ("game" in src) {
    if (!HOME_BANNER_GAMES.includes(src.game)) bad("game");
    out.game = src.game;
  }
  if ("eventId" in src) {
    const n = Number(src.eventId);
    out.eventId = src.eventId == null || src.eventId === "" ? null : Number.isSafeInteger(n) && n > 0 ? n : bad("eventId");
  }
  // A tournament belongs to one game.
  if (out.game === "all" || out.game === "knowledge") out.eventId = null;
  return out;
}

export async function readHomeBanner() {
  const row = await getSetting(HOME_BANNER_KEY);
  try {
    return normalizeHomeBanner(row?.value_json || {}, HOME_BANNER_DEFAULTS);
  } catch {
    return { ...HOME_BANNER_DEFAULTS };
  }
}

export async function saveHomeBanner(actorUserId, input) {
  const current = await readHomeBanner();
  const next = normalizeHomeBanner(input, current);
  await upsertSetting({ key: HOME_BANNER_KEY, value: next, actorUserId });
  return next;
}

async function canEdit(req) {
  if (req.userIsSuperAdmin === true || req.authUserIsSuperAdmin === true) return true;
  try {
    return (await checkPermission(Number(req.userId), "competitions.manage", "own")).allowed === true;
  } catch {
    return false;
  }
}

/** GET /games/home-banner (any signed-in user). */
export const homeBannerRouter = Router();
homeBannerRouter.get("/", async (req, res, next) => {
  try {
    const banner = await readHomeBanner();
    return res.json({ banner, canEdit: await canEdit(req) });
  } catch (error) {
    return next(error);
  }
});

/** PUT /games/admin/home-banner (competitions.manage). */
export const homeBannerAdminRouter = Router();
homeBannerAdminRouter.put("/", async (req, res, next) => {
  try {
    const banner = await saveHomeBanner(Number(req.userId), req.body || {});
    return res.json({ banner, canEdit: true });
  } catch (error) {
    return next(error);
  }
});
