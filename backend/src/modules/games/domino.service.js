/**
 * Purpose:
 * Domino rooms: seats, turns, bots, timeouts, XP and cosmetics.
 *
 * Critical notes:
 * - The server owns every hand. Clients receive viewFor(seat) only.
 * - Every change locks the room row first, then seats/profiles.
 */
import crypto from "node:crypto";

import { pool, q } from "../../config/db.js";
import { emitRealtimeToUsers } from "../../shared/realtime/realtime-gateway.js";
import { AppError } from "../../shared/utils/errors.js";
import { botReaction, pickBots } from "./domino.bots.js";
import {
  badgeItems,
  badgesEarned,
  DOMINO_BADGES,
  DOMINO_DEFAULTS,
  DOMINO_GIFTS,
  DOMINO_ITEMS,
  dominoDay,
  findItem,
  isUnlocked,
  levelForXp,
  tasksFor,
  unlockedBetween,
  xpForLevel,
} from "./domino.catalog.js";
import { assertNotInCup as notInCup, openCup, replaceCupPlayer } from "./domino.cup.js";
import { assertNotInEvent, featuredEvent } from "./domino.event.js";
import { addPoints, leagueSummary, ratePoints } from "./domino.league.js";
import * as rules from "./domino.logic.js";
import { invites } from "./domino.social.js";
import {
  dominoTalkOpen, dominoTalkTable, dominoVoiceAvailable, removeDominoVoiceParticipant, syncDominoTalkVoice,
} from "./domino.voice.js";
import { assertNoBlockedMembers } from "./games.safety.js";

export const DOMINO_TURN_SECONDS = 25;
const TURN_GRACE_MS = 1200;
const ROUND_PAUSE_MS = 6500;
/** Tournament tables: talk before the first deal, at most this long (or until all are ready). */
export const TALK_SECONDS = 60;
/** Talk tables (tournament and private): the break between hands, at most this long. */
export const ROUND_TALK_SECONDS = 15;
/** Everyone ready: a short beat so the last word lands before the deal. */
const READY_PAUSE_MS = 2500;
const DEAL_MS = 2600;
const PUBLIC_WAIT_SECONDS = 20;
const LOBBY_IDLE_MINUTES = 30;
const GAME_IDLE_MINUTES = 5;
const BOT_XP_DAILY_CAP = 400;

/** Not in a cup, nor checked in to a tournament that is on. */
export async function assertNotInCup(client, userId) {
  await notInCup(client, userId);
  await assertNotInEvent(client, userId);
}

export let wake = () => {};
export function onDominoChange(fn) {
  wake = fn;
}

export const randomInt = (n) => crypto.randomInt(n);

export async function transaction(run) {
  const client = await pool.connect();
  try {
    await client.query("BEGIN");
    const out = await run(client);
    await client.query("COMMIT");
    return out;
  } catch (error) {
    await client.query("ROLLBACK").catch(() => {});
    throw error?.domino ? new AppError(error.message, { status: 409 }) : error;
  } finally {
    client.release();
  }
}

export async function lockRoom(client, roomId) {
  const r = await client.query(`SELECT * FROM domino_room WHERE id=$1 FOR UPDATE`, [roomId]);
  if (!r.rows[0]) throw new AppError("DOMINO_ROOM_NOT_FOUND", { status: 404 });
  return r.rows[0];
}

export async function loadSeats(client, roomId) {
  const r = await client.query(
    `SELECT s.*,u.full_name,u.image_url,p.xp,p.tier,COALESCE(p.always_ready,FALSE) AS always_ready FROM domino_seat s
       LEFT JOIN app_user u ON u.id=s.user_id LEFT JOIN domino_profile p ON p.user_id=s.user_id WHERE s.room_id=$1 ORDER BY s.seat`,
    [roomId]
  );
  return r.rows;
}

export function seatOf(seats, userId) {
  const seat = seats.find((s) => Number(s.user_id) === Number(userId));
  if (!seat) throw new AppError("DOMINO_ROOM_FORBIDDEN", { status: 403 });
  return seat;
}

export async function saveRoom(client, room, patch = {}) {
  const next = { ...room, ...patch };
  await client.query(
    `UPDATE domino_room SET state=$2::jsonb,status=$3,winner_side=$4,due_at=$5,
       started_at=$6,completed_at=$7,host_user_id=$8,state_version=state_version+1,updated_at=NOW()
     WHERE id=$1`,
    [
      room.id,
      JSON.stringify(next.state),
      next.status,
      next.winner_side,
      next.due_at,
      next.started_at,
      next.completed_at,
      next.host_user_id,
    ]
  );
  return next;
}

const inMs = (ms) => new Date(Date.now() + ms);

function botDelay(state, persona) {
  // A human pace; quicker when there is nothing to think about.
  const moves = rules.legalMoves(state, state.turn).length;
  if (persona === "fast") return 600 + randomInt(500);
  if (persona === "haji") return 1300 + randomInt(700) + (moves > 1 ? randomInt(900) : 0);
  return 900 + randomInt(700) + (moves > 1 ? randomInt(900) : 0);
}

/** Bots, the "always ready" and those who pressed ready. */
export const talkReady = (state, seats) =>
  seats.every((s) => !s.user_id || s.always_ready || state.ready?.[s.seat] === true);

/** When must the worker look at this room again? A tournament table talks between hands. */
function dueFor(state, seats, { extraMs = 0, room = null } = {}) {
  if (state.phase === "round_over") {
    if (!dominoTalkTable(room)) return inMs(ROUND_PAUSE_MS);
    return inMs(talkReady(state, seats) ? ROUND_PAUSE_MS : ROUND_TALK_SECONDS * 1000);
  }
  if (state.phase !== "playing") return null;
  const seat = seats.find((s) => s.seat === state.turn);
  if (!seat?.user_id) return inMs(botDelay(state, seat?.look?.persona) + extraMs);
  // A player who keeps timing out is moved along quickly.
  const seconds = seat.missed_turns >= 2 ? 4 : DOMINO_TURN_SECONDS;
  return inMs(seconds * 1000 + TURN_GRACE_MS + extraMs);
}

