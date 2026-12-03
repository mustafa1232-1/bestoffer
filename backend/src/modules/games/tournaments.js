/**
 * Hosted tournaments for domino (1 v 1 or 2 v 2), «چاي وچذب» and the
 * knowledge game (1 v 1). An admin makes an account a tournament host
 * (game_tournament_host); a host creates events of their own, adds people by
 * their account number, or finds anyone by name and invites them (friends or
 * not). An invited person accepts or declines; an accepted invitation is a
 * registration. Moderators follow every event in the games monitor.
 *
 * Mounted under /games/tournaments (players and hosts) and
 * /games/admin/tournaments (competitions.manage: hosts and any hosted event).
 */
import { Router } from "express";

import { q } from "../../config/db.js";
import { AppError } from "../../shared/utils/errors.js";
import { createNotification } from "../notifications/notifications.repo.js";
import * as chathabEvents from "./chathab.event.js";
import * as dominoEvents from "./domino.event.js";
import * as knowledge from "./knowledge.service.js";
import { createWorkerLoop } from "./games.worker-loop.js";
import { hideChat, listChat, postChat } from "./tournament-chat.js";

export const TOURNAMENT_GAMES = Object.freeze(["domino", "chathab", "knowledge"]);
const GAME_TITLES = { domino: "الدومينو", chathab: "چاي وچذب", knowledge: "خريطة المعرفة" };
const SEARCH_LIMIT = 20;

const id = (value) => {
  const n = Number(value);
  return Number.isSafeInteger(n) && n > 0 ? n : null;
};
const gameOf = (value) => {
  if (!TOURNAMENT_GAMES.includes(value)) throw new AppError("TOURNAMENT_GAME_NOT_FOUND", { status: 404 });
  return value;
};

// ---- hosts

export async function isHost(userId) {
  const r = await q(`SELECT 1 FROM game_tournament_host WHERE user_id=$1`, [userId]);
  return Boolean(r.rows[0]);
}

async function assertHost(actor) {
  if (actor.isAdmin) return;
  if (!(await isHost(actor.userId))) throw new AppError("TOURNAMENT_HOST_REQUIRED", { status: 403 });
}

export async function listHosts() {
  const r = await q(
    `SELECT h.user_id,h.granted_at,h.note,u.full_name,u.image_url,g.full_name AS granted_by_name
       FROM game_tournament_host h JOIN app_user u ON u.id=h.user_id
       LEFT JOIN app_user g ON g.id=h.granted_by ORDER BY h.granted_at DESC LIMIT 200`);
  return {
    hosts: r.rows.map((x) => ({
      userId: Number(x.user_id), name: x.full_name || "", imageUrl: x.image_url || null,
      note: x.note, grantedAt: x.granted_at, grantedBy: x.granted_by_name || null,
    })),
  };
}

export async function grantHost(adminId, userId, note = "") {
  const user = await q(
    `SELECT id,full_name FROM app_user WHERE id=$1 AND COALESCE(is_account_disabled,FALSE)=FALSE
        AND COALESCE(account_deleted,FALSE)=FALSE`, [userId]);
  if (!user.rows[0]) throw new AppError("USER_NOT_FOUND", { status: 404 });
  await q(
    `INSERT INTO game_tournament_host(user_id,granted_by,note) VALUES($1,$2,$3)
     ON CONFLICT (user_id) DO UPDATE SET note=EXCLUDED.note`,
    [userId, adminId, String(note || "").trim().slice(0, 120)]
  );
  notify(userId, {
    title: "صرت منظّم بطولات 🏆",
    body: "تگدر هسة تسوي بطولات دومينو وچاي وچذب وخريطة المعرفة وتدعو الناس لها.",
    titleEn: "You are a tournament host",
    bodyEn: "You can now create tournaments and invite people.",
  }, { route: "host" });
  return listHosts();
}

export async function revokeHost(userId) {
  await q(`DELETE FROM game_tournament_host WHERE user_id=$1`, [userId]);
  return listHosts();
}

// ---- people

