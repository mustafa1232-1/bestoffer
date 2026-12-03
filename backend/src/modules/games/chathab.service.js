/**
 * Purpose:
 * «چاي وچذب» tables: seats, turns, bots, timeouts, chat, reports, watching, XP and
 * Maslaki looks. docs/chathab_spec.md section 2; domino.service.js is the model.
 *
 * Critical notes:
 * - The server owns every hand and every tray's sour glass (`state.sourAt`).
 *   Clients and moderators receive viewFor(seat) only; raw state is never sent
 *   or logged, and SQL reads of it pick named keys (drunk, out), never the whole.
 * - Lock order: player advisory -> room -> seats -> profiles (by user id).
 *   Chat and look changes hold a profile only, and touch rooms after commit.
 * - Chat is stored masked; what was typed is kept only when flagged, for moderators.
 * - Head turns (look) live in this process's memory only, 10 s; never stored or logged.
 */
import crypto from "node:crypto";

import { pool, q } from "../../config/db.js";
import { emitRealtimeToUsers } from "../../shared/realtime/realtime-gateway.js";
import { AppError } from "../../shared/utils/errors.js";
import { botReaction, pickBots } from "./chathab.bots.js";
import { assertNotInEvent, featuredEvent } from "./chathab.event.js";
import * as rules from "./chathab.logic.js";
import {
  chathabVoiceAllowed, chathabVoiceAvailable, closeChathabVoiceRoom, issueChathabVoiceToken, removeChathabVoiceParticipant,
} from "./chathab.voice.js";
import { dominoDay as chathabDay, levelForXp, xpForLevel } from "./domino.catalog.js";
import { assertNoBlockedMembers, maskOffensiveText } from "./games.safety.js";

export const CHATHAB_TURN_SECONDS = 30;
const SLOW_TURN_SECONDS = 6;
const TURN_GRACE_MS = 1200;
const ROUND_PAUSE_MS = 4500;
const DEAL_MS = 2200;
const PUBLIC_WAIT_SECONDS = 20;
const LOBBY_IDLE_MINUTES = 30;
const GAME_IDLE_MINUTES = 5;
const WATCH_AFTER_END_MINUTES = 15;
const BOT_XP_DAILY_CAP = 200;
const XP_WIN = 40;
const XP_PLAY = 10;
const MAX_SEATS = 4;
export const CHAT_MAX_CHARS = 120;
const CHAT_GAP_MS = 2000;
const CHAT_FLAGS_TO_MUTE = 3;
const CHAT_MUTE_MINUTES = 10;
const REPORTS_PER_HOUR = 10;

// ---- catalog: looks (Maslaki cosmetics), reactions, chat phrases, badges

/** `level`, `wins` or `events` (tournaments won) opens an item. */
export const CHATHAB_ITEMS = Object.freeze({
  person: [
    { id: "shab", name: "الشاب", level: 1 },
    { id: "khala", name: "أم علي", level: 1 },
    { id: "haji", name: "الحجي", level: 1 },
    { id: "sara", name: "سارة", level: 1 },
    { id: "noor", name: "نور", level: 1 },
    { id: "zahraa", name: "زهراء", level: 1 },
    { id: "maryam", name: "مريم", level: 1 },
    { id: "ali", name: "علي", level: 1 },
    { id: "hussein", name: "حسين", level: 1 },
    { id: "yousif", name: "يوسف", level: 1 },
    { id: "ustath", name: "الأستاذ", level: 2 },
    { id: "usta", name: "الأسطة", level: 3 },
    { id: "doctora", name: "الدكتورة", level: 4 },
    { id: "captain", name: "الكابتن", level: 6 },
    { id: "sheikh", name: "الشيخ", level: 8 },
    { id: "singer", name: "الفنان", level: 10 },
    { id: "pasha", name: "الباشا", level: 12 },
    { id: "champ", name: "البطل", events: 1 },
  ],
  frame: [{ id: "none", name: "بلا إطار", level: 1 }, { id: "maslaki", name: "إطار مسلكي", level: 3 }],
  hat: [{ id: "none", name: "بلا طاقية", level: 1 }, { id: "maslaki", name: "طاقية مسلكي", level: 5 }],
  scarf: [{ id: "none", name: "بلا چفية", level: 1 }, { id: "maslaki", name: "چفية مسلكي", wins: 10 }],
  crown: [{ id: "none", name: "بلا تاج", level: 1 }, { id: "champ", name: "تاج البطل", events: 1 }],
});
export const CHATHAB_DEFAULT_LOOK = Object.freeze({ person: "shab", frame: "none", hat: "none", scarf: "none", crown: "none" });

/** The bots' sayings (chathab.bots.js) are among these. */
export const CHATHAB_REACTIONS = Object.freeze([
  { id: "laugh", emoji: "😂", name: "ضحكة" },
  { id: "clap", emoji: "👏", name: "تصفيق" },
  { id: "thumb", emoji: "👍", name: "عاشت إيدك" },
  { id: "tea", emoji: "☕", name: "استكان چاي" },
  { id: "wow", emoji: "😮", name: "ما توقعتها" },
  { id: "think", emoji: "🤔", name: "دا أفكر" },
  { id: "say_sorry", emoji: "🙏", name: "آسف" },
  { id: "say_good", emoji: "🌟", name: "لعبة حلوة" },
]);

/** The only words from the stands, and quick chips for players. */
export const CHATHAB_PHRASES = Object.freeze([
  { id: "trust_me", text: "صدگني 😇" },
  { id: "doubt", text: "ما أصدگ 🤨" },
  { id: "luck", text: "حظ أوفر 🍀" },
  { id: "nice", text: "لعبة حلوة 👏" },
  { id: "hurry", text: "يلا بسرعة ⏳" },
  { id: "hello", text: "هلا بالجميع 👋" },
  { id: "bravo", text: "عفية عليك 💪" },
]);

export const CHATHAB_BADGES = Object.freeze([
  { id: "first_win", name: "أول فوز", stat: "wins", n: 1 },
  { id: "wins10", name: "عشر انتصارات", stat: "wins", n: 10 },
  { id: "catcher", name: "كاشف الچذّابين", stat: "caught", n: 10 },
  { id: "champion", name: "بطل بطولة", stat: "events", n: 1 },
]);

const findItem = (kind, id) => CHATHAB_ITEMS[kind]?.find((i) => i.id === id) || null;
const progressOf = (row) => ({ level: levelForXp(row.xp), wins: row.wins, events: row.stats?.events || 0 });
const isUnlocked = (item, p) =>
  item.events ? p.events >= item.events : item.wins ? p.wins >= item.wins : p.level >= (item.level || 1);
const lockText = (item) =>
  item.events ? "يفتح بالفوز ببطولة" : item.wins ? `يفتح بعد ${item.wins} فوز` : `مستوى ${item.level}`;
const badgesEarned = (stats) => CHATHAB_BADGES.filter((b) => (stats[b.stat] || 0) >= b.n).map((b) => b.id);
const unlockedBetween = (before, after) =>
  Object.entries(CHATHAB_ITEMS).flatMap(([kind, items]) =>
    items.filter((i) => !isUnlocked(i, before) && isUnlocked(i, after)).map((i) => ({ kind, id: i.id, name: i.name })));

// ---- plumbing

export let wake = () => {};
export function onChathabChange(fn) {
  wake = fn;
}