export function announce(room, seats) {
  const users = seats.map((s) => Number(s.user_id)).filter((id) => id > 0);
  wake();
  syncDominoTalkVoice(room);
  // Alone against bots nobody else needs a hint: polling covers it, and the
  // shared realtime queue stays free.
  if (users.length < 2) return;
  void Promise.allSettled(
    users.map((id) =>
      emitRealtimeToUsers([id], "domino_room_updated", { roomId: Number(room.id) }, { module: "games" })
    )
  );
}

// ---- profile

export async function profileRow(client, userId, { lock = false } = {}) {
  await client.query(`INSERT INTO domino_profile(user_id) VALUES($1) ON CONFLICT DO NOTHING`, [userId]);
  const r = await client.query(
    `SELECT * FROM domino_profile WHERE user_id=$1${lock ? " FOR UPDATE" : ""}`,
    [userId]
  );
  return r.rows[0];
}

export const lookOf = (row) => ({
  tiles: row.tiles, table: row.table_skin, hand: row.hand,
  back: row.back, sleeve: row.sleeve, room: row.room, finish: row.finish, person: row.person,
});
const LOOK_COLUMNS = {
  tiles: "tiles", table: "table_skin", hand: "hand",
  back: "back", sleeve: "sleeve", room: "room", finish: "finish", person: "person",
};
const badgeName = (id) => DOMINO_BADGES.find((b) => b.id === id)?.name || "";

/** Today's counters; yesterday's are simply dropped. */
function dailyOf(row, day = dominoDay()) {
  const d = row.daily;
  return d?.day === day ? { day, m: { ...d.m }, claimed: [...(d.claimed || [])] } : { day, m: {}, claimed: [] };
}

function giftOf(row, day = dominoDay()) {
  const ready = row.gift_day !== day;
  const kept = row.gift_day === day || row.gift_day === dominoDay(Date.now() - 86_400_000);
  const streak = kept ? row.gift_streak : 0;
  const next = ready ? streak + 1 : Math.max(1, streak);
  return { ready, streak, day: ((next - 1) % 7) + 1, xp: DOMINO_GIFTS[(next - 1) % 7], days: DOMINO_GIFTS };
}

function presentProfile(row) {
  const level = levelForXp(row.xp);
  const daily = dailyOf(row);
  const stats = { ...row.stats, wins: row.wins };
  return {
    xp: row.xp,
    level,
    levelXp: xpForLevel(level),
    nextLevelXp: xpForLevel(level + 1),
    games: row.games,
    wins: row.wins,
    roundsWon: row.rounds_won,
    look: lookOf(row),
    tier: row.tier,
    streak: row.stats.winStreak || 0,
    gift: giftOf(row),
    tasks: tasksFor(daily.day).map((t) => ({
      id: t.id, name: t.name, xp: t.xp, goal: t.n,
      progress: Math.min(t.n, daily.m[t.metric] || 0),
      claimed: daily.claimed.includes(t.id),
    })),
    badges: DOMINO_BADGES.map((b) => ({
      id: b.id, name: b.name, goal: b.n, done: row.badges.includes(b.id),
      progress: Math.min(b.n, stats[b.stat] || 0),
      gift: badgeItems([b.id]).map((i) => i.name).join("، "),
    })),
    items: Object.fromEntries(
      Object.entries(DOMINO_ITEMS).map(([kind, items]) => [
        kind,
        items.map((item) => ({
          ...item,
          unlocked: isUnlocked(item, level, row.badges),
          lock: item.badge ? badgeName(item.badge) : `مستوى ${item.level}`,
        })),
      ])
    ),
  };
}

export async function getProfile(userId) {
  return presentProfile(await profileRow({ query: q }, userId));
}

export async function equip(userId, { kind, id }) {
  const column = Object.hasOwn(LOOK_COLUMNS, kind) ? LOOK_COLUMNS[kind] : null;
  const item = column && findItem(kind, id);
  if (!item) throw new AppError("DOMINO_ITEM_INVALID", { status: 400 });
  const row = await profileRow({ query: q }, userId);
  if (!isUnlocked(item, levelForXp(row.xp), row.badges)) throw new AppError("DOMINO_ITEM_LOCKED", { status: 403 });
  const r = await q(
    `UPDATE domino_profile SET ${column}=$2,updated_at=NOW() WHERE user_id=$1 RETURNING *`,
    [userId, id]
  );
  const profile = presentProfile(r.rows[0]);
  // Show the new look at any table they are sitting at.
  const rooms = await q(
    `UPDATE domino_seat s SET look=$2::jsonb FROM domino_room r
      WHERE r.id=s.room_id AND s.user_id=$1 AND r.status IN ('lobby','active') RETURNING s.room_id`,
    [userId, JSON.stringify(profile.look)]
  );
  for (const { room_id: roomId } of rooms.rows) {
    await q(`UPDATE domino_room SET state_version=state_version+1 WHERE id=$1`, [roomId]);
  }
  return profile;
}

const botXpUsed = (row, today) => {
  const at = row.bot_xp_day;
  const day = at && new Date(at.getTime() - at.getTimezoneOffset() * 60_000).toISOString().slice(0, 10);
  return day === today ? row.bot_xp_today : 0;
};

/**
 * Cosmetic XP and achievements from the league and the cup. When [capped] says
 * so (given the stats before), the XP counts toward today's bot cap.
 */