/** By account number (exact) or by name; never phones or anything private. */
export async function searchUsers(term, viewerId) {
  const text = String(term || "").trim();
  const byId = /^\d{1,12}$/.test(text) ? Number(text) : null;
  if (!byId && [...text].length < 2) return { users: [] };
  const r = await q(
    `SELECT id,full_name,image_url FROM app_user
      WHERE role='user' AND COALESCE(is_account_disabled,FALSE)=FALSE AND COALESCE(account_deleted,FALSE)=FALSE
        AND id<>$3 AND (id=$1 OR ($2::text IS NOT NULL AND full_name ILIKE '%' || $2 || '%'))
      ORDER BY (id=$1) DESC, full_name LIMIT $4`,
    [byId || 0, byId ? null : text.replace(/[%_\\]/g, (c) => `\\${c}`), viewerId, SEARCH_LIMIT]
  );
  return { users: r.rows.map((u) => ({ userId: Number(u.id), name: u.full_name || "", imageUrl: u.image_url || null })) };
}

async function userRow(userId) {
  const r = await q(
    `SELECT id,full_name FROM app_user WHERE id=$1 AND role='user'
        AND COALESCE(is_account_disabled,FALSE)=FALSE AND COALESCE(account_deleted,FALSE)=FALSE`, [userId]);
  if (!r.rows[0]) throw new AppError("USER_NOT_FOUND", { status: 404 });
  return r.rows[0];
}

// ---- notifications (never undo the change that caused them)

/**
 * [route]: "invites" (the invitations page), "host" (a host's page), or a game
 * event: domino and «چاي وچذب» reuse their own event notifications, so a tap
 * opens that tournament; the knowledge game opens its page.
 */
function notify(userId, text, { route = "invites", game = null, eventId = null, inviteId = null } = {}) {
  const typeOf = route === "event" && (game === "domino" || game === "chathab") ? `${game}_event` : "game_tournament";
  const target = typeOf !== "game_tournament" ? typeOf
    : route === "host" ? "game_tournament_host" : route === "event" ? "game_tournament_knowledge" : "game_tournament";
  void createNotification({
    userId, type: typeOf, title: text.title, body: text.body,
    textEn: { title: text.titleEn, body: text.bodyEn },
    payload: {
      target, targetEntity: target, game, route,
      ...(eventId ? { entityId: Number(eventId), eventId: Number(eventId) } : {}),
      ...(inviteId ? { inviteId: Number(inviteId) } : {}),
    },
  }).catch((error) =>
    console.warn(JSON.stringify({ event: "game_tournament_notify_failed", code: error?.code || "FAILED" })));
}

// ---- events of every game, seen the same way

/** The few facts the host screens need, whatever the game. */
async function eventFacts(game, eventId) {
  if (game === "domino" || game === "chathab") {
    const row = await (game === "domino" ? dominoEvents : chathabEvents).eventRow(eventId);
    return { id: Number(row.id), title: row.title, status: row.status, hostUserId: row.host_user_id == null ? null : Number(row.host_user_id), startsAt: row.starts_at };
  }
  const r = await q(`SELECT * FROM maslaki_quiz_event WHERE id=$1 AND event_type='tournament'`, [eventId]);
  const row = r.rows[0];
  if (!row) throw new AppError("TOURNAMENT_NOT_FOUND", { status: 404 });
  return { id: Number(row.id), title: row.title, status: row.status, hostUserId: row.host_user_id == null ? null : Number(row.host_user_id), startsAt: row.starts_at };
}

async function ownEvent(actor, game, eventId) {
  const event = await eventFacts(game, eventId);
  if (actor.isAdmin) return event;
  await assertHost(actor);
  if (event.hostUserId !== Number(actor.userId)) throw new AppError("TOURNAMENT_NOT_YOURS", { status: 403 });
  return event;
}

const knowledgeSummary = (row) => ({
  id: Number(row.id), game: "knowledge", title: row.title, status: row.status,
  startsAt: row.starts_at, maxPlayers: Number(row.max_teams), teamSize: 1,
  registered: Number(row.teams || 0), inviteOnly: Boolean(row.invite_only),
  prize: row.prize_title || "", bestOf: Number(row.best_of || 1),
});

