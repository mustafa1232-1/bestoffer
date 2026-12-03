/**
 * Admin monitoring of the games (permission `games.monitor`): game cards ->
 * tournaments -> bracket -> a live table with its chat, reports and a hidden
 * listen-only voice token. docs/chathab_spec.md section 3.
 *
 * Moderators watch like a guest: never a hand. Only public and tournament
 * tables are monitored (players there are told so). A private table is never
 * watched or heard: once someone at it reported, moderators see the reports and
 * the reported messages only (`reportOnly`). Every view and listen is logged
 * (`admin_game_monitor`), on top of the activity audit middleware.
 */
import { Router } from "express";

import { q } from "../../config/db.js";
import { AppError } from "../../shared/utils/errors.js";
import * as chathabEvents from "./chathab.event.js";
import * as chathab from "./chathab.service.js";
import { issueChathabMonitorToken } from "./chathab.voice.js";
import * as dominoEvents from "./domino.event.js";
import * as domino from "./domino.service.js";
import { readKnowledgeBracket } from "./knowledge.service.js";

const GAMES = Object.freeze({
  domino: { title: "دومينو", rooms: "domino_room", events: "domino_event" },
  chathab: { title: "چاي وچذب", rooms: "chathab_room", events: "chathab_event" },
  // Tournaments of 1 v 1 (or team) duels; a "room" here is a match.
  knowledge: { title: "خريطة المعرفة" },
});
const MAX_MUTE_MINUTES = 24 * 60;

function audit(req, action, details) {
  console.info(JSON.stringify({ event: "admin_game_monitor", adminId: Number(req.userId), action, ...details }));
}

// The live table is polled every few seconds: log the first look and then
// once per few minutes, so listens and mutes stay easy to find.
const VIEW_AUDIT_EVERY_MS = 5 * 60_000;
const viewedAt = new Map();
function auditView(req, game, roomId) {
  const key = `${Number(req.userId)}:${game}:${roomId}`;
  if (Date.now() - (viewedAt.get(key) || 0) < VIEW_AUDIT_EVERY_MS) return;
  if (viewedAt.size > 5000) viewedAt.clear();
  viewedAt.set(key, Date.now());
  audit(req, "view_room", { game, roomId });
}

const gameOf = (value) => {
  if (!Object.hasOwn(GAMES, value)) throw new AppError("MONITOR_GAME_NOT_FOUND", { status: 404 });
  return value;
};
const id = (value) => {
  const n = Number(value);
  return Number.isSafeInteger(n) && n > 0 ? n : null;
};

/** `[{game, title, liveTables, activeEvents, upcomingEvents}]` */
export async function gameCards() {
  return Promise.all(Object.entries(GAMES).map(async ([game, g]) => {
    if (game === "knowledge") {
      const r = await q(
        `SELECT (SELECT COUNT(*)::int FROM maslaki_quiz_match m JOIN maslaki_quiz_event e ON e.id=m.event_id
                   WHERE m.status IN ('pending','active') AND e.event_type='tournament') AS live,
                (SELECT COUNT(*)::int FROM maslaki_quiz_event WHERE event_type='tournament' AND status='active') AS active,
                (SELECT COUNT(*)::int FROM maslaki_quiz_event WHERE event_type='tournament' AND status='registration') AS upcoming`);
      const row = r.rows[0];
      return { game, title: g.title, liveTables: row.live, activeEvents: row.active, upcomingEvents: row.upcoming };
    }
    const r = await q(
      `SELECT (SELECT COUNT(*)::int FROM ${g.rooms} WHERE status='active' AND visibility IN ('public','cup')) AS live,
              (SELECT COUNT(*)::int FROM ${g.events} WHERE status IN ('checkin','active')) AS active,
              (SELECT COUNT(*)::int FROM ${g.events} WHERE status='open') AS upcoming`
    );
    const row = r.rows[0];
    return { game, title: g.title, liveTables: row.live, activeEvents: row.active, upcomingEvents: row.upcoming };
  }));
}

const KNOWLEDGE_STATUS = { registration: "open", active: "active", completed: "completed", cancelled: "cancelled", closed: "cancelled" };