export async function grantTx(client, userId, xp, change = (stats) => stats, { capped = () => false } = {}) {
  const row = await profileRow(client, userId, { lock: true });
  const today = dominoDay();
  if (capped(row.stats)) {
    const used = botXpUsed(row, today);
    xp = Math.max(0, Math.min(xp, BOT_XP_DAILY_CAP - used));
    await client.query(
      `UPDATE domino_profile SET bot_xp_day=$2::date,bot_xp_today=$3 WHERE user_id=$1`,
      [userId, today, used + xp]
    );
  }
  const stats = change(row.stats);
  const earned = badgesEarned({ ...stats, wins: row.wins }).filter((id) => !row.badges.includes(id));
  await client.query(
    `UPDATE domino_profile SET xp=xp+$2,stats=$3::jsonb,badges=$4::jsonb,updated_at=NOW() WHERE user_id=$1`,
    [userId, xp, JSON.stringify(stats), JSON.stringify([...row.badges, ...earned])]
  );
}

/** Adds XP outside a game: the daily gift and finished tasks. */
async function claim(userId, change) {
  return transaction(async (client) => {
    const row = await profileRow(client, userId, { lock: true });
    const patch = change(row);
    const stats = patch.stats || row.stats;
    const earned = badgesEarned({ ...stats, wins: row.wins }).filter((id) => !row.badges.includes(id));
    const r = await client.query(
      `UPDATE domino_profile SET xp=xp+$2,daily=$3::jsonb,gift_day=$4,gift_streak=$5,stats=$6::jsonb,
         badges=$7::jsonb,updated_at=NOW() WHERE user_id=$1 RETURNING *`,
      [
        userId, patch.xp, JSON.stringify(patch.daily || row.daily), patch.giftDay || row.gift_day,
        patch.giftStreak || row.gift_streak, JSON.stringify(stats), JSON.stringify([...row.badges, ...earned]),
      ]
    );
    const before = levelForXp(row.xp);
    const level = levelForXp(r.rows[0].xp);
    return {
      profile: presentProfile(r.rows[0]),
      reward: {
        gained: patch.xp, level, leveledUp: level > before,
        unlocked: [...unlockedBetween(before, level), ...badgeItems(earned)],
      },
    };
  });
}

export const claimGift = (userId) =>
  claim(userId, (row) => {
    const day = dominoDay();
    const gift = giftOf(row, day);
    if (!gift.ready) throw new AppError("DOMINO_ALREADY_CLAIMED", { status: 409 });
    const giftStreak = gift.streak + 1;
    return {
      xp: gift.xp, giftDay: day, giftStreak,
      stats: { ...row.stats, bestGift: Math.max(row.stats.bestGift || 0, giftStreak) },
    };
  });

export const claimTask = (userId, taskId) =>
  claim(userId, (row) => {
    const daily = dailyOf(row);
    const task = tasksFor(daily.day).find((t) => t.id === taskId);
    if (!task) throw new AppError("DOMINO_ITEM_INVALID", { status: 400 });
    if (daily.claimed.includes(task.id)) throw new AppError("DOMINO_ALREADY_CLAIMED", { status: 409 });
    if ((daily.m[task.metric] || 0) < task.n) throw new AppError("DOMINO_TASK_OPEN", { status: 409 });
    daily.claimed.push(task.id);
    return { xp: task.xp, daily };
  });

async function awardXp(client, seats, state, room) {
  // Someone who left a game under way was a real opponent; a seat nobody is
  // playing is not. The daily cap is lifted only at a public table, with another
  // person still there, under the daily pair limit: a second account of one's
  // own cannot mint levels.
  const here = seats.filter((s) => s.user_id && s.missed_turns < 2).length;
  const humans = here + (state.leavers || []).filter((l) => l.here).length;
  const rewards = {};
  const rated = await ratePoints(client, room, seats, state);
  // Stable order: two rooms finishing together cannot deadlock on profiles.
  for (const s of [...seats].filter((x) => x.user_id).sort((a, b) => Number(a.user_id) - Number(b.user_id))) {
    const userId = Number(s.user_id);
    const side = rules.sideOf(state.mode, s.seat);
    const won = side === room.winner_side;
    let gained = (won ? 80 : 25) + state.roundWins[side] * 8;
    if (humans < 2) gained = Math.round(gained / 2);
    // Absent players get nothing: no farming by leaving a table running.
    if (s.missed_turns >= 2) gained = 0;
    const row = await profileRow(client, userId, { lock: true });
    const today = dominoDay();
    const usedToday = botXpUsed(row, today);
    const capped = here < 2 || !rated.has(userId);
    if (capped) gained = Math.max(0, Math.min(gained, BOT_XP_DAILY_CAP - usedToday));
    const before = levelForXp(row.xp);
    const after = levelForXp(row.xp + gained);
    // Tasks and achievements only count for someone who actually played.
    const present = s.missed_turns < 2;
    const stats = { ...row.stats };
    const daily = dailyOf(row, today);
    const mine = state.tally?.[s.seat] || {};
    const online = humans >= 2 && rated.has(userId);
    const bump = (into, key, n) => { if (n) into[key] = (into[key] || 0) + n; };
    if (present) {
      bump(daily.m, "games", 1);
      bump(daily.m, "wins", won ? 1 : 0);
      bump(daily.m, "rounds", state.roundWins[side]);
      for (const key of ["outs", "doubles", "locks"]) bump(daily.m, key, mine[key]);
      bump(daily.m, "online", humans >= 2 ? 1 : 0);
      bump(daily.m, "pairs", state.mode === "pairs" ? 1 : 0);
      bump(stats, "locks", mine.locks);
      if (won) {
        if (state.mode === "pairs") bump(stats, "pairsWins", 1);
        if (online) bump(stats, "onlineWins", 1);
        if (state.scores.every((v, i) => i === side || v === 0)) bump(stats, "sweeps", 1);
      }
    }
    // A streak is worth something only against people or the strongest bots.
    if (!won) stats.winStreak = 0;
    else if (present && (online || (room.visibility === "solo" && room.bot_level === 3))) {
      stats.winStreak = (stats.winStreak || 0) + 1;
      stats.bestStreak = Math.max(stats.bestStreak || 0, stats.winStreak);
    }
    const earned = badgesEarned({ ...stats, wins: row.wins + (won ? 1 : 0) }).filter((b) => !row.badges.includes(b));
    await client.query(
      `UPDATE domino_profile SET xp=xp+$2,games=games+1,wins=wins+$3,rounds_won=rounds_won+$4,
         bot_xp_day=$5::date,bot_xp_today=$6,stats=$7::jsonb,daily=$8::jsonb,badges=$9::jsonb,
         updated_at=NOW() WHERE user_id=$1`,
      [
        userId, gained, won ? 1 : 0, state.roundWins[side], today,
        capped ? usedToday + gained : usedToday,
        JSON.stringify(stats), JSON.stringify(daily), JSON.stringify([...row.badges, ...earned]),
      ]
    );
    const leaguePoints = rated.get(userId) || 0;
    if (leaguePoints) await addPoints(client, userId, row.tier, leaguePoints);
    rewards[userId] = {
      gained, leaguePoints, level: after, leveledUp: after > before,
      badges: earned.map(badgeName),
      unlocked: [...unlockedBetween(before, after), ...badgeItems(earned)],
    };
  }
  state.rewards = rewards;
}

