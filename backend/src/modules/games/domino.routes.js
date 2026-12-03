import { Router } from "express";
import * as cup from "./domino.cup.js";
import * as events from "./domino.event.js";
import { league } from "./domino.league.js";
import { DOMINO_MODES, DOMINO_TARGETS } from "./domino.logic.js";
import * as service from "./domino.service.js";
import * as social from "./domino.social.js";

/** Mounted under /games/domino, after the games auth and rate limit. */
export const dominoRouter = Router();

const id = (value) => {
  const n = Number(value);
  return Number.isSafeInteger(n) && n > 0 ? n : null;
};
const commandId = (value) =>
  /^[A-Za-z0-9_-]{8,64}$/.test(String(value || "")) ? String(value) : null;

function roomOptions(body = {}) {
  const mode = Object.hasOwn(DOMINO_MODES, body.mode) ? body.mode : null;
  const target = body.target == null ? 101 : Number(body.target);
  const botLevel = body.botLevel == null ? 2 : Number(body.botLevel);
  const rules = body.rules ?? {};
  if (!mode || !DOMINO_TARGETS.includes(target) || ![1, 2, 3].includes(botLevel)) return null;
  if (typeof rules !== "object" || !["boolean", "undefined"].includes(typeof rules.draw)) return null;
  return { mode, target, botLevel, rules: { draw: rules.draw !== false } };
}

function tileOf(value) {
  return Array.isArray(value) && value.length === 2 &&
    value.every((n) => Number.isInteger(n) && n >= 0 && n <= 6)
    ? value
    : null;
}

const handle = (fn) => async (req, res, next) => {
  try {
    const out = await fn(req);
    if (out === undefined) return res.status(400).json({ message: "VALIDATION_ERROR" });
    return res.json(out);
  } catch (error) {
    return next(error);
  }
};

dominoRouter.get("/home", handle((req) => service.home(req.userId)));
dominoRouter.post("/gift", handle((req) => service.claimGift(req.userId)));
dominoRouter.post("/tasks/:taskId/claim", handle((req) =>
  /^[a-z0-9]{1,8}$/.test(req.params.taskId) ? service.claimTask(req.userId, req.params.taskId) : undefined));
dominoRouter.put("/look", handle((req) =>
  service.equip(req.userId, { kind: String(req.body?.kind || ""), id: String(req.body?.id || "") })));
dominoRouter.post("/rooms", handle((req) => {
  const options = roomOptions(req.body);
  const visibility = ["solo", "private"].includes(req.body?.visibility) ? req.body.visibility : null;
  return options && visibility ? service.createRoom(req.userId, { ...options, visibility }) : undefined;
}));
dominoRouter.post("/quick", handle((req) => {
  const options = roomOptions(req.body);
  return options ? service.quickMatch(req.userId, options) : undefined;
}));
dominoRouter.post("/rooms/join", handle((req) =>
  /^[A-HJ-NP-Z2-9]{6}$/i.test(String(req.body?.code || "").trim())
    ? service.joinRoom(req.userId, req.body.code)
    : undefined));

for (const [path, read] of [["/friends", social.friends], ["/league", league], ["/live", social.live], ["/history", social.history]]) {
  dominoRouter.get(path, handle((req) => read(req.userId)));
}
dominoRouter.post("/rooms/:roomId/invite", handle((req) => {
  const roomId = id(req.params.roomId);
  const target = id(req.body?.userId);
  return roomId && target ? social.invite(req.userId, roomId, target) : undefined;
}));
dominoRouter.post("/invites/:roomId/dismiss", handle((req) => {
  const roomId = id(req.params.roomId);
  return roomId ? social.dismissInvite(req.userId, roomId) : undefined;
}));
dominoRouter.get("/rooms/:roomId/watch", handle((req) => {
  const roomId = id(req.params.roomId);
  return roomId ? social.watch(req.userId, roomId) : undefined;
}));
dominoRouter.post("/rooms/:roomId/voice", handle((req) => {
  const roomId = id(req.params.roomId);
  return roomId ? social.voice(req.userId, roomId) : undefined;
}));
dominoRouter.post("/cups/join", handle((req) => cup.joinCup(req.userId)));
dominoRouter.get("/cups/:cupId", handle((req) => {
  const cupId = id(req.params.cupId);
  return cupId ? cup.cupView(req.userId, cupId) : undefined;
}));
dominoRouter.post("/cups/:cupId/leave", handle((req) => {
  const cupId = id(req.params.cupId);
  return cupId ? cup.leaveCup(req.userId, cupId) : undefined;
}));