export const randomInt = (n) => crypto.randomInt(n);
const inMs = (ms) => new Date(Date.now() + ms);
const untilMs = (at) => (at ? Math.max(0, new Date(at).getTime() - Date.now()) : null);

export async function transaction(run) {
  const client = await pool.connect();
  try {
    await client.query("BEGIN");
    const out = await run(client);
    await client.query("COMMIT");
    return out;
  } catch (error) {
    await client.query("ROLLBACK").catch(() => {});
    throw error?.chathab ? new AppError(error.message, { status: 409 }) : error;
  } finally {
    client.release();
  }
}

export async function lockRoom(client, roomId) {
  const r = await client.query(`SELECT * FROM chathab_room WHERE id=$1 FOR UPDATE`, [roomId]);
  if (!r.rows[0]) throw new AppError("CHATHAB_ROOM_NOT_FOUND", { status: 404 });
  return r.rows[0];
}

export async function loadSeats(client, roomId) {
  const r = await client.query(
    `SELECT s.*,u.full_name,u.image_url,p.xp FROM chathab_seat s
       LEFT JOIN app_user u ON u.id=s.user_id LEFT JOIN chathab_profile p ON p.user_id=s.user_id
      WHERE s.room_id=$1 ORDER BY s.seat`,
    [roomId]
  );
  return r.rows;
}

export function seatOf(seats, userId) {
  const seat = seats.find((s) => Number(s.user_id) === Number(userId));
  if (!seat) throw new AppError("CHATHAB_ROOM_FORBIDDEN", { status: 403 });
  return seat;
}

export async function saveRoom(client, room, patch = {}) {
  const next = { ...room, ...patch };
  const r = await client.query(
    `UPDATE chathab_room SET state=$2::jsonb,status=$3,winner_seat=$4,due_at=$5,started_at=$6,completed_at=$7,
       host_user_id=$8,players=$9,state_version=state_version+1,updated_at=NOW()
     WHERE id=$1 RETURNING state_version`,
    [
      room.id, JSON.stringify(next.state), next.status, next.winner_seat, next.due_at,
      next.started_at, next.completed_at, next.host_user_id, next.players,
    ]
  );
  next.state_version = r.rows[0]?.state_version ?? next.state_version;
  return next;
}

const turnSecondsOf = (seat) => (seat?.missed_turns >= 2 ? SLOW_TURN_SECONDS : CHATHAB_TURN_SECONDS);

/** When must the worker look at this room again? */
export function dueFor(state, seats, { extraMs = 0 } = {}) {
  if (state.phase === "round_over") return inMs(ROUND_PAUSE_MS + extraMs);
  if (state.phase !== "playing") return null;
  const seat = seats.find((s) => s.seat === state.turn);
  // Bots think like people: a second or two.
  if (!seat?.user_id) return inMs(1000 + randomInt(1500) + extraMs);
  // A player who keeps timing out is moved along quickly.
  return inMs(turnSecondsOf(seat) * 1000 + TURN_GRACE_MS + extraMs);
}

export function announce(room, seats) {
  const users = seats.map((s) => Number(s.user_id)).filter((id) => id > 0);
  wake();
  // The game is over: so is its call.
  if (room.visibility !== "solo" && ["completed", "cancelled"].includes(room.status)) closeChathabVoiceRoom(room.id);
  // Alone against bots polling covers it; the shared realtime queue stays free.
  if (users.length < 2) return;
  void Promise.allSettled(
    users.map((id) =>
      emitRealtimeToUsers([id], "chathab_room_updated", { roomId: Number(room.id) }, { module: "games" })
    )
  );
}

// ---- profile

export async function profileRow(client, userId, { lock = false } = {}) {
  await client.query(`INSERT INTO chathab_profile(user_id) VALUES($1) ON CONFLICT DO NOTHING`, [userId]);
  const r = await client.query(
    `SELECT * FROM chathab_profile WHERE user_id=$1${lock ? " FOR UPDATE" : ""}`,
    [userId]
  );
  return r.rows[0];
}

export const lookOf = (row) =>
  Object.fromEntries(Object.keys(CHATHAB_DEFAULT_LOOK).map((k) => [k, row?.look?.[k] || CHATHAB_DEFAULT_LOOK[k]]));

const mutedForMs = (row) => untilMs(row?.chat_muted_until) || 0;

function presentProfile(row) {
  const p = progressOf(row);
  const stats = { ...row.stats, wins: row.wins };
  return {
    xp: row.xp,
    level: p.level,
    levelXp: xpForLevel(p.level),
    nextLevelXp: xpForLevel(p.level + 1),
    games: row.games,
    wins: row.wins,
    look: lookOf(row),
    stats: { caught: stats.caught || 0, events: stats.events || 0, winStreak: stats.winStreak || 0 },
    badges: CHATHAB_BADGES.map((b) => ({
      id: b.id, name: b.name, goal: b.n, progress: Math.min(b.n, stats[b.stat] || 0), done: row.badges.includes(b.id),
    })),
    items: Object.fromEntries(Object.entries(CHATHAB_ITEMS).map(([kind, items]) => [
      kind, items.map((item) => ({ ...item, unlocked: isUnlocked(item, p), lock: lockText(item) })),
    ])),
    chatMutedForMs: mutedForMs(row),
  };
}

export async function getProfile(userId) {
  return presentProfile(await profileRow({ query: q }, userId));
}

export async function equip(userId, { kind, id }) {
  const item = Object.hasOwn(CHATHAB_ITEMS, kind) ? findItem(kind, id) : null;
  if (!item) throw new AppError("CHATHAB_ITEM_INVALID", { status: 400 });
  const row = await profileRow({ query: q }, userId);
  if (!isUnlocked(item, progressOf(row))) throw new AppError("CHATHAB_ITEM_LOCKED", { status: 403 });
  const r = await q(
    `UPDATE chathab_profile SET look=look||jsonb_build_object($2::text,$3::text),updated_at=NOW() WHERE user_id=$1 RETURNING *`,
    [userId, kind, id]
  );
  const profile = presentProfile(r.rows[0]);
  // Show the new look at any table they are sitting at.
  const rooms = await q(
    `UPDATE chathab_seat s SET look=$2::jsonb FROM chathab_room r
      WHERE r.id=s.room_id AND s.user_id=$1 AND r.status IN ('lobby','active') RETURNING s.room_id`,
    [userId, JSON.stringify(profile.look)]
  );
  for (const { room_id: roomId } of rooms.rows) {
    await q(`UPDATE chathab_room SET state_version=state_version+1 WHERE id=$1`, [roomId]);
  }
  return profile;
}

const botXpUsed = (row, today) => {
  const at = row.bot_xp_day;
  const day = at && new Date(at.getTime() - at.getTimezoneOffset() * 60_000).toISOString().slice(0, 10);
  return day === today ? row.bot_xp_today : 0;
};

/** The tournament champion: XP and the crown (stats.events). */
export async function grantChampion(client, userId, xp) {
  const row = await profileRow(client, userId, { lock: true });
  const stats = { ...row.stats, events: (row.stats.events || 0) + 1 };
  const earned = badgesEarned({ ...stats, wins: row.wins }).filter((id) => !row.badges.includes(id));
  await client.query(
    `UPDATE chathab_profile SET xp=xp+$2,stats=$3::jsonb,badges=$4::jsonb,updated_at=NOW() WHERE user_id=$1`,
    [userId, xp, JSON.stringify(stats), JSON.stringify([...row.badges, ...earned])]
  );
}