/** A host's events of all three games, newest first (an admin: every hosted event). */
export async function listHosted(actor) {
  await assertHost(actor);
  const hostId = actor.isAdmin && actor.all ? null : Number(actor.userId);
  const [domino, chathab, quiz] = await Promise.all([
    hostId ? dominoEvents.adminList({ hostId }) : dominoEvents.adminList(),
    hostId ? chathabEvents.adminList({ hostId }) : chathabEvents.adminList(),
    q(`SELECT e.*,(SELECT COUNT(*) FROM maslaki_quiz_team t WHERE t.event_id=e.id) AS teams
         FROM maslaki_quiz_event e WHERE e.event_type='tournament' AND ($1::bigint IS NULL OR e.host_user_id=$1)
           AND ($1::bigint IS NOT NULL OR e.host_user_id IS NOT NULL)
        ORDER BY e.created_at DESC LIMIT 50`, [hostId]),
  ]);
  const hosted = (list) => (hostId ? list : list.filter((e) => e.host));
  return {
    isHost: true,
    events: [
      ...hosted(domino.events).map((e) => ({ ...e, game: "domino" })),
      ...hosted(chathab.events).map((e) => ({ ...e, game: "chathab", teamSize: 1 })),
      ...quiz.rows.map(knowledgeSummary),
    ].sort((a, b) => new Date(b.startsAt || 0) - new Date(a.startsAt || 0)),
  };
}

/** The prize is the admin's to set (setPrize), never the host's. */
function eventBody(game, body, { admin = false } = {}) {
  const out = { ...body, inviteOnly: body.inviteOnly !== false };
  if (game === "chathab") delete out.teamSize;
  if (!admin) out.prize = "";
  return out;
}

export async function createEvent(actor, game, body = {}) {
  await assertHost(actor);
  const hostId = Number(actor.userId);
  const input = eventBody(game, body, { admin: actor.isAdmin });
  if (game === "domino") return { game, ...(await dominoEvents.adminCreate(hostId, input, { hostId })) };
  if (game === "chathab") return { game, ...(await chathabEvents.adminCreate(hostId, input, { hostId })) };
  const maxTeams = Number(body.maxPlayers);
  const title = String(body.title ?? "").trim();
  const startsAt = body.startsAt == null ? null : new Date(String(body.startsAt));
  const bestOf = Number(body.bestOf ?? 1);
  if (title.length < 3 || title.length > 80 || !Number.isInteger(maxTeams) || maxTeams < 2 || maxTeams > 64 ||
      ![1, 3, 5].includes(bestOf) || (startsAt && (Number.isNaN(startsAt.getTime()) || startsAt.getTime() < Date.now() + 60_000))) {
    throw new AppError("VALIDATION_ERROR", { status: 400 });
  }
  const prize = actor.isAdmin ? String(body.prize ?? "").trim().slice(0, 120) : "";
  const made = await knowledge.createKnowledgeTournament(
    { userId: hostId, canManageGames: true, hostId },
    { title, teamSize: 1, maxTeams, bestOf, prizeTitle: prize || null, prizeDescription: null, prizeIsMock: false,
      startsAt: startsAt ? startsAt.toISOString() : null, endsAt: null, inviteOnly: body.inviteOnly !== false });
  return { game, event: { id: made.id, title: made.title, status: made.status } };
}

/** Everything the host's page shows: the event, its people and its invitations. */
export async function hostView(actor, game, eventId) {
  const event = await ownEvent(actor, game, eventId);
  const invites = await q(
    `SELECT i.id,i.user_id,i.status,i.created_at,u.full_name,u.image_url FROM game_tournament_invite i
       JOIN app_user u ON u.id=i.user_id WHERE i.game=$1 AND i.event_id=$2 ORDER BY i.created_at DESC LIMIT 300`,
    [game, eventId]);
  const inviteList = invites.rows.map((x) => ({
    id: Number(x.id), userId: Number(x.user_id), name: x.full_name || "", imageUrl: x.image_url || null,
    status: x.status, createdAt: x.created_at,
  }));
  if (game === "domino" || game === "chathab") {
    const view = await (game === "domino" ? dominoEvents : chathabEvents).eventView(actor.userId, eventId, { admin: true });
    return { game, ...view, invites: inviteList };
  }
  const [row, players, bracket] = await Promise.all([
    q(`SELECT e.*,(SELECT COUNT(*) FROM maslaki_quiz_team t WHERE t.event_id=e.id) AS teams
         FROM maslaki_quiz_event e WHERE e.id=$1`, [eventId]),
    q(`SELECT t.id AS team_id,m.user_id,u.full_name,u.image_url FROM maslaki_quiz_team t
         JOIN maslaki_quiz_team_member m ON m.team_id=t.id JOIN app_user u ON u.id=m.user_id
        WHERE t.event_id=$1 ORDER BY t.created_at,t.id`, [eventId]),
    event.status === "registration" ? null : knowledge.readKnowledgeBracket(actor.userId, eventId).catch(() => null),
  ]);
  return {
    game,
    event: knowledgeSummary(row.rows[0]),
    players: players.rows.map((p) => ({ userId: Number(p.user_id), teamId: Number(p.team_id), name: p.full_name || "", imageUrl: p.image_url || null })),
    bracket,
    invites: inviteList,
  };
}

