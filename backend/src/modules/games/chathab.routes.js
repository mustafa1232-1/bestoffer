import { Router } from "express";
import * as events from "./chathab.event.js";
import { MAX_PLAY } from "./chathab.logic.js";
import * as service from "./chathab.service.js";

/** Mounted under /games/chathab, after the games auth and rate limit. */
export const chathabRouter = Router();

const id = (value) => {
  const n = Number(value);
  return Number.isSafeInteger(n) && n > 0 ? n : null;
};
const commandId = (value) =>
  /^[A-Za-z0-9_-]{8,64}$/.test(String(value || "")) ? String(value) : null;
const cardIds = (value) =>
  Array.isArray(value) && value.length >= 1 && value.length <= MAX_PLAY &&
  value.every((c) => typeof c === "string" && /^c(1?[0-9])$/.test(c))
    ? value
    : null;
/** One line of at most 120 characters, spaces collapsed. */
const chatText = (value) => {
  if (typeof value !== "string") return null;
  const text = value.replace(/\s+/g, " ").trim();
  return text && [...text].length <= service.CHAT_MAX_CHARS ? text : null;
};

const handle = (fn) => async (req, res, next) => {
  try {
    const out = await fn(req);
    if (out === undefined) return res.status(400).json({ message: "VALIDATION_ERROR" });
    return res.json(out);
  } catch (error) {
    return next(error);
  }
};
/** A route on one room: `/rooms/:roomId/...` with a valid id. */
const onRoom = (fn) => handle((req) => {
  const roomId = id(req.params.roomId);
  return roomId ? fn(req, roomId) : undefined;
});

chathabRouter.get("/home", handle((req) => service.home(req.userId)));
chathabRouter.put("/look", handle((req) =>
  service.equip(req.userId, { kind: String(req.body?.kind || ""), id: String(req.body?.id || "") })));
chathabRouter.get("/live", handle((req) => service.live(req.userId)));
chathabRouter.post("/rooms", handle((req) => {
  const visibility = ["solo", "private"].includes(req.body?.visibility) ? req.body.visibility : null;
  const bots = req.body?.bots == null ? 3 : Number(req.body.bots);
  if (!visibility || (visibility === "solo" && ![1, 2, 3].includes(bots))) return undefined;
  return service.createRoom(req.userId, { visibility, bots });
}));
chathabRouter.post("/quick", handle((req) => service.quickMatch(req.userId)));
chathabRouter.post("/rooms/join", handle((req) =>
  /^[A-HJ-NP-Z2-9]{6}$/i.test(String(req.body?.code || "").trim())
    ? service.joinRoom(req.userId, req.body.code)
    : undefined));

chathabRouter.get("/events", handle((req) => events.listEvents(req.userId)));
chathabRouter.get("/events/:eventId", handle((req) => {
  const eventId = id(req.params.eventId);
  return eventId ? events.eventView(req.userId, eventId) : undefined;
}));
for (const [path, action] of [["register", events.register], ["unregister", events.unregister], ["checkin", events.checkIn]]) {
  chathabRouter.post(`/events/:eventId/${path}`, handle((req) => {
    const eventId = id(req.params.eventId);
    return eventId ? action(req.userId, eventId) : undefined;
  }));
}

chathabRouter.get("/rooms/:roomId", onRoom((req, roomId) => service.snapshot(req.userId, roomId)));
chathabRouter.get("/rooms/:roomId/watch", onRoom((req, roomId) => service.watch(req.userId, roomId)));
chathabRouter.post("/rooms/:roomId/start", onRoom((req, roomId) =>
  service.startRoom(req.userId, roomId, { fill: req.body?.fill === true })));
chathabRouter.post("/rooms/:roomId/again", onRoom((req, roomId) => service.playAgain(req.userId, roomId)));
chathabRouter.post("/rooms/:roomId/leave", onRoom((req, roomId) => service.leaveRoom(req.userId, roomId)));
chathabRouter.post("/rooms/:roomId/voice", onRoom((req, roomId) => service.voice(req.userId, roomId)));
chathabRouter.post("/rooms/:roomId/play", onRoom((req, roomId) => {
  const cards = cardIds(req.body?.cardIds);
  const command = commandId(req.body?.commandId);
  return cards && command ? service.playCards(req.userId, roomId, { cardIds: cards, commandId: command }) : undefined;
}));
chathabRouter.post("/rooms/:roomId/call", onRoom((req, roomId) => {
  const command = commandId(req.body?.commandId);
  return command ? service.callBluff(req.userId, roomId, { commandId: command }) : undefined;
}));
chathabRouter.post("/rooms/:roomId/react", onRoom((req, roomId) =>
  service.react(req.userId, roomId, { reaction: String(req.body?.reaction || "") })));
/** v5 head sync: `{yaw, pitch}` in -1..1 (clamped, rounded to 0.05 by the service). */
chathabRouter.post("/rooms/:roomId/look", onRoom((req, roomId) => {
  const { yaw, pitch } = req.body || {};
  const finite = (v) => typeof v === "number" && Number.isFinite(v);
  return finite(yaw) && finite(pitch) ? service.look(req.userId, roomId, { yaw, pitch }) : undefined;
}));
chathabRouter.post("/rooms/:roomId/chat", onRoom((req, roomId) => {
  const hasText = req.body?.text != null;
  const hasPhrase = req.body?.phrase != null;
  if (hasText === hasPhrase) return undefined;
  if (hasPhrase) return typeof req.body.phrase === "string" ? service.chat(req.userId, roomId, { phrase: req.body.phrase }) : undefined;
  const text = chatText(req.body.text);
  return text ? service.chat(req.userId, roomId, { text }) : undefined;
}));
chathabRouter.post("/rooms/:roomId/report", onRoom((req, roomId) => {
  const messageId = req.body?.messageId == null ? null : id(req.body.messageId);
  const userId = req.body?.userId == null ? null : id(req.body.userId);
  const reason = typeof req.body?.reason === "string" ? req.body.reason.trim().slice(0, 200) : "";
  if (!reason || (req.body?.messageId != null && !messageId) || (req.body?.userId != null && !userId)) return undefined;
  if (!messageId && !userId) return undefined;
  return service.report(req.userId, roomId, { messageId, userId, reason });
}));

/** Mounted under /games/admin/chathab with competitions.manage. */
export const chathabAdminRouter = Router();
chathabAdminRouter.get("/events", handle(() => events.adminList()));
chathabAdminRouter.post("/events", handle((req) => events.adminCreate(req.userId, req.body || {})));
chathabAdminRouter.patch("/events/:eventId", handle((req) => {
  const eventId = id(req.params.eventId);
  return eventId ? events.adminUpdate(eventId, req.body || {}) : undefined;
}));
for (const [path, action] of [["cancel", events.adminCancel], ["announce", events.adminAnnounce]]) {
  chathabAdminRouter.post(`/events/:eventId/${path}`, handle((req) => {
    const eventId = id(req.params.eventId);
    return eventId ? action(eventId) : undefined;
  }));
}