/** Calls that caught a liar since [fromSeq], kept past the 40-event window. */
function tallyCalls(state, fromSeq) {
  for (const e of state.events) {
    if (e.seq <= fromSeq || e.type !== "call" || !e.lie) continue;
    const mine = ((state.tally ||= {})[e.seat] ||= {});
    mine.caught = (mine.caught || 0) + 1;
  }
}

async function awardXp(client, seats, state, room) {
  // Only people who actually sat there lift the daily cap against bots.
  const here = seats.filter((s) => s.user_id && !s.gone && s.missed_turns < 2).length;
  const rewards = {};
  // Stable order: two rooms finishing together cannot deadlock on profiles.
  for (const s of seats.filter((x) => x.user_id).sort((a, b) => Number(a.user_id) - Number(b.user_id))) {
    const userId = Number(s.user_id);
    const won = s.seat === room.winner_seat;
    // Absent or walked out: nothing. No farming by leaving a table running.
    let gained = s.gone || s.missed_turns >= 2 ? 0 : won ? XP_WIN : XP_PLAY;
    const row = await profileRow(client, userId, { lock: true });
    const today = chathabDay();
    const used = botXpUsed(row, today);
    const capped = here < 2;
    if (capped) gained = Math.max(0, Math.min(gained, BOT_XP_DAILY_CAP - used));
    const stats = { ...row.stats };
    const caught = state.tally?.[s.seat]?.caught || 0;
    if (caught && !s.gone) stats.caught = (stats.caught || 0) + caught;
    // A streak is worth something only against people.
    if (!won) stats.winStreak = 0;
    else if (here >= 2) {
      stats.winStreak = (stats.winStreak || 0) + 1;
      stats.bestStreak = Math.max(stats.bestStreak || 0, stats.winStreak);
    }
    const wins = row.wins + (won ? 1 : 0);
    const earned = badgesEarned({ ...stats, wins }).filter((b) => !row.badges.includes(b));
    const before = progressOf(row);
    const after = progressOf({ xp: row.xp + gained, wins, stats });
    await client.query(
      `UPDATE chathab_profile SET xp=xp+$2,games=games+1,wins=$3,bot_xp_day=$4::date,bot_xp_today=$5,
         stats=$6::jsonb,badges=$7::jsonb,updated_at=NOW() WHERE user_id=$1`,
      [userId, gained, wins, today, capped ? used + gained : used, JSON.stringify(stats), JSON.stringify([...row.badges, ...earned])]
    );
    rewards[userId] = {
      gained, level: after.level, leveledUp: after.level > before.level,
      badges: earned.map((id) => CHATHAB_BADGES.find((b) => b.id === id)?.name || ""),
      unlocked: unlockedBetween(before, after),
    };
  }
  state.rewards = rewards;
}

// ---- views

/** Public and tournament tables may be watched (and are monitored). */
export const isWatchable = (room) => ["public", "cup"].includes(room.visibility);

/** People watching now; read together with a room aliased `r`. */
export const watchersSql = `(CASE WHEN r.visibility IN ('public','cup') THEN (SELECT COUNT(*)::int FROM chathab_watch w
  WHERE w.room_id=r.id AND w.seen_at > NOW()-INTERVAL '25 seconds') ELSE 0 END) AS watchers`;

const notBlocked = (other, me) => `NOT EXISTS (SELECT 1 FROM social_user_relation b
  WHERE b.status='blocked' AND b.user_a_id=LEAST(${other},${me}) AND b.user_b_id=GREATEST(${other},${me}))`;

/** Last masked messages, oldest first; nothing from someone the viewer blocked (or who blocked them). */
export async function loadMessages(client, roomId, viewerId, limit = 40) {
  const r = await client.query(
    `SELECT m.id,m.user_id,m.body,m.kind,m.created_at,u.full_name,s.seat FROM chathab_message m
       LEFT JOIN app_user u ON u.id=m.user_id
       LEFT JOIN chathab_seat s ON s.room_id=m.room_id AND s.user_id=m.user_id
      WHERE m.room_id=$1 AND (m.user_id IS NULL OR m.user_id=$2 OR ${notBlocked("m.user_id", "$2::bigint")})
      ORDER BY m.id DESC LIMIT $3`,
    [roomId, viewerId || 0, limit]
  );
  return r.rows.reverse().map((m) => ({
    id: Number(m.id), userId: m.user_id == null ? null : Number(m.user_id), name: m.full_name || "",
    seat: m.seat ?? null, body: m.body, kind: m.kind, at: m.created_at,
  }));
}

/** A watcher has no seat: the same shape, with nothing that belongs to a player. */
export function present(room, seats, userId, { watch = false, messages = [] } = {}) {
  const mine = watch ? { seat: null } : seatOf(seats, userId);
  const { state } = room;
  const playing = room.status === "active" && state.phase === "playing";
  const turnSeat = seats.find((s) => s.seat === state.turn);
  const now = lookDeps.now();
  return {
    room: {
      id: Number(room.id),
      inviteCode: !watch && room.visibility === "private" ? room.invite_code : null,
      hostUserId: Number(room.host_user_id),
      visibility: room.visibility,
      status: room.status,
      stateVersion: room.state_version,
      winnerSeat: room.winner_seat ?? null,
      eventId: room.event_id == null ? null : Number(room.event_id),
    },
    mySeat: mine.seat,
    watching: watch,
    watchers: room.watchers || 0,
    seats: seats.map((s) => {
      const drunk = state.drunk?.[s.seat] ?? 0;
      return {
        seat: s.seat,
        userId: s.user_id == null ? null : Number(s.user_id),
        isBot: s.user_id == null,
        name: s.user_id == null ? s.bot_name || "لاعب آلي" : s.full_name || "",
        imageUrl: s.image_url || null,
        // Cosmetics (a bot's persona stays on the server), plus {yaw, pitch}
        // while the player's head turn is fresh (v5 head sync, 10 s).
        look: { ...lookOf(s), ...headOf(room.id, s, now) },
        level: s.user_id == null ? null : levelForXp(s.xp || 0),
        away: s.user_id != null && Date.now() - new Date(s.last_seen_at).getTime() > 25_000,
        drunk,
        out: room.status !== "lobby" && state.out?.[s.seat] === true,
        left: room.status !== "lobby" && state.left?.[s.seat] === true, // walked out, no sour glass
        gone: Boolean(s.gone),
      };
    }),
    game: rules.viewFor(state, mine.seat),
    messages,
    turnEndsInMs: playing && room.due_at ? Math.max(0, new Date(room.due_at).getTime() - TURN_GRACE_MS - Date.now()) : null,
    nextDealInMs: room.status === "active" && state.phase === "round_over" ? untilMs(room.due_at) : null,
    startsInMs: room.status === "lobby" ? untilMs(room.due_at) : null,
    turnSeconds: turnSecondsOf(turnSeat),
    voiceAvailable: !watch && chathabVoiceAvailable(room, seats),
    // Disclosed to everyone at public and cup tables: moderators may watch and listen.
    monitored: isWatchable(room),
    reward: watch ? null : state.rewards?.[String(userId)] || null,
    serverTime: new Date().toISOString(),
    // Whoever asked: a watcher has no seat but still owns their messages.
    viewerId: Number(userId) || null,
  };
}