export async function updateEvent(actor, game, eventId, body) {
  await ownEvent(actor, game, eventId);
  const input = { ...body };
  if (!actor.isAdmin) delete input.prize;
  // Only a prize (which a host may not set) was sent: nothing to change.
  if (!Object.keys(input).length) return hostView(actor, game, eventId);
  if (game === "domino") return dominoEvents.adminUpdate(eventId, input);
  if (game === "chathab") return chathabEvents.adminUpdate(eventId, input);
  throw new AppError("TOURNAMENT_EDIT_UNSUPPORTED", { status: 409 });
}

/** Admin only: the prize of any hosted tournament, at any time before it is cancelled. */
export async function setPrize(actor, game, eventId, prize) {
  if (!actor.isAdmin) throw new AppError("FORBIDDEN", { status: 403 });
  const text = String(prize ?? "").trim();
  if ([...text].length > 120) throw new AppError("VALIDATION_ERROR", { status: 400 });
  const r = game === "knowledge"
    ? await q(`UPDATE maslaki_quiz_event SET prize_title=NULLIF($2,''),prize_is_mock=FALSE,updated_at=NOW()
                WHERE id=$1 AND event_type='tournament' AND status<>'cancelled' RETURNING id`, [eventId, text])
    : await q(`UPDATE ${game}_event SET prize=$2 WHERE id=$1 AND status<>'cancelled' RETURNING id`, [eventId, text]);
  if (!r.rows[0]) throw new AppError("TOURNAMENT_NOT_FOUND", { status: 404 });
  return hostView(actor, game, eventId);
}

export async function cancelEvent(actor, game, eventId) {
  await ownEvent(actor, game, eventId);
  await q(`UPDATE game_tournament_invite SET status='cancelled' WHERE game=$1 AND event_id=$2 AND status='pending'`, [game, eventId]);
  if (game === "domino") return dominoEvents.adminCancel(eventId);
  if (game === "chathab") return chathabEvents.adminCancel(eventId);
  return knowledge.cancelKnowledgeTournament(eventId);
}

/** The knowledge game has no check-in: its host (or the clock) starts the draw. */
export async function startEvent(actor, game, eventId) {
  await ownEvent(actor, game, eventId);
  if (game !== "knowledge") throw new AppError("TOURNAMENT_STARTS_ON_TIME", { status: 409 });
  return knowledge.startKnowledgeTournament({ canManageGames: true }, eventId);
}

async function registerFor(game, userId, eventId, { byHost }) {
  if (game === "domino") return dominoEvents.register(userId, eventId, { byHost });
  if (game === "chathab") return chathabEvents.register(userId, eventId, { byHost });
  const user = await userRow(userId);
  // A one-person side is named after its player; two people may share a name.
  const name = (String(user.full_name || "").trim() || "لاعب").slice(0, 40);
  const taken = await q(`SELECT 1 FROM maslaki_quiz_team WHERE event_id=$1 AND team_name=$2`, [eventId, name]);
  return knowledge.registerTeam(userId, eventId, taken.rows[0] ? `${name} ${Number(userId) % 100000}` : name, { byHost });
}

/** The host adds someone by account number: registered at once, and told so. */
export async function addPlayer(actor, game, eventId, userId) {
  const event = await ownEvent(actor, game, eventId);
  await userRow(userId);
  await registerFor(game, userId, eventId, { byHost: true });
  await q(
    `INSERT INTO game_tournament_invite(game,event_id,user_id,invited_by,status,responded_at)
     VALUES($1,$2,$3,$4,'accepted',NOW())
     ON CONFLICT (game,event_id,user_id) DO UPDATE SET status='accepted',responded_at=NOW()`,
    [game, eventId, userId, actor.userId]
  );
  notify(userId, {
    title: `انضافيت لبطولة ${event.title} 🏆`,
    body: `سجّلك المنظّم ببطولة ${GAME_TITLES[game]}. افتحها وشوف موعدها.`,
    titleEn: `You were added to ${event.title}`,
    bodyEn: "The host registered you. Open it to see when it starts.",
  }, { route: "event", game, eventId });
  return hostView(actor, game, eventId);
}