// ---- views

/** People watching now; read together with a room aliased `r`. */
export const watchersSql = `(CASE WHEN r.visibility IN ('public','cup') THEN (SELECT COUNT(*)::int FROM domino_watch w
  WHERE w.room_id=r.id AND w.seen_at > NOW()-INTERVAL '25 seconds') ELSE 0 END) AS watchers`;

/** A watcher has no seat: the same shape, with nothing that belongs to a player. */
export function present(room, seats, userId, { watch = false } = {}) {
  const mine = watch ? { seat: null } : seatOf(seats, userId);
  const state = room.state;
  const { rewards } = state;
  return {
    room: {
      id: Number(room.id),
      inviteCode: watch ? null : room.invite_code,
      hostUserId: Number(room.host_user_id),
      mode: room.mode,
      visibility: room.visibility,
      status: room.status,
      target: room.target,
      winnerSide: room.winner_side,
      stateVersion: room.state_version,
      rules: { draw: !state.noDraw },
      cupId: room.cup_id == null ? null : Number(room.cup_id),
      eventId: room.event_id == null ? null : Number(room.event_id),
    },
    mySeat: mine.seat,
    watching: watch,
    watchers: room.watchers || 0,
    voiceAvailable: !watch && dominoVoiceAvailable(room, seats),
    // Tournament and private tables talk only before the first deal and between hands.
    talk: !dominoTalkTable(room) ? null : {
      open: dominoTalkOpen(room),
      endsInMs: dominoTalkOpen(room) && room.due_at ? Math.max(0, new Date(room.due_at).getTime() - Date.now()) : null,
      seconds: room.status === "lobby" ? TALK_SECONDS : ROUND_TALK_SECONDS,
      ready: seats.filter((s) => s.user_id && (s.always_ready || state.ready?.[s.seat] === true)).map((s) => s.seat),
      meReady: !watch && mine.seat != null && (state.ready?.[mine.seat] === true || Boolean(seats.find((s) => s.seat === mine.seat)?.always_ready)),
      alwaysReady: !watch && Boolean(seats.find((s) => s.seat === mine.seat)?.always_ready),
    },
    seats: seats.map((s) => ({
      seat: s.seat,
      side: rules.sideOf(room.mode, s.seat),
      userId: s.user_id == null ? null : Number(s.user_id),
      isBot: s.user_id == null,
      name: s.user_id == null ? s.bot_name || "لاعب آلي" : s.full_name,
      imageUrl: s.image_url || null,
      away: s.user_id != null && Date.now() - new Date(s.last_seen_at).getTime() > 25_000,
      look: { ...DOMINO_DEFAULTS, ...(s.look || {}) },
      persona: s.user_id == null ? s.look?.persona || null : null,
      level: s.user_id == null ? null : levelForXp(s.xp || 0),
      tier: s.user_id == null ? null : s.tier || 1,
    })),
    game: rules.viewFor(state, mine.seat),
    turnEndsInMs:
      room.status === "active" && state.phase === "playing" && room.due_at
        ? Math.max(0, new Date(room.due_at).getTime() - TURN_GRACE_MS - Date.now())
        : null,
    startsInMs:
      room.status === "lobby" && room.due_at
        ? Math.max(0, new Date(room.due_at).getTime() - Date.now())
        : null,
    nextDealInMs:
      state.phase === "round_over" && room.due_at
        ? Math.max(0, new Date(room.due_at).getTime() - Date.now())
        : null,
    turnSeconds: DOMINO_TURN_SECONDS,
    reward: watch ? null : rewards?.[String(userId)] || null,
    serverTime: new Date().toISOString(),
  };
}