export async function snapshot(userId, roomId) {
  const [room, seats, messages] = await Promise.all([
    q(`SELECT r.*,${watchersSql} FROM chathab_room r WHERE r.id=$1`, [roomId]),
    loadSeats({ query: q }, roomId),
    loadMessages({ query: q }, roomId, userId),
  ]);
  if (!room.rows[0]) throw new AppError("CHATHAB_ROOM_NOT_FOUND", { status: 404 });
  const mine = seatOf(seats, userId);
  // Presence without turning every poll into a write.
  if (Date.now() - new Date(mine.last_seen_at).getTime() > 8000) {
    await q(`UPDATE chathab_seat SET last_seen_at=NOW() WHERE room_id=$1 AND user_id=$2`, [roomId, userId]);
  }
  return present(room.rows[0], seats, userId, { messages });
}

// ---- lobby

const CODE_CHARS = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
const inviteCode = () => Array.from({ length: 6 }, () => CODE_CHARS[randomInt(CODE_CHARS.length)]).join("");

export function lockPlayer(client, userId) {
  return client.query(`SELECT pg_advisory_xact_lock(719257, hashtext($1::text))`, [String(userId)]);
}

/** The table this player is at now. A tournament walk-out is free to go. */
export async function activeRoomId(client, userId) {
  const r = await client.query(
    `SELECT r.id FROM chathab_seat s JOIN chathab_room r ON r.id=s.room_id
      WHERE s.user_id=$1 AND NOT s.gone AND r.status IN ('lobby','active') ORDER BY r.updated_at DESC LIMIT 1`,
    [userId]
  );
  return r.rows[0] ? Number(r.rows[0].id) : null;
}

export async function takeSeat(client, roomId, seat, userId) {
  const profile = await profileRow(client, userId);
  await client.query(
    `INSERT INTO chathab_seat(room_id,seat,user_id,look) VALUES($1,$2,$3,$4::jsonb)`,
    [roomId, seat, userId, JSON.stringify(lookOf(profile))]
  );
}

/** Seats [total] players (bots fill what people left free) and deals the first round. */
export async function startTx(client, room, seats, total) {
  if (total < 2 || total > MAX_SEATS || seats.length > total) {
    throw new AppError("CHATHAB_NOT_ENOUGH_PLAYERS", { status: 409 });
  }
  // A lobby can have gaps after someone left: the game wants seats 0..n-1.
  if (seats.some((s, i) => s.seat !== i)) {
    await client.query(`DELETE FROM chathab_seat WHERE room_id=$1`, [room.id]);
    for (const [i, s] of seats.entries()) {
      await client.query(
        `INSERT INTO chathab_seat(room_id,seat,user_id,bot_name,look,last_seen_at) VALUES($1,$2,$3,$4,$5::jsonb,$6)`,
        [room.id, i, s.user_id, s.bot_name, JSON.stringify(s.look || {}), s.last_seen_at]
      );
    }
  }
  const bots = pickBots(total - seats.length, randomInt, seats.map((s) => s.bot_name));
  for (const [i, bot] of bots.entries()) {
    await client.query(
      `INSERT INTO chathab_seat(room_id,seat,user_id,bot_name,look) VALUES($1,$2,NULL,$3,$4::jsonb)`,
      [room.id, seats.length + i, bot.name, JSON.stringify(bot.look)]
    );
  }
  const all = await loadSeats(client, room.id);
  // The trays' sour glasses are drawn here, once per game.
  room.state = rules.newGame({ players: all.length, randomInt });
  rules.dealRound(room.state, randomInt);
  const next = await saveRoom(client, room, {
    status: "active", players: all.length, started_at: new Date(),
    due_at: dueFor(room.state, all, { extraMs: DEAL_MS }),
  });
  return { room: next, seats: all };
}

/** A new room with a free invite code; `columns` override the defaults. */
export async function insertRoom(client, columns) {
  for (let attempt = 0; attempt < 8; attempt += 1) {
    const cols = { invite_code: inviteCode(), state: JSON.stringify(rules.newGame({ players: MAX_SEATS })), ...columns };
    const keys = Object.keys(cols);
    const r = await client.query(
      `INSERT INTO chathab_room(${keys.join(",")}) VALUES(${keys.map((k, i) => (k === "state" ? `$${i + 1}::jsonb` : `$${i + 1}`)).join(",")})
       ON CONFLICT (invite_code) DO NOTHING RETURNING *`,
      keys.map((k) => cols[k])
    );
    if (r.rows[0]) return r.rows[0];
  }
  throw new AppError("CHATHAB_CODE_UNAVAILABLE", { status: 503 });
}

export async function createRoom(userId, { visibility, bots = 3 }) {
  const id = await transaction(async (client) => {
    await lockPlayer(client, userId);
    await assertNotInEvent(client, userId);
    const existing = await activeRoomId(client, userId);
    if (existing) return existing;
    const room = await insertRoom(client, {
      host_user_id: userId, visibility,
      due_at: visibility === "public" ? inMs(PUBLIC_WAIT_SECONDS * 1000) : null,
    });
    await takeSeat(client, room.id, 0, userId);
    if (visibility === "solo") await startTx(client, room, await loadSeats(client, room.id), bots + 1);
    return Number(room.id);
  });
  wake();
  return snapshot(userId, id);
}

const SKIPPABLE = ["CHATHAB_ROOM_FULL", "CHATHAB_ROOM_STARTED", "CHATHAB_ROOM_BLOCKED", "CHATHAB_ROOM_NOT_FOUND"];

/** Joins a waiting public table, or opens one that bots complete after 20 seconds. */
export async function quickMatch(userId) {
  await assertNotInEvent({ query: q }, userId);
  const existing = await activeRoomId({ query: q }, userId);
  if (existing) return snapshot(userId, existing);
  const open = await q(
    `SELECT r.invite_code FROM chathab_room r
      WHERE r.status='lobby' AND r.visibility='public'
        AND (SELECT COUNT(*) FROM chathab_seat s WHERE s.room_id=r.id) < $1
      ORDER BY r.created_at LIMIT 5`,
    [MAX_SEATS]
  );
  for (const room of open.rows) {
    try {
      return await joinRoom(userId, room.invite_code);
    } catch (error) {
      if (!SKIPPABLE.includes(error?.message)) throw error;
    }
  }
  return createRoom(userId, { visibility: "public" });
}