dominoRouter.get("/events", handle((req) => events.listEvents(req.userId)));
dominoRouter.get("/events/:eventId", handle((req) => {
  const eventId = id(req.params.eventId);
  return eventId ? events.eventView(req.userId, eventId) : undefined;
}));
for (const [path, action] of [["register", events.register], ["unregister", events.unregister], ["checkin", events.checkIn]]) {
  dominoRouter.post(`/events/:eventId/${path}`, handle((req) => {
    const eventId = id(req.params.eventId);
    return eventId ? action(req.userId, eventId) : undefined;
  }));
}

// 2 v 2 events: choose (or, with null, drop) a partner among the registered.
dominoRouter.post("/events/:eventId/partner", handle((req) => {
  const eventId = id(req.params.eventId);
  const partner = req.body?.partnerUserId == null ? null : id(req.body.partnerUserId);
  if (!eventId || (req.body?.partnerUserId != null && !partner)) return undefined;
  return events.choosePartner(req.userId, eventId, partner);
}));

/** Mounted under /games/admin/domino with competitions.manage. */
export const dominoAdminRouter = Router();
dominoAdminRouter.get("/events", handle(() => events.adminList()));
dominoAdminRouter.post("/events", handle((req) => events.adminCreate(req.userId, req.body || {})));
dominoAdminRouter.patch("/events/:eventId", handle((req) => {
  const eventId = id(req.params.eventId);
  return eventId ? events.adminUpdate(eventId, req.body || {}) : undefined;
}));
for (const [path, action] of [["cancel", events.adminCancel], ["announce", events.adminAnnounce]]) {
  dominoAdminRouter.post(`/events/:eventId/${path}`, handle((req) => {
    const eventId = id(req.params.eventId);
    return eventId ? action(eventId) : undefined;
  }));
}

dominoRouter.get("/rooms/:roomId", handle((req) => {
  const roomId = id(req.params.roomId);
  return roomId ? service.snapshot(req.userId, roomId) : undefined;
}));
dominoRouter.post("/rooms/:roomId/start", handle((req) => {
  const roomId = id(req.params.roomId);
  return roomId ? service.startRoom(req.userId, roomId) : undefined;
}));
dominoRouter.post("/rooms/:roomId/again", handle((req) => {
  const roomId = id(req.params.roomId);
  return roomId ? service.playAgain(req.userId, roomId) : undefined;
}));
dominoRouter.post("/rooms/:roomId/leave", handle((req) => {
  const roomId = id(req.params.roomId);
  return roomId ? service.leaveRoom(req.userId, roomId) : undefined;
}));
dominoRouter.post("/rooms/:roomId/play", handle((req) => {
  const roomId = id(req.params.roomId);
  const tile = tileOf(req.body?.tile);
  const command = commandId(req.body?.commandId);
  const end = ["left", "right", "start"].includes(req.body?.end) ? req.body.end : null;
  return roomId && tile && command && end
    ? service.playTile(req.userId, roomId, { tile, end, commandId: command })
    : undefined;
}));
for (const [path, action] of [["draw", service.drawTile], ["pass", service.passTurn]]) {
  dominoRouter.post(`/rooms/:roomId/${path}`, handle((req) => {
    const roomId = id(req.params.roomId);
    const command = commandId(req.body?.commandId);
    return roomId && command ? action(req.userId, roomId, { commandId: command }) : undefined;
  }));
}
dominoRouter.post("/rooms/:roomId/react", handle((req) => {
  const roomId = id(req.params.roomId);
  return roomId
    ? service.react(req.userId, roomId, { reaction: String(req.body?.reaction || "") })
    : undefined;
}));
// Tournament tables: "ready" in a talk window, and the "always ready" setting.
dominoRouter.post("/rooms/:roomId/ready", handle((req) => {
  const roomId = id(req.params.roomId);
  return roomId ? service.ready(req.userId, roomId) : undefined;
}));
dominoRouter.put("/settings/always-ready", handle((req) =>
  typeof req.body?.alwaysReady === "boolean" ? service.setAlwaysReady(req.userId, req.body.alwaysReady) : undefined));