/** A knowledge tournament in the shape the monitor lists domino and «چاي وچذب» events. */
function knowledgeEventRow(row) {
  return {
    id: Number(row.id), title: row.title, prize: row.prize_title || "", status: KNOWLEDGE_STATUS[row.status] || row.status,
    startsAt: row.starts_at ? new Date(row.starts_at).toISOString() : null,
    startsInMs: row.starts_at ? Math.max(0, new Date(row.starts_at).getTime() - Date.now()) : null,
    registered: Number(row.teams || 0), checkedIn: Number(row.teams || 0), maxPlayers: Number(row.max_teams),
    size: null, teamSize: Number(row.team_size), inviteOnly: Boolean(row.invite_only),
    host: row.host_user_id == null ? null : { userId: Number(row.host_user_id), name: row.host_name || "" },
    champion: row.champion_name ? { name: row.champion_name, imageUrl: null, person: "shab" } : null,
    createdAt: row.created_at,
  };
}
const knowledgeEventsSql = `SELECT e.*,(SELECT COUNT(*) FROM maslaki_quiz_team t WHERE t.event_id=e.id) AS teams,
    h.full_name AS host_name,c.team_name AS champion_name
  FROM maslaki_quiz_event e LEFT JOIN app_user h ON h.id=e.host_user_id
  LEFT JOIN maslaki_quiz_team c ON c.id=e.champion_team_id WHERE e.event_type='tournament'`;

export async function gameEvents(game) {
  if (game === "knowledge") {
    const r = await q(`${knowledgeEventsSql} ORDER BY e.created_at DESC LIMIT 30`);
    return { events: r.rows.map(knowledgeEventRow) };
  }
  const { events } = game === "domino" ? await dominoEvents.adminList() : await chathabEvents.adminList({ limit: 30 });
  return { events: events.slice(0, 30) };
}

/** The bracket as a moderator sees it: nobody is "me". */
export async function gameEvent(game, eventId) {
  if (game === "knowledge") {
    const r = await q(`${knowledgeEventsSql} AND e.id=$1`, [eventId]);
    if (!r.rows[0]) throw new AppError("TOURNAMENT_NOT_FOUND", { status: 404 });
    const players = await q(
      `SELECT t.id AS team_id,t.team_name,m.user_id,u.full_name FROM maslaki_quiz_team t
         JOIN maslaki_quiz_team_member m ON m.team_id=t.id JOIN app_user u ON u.id=m.user_id
        WHERE t.event_id=$1 ORDER BY t.created_at,t.id`, [eventId]);
    const bracket = r.rows[0].status === "registration" ? null : await readKnowledgeBracket(0, eventId);
    // Live matches carry their id, so the bracket opens them like tables.
    const live = await q(`SELECT id,round_number,match_number FROM maslaki_quiz_match WHERE event_id=$1 AND status IN ('pending','active')`, [eventId]);
    return {
      kind: "knowledge",
      event: knowledgeEventRow(r.rows[0]),
      players: players.rows.map((p) => ({ teamId: Number(p.team_id), team: p.team_name, userId: Number(p.user_id), name: p.full_name || "" })),
      bracket,
      liveMatchIds: live.rows.map((m) => Number(m.id)),
    };
  }
  if (game === "chathab") return chathabEvents.eventView(0, eventId, { admin: true });
  const view = await dominoEvents.eventView(0, eventId, { admin: true });
  delete view.event.me;
  for (const p of view.players) delete p.me;
  return view;
}

/** Live public and tournament tables of a game. */
export async function gameLive(game) {
  if (game === "knowledge") {
    const r = await q(
      `SELECT m.id,m.event_id,m.round_number,m.score_a,m.score_b,m.updated_at,e.title,
              ta.team_name AS a,tb.team_name AS b
         FROM maslaki_quiz_match m JOIN maslaki_quiz_event e ON e.id=m.event_id AND e.event_type='tournament'
         LEFT JOIN maslaki_quiz_team ta ON ta.id=m.team_a_id LEFT JOIN maslaki_quiz_team tb ON tb.id=m.team_b_id
        WHERE m.status IN ('pending','active') ORDER BY m.id DESC LIMIT 50`);
    return {
      tables: r.rows.map((x) => ({
        roomId: Number(x.id), visibility: "cup", eventId: Number(x.event_id), startedAt: x.updated_at,
        players: [{ name: x.a || "", isBot: false, person: "shab" }, { name: x.b || "", isBot: false, person: "shab" }],
        scores: [Number(x.score_a), Number(x.score_b)], eventTitle: x.title,
      })),
    };
  }
  const g = GAMES[game];
  const r = await q(
    `SELECT r.id,r.visibility,r.event_id,r.started_at,
            (SELECT json_agg(json_build_object('name',COALESCE(u.full_name,s.bot_name,'لاعب آلي'),'isBot',s.user_id IS NULL,
               'person',COALESCE(s.look->>'person','shab')) ORDER BY s.seat)
               FROM ${game}_seat s LEFT JOIN app_user u ON u.id=s.user_id WHERE s.room_id=r.id) AS players
       FROM ${g.rooms} r WHERE (r.status='active' AND r.visibility IN ('public','cup'))
          OR (r.status='lobby' AND r.event_id IS NOT NULL)
      ORDER BY r.started_at DESC NULLS FIRST LIMIT 50`
  );
  return {
    tables: r.rows.map((x) => ({
      roomId: Number(x.id), visibility: x.visibility, eventId: x.event_id == null ? null : Number(x.event_id),
      startedAt: x.started_at, players: x.players || [],
    })),
  };
}