export async function joinRoom(userId, code) {
  const out = await transaction(async (client) => {
    await lockPlayer(client, userId);
    const found = await client.query(
      `SELECT * FROM chathab_room WHERE invite_code=$1 FOR UPDATE`, [String(code || "").trim().toUpperCase()]);
    const room = found.rows[0];
    if (!room || ["solo", "cup"].includes(room.visibility)) throw new AppError("CHATHAB_ROOM_NOT_FOUND", { status: 404 });
    let seats = await loadSeats(client, room.id);
    if (seats.some((s) => Number(s.user_id) === Number(userId))) return { room, seats };
    if (room.status !== "lobby") throw new AppError("CHATHAB_ROOM_STARTED", { status: 409 });
    await assertNotInEvent(client, userId);
    const other = await activeRoomId(client, userId);
    if (other) throw new AppError("CHATHAB_ALREADY_PLAYING", { status: 409, details: { roomId: other } });
    await assertNoBlockedMembers(client, userId, seats.map((s) => s.user_id), "CHATHAB_ROOM_BLOCKED");
    const seat = [0, 1, 2, 3].find((n) => !seats.some((s) => s.seat === n));
    if (seat == null) throw new AppError("CHATHAB_ROOM_FULL", { status: 409 });
    await takeSeat(client, room.id, seat, userId);
    seats = await loadSeats(client, room.id);
    // A full public table starts by itself.
    if (room.visibility === "public" && seats.length === MAX_SEATS) return startTx(client, room, seats, MAX_SEATS);
    return { room: await saveRoom(client, room), seats };
  });
  announce(out.room, out.seats);
  return snapshot(userId, Number(out.room.id));
}

/** The host starts: with the people seated, or `fill` empty chairs with bots. */
export async function startRoom(userId, roomId, { fill = false } = {}) {
  const out = await transaction(async (client) => {
    const room = await lockRoom(client, roomId);
    const seats = await loadSeats(client, roomId);
    seatOf(seats, userId);
    if (room.status === "active") return { room, seats };
    if (Number(room.host_user_id) !== Number(userId)) throw new AppError("CHATHAB_HOST_REQUIRED", { status: 403 });
    if (room.status !== "lobby") throw new AppError("CHATHAB_ROOM_FINISHED", { status: 409 });
    return startTx(client, room, seats, fill ? MAX_SEATS : seats.length);
  });
  announce(out.room, out.seats);
  return snapshot(userId, roomId);
}

export async function leaveRoom(userId, roomId) {
  const out = await transaction(async (client) => {
    const room = await lockRoom(client, roomId);
    const seats = await loadSeats(client, roomId);
    const mine = seats.find((s) => Number(s.user_id) === Number(userId) && !s.gone);
    if (!mine || ["completed", "cancelled"].includes(room.status)) return { room, seats };
    const rest = seats.filter((s) => s.user_id && !s.gone && s !== mine);
    if (room.status === "active") {
      await client.query(`UPDATE chathab_profile SET stats=jsonb_set(stats,'{winStreak}','0') WHERE user_id=$1`, [userId]);
    }
    // A tournament table: walking out is being out of the game.
    if (room.event_id && room.status === "active") {
      const wasIn = rules.isAlive(room.state, mine.seat);
      rules.retire(room.state, mine.seat);
      mine.gone = true;
      await client.query(`UPDATE chathab_seat SET gone=TRUE WHERE room_id=$1 AND seat=$2`, [roomId, mine.seat]);
      // Already out: nothing in the game changed, so the turn's clock keeps running.
      if (!wasIn) return { room: await saveRoom(client, room), seats };
      return { room: await settleTx(client, room, seats, room.state.seq), seats };
    }
    if (room.status === "lobby") {
      await client.query(`DELETE FROM chathab_seat WHERE room_id=$1 AND seat=$2`, [roomId, mine.seat]);
    } else {
      // A bot takes the chair, with its own face and manner.
      const [bot] = pickBots(1, randomInt, seats.map((s) => s.bot_name));
      await client.query(
        `UPDATE chathab_seat SET user_id=NULL,bot_name=$3,missed_turns=0,look=$4::jsonb WHERE room_id=$1 AND seat=$2`,
        [roomId, mine.seat, bot.name, JSON.stringify(bot.look)]
      );
      // Leaving a game with other people counts as played: it cannot hide a loss.
      if (rest.length) {
        await profileRow(client, userId);
        await client.query(`UPDATE chathab_profile SET games=games+1,updated_at=NOW() WHERE user_id=$1`, [userId]);
      }
    }
    if (!rest.length) {
      return { room: await saveRoom(client, room, { status: "cancelled", due_at: null, completed_at: new Date() }), seats };
    }
    const all = await loadSeats(client, roomId);
    const patch = {};
    if (Number(room.host_user_id) === Number(userId)) patch.host_user_id = rest[0].user_id;
    if (room.status === "active" && room.state.turn === mine.seat) patch.due_at = dueFor(room.state, all);
    return { room: await saveRoom(client, room, patch), seats: all };
  });
  announce(out.room, out.seats);
  if (out.room.visibility !== "solo") removeChathabVoiceParticipant(roomId, userId);
  return { ok: true };
}

/** The same table again. Friends of a private table meet in one new lobby. */
export async function playAgain(userId, roomId) {
  const { room, seats } = await snapshot(userId, roomId);
  if (room.status !== "completed") throw new AppError("CHATHAB_ROOM_STARTED", { status: 409 });
  if (room.visibility === "cup") throw new AppError("CHATHAB_ROOM_FINISHED", { status: 409 });
  if (room.visibility === "public") return quickMatch(userId);
  if (room.visibility === "solo") return createRoom(userId, { visibility: "solo", bots: Math.max(1, seats.length - 1) });
  const usable = async (code) => {
    if (!code) return null;
    try {
      return await joinRoom(userId, code);
    } catch (error) {
      if (SKIPPABLE.includes(error?.message)) return null;
      throw error;
    }
  };
  const before = (await q(`SELECT state->>'rematchCode' AS code FROM chathab_room WHERE id=$1`, [roomId])).rows[0].code;
  const joined = await usable(before);
  if (joined) return joined;
  const made = await createRoom(userId, { visibility: "private" });
  const mine = made.room.inviteCode;
  // Two friends pressing together: the first lobby wins.
  const claimed = await q(
    `UPDATE chathab_room SET state=jsonb_set(state,'{rematchCode}',to_jsonb($2::text))
      WHERE id=$1 AND state->>'rematchCode' IS NOT DISTINCT FROM $3 RETURNING 1`,
    [roomId, mine, before]
  );
  if (claimed.rows[0] || made.room.status !== "lobby") return made;
  const other = (await q(`SELECT state->>'rematchCode' AS code FROM chathab_room WHERE id=$1`, [roomId])).rows[0].code;
  if (!other || other === mine) return made;
  await leaveRoom(userId, made.room.id);
  return (await usable(other)) || createRoom(userId, { visibility: "private" });
}

// ---- play

/** The game is over: winner, XP, and the room closes. */
export async function finishTx(client, room, seats) {
  room.winner_seat = room.state.winner;
  await awardXp(client, seats, room.state, room);
  return saveRoom(client, room, { status: "completed", completed_at: new Date(), due_at: null });
}

export async function settleTx(client, room, seats, fromSeq) {
  tallyCalls(room.state, fromSeq);
  const said = botReaction(room.state, seats, fromSeq, randomInt);
  if (said) rules.pushEvent(room.state, { type: "react", ...said });
  if (room.state.phase === "game_over") return finishTx(client, room, seats);
  return saveRoom(client, room, { due_at: dueFor(room.state, seats) });
}