export async function snapshot(userId, roomId) {
  const [room, seats] = await Promise.all([
    q(`SELECT r.*,${watchersSql} FROM domino_room r WHERE r.id=$1`, [roomId]),
    loadSeats({ query: q }, roomId),
  ]);
  if (!room.rows[0]) throw new AppError("DOMINO_ROOM_NOT_FOUND", { status: 404 });
  const mine = seatOf(seats, userId);
  // Presence without turning every poll into a write.
  if (Date.now() - new Date(mine.last_seen_at).getTime() > 8000) {
    await q(`UPDATE domino_seat SET last_seen_at=NOW() WHERE room_id=$1 AND user_id=$2`, [roomId, userId]);
  }
  return present(room.rows[0], seats, userId);
}

// ---- lobby

const CODE_CHARS = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
const inviteCode = () =>
  Array.from({ length: 6 }, () => CODE_CHARS[randomInt(CODE_CHARS.length)]).join("");

export function lockPlayer(client, userId) {
  return client.query(`SELECT pg_advisory_xact_lock(719253, hashtext($1::text))`, [String(userId)]);
}

export async function activeRoomId(client, userId) {
  const r = await client.query(
    `SELECT r.id FROM domino_seat s JOIN domino_room r ON r.id=s.room_id
      WHERE s.user_id=$1 AND r.status IN ('lobby','active') ORDER BY r.updated_at DESC LIMIT 1`,
    [userId]
  );
  return r.rows[0] ? Number(r.rows[0].id) : null;
}

export async function takeSeat(client, roomId, seat, userId) {
  const profile = await profileRow(client, userId);
  const look = lookOf(profile);
  await client.query(
    `INSERT INTO domino_seat(room_id,seat,user_id,look) VALUES($1,$2,$3,$4::jsonb)`,
    [roomId, seat, userId, JSON.stringify(look)]
  );
}

/** In pairs the second player to sit down is the first one's partner. */
function freeSeat(seats, mode) {
  const order = mode === "pairs" ? [0, 2, 1, 3] : [...Array(rules.DOMINO_MODES[mode]).keys()];
  for (const seat of order) {
    if (!seats.some((s) => s.seat === seat)) return seat;
  }
  return null;
}

export async function startTx(client, room, seats) {
  const total = rules.DOMINO_MODES[room.mode];
  const bots = pickBots(total, randomInt, seats.map((s) => s.bot_name));
  for (let seat = 0; seat < total; seat += 1) {
    if (seats.some((s) => s.seat === seat)) continue;
    await client.query(
      `INSERT INTO domino_seat(room_id,seat,user_id,bot_name,look) VALUES($1,$2,NULL,$3,$4::jsonb)`,
      [room.id, seat, bots[seat].name, JSON.stringify(bots[seat].look)]
    );
  }
  const all = await loadSeats(client, room.id);
  room.state.ready = {};
  rules.dealRound(room.state, randomInt);
  const next = await saveRoom(client, room, {
    status: "active",
    started_at: new Date(),
    due_at: dueFor(room.state, all, { extraMs: DEAL_MS }),
  });
  return { room: next, seats: all };
}

export async function createRoom(userId, { mode, visibility, target, botLevel, rules: house = null }) {
  const id = await transaction(async (client) => {
    await lockPlayer(client, userId);
    await assertNotInCup(client, userId);
    const existing = await activeRoomId(client, userId);
    if (existing) return existing;
    const noDraw = visibility !== "public" && house?.draw === false;
    const state = rules.newGame({ mode, target, noDraw });
    let inserted;
    for (let attempt = 0; attempt < 8 && !inserted; attempt += 1) {
      const r = await client.query(
        `INSERT INTO domino_room(invite_code,host_user_id,mode,visibility,target,bot_level,state,due_at)
         VALUES($1,$2,$3,$4,$5,$6,$7::jsonb,$8) ON CONFLICT (invite_code) DO NOTHING RETURNING *`,
        [
          inviteCode(), userId, mode, visibility, target, botLevel, JSON.stringify(state),
          visibility === "public" ? inMs(PUBLIC_WAIT_SECONDS * 1000) : null,
        ]
      );
      inserted = r.rows[0];
    }
    if (!inserted) throw new AppError("DOMINO_CODE_UNAVAILABLE", { status: 503 });
    await takeSeat(client, inserted.id, 0, userId);
    if (visibility === "solo") await startTx(client, inserted, await loadSeats(client, inserted.id));
    return Number(inserted.id);
  });
  wake();
  return snapshot(userId, id);
}

/** Joins a waiting public table, or opens one that bots complete shortly. */
export async function quickMatch(userId, { mode, target, botLevel }) {
  await assertNotInCup({ query: q }, userId);
  const existing = await activeRoomId({ query: q }, userId);
  if (existing) return snapshot(userId, existing);
  const open = await q(
    `SELECT r.id,r.invite_code FROM domino_room r
      WHERE r.status='lobby' AND r.visibility='public' AND r.mode=$1 AND r.target=$2
        AND (SELECT COUNT(*) FROM domino_seat s WHERE s.room_id=r.id) < $3
      ORDER BY r.created_at LIMIT 5`,
    [mode, target, rules.DOMINO_MODES[mode]]
  );
  for (const room of open.rows) {
    try {
      return await joinRoom(userId, room.invite_code);
    } catch (error) {
      if (!["DOMINO_ROOM_FULL", "DOMINO_ROOM_STARTED", "DOMINO_ROOM_BLOCKED", "DOMINO_ROOM_NOT_FOUND"].includes(error?.message)) {
        throw error;
      }
    }
  }
  return createRoom(userId, { mode, visibility: "public", target, botLevel });
}