export async function removePlayer(actor, game, eventId, userId) {
  await ownEvent(actor, game, eventId);
  if (game === "domino") await dominoEvents.removePlayer(eventId, userId);
  else if (game === "chathab") await chathabEvents.removePlayer(eventId, userId);
  else await knowledge.removeKnowledgePlayer(eventId, userId);
  await q(`UPDATE game_tournament_invite SET status='cancelled' WHERE game=$1 AND event_id=$2 AND user_id=$3`, [game, eventId, userId]);
  return hostView(actor, game, eventId);
}

/** An invitation to anyone found by name; they accept or decline. */
export async function invite(actor, game, eventId, userId) {
  const event = await ownEvent(actor, game, eventId);
  if (!["open", "checkin", "registration"].includes(event.status)) throw new AppError("TOURNAMENT_CLOSED", { status: 409 });
  await userRow(userId);
  const r = await q(
    `INSERT INTO game_tournament_invite(game,event_id,user_id,invited_by) VALUES($1,$2,$3,$4)
     ON CONFLICT (game,event_id,user_id) DO UPDATE SET status='pending',invited_by=EXCLUDED.invited_by,
        created_at=NOW(),responded_at=NULL
       WHERE game_tournament_invite.status IN ('declined','cancelled')
     RETURNING id`,
    [game, eventId, userId, actor.userId]
  );
  if (r.rows[0]) {
    const host = await q(`SELECT full_name FROM app_user WHERE id=$1`, [actor.userId]);
    notify(userId, {
      title: `دعوة لبطولة ${event.title} 🏆`,
      body: `${host.rows[0]?.full_name || "منظّم"} يدعوك لبطولة ${GAME_TITLES[game]}. اقبل الدعوة حتى تنحجز إلك مكان.`,
      titleEn: `Invitation: ${event.title}`,
      bodyEn: "You are invited to a tournament. Accept to take your place.",
    }, { route: "invites", game, eventId, inviteId: r.rows[0].id });
  }
  return hostView(actor, game, eventId);
}

export async function cancelInvite(actor, game, eventId, userId) {
  await ownEvent(actor, game, eventId);
  await q(`UPDATE game_tournament_invite SET status='cancelled' WHERE game=$1 AND event_id=$2 AND user_id=$3 AND status='pending'`,
    [game, eventId, userId]);
  return hostView(actor, game, eventId);
}

/** 2 v 2 domino: the host pairs two players, or (no partner) splits one off. */
export async function pair(actor, game, eventId, a, b) {
  await ownEvent(actor, game, eventId);
  if (game !== "domino") throw new AppError("TOURNAMENT_NOT_TEAMS", { status: 409 });
  await dominoEvents.pairPlayers(eventId, a, b);
  return hostView(actor, game, eventId);
}

// ---- the invited

export async function myInvites(userId) {
  const r = await q(
    `SELECT i.id,i.game,i.event_id,i.created_at,h.full_name AS host_name,
            COALESCE(d.title,c.title,k.title) AS title,
            COALESCE(d.starts_at,c.starts_at,k.starts_at) AS starts_at,
            COALESCE(d.status,c.status,k.status) AS status,
            COALESCE(d.team_size,1) AS team_size
       FROM game_tournament_invite i
       LEFT JOIN app_user h ON h.id=i.invited_by
       LEFT JOIN domino_event d ON i.game='domino' AND d.id=i.event_id
       LEFT JOIN chathab_event c ON i.game='chathab' AND c.id=i.event_id
       LEFT JOIN maslaki_quiz_event k ON i.game='knowledge' AND k.id=i.event_id
      WHERE i.user_id=$1 AND i.status='pending'
        AND COALESCE(d.status,c.status,k.status) IN ('open','checkin','registration')
      ORDER BY i.created_at DESC LIMIT 50`,
    [userId]
  );
  return {
    invites: r.rows.map((x) => ({
      id: Number(x.id), game: x.game, gameTitle: GAME_TITLES[x.game], eventId: Number(x.event_id),
      title: x.title || "", startsAt: x.starts_at, status: x.status, teamSize: Number(x.team_size) || 1,
      hostName: x.host_name || "", createdAt: x.created_at,
    })),
  };
}