async function act(userId, roomId, commandId, apply) {
  const out = await transaction(async (client) => {
    const room = await lockRoom(client, roomId);
    const seats = await loadSeats(client, roomId);
    const mine = seatOf(seats, userId);
    const fresh = await client.query(
      `INSERT INTO chathab_command(room_id,user_id,command_id) VALUES($1,$2,$3) ON CONFLICT DO NOTHING RETURNING 1`,
      [roomId, userId, commandId]
    );
    if (!fresh.rows[0]) return { room, seats, repeated: true };
    if (room.status !== "active" || mine.gone) throw new AppError("CHATHAB_NOT_PLAYING", { status: 409 });
    const { seq } = room.state;
    apply(room.state, mine.seat);
    (room.state.played ||= {})[mine.seat] = true;
    if (mine.missed_turns) {
      mine.missed_turns = 0;
      await client.query(`UPDATE chathab_seat SET missed_turns=0 WHERE room_id=$1 AND seat=$2`, [roomId, mine.seat]);
    }
    return { room: await settleTx(client, room, seats, seq), seats };
  });
  if (!out.repeated) announce(out.room, out.seats);
  return snapshot(userId, roomId);
}

export const playCards = (userId, roomId, { cardIds, commandId }) =>
  act(userId, roomId, commandId, (state, seat) => rules.play(state, seat, cardIds));
export const callBluff = (userId, roomId, { commandId }) =>
  act(userId, roomId, commandId, (state, seat) => rules.call(state, seat));

const reactedAt = new Map();
export async function react(userId, roomId, { reaction }) {
  if (!CHATHAB_REACTIONS.some((r) => r.id === reaction)) throw new AppError("CHATHAB_ITEM_INVALID", { status: 400 });
  const key = `${roomId}:${userId}`;
  const now = Date.now();
  if (now - (reactedAt.get(key) || 0) < 2500) throw new AppError("CHATHAB_REACTION_TOO_FAST", { status: 429 });
  if (reactedAt.size > 5000) reactedAt.clear();
  reactedAt.set(key, now);
  const out = await transaction(async (client) => {
    const room = await lockRoom(client, roomId);
    const seats = await loadSeats(client, roomId);
    const mine = seatOf(seats, userId);
    // A tournament walk-out is in the stands now.
    if (room.status !== "active" || mine.gone) throw new AppError("CHATHAB_NOT_PLAYING", { status: 409 });
    rules.pushEvent(room.state, { type: "react", seat: mine.seat, reaction });
    return { room: await saveRoom(client, room), seats };
  });
  announce(out.room, out.seats);
  return { ok: true };
}

// ---- head sync: where each player is looking (docs/chathab_spec.md "Visual v5")

export const LOOK_TTL_MS = 10_000;
const LOOKS_PER_SECOND = 4;
/** `${roomId}:${seat}` -> {userId, yaw, pitch, at}. Memory only: never stored, never logged. */
const looks = new Map();
/** `${roomId}:${userId}` -> times of the last accepted looks (at most LOOKS_PER_SECOND). */
const lookTimes = new Map();
/** Swappable in tests: the clock and the realtime sender. */
export const lookDeps = { now: () => Date.now(), emit: emitRealtimeToUsers };

/** -1..1, in steps of 0.05; anything that is not a finite number is null. */
export function lookValue(value) {
  const n = typeof value === "number" ? value : NaN;
  if (!Number.isFinite(n)) return null;
  const v = Math.round(Math.max(-1, Math.min(1, n)) * 20) / 20;
  return v === 0 ? 0 : v; // no -0
}

function sweepLooks(now) {
  for (const [key, l] of looks) if (now - l.at > LOOK_TTL_MS) looks.delete(key);
  for (const [key, times] of lookTimes) if (now - (times.at(-1) || 0) > 1000) lookTimes.delete(key);
}

/** The fresh look of the person sitting in [s] now, if any. */
export function headOf(roomId, s, now = lookDeps.now()) {
  if (s.user_id == null || s.gone) return null;
  const l = looks.get(`${roomId}:${s.seat}`);
  if (!l || Number(l.userId) !== Number(s.user_id) || now - l.at > LOOK_TTL_MS) return null;
  return { yaw: l.yaw, pitch: l.pitch };
}

/** Forgets the look and the rate state of everyone (tests). */
export function resetLooks() {
  looks.clear();
  lookTimes.clear();
}

/**
 * A seated player turned their head. At most 4 a second (a faster one answers
 * CHATHAB_LOOK_TOO_FAST, which the app ignores); the other seated people get
 * `chathab_look` at once, watchers see it in the next snapshot.
 */
export async function look(userId, roomId, { yaw, pitch }) {
  const y = lookValue(yaw);
  const p = lookValue(pitch);
  if (y == null || p == null) throw new AppError("VALIDATION_ERROR", { status: 400 });
  const now = lookDeps.now();
  const rateKey = `${roomId}:${userId}`;
  const times = (lookTimes.get(rateKey) || []).filter((t) => now - t < 1000);
  if (times.length >= LOOKS_PER_SECOND) throw new AppError("CHATHAB_LOOK_TOO_FAST", { status: 429 });
  const r = await q(
    `SELECT r.status,s.seat,s.user_id,s.gone FROM chathab_room r JOIN chathab_seat s ON s.room_id=r.id WHERE r.id=$1`,
    [roomId]
  );
  if (!r.rows[0]) {
    const exists = await q(`SELECT 1 FROM chathab_room WHERE id=$1`, [roomId]);
    throw exists.rows[0]
      ? new AppError("CHATHAB_ROOM_FORBIDDEN", { status: 403 })
      : new AppError("CHATHAB_ROOM_NOT_FOUND", { status: 404 });
  }
  // Players of this table only: watchers and tournament walk-outs cannot.
  const mine = r.rows.find((s) => Number(s.user_id) === Number(userId) && !s.gone);
  if (!mine) throw new AppError("CHATHAB_ROOM_FORBIDDEN", { status: 403 });
  if (!["lobby", "active"].includes(r.rows[0].status)) throw new AppError("CHATHAB_NOT_PLAYING", { status: 409 });
  times.push(now);
  lookTimes.set(rateKey, times);
  if (looks.size > 20_000 || lookTimes.size > 20_000) sweepLooks(now);
  looks.set(`${roomId}:${mine.seat}`, { userId: Number(userId), yaw: y, pitch: p, at: now });
  const others = r.rows
    .filter((s) => s.user_id != null && !s.gone && Number(s.user_id) !== Number(userId))
    .map((s) => Number(s.user_id));
  if (others.length) {
    void Promise.resolve()
      .then(() => lookDeps.emit(others, "chathab_look", { roomId: Number(roomId), seat: mine.seat, yaw: y, pitch: p }, { module: "games" }))
      .catch(() => {});
  }
  return { ok: true, seat: mine.seat, yaw: y, pitch: p };
}

// ---- chat and reports

/** A room one may talk at (or report from): seated, or watching a public/tournament table. */
async function chatRoom(client, userId, roomId) {
  const r = await client.query(`SELECT * FROM chathab_room WHERE id=$1`, [roomId]);
  const room = r.rows[0];
  if (!room) throw new AppError("CHATHAB_ROOM_NOT_FOUND", { status: 404 });
  const seats = await loadSeats(client, roomId);
  // A tournament walk-out (gone) talks like a watcher: phrases only.
  const mine = seats.find((s) => Number(s.user_id) === Number(userId) && !s.gone) || null;
  if (!mine) {
    if (!isWatchable(room)) throw new AppError("CHATHAB_ROOM_FORBIDDEN", { status: 403 });
    await assertNoBlockedMembers(client, userId, seats.map((s) => s.user_id), "CHATHAB_ROOM_BLOCKED");
  }
  const ended = room.completed_at && Date.now() - new Date(room.completed_at).getTime() > WATCH_AFTER_END_MINUTES * 60_000;
  if (room.status === "cancelled" || ended) throw new AppError("CHATHAB_NOT_PLAYING", { status: 409 });
  return { room, seats, mine };
}