async function chathabRoomRow(roomId) {
  const r = await q(
    `SELECT r.*,${chathab.watchersSql},EXISTS (SELECT 1 FROM chathab_report p WHERE p.room_id=r.id) AS reported
       FROM chathab_room r WHERE r.id=$1`,
    [roomId]
  );
  const room = r.rows[0];
  if (!room) throw new AppError("CHATHAB_ROOM_NOT_FOUND", { status: 404 });
  if (!chathab.isWatchable(room) && !(room.visibility === "private" && room.reported)) {
    throw new AppError("CHATHAB_MONITOR_FORBIDDEN", { status: 403 });
  }
  return room;
}

/** The table like a guest sees it, plus the whole chat (flagged originals) and its reports. */
/**
 * A knowledge match as a moderator sees it: both sides, the score, the question
 * on screen and how many of each side answered. Team chats stay private; the
 * public channel only.
 */
async function knowledgeMatch(matchId) {
  const r = await q(
    `SELECT m.*,e.title,e.best_of,ta.team_name AS a_name,tb.team_name AS b_name,statement_timestamp() AS now,
       rd.id AS round_id,rd.round_number AS round_no,rd.starts_at AS round_starts,rd.deadline_at AS round_deadline,rd.finalized_at,
       qu.question_ar,qu.options_json,qu.category,qu.difficulty,
       (SELECT COUNT(*)::int FROM maslaki_quiz_submission s WHERE s.round_id=rd.id AND s.team_id=m.team_a_id) AS answered_a,
       (SELECT COUNT(*)::int FROM maslaki_quiz_submission s WHERE s.round_id=rd.id AND s.team_id=m.team_b_id) AS answered_b,
       (SELECT jsonb_agg(jsonb_build_object('userId',x.user_id,'teamId',x.team_id,'name',u.full_name))
          FROM maslaki_quiz_team_member x JOIN app_user u ON u.id=x.user_id WHERE x.team_id IN (m.team_a_id,m.team_b_id)) AS members,
       (SELECT jsonb_agg(to_jsonb(c)) FROM (SELECT c.id,c.user_id AS "userId",u.full_name AS name,c.body,c.created_at AS at
          FROM maslaki_quiz_chat_message c JOIN app_user u ON u.id=c.user_id
         WHERE c.match_id=m.id AND c.channel='public' ORDER BY c.id DESC LIMIT 40) c) AS messages
     FROM maslaki_quiz_match m JOIN maslaki_quiz_event e ON e.id=m.event_id
     LEFT JOIN maslaki_quiz_team ta ON ta.id=m.team_a_id LEFT JOIN maslaki_quiz_team tb ON tb.id=m.team_b_id
     LEFT JOIN LATERAL (SELECT * FROM maslaki_quiz_round WHERE match_id=m.id ORDER BY round_number DESC LIMIT 1) rd ON TRUE
     LEFT JOIN maslaki_quiz_question qu ON qu.id=rd.question_id
    WHERE m.id=$1 AND e.event_type='tournament'`, [matchId]);
  const m = r.rows[0];
  if (!m) throw new AppError("MATCH_NOT_FOUND", { status: 404 });
  const members = m.members || [];
  const side = (key) => ({
    teamId: m[`team_${key}_id`] == null ? null : Number(m[`team_${key}_id`]), name: m[`${key}_name`] || "",
    score: Number(m[`score_${key}`] || 0), wins: Number(m[`wins_${key}`] || 0), answered: Number(m[`answered_${key}`] || 0),
    members: members.filter((x) => Number(x.teamId) === Number(m[`team_${key}_id`])).map((x) => ({ userId: Number(x.userId), name: x.name })),
  });
  const now = new Date(m.now).getTime();
  const open = m.round_id && !m.finalized_at && now >= new Date(m.round_starts).getTime();
  return {
    kind: "knowledge",
    match: {
      id: Number(m.id), eventId: Number(m.event_id), eventTitle: m.title, status: m.status,
      round: Number(m.round_number), matchNumber: Number(m.match_number), bestOf: Number(m.best_of || 1),
      winnerTeamId: m.winner_team_id == null ? null : Number(m.winner_team_id),
      a: side("a"), b: side("b"),
    },
    question: m.round_id ? {
      number: Number(m.round_no), text: open || m.finalized_at ? m.question_ar : null,
      options: open || m.finalized_at ? m.options_json || [] : [], category: m.category, difficulty: m.difficulty,
      endsInMs: m.round_deadline ? Math.max(0, new Date(m.round_deadline).getTime() - now) : null,
      closed: Boolean(m.finalized_at),
    } : null,
    messages: (m.messages || []).reverse(),
  };
}