export async function joinRoom(userId, code) {
  const out = await transaction(async (client) => {
    await lockPlayer(client, userId);
    const found = await client.query(
      `SELECT * FROM domino_room WHERE invite_code=$1 FOR UPDATE`,
      [String(code || "").trim().toUpperCase()]
    );
    const room = found.rows[0];
    if (!room) throw new AppError("DOMINO_ROOM_NOT_FOUND", { status: 404 });
    let seats = await loadSeats(client, room.id);
    if (seats.some((s) => Number(s.user_id) === Number(userId))) return { room, seats };
    if (room.visibility === "solo") throw new AppError("DOMINO_ROOM_NOT_FOUND", { status: 404 });
    if (room.status !== "lobby") throw new AppError("DOMINO_ROOM_STARTED", { status: 409 });
    await assertNotInCup(client, userId);
    const other = await activeRoomId(client, userId);
    if (other) throw new AppError("DOMINO_ALREADY_PLAYING", { status: 409, details: { roomId: other } });
    await assertNoBlockedMembers(client, userId, seats.map((s) => s.user_id), "DOMINO_ROOM_BLOCKED");
    const seat = freeSeat(seats, room.mode);
    if (seat == null) throw new AppError("DOMINO_ROOM_FULL", { status: 409 });
    await takeSeat(client, room.id, seat, userId);
    seats = await loadSeats(client, room.id);
    // A full public table starts by itself.
    if (room.visibility === "public" && seats.length === rules.DOMINO_MODES[room.mode]) {
      return startTx(client, room, seats);
    }
    return { room: await saveRoom(client, room), seats };
  });
  announce(out.room, out.seats);
  return snapshot(userId, Number(out.room.id));
}

export async function startRoom(userId, roomId) {
  const out = await transaction(async (client) => {
    const room = await lockRoom(client, roomId);
    const seats = await loadSeats(client, roomId);
    seatOf(seats, userId);
    if (room.status === "active") return { room, seats };
    // A tournament table starts when everyone is ready or its talk minute is up.
    if (room.event_id != null) return { room, seats, readyInstead: true };
    if (Number(room.host_user_id) !== Number(userId)) throw new AppError("DOMINO_HOST_REQUIRED", { status: 403 });
    if (room.status !== "lobby") throw new AppError("DOMINO_ROOM_FINISHED", { status: 409 });
    return startTx(client, room, seats);
  });
  if (out.readyInstead) return ready(userId, roomId);
  announce(out.room, out.seats);
  return snapshot(userId, roomId);
}