/** `{text}` from players (masked, flood-limited) or a fixed `{phrase}` from anyone at the table. */
export async function chat(userId, roomId, { text = null, phrase = null }) {
  const out = await transaction(async (client) => {
    await lockPlayer(client, userId);
    const { room, seats, mine } = await chatRoom(client, userId, roomId);
    // No free text from the stands.
    if (!mine && text != null) throw new AppError("CHATHAB_CHAT_PHRASES_ONLY", { status: 403 });
    const profile = await profileRow(client, userId, { lock: true });
    const muted = mutedForMs(profile);
    if (muted) throw new AppError("CHATHAB_CHAT_MUTED", { status: 403, details: { mutedForMs: muted } });
    const recent = await client.query(
      `SELECT 1 FROM chathab_message WHERE user_id=$1 AND created_at > NOW()-$2*INTERVAL '1 millisecond' LIMIT 1`,
      [userId, CHAT_GAP_MS]
    );
    if (recent.rows[0]) throw new AppError("CHATHAB_CHAT_TOO_FAST", { status: 429 });
    let body;
    let flagged = false;
    let original = null;
    if (phrase != null) {
      const item = CHATHAB_PHRASES.find((p) => p.id === phrase);
      if (!item) throw new AppError("CHATHAB_ITEM_INVALID", { status: 400 });
      body = item.text;
    } else {
      const masked = maskOffensiveText(text);
      ({ text: body, flagged } = masked);
      if (flagged) original = text;
    }
    const r = await client.query(
      `INSERT INTO chathab_message(room_id,user_id,body,flagged,original,kind) VALUES($1,$2,$3,$4,$5,$6) RETURNING id`,
      [roomId, userId, body, flagged, original, phrase != null ? "phrase" : "text"]
    );
    let mutedNow = false;
    if (flagged) {
      const n = await client.query(
        `SELECT COUNT(*)::int AS n FROM chathab_message WHERE user_id=$1 AND flagged AND created_at > NOW()-INTERVAL '10 minutes'`,
        [userId]
      );
      if (n.rows[0].n >= CHAT_FLAGS_TO_MUTE) {
        mutedNow = true;
        await client.query(
          `UPDATE chathab_profile SET chat_muted_until=NOW()+$2*INTERVAL '1 minute',updated_at=NOW() WHERE user_id=$1`,
          [userId, CHAT_MUTE_MINUTES]
        );
      }
    }
    return { room, seats, id: Number(r.rows[0].id), flagged, muted: mutedNow };
  });
  // After commit: a new message is a new version of the table for pollers.
  await q(`UPDATE chathab_room SET state_version=state_version+1 WHERE id=$1`, [roomId]);
  announce(out.room, out.seats);
  return { ok: true, messageId: out.id, flagged: out.flagged, muted: out.muted };
}

export async function report(userId, roomId, { messageId = null, userId: targetId = null, reason }) {
  await transaction(async (client) => {
    await lockPlayer(client, userId);
    const { seats } = await chatRoom(client, userId, roomId);
    let reported = targetId;
    if (messageId) {
      const m = await client.query(`SELECT user_id FROM chathab_message WHERE id=$1 AND room_id=$2`, [messageId, roomId]);
      if (!m.rows[0]) throw new AppError("CHATHAB_MESSAGE_NOT_FOUND", { status: 404 });
      reported = m.rows[0].user_id == null ? null : Number(m.rows[0].user_id);
    } else if (!seats.some((s) => Number(s.user_id) === Number(reported))) {
      throw new AppError("CHATHAB_REPORT_INVALID", { status: 400 });
    }
    if (!reported || Number(reported) === Number(userId)) throw new AppError("CHATHAB_REPORT_INVALID", { status: 400 });
    const used = await client.query(
      `SELECT COUNT(*) FILTER (WHERE created_at > NOW()-INTERVAL '1 hour')::int AS hour,
              COUNT(*) FILTER (WHERE room_id=$2 AND reported_user_id=$3 AND message_id IS NOT DISTINCT FROM $4)::int AS same
         FROM chathab_report WHERE reporter_id=$1 AND created_at > NOW()-INTERVAL '1 day'`,
      [userId, roomId, reported, messageId]
    );
    // The same report twice is one report.
    if (used.rows[0].same) return;
    if (used.rows[0].hour >= REPORTS_PER_HOUR) throw new AppError("CHATHAB_REPORT_LIMIT", { status: 429 });
    await client.query(
      `INSERT INTO chathab_report(room_id,message_id,reporter_id,reported_user_id,reason) VALUES($1,$2,$3,$4,$5)`,
      [roomId, messageId, userId, reported, reason]
    );
  });
  return { ok: true };
}

// ---- watching, live tables, voice

const watchedAt = new Map();
export async function watch(userId, roomId) {
  const load = () => q(
    `SELECT r.*,${watchersSql} FROM chathab_room r WHERE r.id=$1 AND r.visibility IN ('public','cup')
        AND (r.status='active' OR (r.status IN ('completed','cancelled')
          AND r.started_at IS NOT NULL AND r.updated_at > NOW()-INTERVAL '${WATCH_AFTER_END_MINUTES} minutes'))`,
    [roomId]
  );
  const [found, seats, messages] = await Promise.all([
    load(), loadSeats({ query: q }, roomId), loadMessages({ query: q }, roomId, userId),
  ]);
  let room = found.rows[0];
  if (!room) throw new AppError("CHATHAB_ROOM_NOT_FOUND", { status: 404 });
  await assertNoBlockedMembers({ query: q }, userId, seats.map((s) => s.user_id), "CHATHAB_ROOM_BLOCKED");
  const key = `${roomId}:${userId}`;
  if (Date.now() - (watchedAt.get(key) || 0) > 8000) {
    if (watchedAt.size > 5000) watchedAt.clear();
    watchedAt.set(key, Date.now());
    await q(
      `INSERT INTO chathab_watch(room_id,user_id) VALUES($1,$2) ON CONFLICT (room_id,user_id) DO UPDATE SET seen_at=NOW()`,
      [roomId, userId]
    );
    room = (await load()).rows[0] || room;
  }
  return present(room, seats, userId, { watch: true, messages });
}