export async function gameRoom(game, roomId, adminId) {
  if (game === "knowledge") return knowledgeMatch(roomId);
  if (game === "domino") {
    const r = await q(`SELECT r.*,${domino.watchersSql} FROM domino_room r WHERE r.id=$1 AND r.visibility IN ('public','cup')`, [roomId]);
    if (!r.rows[0]) throw new AppError("DOMINO_ROOM_NOT_FOUND", { status: 404 });
    return domino.present(r.rows[0], await domino.loadSeats({ query: q }, roomId), adminId, { watch: true });
  }
  const room = await chathabRoomRow(roomId);
  // A reported private table: the reported messages only, never the table or the whole chat.
  const reportOnly = !chathab.isWatchable(room);
  const [seats, chat, reports] = await Promise.all([
    chathab.loadSeats({ query: q }, roomId),
    q(
      `SELECT m.*,u.full_name,s.seat FROM chathab_message m LEFT JOIN app_user u ON u.id=m.user_id
         LEFT JOIN chathab_seat s ON s.room_id=m.room_id AND s.user_id=m.user_id
        WHERE m.room_id=$1 AND (NOT $2::boolean OR m.id IN (SELECT p.message_id FROM chathab_report p WHERE p.room_id=$1))
        ORDER BY m.id DESC LIMIT 200`,
      [roomId, reportOnly]
    ),
    q(
      `SELECT p.*,a.full_name AS reporter_name,b.full_name AS reported_name,m.body AS message_body
         FROM chathab_report p LEFT JOIN app_user a ON a.id=p.reporter_id LEFT JOIN app_user b ON b.id=p.reported_user_id
         LEFT JOIN chathab_message m ON m.id=p.message_id
        WHERE p.room_id=$1 ORDER BY p.created_at DESC LIMIT 50`,
      [roomId]
    ),
  ]);
  const messages = chat.rows.slice(0, 40).reverse().map((m) => ({
    id: Number(m.id), userId: m.user_id == null ? null : Number(m.user_id), name: m.full_name || "",
    seat: m.seat ?? null, body: m.body, kind: m.kind, at: m.created_at,
  }));
  const people = seats.filter((s) => s.user_id).map((s) => Number(s.user_id));
  const muted = await q(
    `SELECT p.user_id,u.full_name,p.chat_muted_until FROM chathab_profile p JOIN app_user u ON u.id=p.user_id
      WHERE p.user_id=ANY($1::bigint[]) AND p.chat_muted_until>NOW()`,
    [people]
  );
  const view = chathab.present(room, seats, adminId, { watch: true, messages });
  const table = reportOnly
    ? {
      room: view.room, watching: true, watchers: 0, reportOnly: true, game: {}, messages: [],
      seats: view.seats.map(({ seat, userId, isBot, name, imageUrl, look }) => ({ seat, userId, isBot, name, imageUrl, look })),
    }
    : { ...view, reportOnly: false };
  return {
    ...table,
    chat: chat.rows.reverse().map((m) => ({
      id: Number(m.id), userId: m.user_id == null ? null : Number(m.user_id), name: m.full_name || "",
      seat: m.seat ?? null, body: m.body, ...(m.flagged ? { original: m.original } : {}), flagged: m.flagged,
      kind: m.kind, at: m.created_at,
    })),
    reports: reports.rows.map((p) => ({
      id: Number(p.id), messageId: p.message_id == null ? null : Number(p.message_id), messageBody: p.message_body || null,
      reporterId: p.reporter_id == null ? null : Number(p.reporter_id), reporterName: p.reporter_name || "",
      reportedUserId: p.reported_user_id == null ? null : Number(p.reported_user_id), reportedName: p.reported_name || "",
      reason: p.reason, createdAt: p.created_at, resolvedAt: p.resolved_at,
    })),
    muted: muted.rows.map((m) => ({
      userId: Number(m.user_id), name: m.full_name || "", mutedForMs: Math.max(0, new Date(m.chat_muted_until).getTime() - Date.now()),
    })),
  };
}