export async function respond(userId, inviteId, accept) {
  const r = await q(`SELECT * FROM game_tournament_invite WHERE id=$1 AND user_id=$2`, [inviteId, userId]);
  const row = r.rows[0];
  if (!row) throw new AppError("TOURNAMENT_INVITE_NOT_FOUND", { status: 404 });
  if (row.status !== "pending") return { ok: true, status: row.status, game: row.game, eventId: Number(row.event_id) };
  if (!accept) {
    await q(`UPDATE game_tournament_invite SET status='declined',responded_at=NOW() WHERE id=$1 AND status='pending'`, [inviteId]);
    return { ok: true, status: "declined", game: row.game, eventId: Number(row.event_id) };
  }
  // Registering takes the invitation (the game marks it accepted in the same step).
  await registerFor(row.game, userId, Number(row.event_id), { byHost: false });
  return { ok: true, status: "accepted", game: row.game, eventId: Number(row.event_id) };
}

/** What the games page needs: am I a host, and how many invitations wait. */
export async function myStatus(userId) {
  const [host, waiting] = await Promise.all([
    isHost(userId),
    q(`SELECT COUNT(*)::int AS n FROM game_tournament_invite i
          LEFT JOIN domino_event d ON i.game='domino' AND d.id=i.event_id
          LEFT JOIN chathab_event c ON i.game='chathab' AND c.id=i.event_id
          LEFT JOIN maslaki_quiz_event k ON i.game='knowledge' AND k.id=i.event_id
         WHERE i.user_id=$1 AND i.status='pending' AND COALESCE(d.status,c.status,k.status) IN ('open','checkin','registration')`, [userId]),
  ]);
  return { isHost: host, pendingInvites: waiting.rows[0].n };
}

// ---- the clock starts hosted knowledge tournaments

export async function runKnowledgeStarts() {
  const due = await q(
    `SELECT id,title FROM maslaki_quiz_event WHERE event_type='tournament' AND status='registration'
        AND host_user_id IS NOT NULL AND starts_at IS NOT NULL AND starts_at<=NOW() LIMIT 10`);
  let changed = 0;
  for (const row of due.rows) {
    try {
      await knowledge.startKnowledgeTournament({ canManageGames: true }, row.id);
      changed += 1;
    } catch (error) {
      if (error?.code === "TOURNAMENT_NEEDS_TWO_FULL_TEAMS" || error?.message === "TOURNAMENT_NEEDS_TWO_FULL_TEAMS") {
        await q(`UPDATE maslaki_quiz_event SET status='cancelled',updated_at=NOW() WHERE id=$1 AND status='registration'`, [row.id]);
        changed += 1;
      } else {
        console.warn(JSON.stringify({ event: "knowledge_tournament_start_failed", eventId: Number(row.id), code: error?.code || error?.message }));
      }
    }
  }
  const next = await q(
    `SELECT GREATEST(0,EXTRACT(EPOCH FROM MIN(starts_at)-NOW())*1000)::int AS ms FROM maslaki_quiz_event
      WHERE event_type='tournament' AND status='registration' AND host_user_id IS NOT NULL AND starts_at IS NOT NULL`);
  const ms = next.rows[0]?.ms;
  return { busy: changed > 0, nextDueMs: ms == null ? 30_000 : Math.min(Number(ms), 30_000) };
}

const startsLoop = createWorkerLoop("tournament-starts", runKnowledgeStarts, { maxDelayMs: 30_000 });
export const startTournamentWorker = () => startsLoop.start();
export const stopTournamentWorker = () => startsLoop.stop();

// ---- routes

const handle = (fn) => async (req, res, next) => {
  try {
    const out = await fn(req);
    if (out === undefined) return res.status(400).json({ message: "VALIDATION_ERROR" });
    return res.json(out);
  } catch (error) {
    return next(error);
  }
};
const actorOf = (req, { admin = false } = {}) => ({ userId: Number(req.userId), isAdmin: admin, all: admin });

export const tournamentsRouter = Router();
tournamentsRouter.get("/me", handle((req) => myStatus(req.userId)));
tournamentsRouter.get("/invites", handle((req) => myInvites(req.userId)));
tournamentsRouter.post("/invites/:inviteId/respond", handle((req) => {
  const inviteId = id(req.params.inviteId);
  if (!inviteId || typeof req.body?.accept !== "boolean") return undefined;
  return respond(req.userId, inviteId, req.body.accept);
}));
tournamentsRouter.get("/users", handle((req) => searchUsers(req.query.q, req.userId)));
tournamentsRouter.get("/hosted", handle((req) => listHosted(actorOf(req))));
mountChatRoutes(tournamentsRouter, false);
mountHostRoutes(tournamentsRouter, (req) => actorOf(req));