/** Public and tournament tables being played now, most watched first. */
export async function live(userId, { limit = 30 } = {}) {
  const r = await q(
    `SELECT r.id,r.visibility,r.event_id,r.state->'round' AS round,r.state->'drunk' AS drunk,r.state->'out' AS out,r.state->'left' AS left_seats,${watchersSql}
       FROM chathab_room r
      WHERE r.status='active' AND r.visibility IN ('public','cup')
        AND EXISTS (SELECT 1 FROM chathab_seat s WHERE s.room_id=r.id AND s.user_id IS NOT NULL
                      AND s.last_seen_at > NOW()-INTERVAL '1 minute')
        AND NOT EXISTS (SELECT 1 FROM chathab_seat s WHERE s.room_id=r.id AND s.user_id=$1)
        AND NOT EXISTS (SELECT 1 FROM chathab_seat s JOIN social_user_relation b
              ON b.status='blocked' AND b.user_a_id=LEAST(s.user_id,$1::bigint) AND b.user_b_id=GREATEST(s.user_id,$1::bigint)
            WHERE s.room_id=r.id AND s.user_id IS NOT NULL)
      ORDER BY watchers DESC,r.started_at DESC LIMIT $2`,
    [userId, limit]
  );
  const seats = await q(
    `SELECT s.room_id,s.seat,s.user_id,s.bot_name,s.look,u.full_name FROM chathab_seat s
       LEFT JOIN app_user u ON u.id=s.user_id WHERE s.room_id=ANY($1::bigint[]) ORDER BY s.seat`,
    [r.rows.map((x) => x.id)]
  );
  return {
    tables: r.rows.map((x) => ({
      roomId: Number(x.id), visibility: x.visibility, eventId: x.event_id == null ? null : Number(x.event_id),
      round: x.round,
      players: seats.rows.filter((s) => s.room_id === x.id).map((s) => ({
        name: s.user_id ? s.full_name : s.bot_name || "لاعب آلي",
        isBot: !s.user_id,
        person: s.look?.person || "shab",
        drunk: x.drunk?.[s.seat] ?? 0,
        out: x.out?.[s.seat] === true,
        left: x.left_seats?.[s.seat] === true,
      })),
      watchers: x.watchers,
    })),
  };
}

export async function voice(userId, roomId) {
  const [found, seats] = await Promise.all([
    q(`SELECT * FROM chathab_room WHERE id=$1`, [roomId]),
    loadSeats({ query: q }, roomId),
  ]);
  const room = found.rows[0];
  if (!room) throw new AppError("CHATHAB_ROOM_NOT_FOUND", { status: 404 });
  const mine = seatOf(seats, userId);
  if (mine.gone || !chathabVoiceAllowed(room, seats)) throw new AppError("CHATHAB_VOICE_UNAVAILABLE", { status: 409 });
  await assertNoBlockedMembers({ query: q }, userId, seats.map((s) => s.user_id), "CHATHAB_ROOM_BLOCKED");
  return issueChathabVoiceToken(room, userId, mine.full_name);
}

// ---- worker

async function advanceRoom(roomId) {
  const out = await transaction(async (client) => {
    const r = await client.query(
      `SELECT * FROM chathab_room WHERE id=$1 AND status IN ('lobby','active') AND due_at<=NOW() FOR UPDATE SKIP LOCKED`,
      [roomId]
    );
    const room = r.rows[0];
    if (!room) return null;
    const seats = await loadSeats(client, roomId);
    if (room.status === "lobby") {
      if (!seats.length) return { room: await saveRoom(client, room, { status: "cancelled", due_at: null }), seats };
      // A public table waited long enough: bots take the empty chairs.
      return startTx(client, room, seats, MAX_SEATS);
    }
    const { state } = room;
    if (state.phase === "round_over") {
      rules.dealRound(state, randomInt);
      return { room: await saveRoom(client, room, { due_at: dueFor(state, seats, { extraMs: DEAL_MS }) }), seats };
    }
    if (state.phase !== "playing") return { room: await saveRoom(client, room, { due_at: null }), seats };
    const seat = seats.find((s) => s.seat === state.turn);
    const { seq } = state;
    // Timed out: the table plays on with a careful move for the absent player.
    const move = rules.chooseMove(state, state.turn, {
      persona: seat?.user_id ? "honest" : seat?.look?.persona, randomInt,
    });
    if (seat?.user_id) {
      seat.missed_turns += 1;
      await client.query(`UPDATE chathab_seat SET missed_turns=$3 WHERE room_id=$1 AND seat=$2`, [roomId, seat.seat, seat.missed_turns]);
    }
    if (move?.kind === "call") rules.call(state, state.turn);
    else if (move?.kind === "play") rules.play(state, state.turn, move.cardIds);
    return { room: await settleTx(client, room, seats, seq), seats };
  });
  if (out) announce(out.room, out.seats);
  return Boolean(out);
}

export async function runChathabDue() {
  const due = await q(
    `SELECT id FROM chathab_room WHERE status IN ('lobby','active') AND due_at<=NOW() ORDER BY due_at LIMIT 64`
  );
  let changed = 0;
  let failed = 0;
  for (let i = 0; i < due.rows.length; i += 6) {
    const results = await Promise.allSettled(due.rows.slice(i, i + 6).map((r) => advanceRoom(r.id)));
    changed += results.filter((r) => r.status === "fulfilled" && r.value).length;
    for (const [k, r] of results.entries()) {
      if (r.status !== "rejected") continue;
      failed += 1;
      const id = due.rows[i + k].id;
      console.warn(JSON.stringify({ event: "chathab_advance_failed", roomId: Number(id), code: r.reason?.code || r.reason?.message }));
      // Never spin on a broken room.
      await q(`UPDATE chathab_room SET due_at=NOW()+INTERVAL '5 seconds' WHERE id=$1`, [id]).catch(() => {});
    }
  }
  return { changed, failed };
}

export async function nextChathabDueMs() {
  const r = await q(
    `SELECT CASE WHEN MIN(due_at) IS NOT NULL THEN GREATEST(0,EXTRACT(EPOCH FROM MIN(due_at)-clock_timestamp())*1000)::int END AS ms
       FROM chathab_room WHERE status IN ('lobby','active') AND due_at IS NOT NULL`
  );
  return r.rows[0]?.ms == null ? null : Number(r.rows[0].ms);
}

/** Tables every human has walked away from; old commands and watchers. */
export async function cancelIdleChathabRooms() {
  const r = await q(
    `UPDATE chathab_room r SET status='cancelled',due_at=NULL,completed_at=NOW(),
        state_version=state_version+1,updated_at=NOW()
      WHERE r.status IN ('lobby','active')
        AND r.created_at < NOW() - INTERVAL '${GAME_IDLE_MINUTES} minutes'
        AND NOT EXISTS (
          SELECT 1 FROM chathab_seat s WHERE s.room_id=r.id AND s.user_id IS NOT NULL AND NOT s.gone
            AND s.last_seen_at > NOW() - (CASE WHEN r.status='lobby'
              THEN ${LOBBY_IDLE_MINUTES} ELSE ${GAME_IDLE_MINUTES} END * INTERVAL '1 minute'))
      RETURNING r.id,r.visibility`
  );
  await q(
    `DELETE FROM chathab_command c USING chathab_room r
      WHERE r.id=c.room_id AND r.status IN ('completed','cancelled') AND r.updated_at < NOW() - INTERVAL '1 hour'`
  );
  await q(`DELETE FROM chathab_watch WHERE seen_at < NOW()-INTERVAL '10 minutes'`);
  for (const room of r.rows) if (room.visibility !== "solo") closeChathabVoiceRoom(room.id);
  if (r.rowCount) wake();
  return r.rowCount;
}

export async function home(userId) {
  // The profile row first: what follows reads it.
  const profile = await getProfile(userId);
  const [active, tables, event] = await Promise.all([
    activeRoomId({ query: q }, userId),
    live(userId, { limit: 10 }),
    featuredEvent(userId),
  ]);
  return {
    profile,
    activeRoomId: active,
    live: tables.tables,
    event,
    items: { reactions: CHATHAB_REACTIONS, phrases: CHATHAB_PHRASES },
  };
}