/** A hidden, listen-only token; public and tournament tables being played only. */
export async function listen(roomId, adminId) {
  const r = await q(`SELECT * FROM chathab_room WHERE id=$1`, [roomId]);
  const room = r.rows[0];
  if (!room) throw new AppError("CHATHAB_ROOM_NOT_FOUND", { status: 404 });
  if (!chathab.isWatchable(room)) throw new AppError("CHATHAB_MONITOR_FORBIDDEN", { status: 403 });
  if (!["lobby", "active"].includes(room.status)) throw new AppError("CHATHAB_NOT_PLAYING", { status: 409 });
  return issueChathabMonitorToken(roomId, adminId);
}

/** Silences someone's chat for [minutes] (0 lifts it). They must have been at that table. */
export async function mute(roomId, userId, minutes) {
  const r = await q(
    `SELECT 1 FROM chathab_seat WHERE room_id=$1 AND user_id=$2
      UNION ALL SELECT 1 FROM chathab_message WHERE room_id=$1 AND user_id=$2 LIMIT 1`,
    [roomId, userId]
  );
  if (!r.rows[0]) throw new AppError("CHATHAB_MONITOR_USER_NOT_AT_TABLE", { status: 404 });
  await q(
    `INSERT INTO chathab_profile(user_id,chat_muted_until)
     VALUES($1,CASE WHEN $2::int>0 THEN NOW()+$2::int*INTERVAL '1 minute' END)
     ON CONFLICT (user_id) DO UPDATE SET chat_muted_until=EXCLUDED.chat_muted_until,updated_at=NOW()`,
    [userId, minutes]
  );
  return { ok: true, userId, mutedForMs: minutes * 60_000 };
}

export async function resolveReport(reportId) {
  const r = await q(`UPDATE chathab_report SET resolved_at=COALESCE(resolved_at,NOW()) WHERE id=$1 RETURNING id`, [reportId]);
  if (!r.rows[0]) throw new AppError("CHATHAB_REPORT_NOT_FOUND", { status: 404 });
  return { ok: true };
}

// ---- routes, mounted under /games/admin/monitor with games.monitor

export const gamesMonitorRouter = Router();

const handle = (fn) => async (req, res, next) => {
  try {
    const out = await fn(req);
    if (out === undefined) return res.status(400).json({ message: "VALIDATION_ERROR" });
    return res.json(out);
  } catch (error) {
    return next(error);
  }
};

gamesMonitorRouter.get("/games", handle(async () => ({ games: await gameCards() })));
gamesMonitorRouter.post("/chathab/rooms/:roomId/listen", handle(async (req) => {
  const roomId = id(req.params.roomId);
  if (!roomId) return undefined;
  const out = await listen(roomId, req.userId);
  audit(req, "listen", { game: "chathab", roomId });
  return out;
}));
gamesMonitorRouter.post("/chathab/rooms/:roomId/mute", handle(async (req) => {
  const roomId = id(req.params.roomId);
  const userId = id(req.body?.userId);
  const minutes = Number(req.body?.minutes);
  if (!roomId || !userId || !Number.isInteger(minutes) || minutes < 0 || minutes > MAX_MUTE_MINUTES) return undefined;
  const out = await mute(roomId, userId, minutes);
  audit(req, "mute", { game: "chathab", roomId, userId, minutes });
  return out;
}));
gamesMonitorRouter.post("/chathab/reports/:reportId/resolve", handle(async (req) => {
  const reportId = id(req.params.reportId);
  if (!reportId) return undefined;
  const out = await resolveReport(reportId);
  audit(req, "resolve_report", { game: "chathab", reportId });
  return out;
}));
gamesMonitorRouter.get("/:game/events", handle((req) => gameEvents(gameOf(req.params.game))));
gamesMonitorRouter.get("/:game/live", handle((req) => gameLive(gameOf(req.params.game))));
gamesMonitorRouter.get("/:game/events/:eventId", handle(async (req) => {
  const game = gameOf(req.params.game);
  const eventId = id(req.params.eventId);
  if (!eventId) return undefined;
  const out = await gameEvent(game, eventId);
  audit(req, "view_event", { game, eventId });
  return out;
}));
gamesMonitorRouter.get("/:game/rooms/:roomId", handle(async (req) => {
  const game = gameOf(req.params.game);
  const roomId = id(req.params.roomId);
  if (!roomId) return undefined;
  const out = await gameRoom(game, roomId, req.userId);
  auditView(req, game, roomId);
  return out;
}));