/** Admin: hosts, and every hosted event the same way a host sees theirs. */
export const tournamentsAdminRouter = Router();
tournamentsAdminRouter.get("/hosts", handle(() => listHosts()));
tournamentsAdminRouter.post("/hosts", handle((req) => {
  const userId = id(req.body?.userId);
  return userId ? grantHost(req.userId, userId, req.body?.note) : undefined;
}));
tournamentsAdminRouter.delete("/hosts/:userId", handle((req) => {
  const userId = id(req.params.userId);
  return userId ? revokeHost(userId) : undefined;
}));
tournamentsAdminRouter.get("/users", handle((req) => searchUsers(req.query.q, 0)));
tournamentsAdminRouter.get("/hosted", handle((req) => listHosted(actorOf(req, { admin: true }))));
mountChatRoutes(tournamentsAdminRouter, true);
tournamentsAdminRouter.post("/chat/:messageId/hide", handle((req) => {
  const messageId = id(req.params.messageId);
  return messageId ? hideChat(messageId, req.body?.hidden !== false) : undefined;
}));
tournamentsAdminRouter.post("/:game/events/:eventId/prize", handle((req) => {
  const eventId = id(req.params.eventId);
  if (!eventId || typeof req.body?.prize !== "string") return undefined;
  return setPrize(actorOf(req, { admin: true }), gameOf(req.params.game), eventId, req.body.prize);
}));
mountHostRoutes(tournamentsAdminRouter, (req) => actorOf(req, { admin: true }));

/** The public text chat of one tournament (no voice). */
function mountChatRoutes(router, admin) {
  router.get("/:game/events/:eventId/chat", handle((req) => {
    const eventId = id(req.params.eventId);
    return eventId ? listChat(req.userId, gameOf(req.params.game), eventId, { after: req.query.after, admin }) : undefined;
  }));
  router.post("/:game/events/:eventId/chat", handle((req) => {
    const eventId = id(req.params.eventId);
    return eventId ? postChat(req.userId, gameOf(req.params.game), eventId, req.body?.text, { admin }) : undefined;
  }));
}

function mountHostRoutes(router, actor) {
  const event = (fn) => handle((req) => {
    const eventId = id(req.params.eventId);
    if (!eventId) return undefined;
    return fn(req, gameOf(req.params.game), eventId);
  });
  const person = (fn) => event((req, game, eventId) => {
    const userId = id(req.body?.userId ?? req.params.userId);
    return userId ? fn(req, game, eventId, userId) : undefined;
  });
  router.post("/:game/events", handle((req) => createEvent(actor(req), gameOf(req.params.game), req.body || {})));
  router.get("/:game/events/:eventId", event((req, game, eventId) => hostView(actor(req), game, eventId)));
  router.patch("/:game/events/:eventId", event((req, game, eventId) => updateEvent(actor(req), game, eventId, req.body || {})));
  router.post("/:game/events/:eventId/cancel", event((req, game, eventId) => cancelEvent(actor(req), game, eventId)));
  router.post("/:game/events/:eventId/start", event((req, game, eventId) => startEvent(actor(req), game, eventId)));
  router.post("/:game/events/:eventId/players", person((req, game, eventId, userId) => addPlayer(actor(req), game, eventId, userId)));
  router.delete("/:game/events/:eventId/players/:userId", person((req, game, eventId, userId) => removePlayer(actor(req), game, eventId, userId)));
  router.post("/:game/events/:eventId/invites", person((req, game, eventId, userId) => invite(actor(req), game, eventId, userId)));
  router.delete("/:game/events/:eventId/invites/:userId", person((req, game, eventId, userId) => cancelInvite(actor(req), game, eventId, userId)));
  router.post("/:game/events/:eventId/pairs", event((req, game, eventId) => {
    const a = id(req.body?.userId);
    const b = req.body?.partnerUserId == null ? null : id(req.body.partnerUserId);
    if (!a || (req.body?.partnerUserId != null && !b)) return undefined;
    return pair(actor(req), game, eventId, a, b);
  }));
}