export async function leaveRoom(userId, roomId) {
  const out = await transaction(async (client) => {
    const room = await lockRoom(client, roomId);
    const seats = await loadSeats(client, roomId);
    const mine = seats.find((s) => Number(s.user_id) === Number(userId));
    if (!mine || ["completed", "cancelled"].includes(room.status)) return { room, seats };
    const rest = seats.filter((s) => s.user_id && s !== mine);
    // Leaving a tournament match concedes it; the event resolves it from here.
    if (room.event_id && ["lobby", "active"].includes(room.status)) {
      room.state.lastLeaver = mine.seat;
      await client.query(
        `UPDATE domino_profile SET stats=jsonb_set(stats,'{winStreak}','0') WHERE user_id=$1`, [userId]);
      return { room: await saveRoom(client, room, { status: "cancelled", due_at: null, completed_at: new Date() }), seats };
    }
    if (room.status === "lobby") {
      await client.query(`DELETE FROM domino_seat WHERE room_id=$1 AND seat=$2`, [roomId, mine.seat]);
    } else {
      // The bot keeps the chair's look, with its own face and manner.
      const [bot] = pickBots(1, randomInt, seats.map((s) => s.bot_name));
      const look = { ...(mine.look || {}), person: bot.look.person, persona: bot.look.persona };
      await client.query(
        `UPDATE domino_seat SET user_id=NULL,bot_name=$3,missed_turns=0,look=$4::jsonb WHERE room_id=$1 AND seat=$2`,
        [roomId, mine.seat, bot.name, JSON.stringify(look)]
      );
      if (room.cup_id) {
        room.state.lastLeaver = mine.seat;
        await replaceCupPlayer(client, room.cup_id, userId, { name: bot.name, look });
      }
    }
    // Leaving a game with other people counts as played, so it cannot hide a loss.
    if (room.status === "active" && rest.length) {
      const { state } = room;
      if (state.round >= 2 && state.played?.[mine.seat]) {
        (state.leavers ||= []).push({ id: Number(userId), seat: mine.seat, here: mine.missed_turns < 2 });
      }
      await profileRow(client, userId);
      await client.query(`UPDATE domino_profile SET games=games+1,updated_at=NOW() WHERE user_id=$1`, [userId]);
    }
    // Nor can it save a winning streak.
    if (room.status === "active") {
      await client.query(
        `UPDATE domino_profile SET stats=jsonb_set(stats,'{winStreak}','0') WHERE user_id=$1`, [userId]);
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
  if (out.room.visibility === "private" || out.room.event_id != null) removeDominoVoiceParticipant(roomId, userId);
  return { ok: true };
}

/** The same table again. Friends of a private table meet in one new lobby. */
export async function playAgain(userId, roomId) {
  const { room } = await snapshot(userId, roomId);
  if (room.status !== "completed") throw new AppError("DOMINO_ROOM_STARTED", { status: 409 });
  if (room.visibility === "cup") throw new AppError("DOMINO_ROOM_FINISHED", { status: 409 });
  const row = (await q(`SELECT bot_level,state->>'rematchCode' AS code FROM domino_room WHERE id=$1`, [roomId])).rows[0];
  const options = { mode: room.mode, target: room.target, botLevel: row.bot_level, rules: room.rules };
  if (room.visibility === "public") return quickMatch(userId, options);
  if (room.visibility === "solo") return createRoom(userId, { ...options, visibility: "solo" });
  const usable = async (code) => {
    if (!code) return null;
    try {
      return await joinRoom(userId, code);
    } catch (error) {
      if (["DOMINO_ROOM_FULL", "DOMINO_ROOM_STARTED", "DOMINO_ROOM_NOT_FOUND", "DOMINO_ROOM_BLOCKED"].includes(error?.message)) return null;
      throw error;
    }
  };
  const joined = await usable(row.code);
  if (joined) return joined;
  const made = await createRoom(userId, { ...options, visibility: "private" });
  const mine = made.room.inviteCode;
  // Two friends pressing together: the first lobby wins.
  const claimed = await q(
    `UPDATE domino_room SET state=jsonb_set(state,'{rematchCode}',to_jsonb($2::text))
      WHERE id=$1 AND state->>'rematchCode' IS NOT DISTINCT FROM $3 RETURNING 1`,
    [roomId, mine, row.code]
  );
  if (claimed.rows[0] || made.room.status !== "lobby") return made;
  const other = (await q(`SELECT state->>'rematchCode' AS code FROM domino_room WHERE id=$1`, [roomId])).rows[0].code;
  if (!other || other === mine) return made;
  await leaveRoom(userId, made.room.id);
  return (await usable(other)) || createRoom(userId, { ...options, visibility: "private" });
}

// ---- play

async function settleTx(client, room, seats, fromSeq) {
  const said = botReaction(room.state, seats, (s) => rules.sideOf(room.mode, s), fromSeq, randomInt);
  if (said) rules.pushEvent(room.state, { type: "react", ...said });
  if (room.state.phase === "game_over") {
    room.winner_side = room.state.winner ?? room.state.result.side;
    await awardXp(client, seats, room.state, room);
    return saveRoom(client, room, { status: "completed", completed_at: new Date(), due_at: null });
  }
  if (room.state.phase === "round_over") room.state.ready = {};
  return saveRoom(client, room, { due_at: dueFor(room.state, seats, { room }) });
}

async function act(userId, roomId, commandId, apply) {
  const out = await transaction(async (client) => {
    const room = await lockRoom(client, roomId);
    const seats = await loadSeats(client, roomId);
    const mine = seatOf(seats, userId);
    const fresh = await client.query(
      `INSERT INTO domino_command(room_id,user_id,command_id) VALUES($1,$2,$3)
       ON CONFLICT DO NOTHING RETURNING 1`,
      [roomId, userId, commandId]
    );
    if (!fresh.rows[0]) return { room, seats, repeated: true };
    if (room.status !== "active") throw new AppError("DOMINO_NOT_PLAYING", { status: 409 });
    const { seq } = room.state;
    apply(room.state, mine.seat);
    (room.state.played ||= {})[mine.seat] = true;
    if (mine.missed_turns) {
      mine.missed_turns = 0;
      await client.query(`UPDATE domino_seat SET missed_turns=0 WHERE room_id=$1 AND seat=$2`, [roomId, mine.seat]);
    }
    return { room: await settleTx(client, room, seats, seq), seats };
  });
  if (!out.repeated) announce(out.room, out.seats);
  return snapshot(userId, roomId);
}

export const playTile = (userId, roomId, { tile, end, commandId }) =>
  act(userId, roomId, commandId, (state, seat) => rules.play(state, seat, tile, end));
export const drawTile = (userId, roomId, { commandId }) =>
  act(userId, roomId, commandId, (state, seat) => rules.draw(state, seat));
export const passTurn = (userId, roomId, { commandId }) =>
  act(userId, roomId, commandId, (state, seat) => rules.pass(state, seat));

/**
 * "Ready" in a talk window of a tournament table: once every person is ready
 * (or always ready) the next deal comes after a short beat, not the full minute.
 */
export async function ready(userId, roomId) {
  const out = await transaction(async (client) => {
    const room = await lockRoom(client, roomId);
    const seats = await loadSeats(client, roomId);
    const mine = seatOf(seats, userId);
    // A friends' lobby talks freely; its host starts the game.
    if (!dominoTalkOpen(room) || (room.status === "lobby" && room.event_id == null)) {
      return { room, seats, unchanged: true };
    }
    (room.state.ready ||= {})[mine.seat] = true;
    const patch = {};
    if (talkReady(room.state, seats)) {
      const soon = inMs(READY_PAUSE_MS);
      if (!room.due_at || new Date(room.due_at) > soon) patch.due_at = soon;
    }
    return { room: await saveRoom(client, room, patch), seats };
  });
  if (!out.unchanged) announce(out.room, out.seats);
  return snapshot(userId, roomId);
}

/** Always ready: this player never holds a tournament table for its talk minute. */
export async function setAlwaysReady(userId, on) {
  await profileRow({ query: q }, userId);
  await q(`UPDATE domino_profile SET always_ready=$2,updated_at=NOW() WHERE user_id=$1`, [userId, Boolean(on)]);
  const roomId = await activeRoomId({ query: q }, userId);
  if (on && roomId) await ready(userId, roomId).catch(() => {});
  return { alwaysReady: Boolean(on) };
}

const reactedAt = new Map();
export async function react(userId, roomId, { reaction }) {
  const item = findItem("reaction", reaction) || findItem("phrase", reaction);
  if (!item) throw new AppError("DOMINO_ITEM_INVALID", { status: 400 });
  const key = `${roomId}:${userId}`;
  const now = Date.now();
  if (now - (reactedAt.get(key) || 0) < 2500) throw new AppError("DOMINO_REACTION_TOO_FAST", { status: 429 });
  if (reactedAt.size > 5000) reactedAt.clear();
  reactedAt.set(key, now);
  const profile = await profileRow({ query: q }, userId);
  if (!isUnlocked(item, levelForXp(profile.xp), profile.badges)) throw new AppError("DOMINO_ITEM_LOCKED", { status: 403 });
  const out = await transaction(async (client) => {
    const room = await lockRoom(client, roomId);
    const seats = await loadSeats(client, roomId);
    const mine = seatOf(seats, userId);
    if (room.status !== "active") throw new AppError("DOMINO_NOT_PLAYING", { status: 409 });
    const { state } = room;
    rules.pushEvent(state, { type: "react", seat: mine.seat, reaction });
    return { room: await saveRoom(client, room), seats };
  });
  announce(out.room, out.seats);
  return { ok: true };
}

// ---- worker

async function advanceRoom(roomId) {
  const out = await transaction(async (client) => {
    const r = await client.query(
      `SELECT * FROM domino_room WHERE id=$1 AND status IN ('lobby','active') AND due_at<=NOW()
       FOR UPDATE SKIP LOCKED`,
      [roomId]
    );
    const room = r.rows[0];
    if (!room) return null;
    const seats = await loadSeats(client, roomId);
    if (room.status === "lobby") {
      if (!seats.length) {
        return { room: await saveRoom(client, room, { status: "cancelled", due_at: null }), seats };
      }
      return startTx(client, room, seats);
    }
    const { state } = room;
    if (state.phase === "round_over") {
      state.ready = {};
      rules.dealRound(state, randomInt);
      return { room: await saveRoom(client, room, { due_at: dueFor(state, seats, { extraMs: DEAL_MS }) }), seats };
    }
    if (state.phase !== "playing") {
      return { room: await saveRoom(client, room, { due_at: null }), seats };
    }
    const seat = seats.find((s) => s.seat === state.turn);
    const turn = state.turn;
    const { seq } = state;
    const move = rules.chooseMove(state, turn, seat?.user_id
      ? { level: 1 }
      : { level: room.bot_level, persona: seat?.look?.persona });
    // Timed out: the table plays on with a simple legal move. Several draws in
    // one turn are still one missed turn.
    if (seat?.user_id && move.kind !== "draw") {
      seat.missed_turns += 1;
      await client.query(`UPDATE domino_seat SET missed_turns=$3 WHERE room_id=$1 AND seat=$2`, [
        roomId, seat.seat, seat.missed_turns,
      ]);
    }
    if (move.kind === "play") rules.play(state, turn, move.tile, move.end);
    else if (move.kind === "draw") rules.draw(state, turn);
    else rules.pass(state, turn);
    // Drawing keeps the turn: continue at a natural pace, not a full timer.
    if (move.kind === "draw" && seat?.user_id) {
      return { room: await saveRoom(client, room, { due_at: inMs(900) }), seats };
    }
    return { room: await settleTx(client, room, seats, seq), seats };
  });
  if (out) announce(out.room, out.seats);
  return Boolean(out);
}

export async function runDominoDue() {
  const due = await q(
    `SELECT id FROM domino_room WHERE status IN ('lobby','active') AND due_at<=NOW() ORDER BY due_at LIMIT 64`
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
      console.warn(JSON.stringify({ event: "domino_advance_failed", roomId: Number(id), code: r.reason?.code || r.reason?.message }));
      // Never spin on a broken room.
      await q(`UPDATE domino_room SET due_at=NOW()+INTERVAL '5 seconds' WHERE id=$1`, [id]).catch(() => {});
    }
  }
  return { changed, failed };
}

export async function nextDominoDueMs() {
  const r = await q(
    `SELECT CASE WHEN MIN(due_at) IS NOT NULL THEN GREATEST(0,EXTRACT(EPOCH FROM MIN(due_at)-clock_timestamp())*1000)::int END AS ms
       FROM domino_room WHERE status IN ('lobby','active') AND due_at IS NOT NULL`
  );
  return r.rows[0]?.ms == null ? null : Number(r.rows[0].ms);
}

/** Tables every human has walked away from. */
export async function cancelIdleDominoRooms() {
  const r = await q(
    `UPDATE domino_room r SET status='cancelled',due_at=NULL,completed_at=NOW(),
        state_version=state_version+1,updated_at=NOW()
      WHERE r.status IN ('lobby','active')
        AND r.created_at < NOW() - INTERVAL '${GAME_IDLE_MINUTES} minutes'
        AND NOT EXISTS (
          SELECT 1 FROM domino_seat s WHERE s.room_id=r.id AND s.user_id IS NOT NULL
            AND s.last_seen_at > NOW() - (CASE WHEN r.status='lobby'
              THEN ${LOBBY_IDLE_MINUTES} ELSE ${GAME_IDLE_MINUTES} END * INTERVAL '1 minute'))`
  );
  await q(
    `DELETE FROM domino_command c USING domino_room r
      WHERE r.id=c.room_id AND r.status IN ('completed','cancelled') AND r.updated_at < NOW() - INTERVAL '1 hour'`
  );
  if (r.rowCount) wake();
  return r.rowCount;
}

export async function home(userId) {
  // The profile row first: what follows reads it.
  const profile = await getProfile(userId);
  const [league, cup, event, invited, active, top] = await Promise.all([
    leagueSummary(userId),
    openCup({ query: q }, userId),
    featuredEvent(userId),
    invites(userId),
    activeRoomId({ query: q }, userId),
    q(
      `SELECT u.full_name AS name,u.image_url,p.xp,p.wins FROM domino_profile p
         JOIN app_user u ON u.id=p.user_id
        WHERE p.games>0 AND COALESCE(u.is_account_disabled,FALSE)=FALSE
        ORDER BY p.xp DESC,p.wins DESC LIMIT 20`
    ),
  ]);
  return {
    profile,
    activeRoomId: active,
    league,
    cup,
    event,
    invites: invited,
    leaderboard: top.rows.map((r) => ({
      name: r.name, imageUrl: r.image_url || null, level: levelForXp(r.xp), xp: r.xp, wins: r.wins,
    })),
  };
}
