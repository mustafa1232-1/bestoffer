/**
 * Scheduled tournaments ("events"): people register ahead, check in shortly
 * before the start, and play a timed knockout of duels (team_size 1) or of
 * 2 v 2 teams (team_size 2: partners share a slot, told apart by team_seat).
 * No bots: an empty place is a bye and a no-show loses by walkover. A host
 * (game_tournament_host) may run invite-only events of their own.
 *
 * Status: open -> checkin -> active -> completed (or cancelled).
 *
 * Lock order: player advisory -> event -> event players/matches -> profile.
 * An event never locks a room while holding the event: rooms are read, and
 * the few room writes (time up, no-show) run in their own transaction.
 */
import { q } from "../../config/db.js";
import { AppError } from "../../shared/utils/errors.js";
import { createManyNotifications, createNotification } from "../notifications/notifications.repo.js";
import { openCup } from "./domino.cup.js";
import { newGame } from "./domino.logic.js";
import {
  activeRoomId, announce, grantTx, loadSeats, lockPlayer, randomInt, saveRoom, takeSeat,
  talkReady, TALK_SECONDS, transaction, wake,
} from "./domino.service.js";

/** Seats of a side: one chair in a duel, two (opposite) in a 2 v 2 room. */
const sideSeats = (mode, side) => (mode === "pairs" ? [side, side + 2] : [side]);
const sideOfSeat = (mode, seat) => (mode === "pairs" ? seat % 2 : seat);

export const EVENT_SIZES = [4, 8, 16, 32, 64, 128];
export const EVENT_TARGETS = [31, 51, 101];
const BETWEEN_SECONDS = 90;
const FINAL_PAUSE_SECONDS = 180;
/** After the deadline, how long a match may run on before it is decided by the score. */
const OVERTIME_MS = 8 * 60_000;
/** A player who has not touched the table this long into the match loses. */
const NO_SHOW_MS = 3 * 60_000;
const CHAMPION_XP = 1000;
const WAITLIST = 2;
const ANNOUNCE_EVERY_MS = 6 * 3600_000;
const ANNOUNCE_PAGE = 200;
const ANNOUNCE_PAUSE_MS = process.env.NODE_ENV === "test" ? 0 : 1500;

const inSeconds = (s) => new Date(Date.now() + s * 1000);
const roundsFor = (size) => Math.round(Math.log2(size));

/** Arabic name of a round, counted from the end. */
export function roundLabel(round, rounds) {
  const left = rounds - round;
  if (left === 0) return "النهائي";
  if (left === 1) return "نصف النهائي";
  if (left === 2) return "ربع النهائي";
  return `دور الـ${2 ** (left + 1)}`;
}

/** Standard seeding: seed 1 meets the last seed, the top two only in the final. */
export function seedOrder(size) {
  let order = [1];
  while (order.length < size) {
    const n = order.length * 2 + 1;
    order = order.flatMap((s) => [s, n - s]);
  }
  return order;
}

const bracketSize = (count) => {
  let n = 2;
  while (n < count) n *= 2;
  return n;
};

// ---- reads shared by views and guards

async function lockEvent(client, eventId) {
  const r = await client.query(`SELECT * FROM domino_event WHERE id=$1 FOR UPDATE`, [eventId]);
  if (!r.rows[0]) throw new AppError("DOMINO_EVENT_NOT_FOUND", { status: 404 });
  return r.rows[0];
}

/** The event this player is playing in now (checked in, not out). */
export async function playingEvent(client, userId) {
  const r = await client.query(
    `SELECT e.id FROM domino_event_player p JOIN domino_event e ON e.id=p.event_id
      WHERE p.user_id=$1 AND NOT p.out AND p.checked_in_at IS NOT NULL
        AND (e.status='active' AND p.slot IS NOT NULL OR e.status='checkin') LIMIT 1`,
    [userId]
  );
  return r.rows[0] ? Number(r.rows[0].id) : null;
}

export async function assertNotInEvent(client, userId) {
  const eventId = await playingEvent(client, userId);
  if (eventId) throw new AppError("DOMINO_IN_EVENT", { status: 409, details: { eventId } });
}

// ---- registration

async function eligible(client, userId, event) {
  const r = await client.query(
    `SELECT phone_verified_at,COALESCE(is_account_disabled,FALSE) AS disabled FROM app_user WHERE id=$1`,
    [userId]
  );
  const u = r.rows[0];
  if (!u || u.disabled) throw new AppError("DOMINO_EVENT_FORBIDDEN", { status: 403 });
  // One person, one place: a verified phone stands for the person.
  if (event.require_verified && !u.phone_verified_at) throw new AppError("DOMINO_EVENT_PHONE_REQUIRED", { status: 403 });
}

/** Checking in means being free when the draw is made: no other table, cup or event. */
async function assertFree(client, userId, eventId) {
  const roomId = await activeRoomId(client, userId);
  if (roomId) throw new AppError("DOMINO_ALREADY_PLAYING", { status: 409, details: { roomId } });
  const cup = await openCup(client, userId);
  if (cup) throw new AppError("DOMINO_IN_CUP", { status: 409, details: { cupId: cup.id } });
  const other = await playingEvent(client, userId);
  if (other && other !== Number(eventId)) throw new AppError("DOMINO_IN_EVENT", { status: 409, details: { eventId: other } });
}

/** An invite-only event takes only people its host added or invited. */
async function assertInvited(client, userId, event) {
  if (!event.invite_only) return;
  const r = await client.query(
    `UPDATE game_tournament_invite SET status='accepted',responded_at=COALESCE(responded_at,NOW())
      WHERE game='domino' AND event_id=$1 AND user_id=$2 AND status IN ('pending','accepted') RETURNING id`,
    [event.id, userId]
  );
  if (!r.rows[0]) throw new AppError("DOMINO_EVENT_INVITE_ONLY", { status: 403 });
}

/** [byHost]: the host adds this person; no invitation needed. */
export async function register(userId, eventId, { byHost = false } = {}) {
  await transaction(async (client) => {
    await lockPlayer(client, userId);
    const event = await lockEvent(client, eventId);
    if (!["open", "checkin"].includes(event.status)) throw new AppError("DOMINO_EVENT_CLOSED", { status: 409 });
    const mine = await client.query(`SELECT 1 FROM domino_event_player WHERE event_id=$1 AND user_id=$2`, [eventId, userId]);
    if (mine.rows[0]) return;
    if (!byHost) await assertInvited(client, userId, event);
    await eligible(client, userId, event);
    if (event.status === "checkin") await assertFree(client, userId, eventId);
    const count = await client.query(`SELECT COUNT(*)::int AS n FROM domino_event_player WHERE event_id=$1`, [eventId]);
    if (count.rows[0].n >= event.max_players * WAITLIST) throw new AppError("DOMINO_EVENT_FULL", { status: 409 });
    // Registering during check-in is checking in.
    await client.query(
      `INSERT INTO domino_event_player(event_id,user_id,checked_in_at) VALUES($1,$2,$3)`,
      [eventId, userId, event.status === "checkin" ? new Date() : null]
    );
  });
  return eventView(userId, eventId);
}

export async function unregister(userId, eventId) {
  await transaction(async (client) => {
    await lockPlayer(client, userId);
    const event = await lockEvent(client, eventId);
    if (!["open", "checkin"].includes(event.status)) throw new AppError("DOMINO_EVENT_STARTED", { status: 409 });
    await dropPlayer(client, eventId, userId);
  });
  return eventView(userId, eventId);
}

async function dropPlayer(client, eventId, userId) {
  await client.query(`DELETE FROM domino_event_player WHERE event_id=$1 AND user_id=$2`, [eventId, userId]);
  await client.query(`UPDATE domino_event_player SET partner_user_id=NULL WHERE event_id=$1 AND partner_user_id=$2`, [eventId, userId]);
}

/** The host takes someone off the list before the draw. */
export async function removePlayer(eventId, userId) {
  await transaction(async (client) => {
    await lockPlayer(client, userId);
    const event = await lockEvent(client, eventId);
    if (!["open", "checkin"].includes(event.status)) throw new AppError("DOMINO_EVENT_STARTED", { status: 409 });
    await dropPlayer(client, eventId, userId);
  });
  return { ok: true };
}

/**
 * 2 v 2: partners are two registered players who chose each other (or whom
 * the host paired). Unpaired people who check in are paired by lot at the draw.
 */
export async function choosePartner(userId, eventId, partnerId) {
  await transaction(async (client) => {
    await lockPlayer(client, userId);
    const event = await lockEvent(client, eventId);
    if (Number(event.team_size) !== 2) throw new AppError("DOMINO_EVENT_NOT_TEAMS", { status: 409 });
    if (!["open", "checkin"].includes(event.status)) throw new AppError("DOMINO_EVENT_STARTED", { status: 409 });
    if (partnerId && Number(partnerId) === Number(userId)) throw new AppError("VALIDATION_ERROR", { status: 400 });
    const ids = partnerId ? [userId, partnerId] : [userId];
    const found = await client.query(
      `SELECT user_id FROM domino_event_player WHERE event_id=$1 AND user_id=ANY($2::bigint[])`, [eventId, ids]);
    if (found.rows.length !== ids.length) throw new AppError("DOMINO_EVENT_NOT_REGISTERED", { status: 409 });
    await client.query(`UPDATE domino_event_player SET partner_user_id=$3 WHERE event_id=$1 AND user_id=$2`,
      [eventId, userId, partnerId || null]);
  });
  return eventView(userId, eventId);
}

/** The host pairs two players (or, with no [b], splits [a] from their partner). */
export async function pairPlayers(eventId, a, b) {
  await transaction(async (client) => {
    const event = await lockEvent(client, eventId);
    if (Number(event.team_size) !== 2) throw new AppError("DOMINO_EVENT_NOT_TEAMS", { status: 409 });
    if (!["open", "checkin"].includes(event.status)) throw new AppError("DOMINO_EVENT_STARTED", { status: 409 });
    if (b && Number(a) === Number(b)) throw new AppError("VALIDATION_ERROR", { status: 400 });
    const ids = b ? [a, b] : [a];
    const found = await client.query(
      `SELECT user_id FROM domino_event_player WHERE event_id=$1 AND user_id=ANY($2::bigint[])`, [eventId, ids]);
    if (found.rows.length !== ids.length) throw new AppError("DOMINO_EVENT_NOT_REGISTERED", { status: 409 });
    await client.query(
      `UPDATE domino_event_player SET partner_user_id=NULL
        WHERE event_id=$1 AND (user_id=ANY($2::bigint[]) OR partner_user_id=ANY($2::bigint[]))`, [eventId, ids]);
    if (b) {
      await client.query(`UPDATE domino_event_player SET partner_user_id=$3 WHERE event_id=$1 AND user_id=$2`, [eventId, a, b]);
      await client.query(`UPDATE domino_event_player SET partner_user_id=$3 WHERE event_id=$1 AND user_id=$2`, [eventId, b, a]);
    }
  });
  return { ok: true };
}

export async function checkIn(userId, eventId) {
  await transaction(async (client) => {
    await lockPlayer(client, userId);
    const event = await lockEvent(client, eventId);
    if (event.status !== "checkin") throw new AppError("DOMINO_EVENT_NOT_CHECKIN", { status: 409 });
    await assertFree(client, userId, eventId);
    const r = await client.query(
      `UPDATE domino_event_player SET checked_in_at=COALESCE(checked_in_at,NOW()) WHERE event_id=$1 AND user_id=$2`,
      [eventId, userId]
    );
    if (!r.rowCount) throw new AppError("DOMINO_EVENT_NOT_REGISTERED", { status: 409 });
  });
  return eventView(userId, eventId);
}

// ---- notifications (never undo the change that caused them)

const eventPayload = (eventId) => ({
  target: "domino_event", targetEntity: "domino_event", entityId: Number(eventId), eventId: Number(eventId),
});

function notifyMany(userIds, { title, body, titleEn, bodyEn }, eventId) {
  if (!userIds.length) return;
  void createManyNotifications(userIds.map((userId) => ({
    userId, type: "domino_event", title, body, textEn: { title: titleEn, body: bodyEn }, payload: eventPayload(eventId),
  }))).catch((error) =>
    console.warn(JSON.stringify({ event: "domino_event_notify_failed", code: error?.code || "FAILED" })));
}

function notifyOne(userId, text, eventId) {
  void createNotification({
    userId, type: "domino_event", title: text.title, body: text.body,
    textEn: { title: text.titleEn, body: text.bodyEn }, payload: eventPayload(eventId),
  }).catch((error) =>
    console.warn(JSON.stringify({ event: "domino_event_notify_failed", code: error?.code || "FAILED" })));
}

// ---- schedule

async function openCheckIn(client, event, notes) {
  await client.query(`UPDATE domino_event SET status='checkin' WHERE id=$1`, [event.id]);
  const r = await client.query(`SELECT user_id FROM domino_event_player WHERE event_id=$1 AND checked_in_at IS NULL`, [event.id]);
  notes.push(() => notifyMany(r.rows.map((x) => Number(x.user_id)), {
    title: `${event.title}: أكّد حضورك`,
    body: `تبدأ البطولة بعد ${event.checkin_minutes} دقيقة. افتحها واضغط «أنا حاضر» حتى تدخل القرعة.`,
    titleEn: `${event.title}: check in`,
    bodyEn: `The tournament starts in ${event.checkin_minutes} minutes. Check in to enter the draw.`,
  }, event.id));
}

/**
 * Teams of two from the people who checked in: mutual choices (or the host's
 * pairs) first, the rest by lot. An odd one out waits for the next event.
 */
export function formTeams(people, partnerOf, randomInt) {
  const here = new Set(people);
  const teams = [];
  const taken = new Set();
  for (const id of people) {
    const mate = partnerOf.get(id);
    if (taken.has(id) || !mate || !here.has(mate) || taken.has(mate) || partnerOf.get(mate) !== id) continue;
    teams.push([id, mate]);
    taken.add(id);
    taken.add(mate);
  }
  const rest = people.filter((id) => !taken.has(id));
  for (let i = rest.length - 1; i > 0; i -= 1) {
    const j = randomInt(i + 1);
    [rest[i], rest[j]] = [rest[j], rest[i]];
  }
  for (let i = 0; i + 1 < rest.length; i += 2) teams.push([rest[i], rest[i + 1]]);
  return teams;
}

async function startEvent(client, event, notes) {
  const teamSize = Number(event.team_size) || 1;
  const r = await client.query(
    `SELECT p.user_id,p.partner_user_id FROM domino_event_player p JOIN app_user u ON u.id=p.user_id
      WHERE p.event_id=$1 AND p.checked_in_at IS NOT NULL AND COALESCE(u.is_account_disabled,FALSE)=FALSE
      ORDER BY p.registered_at,p.user_id LIMIT $2`,
    [event.id, event.max_players]
  );
  const checked = r.rows.map((x) => Number(x.user_id));
  const partnerOf = new Map(r.rows.map((x) => [Number(x.user_id), x.partner_user_id == null ? null : Number(x.partner_user_id)]));
  // An entry is one player, or a team of two; the bracket is made of entries.
  const people = teamSize === 2 ? formTeams(checked, partnerOf, randomInt) : checked.map((id) => [id]);
  if (people.length < 2) {
    await client.query(
      `UPDATE domino_event SET status='cancelled',completed_at=NOW() WHERE id=$1`, [event.id]);
    notes.push(() => notifyMany(checked, {
      title: `${event.title}: أُلغيت`, body: "ما اكتمل عدد الحاضرين، فأُلغيت البطولة.",
      titleEn: `${event.title}: cancelled`, bodyEn: "Not enough players checked in.",
    }, event.id));
    return;
  }
  // A fair draw: random order, then standard seeding so byes meet players.
  for (let i = people.length - 1; i > 0; i -= 1) {
    const j = randomInt(i + 1);
    [people[i], people[j]] = [people[j], people[i]];
  }
  const size = bracketSize(people.length);
  const order = seedOrder(size);
  for (const [slot, seed] of order.entries()) {
    const entry = people[seed - 1];
    if (!entry) continue;
    for (const [teamSeat, userId] of entry.entries()) {
      await client.query(`UPDATE domino_event_player SET slot=$3,team_seat=$4 WHERE event_id=$1 AND user_id=$2`,
        [event.id, userId, slot, teamSeat]);
    }
  }
  // Checked in too late for a place: free to play elsewhere.
  await client.query(`UPDATE domino_event_player SET out=TRUE WHERE event_id=$1 AND slot IS NULL`, [event.id]);
  const rounds = roundsFor(size);
  for (let round = 1; round <= rounds; round += 1) {
    for (let idx = 0; idx < size >> round; idx += 1) {
      await client.query(
        `INSERT INTO domino_event_match(event_id,round,idx,slot_a,slot_b,starts_at) VALUES($1,$2,$3,$4,$5,$6)`,
        [event.id, round, idx, ...(round === 1 ? [idx * 2, idx * 2 + 1, new Date()] : [null, null, null])]
      );
    }
  }
  await client.query(`UPDATE domino_event SET status='active',size=$2,started_at=NOW() WHERE id=$1`, [event.id, size]);
  event.status = "active";
  event.size = size;
}

// ---- matches

/** The player(s) of a slot, in team seat order. */
const members = (players, slot) =>
  slot == null ? [] : players.filter((p) => p.slot === slot).sort((x, y) => (x.team_seat || 0) - (y.team_seat || 0));
const occupant = (players, slot) => members(players, slot)[0] || null;

async function startMatch(client, event, match, players) {
  const sides = [members(players, match.slot_a), members(players, match.slot_b)];
  if (!sides[0].length || !sides[1].length) {
    // A bye: whoever is there goes through.
    await resolve(client, event, match, players, { winner: sides[0].length ? 0 : 1, scores: [0, 0], walkover: true });
    return null;
  }
  const rounds = roundsFor(event.size);
  const target = match.round === rounds ? event.final_target : event.target;
  const mode = Number(event.team_size) === 2 ? "pairs" : "duel";
  const state = newGame({ mode, target });
  state.ready = {};
  const room = (await client.query(
    `INSERT INTO domino_room(host_user_id,mode,visibility,target,bot_level,state,event_id,event_round)
     VALUES($1,$6,'cup',$2,2,$3::jsonb,$4,$5) RETURNING *`,
    [sides[0][0].user_id, target, JSON.stringify(state), event.id, match.round, mode]
  )).rows[0];
  // Side 0 at seats 0 (and 2), side 1 at seats 1 (and 3): partners sit opposite.
  for (const [side, team] of sides.entries()) {
    for (const [i, p] of team.entries()) await takeSeat(client, room.id, sideSeats(mode, side)[i], p.user_id);
  }
  const seats = await loadSeats(client, room.id);
  // A talk minute before the first deal; nobody waits for the "always ready".
  const wait = talkReady(state, seats) ? 3 : TALK_SECONDS;
  const lobby = await saveRoom(client, room, { due_at: inSeconds(wait) });
  const minutes = (match.round === rounds ? event.match_minutes * 1.5 : event.match_minutes) + wait / 60;
  await client.query(
    `UPDATE domino_event_match SET room_id=$4,started_at=NOW(),deadline_at=NOW()+$5*INTERVAL '1 minute'
      WHERE event_id=$1 AND round=$2 AND idx=$3`,
    [event.id, match.round, match.idx, room.id, minutes]
  );
  return { room: lobby, seats, sides, round: match.round, rounds };
}

/** [winner] is 0 (slot_a) or 1 (slot_b). */
async function resolve(client, event, match, players, { winner, scores, walkover = false }) {
  const [won, lost] = winner === 0 ? [match.slot_a, match.slot_b] : [match.slot_b, match.slot_a];
  await client.query(
    `UPDATE domino_event_match SET winner_slot=$4,score_a=$5,score_b=$6,walkover=$7,started_at=COALESCE(started_at,NOW())
      WHERE event_id=$1 AND round=$2 AND idx=$3`,
    [event.id, match.round, match.idx, won, scores[0] || 0, scores[1] || 0, walkover]
  );
  match.winner_slot = won;
  if (lost != null) await client.query(`UPDATE domino_event_player SET out=TRUE WHERE event_id=$1 AND slot=$2`, [event.id, lost]);
  const champion = occupant(players, won);
  for (const loser of members(players, lost)) loser.out = true;
  if (match.round === roundsFor(event.size)) {
    await client.query(
      `UPDATE domino_event SET status='completed',winner_slot=$2,winner_user_id=$3,completed_at=NOW() WHERE id=$1`,
      [event.id, won, champion?.user_id || null]
    );
    event.status = "completed";
    for (const winner of members(players, won)) {
      await grantTx(client, winner.user_id, CHAMPION_XP,
        (stats) => ({ ...stats, events: (stats.events || 0) + 1 }));
    }
    return;
  }
  await client.query(
    `UPDATE domino_event_match SET ${match.idx % 2 ? "slot_b" : "slot_a"}=$4 WHERE event_id=$1 AND round=$2 AND idx=$3`,
    [event.id, match.round + 1, match.idx >> 1, won]
  );
  const final = match.round + 1 === roundsFor(event.size);
  await client.query(
    `UPDATE domino_event_match SET starts_at=$4 WHERE event_id=$1 AND round=$2 AND idx=$3
        AND slot_a IS NOT NULL AND slot_b IS NOT NULL AND starts_at IS NULL`,
    [event.id, match.round + 1, match.idx >> 1, inSeconds(final ? FINAL_PAUSE_SECONDS : BETWEEN_SECONDS)]
  );
}

/** How a finished room decides its match. */
export function verdict(room, seats) {
  const scores = room?.state?.scores || [0, 0];
  const mode = room?.mode || "duel";
  const leaverSide = Number.isInteger(room?.state?.lastLeaver) ? sideOfSeat(mode, room.state.lastLeaver) : null;
  // A side is here while one of its people is (a team plays on for an absent partner).
  const here = (side) => {
    if (!room || leaverSide === side) return false;
    return sideSeats(mode, side).some((i) => {
      const seat = seats.find((s) => s.seat === i);
      return Boolean(seat?.user_id) && seat.missed_turns < 2;
    });
  };
  const present = [here(0), here(1)];
  const played = room?.state?.played || {};
  const playedSide = (side) => sideSeats(mode, side).some((i) => played[i]);
  if (room?.status === "completed") {
    const winner = room.winner_side;
    // Winning on autoplay, never having played a tile, against someone who
    // did play does not count. A late drop of a real player stands.
    if (!playedSide(winner) && playedSide(1 - winner)) return { winner: 1 - winner, scores, walkover: true };
    return { winner, scores };
  }
  if (leaverSide === 0 || leaverSide === 1) {
    return { winner: 1 - leaverSide, scores, walkover: true };
  }
  if (present[0] !== present[1]) return { winner: present[0] ? 0 : 1, scores, walkover: true };
  // Both gone or both there with the table closed: the score, then a coin.
  if (scores[0] !== scores[1]) return { winner: scores[0] > scores[1] ? 0 : 1, scores };
  return { winner: randomInt(2), scores, walkover: true };
}

async function advanceEvent(eventId) {
  const notes = [];
  const out = await transaction(async (client) => {
    const r = await client.query(
      `SELECT * FROM domino_event WHERE id=$1 AND status IN ('open','checkin','active') FOR UPDATE SKIP LOCKED`, [eventId]);
    const event = r.rows[0];
    if (!event) return null;
    const now = new Date((await client.query(`SELECT clock_timestamp() AS t`)).rows[0].t).getTime();
    const startsAt = new Date(event.starts_at).getTime();
    let changed = false;
    if (event.status === "open" && now >= startsAt - event.checkin_minutes * 60_000) {
      await openCheckIn(client, event, notes);
      event.status = "checkin";
      changed = true;
    }
    if (event.status === "checkin" && now >= startsAt) {
      await startEvent(client, event, notes);
      changed = true;
    }
    if (event.status !== "active") return { changed, started: [] };
    const started = [];
    const matches = (await client.query(
      `SELECT * FROM domino_event_match WHERE event_id=$1 AND winner_slot IS NULL
          AND slot_a IS NOT NULL AND slot_b IS NOT NULL ORDER BY round,idx`,
      [eventId]
    )).rows;
    const players = (await client.query(
      `SELECT user_id,slot,team_seat,out FROM domino_event_player WHERE event_id=$1 AND slot IS NOT NULL`, [eventId])).rows
      .map((p) => ({ ...p, user_id: Number(p.user_id) }));
    for (const match of matches) {
      if (match.started_at) {
        const room = match.room_id == null
          ? null
          : (await client.query(`SELECT * FROM domino_room WHERE id=$1`, [match.room_id])).rows[0] || null;
        if (room && !["completed", "cancelled"].includes(room.status)) continue;
        const seats = room ? await loadSeats(client, room.id) : [];
        await resolve(client, event, match, players, verdict(room, seats));
      } else if (match.starts_at && new Date(match.starts_at).getTime() <= now) {
        const game = await startMatch(client, event, match, players);
        if (game) started.push(game);
      } else continue;
      changed = true;
      if (event.status === "completed") break;
    }
    // Byes resolved above may have filled a match that is due now: next pass.
    if (event.status === "completed") {
      const champion = await client.query(
        `SELECT string_agg(u.full_name,' و' ORDER BY p.team_seat) AS names,COUNT(*)::int AS n
           FROM domino_event e JOIN domino_event_player p ON p.event_id=e.id AND p.slot=e.winner_slot
           JOIN app_user u ON u.id=p.user_id WHERE e.id=$1`, [eventId]);
      const all = await client.query(`SELECT user_id FROM domino_event_player WHERE event_id=$1`, [eventId]);
      const name = champion.rows[0]?.names || "البطل";
      const team = Number(champion.rows[0]?.n) > 1;
      notes.push(() => notifyMany(all.rows.map((x) => Number(x.user_id)), {
        title: `${event.title}: عندنا بطل 🏆`,
        body: team ? `فريق ${name} فاز بالبطولة. مبروك لهم!` : `${name} فاز بالبطولة. مبروك له!`,
        titleEn: `${event.title}: we have a champion`, bodyEn: `${name} won the tournament.`,
      }, eventId));
    }
    return { changed, started, event };
  });
  for (const game of out?.started || []) {
    announce(game.room, game.seats);
    for (const [side, team] of game.sides.entries()) {
      const rivals = game.sides[1 - side]
        .map((p) => game.seats.find((s) => Number(s.user_id) === Number(p.user_id))?.full_name)
        .filter(Boolean).join(" و") || "خصمك";
      for (const p of team) {
        notifyOne(p.user_id, {
          title: `${out.event.title}: مباراتك بدأت`,
          body: `${roundLabel(game.round, game.rounds)} ضد ${rivals}. ادخل الآن: دقيقة سوالف قبل التوزيع، والغياب يخسّرك المباراة.`,
          titleEn: `${out.event.title}: your match started`,
          bodyEn: "Join now: a minute to talk before the deal; a no-show loses the match.",
        }, eventId);
      }
    }
    if (game.round === game.rounds) void announceFinal(out.event).catch((error) =>
      console.warn(JSON.stringify({ event: "domino_event_final_announce_failed", code: error?.code || "FAILED" })));
  }
  for (const note of notes) note();
  return Boolean(out?.changed);
}

/** The final is the show: tell everyone who registered that it is live. */
async function announceFinal(event) {
  const r = await q(
    `UPDATE domino_event SET final_announced=TRUE WHERE id=$1 AND NOT final_announced RETURNING id`, [event.id]);
  if (!r.rows[0]) return;
  const all = await q(`SELECT user_id FROM domino_event_player WHERE event_id=$1 AND (out OR slot IS NULL)`, [event.id]);
  notifyMany(all.rows.map((x) => Number(x.user_id)), {
    title: `${event.title}: النهائي بدأ 🔴`, body: "النهائي مباشر هسة. ادخل وتفرّج على الطاولة.",
    titleEn: `${event.title}: the final is live`, bodyEn: "Watch the final table now.",
  }, event.id);
}

/**
 * Room-side rules of a timed match, each in its own short room transaction:
 * time up -> last round; a no-show -> forfeit; far over time -> decided now.
 */
async function policeRooms() {
  const r = await q(
    `SELECT m.room_id,m.deadline_at,m.started_at FROM domino_event_match m
       JOIN domino_event e ON e.id=m.event_id AND e.status='active'
       JOIN domino_room r ON r.id=m.room_id
      WHERE m.winner_slot IS NULL AND r.status='active'
        AND ((m.deadline_at<=clock_timestamp() AND NOT COALESCE((r.state->>'finalRound')::boolean,FALSE))
          OR m.deadline_at+$2*INTERVAL '1 millisecond'<=clock_timestamp()
          OR (m.started_at<=clock_timestamp()-$1*INTERVAL '1 millisecond'
              AND (NOT COALESCE((r.state->'played'->>'0')::boolean,FALSE) OR NOT COALESCE((r.state->'played'->>'1')::boolean,FALSE)
                OR (r.mode='pairs' AND (NOT COALESCE((r.state->'played'->>'2')::boolean,FALSE) OR NOT COALESCE((r.state->'played'->>'3')::boolean,FALSE))))))
      LIMIT 128`,
    [NO_SHOW_MS, OVERTIME_MS]
  );
  let changed = 0;
  for (const row of r.rows) {
    try {
      const out = await transaction(async (client) => {
        const locked = await client.query(`SELECT * FROM domino_room WHERE id=$1 FOR UPDATE SKIP LOCKED`, [row.room_id]);
        const room = locked.rows[0];
        if (!room || room.status !== "active") return null;
        const seats = await loadSeats(client, room.id);
        const state = room.state;
        const now = Date.now();
        const played = state.played || {};
        // Gone: never played, timed out twice, and not even looking at the table
        // (a team is gone only when both partners are).
        const gone = (i) => {
          const seat = seats.find((s) => s.seat === i);
          return !played[i] && seat?.missed_turns >= 2 && now - new Date(seat.last_seen_at).getTime() > 30_000;
        };
        const ghost = [0, 1].filter((side) => sideSeats(room.mode, side).every(gone));
        if (now - new Date(row.started_at).getTime() >= NO_SHOW_MS && ghost.length === 1) {
          state.lastLeaver = ghost[0];
          return { room: await saveRoom(client, room, { status: "cancelled", completed_at: new Date(), due_at: null }), seats };
        }
        const deadline = new Date(row.deadline_at).getTime();
        const tied = state.scores[0] === state.scores[1];
        // Far over time: the score decides; still level much later, the last round's winner, or a coin.
        if (now >= deadline + OVERTIME_MS && (!tied || now >= deadline + 2 * OVERTIME_MS)) {
          room.winner_side = !tied ? (state.scores[0] > state.scores[1] ? 0 : 1) : state.result?.side ?? randomInt(2);
          state.winner = room.winner_side;
          return { room: await saveRoom(client, room, { status: "completed", completed_at: new Date(), due_at: null }), seats };
        }
        if (now >= deadline && !state.finalRound) {
          state.finalRound = true;
          return { room: await saveRoom(client, room, {}), seats };
        }
        return null;
      });
      if (out) {
        changed += 1;
        announce(out.room, out.seats);
      }
    } catch (error) {
      console.warn(JSON.stringify({ event: "domino_event_room_failed", roomId: Number(row.room_id), code: error?.code || error?.message }));
    }
  }
  return changed;
}

const retryAt = new Map();
export async function runEventsDue() {
  const policed = await policeRooms();
  const due = await q(
    `SELECT id FROM domino_event WHERE status='open' AND starts_at-checkin_minutes*INTERVAL '1 minute'<=clock_timestamp()
     UNION SELECT id FROM domino_event WHERE status='checkin' AND starts_at<=clock_timestamp()
     UNION
     SELECT m.event_id FROM domino_event e JOIN domino_event_match m ON m.event_id=e.id
       LEFT JOIN domino_room r ON r.id=m.room_id
      WHERE e.status='active' AND m.winner_slot IS NULL AND m.slot_a IS NOT NULL AND m.slot_b IS NOT NULL
        AND ((m.started_at IS NULL AND m.starts_at<=clock_timestamp())
          OR (m.started_at IS NOT NULL AND (r.id IS NULL OR r.status IN ('completed','cancelled'))))
     LIMIT 32`
  );
  let changed = policed;
  let failed = 0;
  let waiting = 0;
  for (const { id } of due.rows) {
    if ((retryAt.get(id) || 0) > Date.now()) {
      waiting += 1;
      continue;
    }
    try {
      if (await advanceEvent(id)) changed += 1;
      retryAt.delete(id);
    } catch (error) {
      failed += 1;
      retryAt.set(id, Date.now() + 5000);
      console.warn(JSON.stringify({ event: "domino_event_failed", eventId: Number(id), code: error?.code || error?.message }));
    }
  }
  return { changed, failed, waiting };
}

export async function nextEventDueMs() {
  const r = await q(
    `SELECT CASE WHEN MIN(at) IS NOT NULL THEN GREATEST(0,EXTRACT(EPOCH FROM MIN(at)-clock_timestamp())*1000)::int END AS ms FROM (
       SELECT starts_at-checkin_minutes*INTERVAL '1 minute' AS at FROM domino_event WHERE status='open'
       UNION ALL SELECT starts_at FROM domino_event WHERE status='checkin'
       UNION ALL SELECT m.starts_at FROM domino_event e JOIN domino_event_match m ON m.event_id=e.id
        WHERE e.status='active' AND m.winner_slot IS NULL AND m.started_at IS NULL AND m.starts_at IS NOT NULL) t`
  );
  const ms = r.rows[0]?.ms == null ? null : Number(r.rows[0].ms);
  // Running matches (time up, no-shows) are looked at every 15 seconds.
  const live = await q(
    `SELECT 1 FROM domino_event_match m JOIN domino_room r ON r.id=m.room_id
      WHERE m.winner_slot IS NULL AND r.status='active' LIMIT 1`);
  return live.rows[0] ? Math.min(ms ?? 15_000, 15_000) : ms;
}

// ---- views

const until = (at) => (at ? Math.max(0, new Date(at).getTime() - Date.now()) : null);

function summary(row, mine) {
  const startsAt = new Date(row.starts_at);
  return {
    id: Number(row.id),
    title: row.title,
    prize: row.prize,
    status: row.status,
    startsAt: startsAt.toISOString(),
    startsInMs: until(startsAt),
    checkinOpensInMs: row.status === "open" ? until(new Date(startsAt.getTime() - row.checkin_minutes * 60_000)) : null,
    registered: Number(row.registered || 0),
    checkedIn: Number(row.checked_in || 0),
    maxPlayers: row.max_players,
    size: row.size,
    teamSize: Number(row.team_size) || 1,
    inviteOnly: Boolean(row.invite_only),
    host: row.host_user_id == null ? null : { userId: Number(row.host_user_id), name: row.host_name || "" },
    rules: {
      target: row.target, finalTarget: row.final_target, matchMinutes: row.match_minutes,
      checkinMinutes: row.checkin_minutes, requireVerified: row.require_verified,
    },
    champion: row.winner_name || row.status === "completed"
      ? { name: row.winner_team || row.winner_name || "", imageUrl: row.winner_image || null, person: row.winner_person || "shab",
          team: Number(row.team_size) === 2 }
      : null,
    me: mine
      ? { registered: true, checkedIn: Boolean(mine.checked_in_at), slot: mine.slot, out: mine.out,
          partnerUserId: mine.partner_user_id == null ? null : Number(mine.partner_user_id),
          champion: row.status === "completed" && mine.slot != null && mine.slot === row.winner_slot }
      : { registered: false, checkedIn: false, slot: null, out: false, partnerUserId: null, champion: false },
  };
}

const eventRowsSql = `SELECT e.*,
    (SELECT COUNT(*) FROM domino_event_player p WHERE p.event_id=e.id) AS registered,
    (SELECT COUNT(*) FROM domino_event_player p WHERE p.event_id=e.id AND p.checked_in_at IS NOT NULL) AS checked_in,
    u.full_name AS winner_name,u.image_url AS winner_image,d.person AS winner_person,h.full_name AS host_name,
    (SELECT string_agg(wu.full_name,' و' ORDER BY wp.team_seat) FROM domino_event_player wp JOIN app_user wu ON wu.id=wp.user_id
      WHERE wp.event_id=e.id AND e.winner_slot IS NOT NULL AND wp.slot=e.winner_slot) AS winner_team
  FROM domino_event e LEFT JOIN app_user u ON u.id=e.winner_user_id
  LEFT JOIN domino_profile d ON d.user_id=e.winner_user_id
  LEFT JOIN app_user h ON h.id=e.host_user_id`;

/** Who may see an event: everyone, or for invite-only ones its people, invitees and host. */
const visibleSql = (userParam) => `(NOT e.invite_only OR e.host_user_id=${userParam}
  OR EXISTS (SELECT 1 FROM domino_event_player vp WHERE vp.event_id=e.id AND vp.user_id=${userParam})
  OR EXISTS (SELECT 1 FROM game_tournament_invite vi WHERE vi.game='domino' AND vi.event_id=e.id
             AND vi.user_id=${userParam} AND vi.status IN ('pending','accepted')))`;

/** Upcoming, running and recently finished events, soonest first. */
export async function listEvents(userId) {
  const r = await q(
    `${eventRowsSql} WHERE (e.status IN ('open','checkin','active')
        OR (e.status='completed' AND e.completed_at>NOW()-INTERVAL '7 days')) AND ${visibleSql("$1")}
      ORDER BY (e.status='completed'), e.starts_at LIMIT 6`, [userId]
  );
  const mine = await q(
    `SELECT * FROM domino_event_player WHERE user_id=$1 AND event_id=ANY($2::bigint[])`,
    [userId, r.rows.map((x) => x.id)]
  );
  return { events: r.rows.map((row) => summary(row, mine.rows.find((m) => String(m.event_id) === String(row.id)))) };
}

/** The one event to show on the domino home, if any. */
export async function featuredEvent(userId) {
  const { events } = await listEvents(userId);
  return events.find((e) => e.status !== "completed")
    || events.find((e) => e.status === "completed" && Date.now() - new Date(e.startsAt).getTime() < 3 * 86_400_000)
    || null;
}

/** [admin]: a moderator or the host sees every event, invite-only or not. */
export async function eventView(userId, eventId, { admin = false } = {}) {
  const r = await q(`${eventRowsSql} WHERE e.id=$1 AND ($3::boolean OR ${visibleSql("$2")})`, [eventId, userId, admin]);
  const row = r.rows[0];
  if (!row) throw new AppError("DOMINO_EVENT_NOT_FOUND", { status: 404 });
  const [playerRows, matchRows] = await Promise.all([
    q(
      `SELECT p.user_id,p.slot,p.team_seat,p.partner_user_id,p.out,p.checked_in_at,u.full_name,u.image_url,d.person
         FROM domino_event_player p JOIN app_user u ON u.id=p.user_id
         LEFT JOIN domino_profile d ON d.user_id=p.user_id
        WHERE p.event_id=$1 ORDER BY p.slot NULLS LAST,p.team_seat,p.registered_at LIMIT 300`,
      [eventId]
    ),
    q(
      `SELECT m.*,r.status AS room_status,r.state->'scores' AS scores,
              COALESCE((r.state->>'finalRound')::boolean,FALSE) AS last_round
         FROM domino_event_match m LEFT JOIN domino_room r ON r.id=m.room_id
        WHERE m.event_id=$1 ORDER BY m.round,m.idx`,
      [eventId]
    ),
  ]);
  const mineRow = playerRows.rows.find((p) => Number(p.user_id) === Number(userId));
  const event = summary(row, mineRow);
  const placed = playerRows.rows.filter((p) => p.slot != null);
  const players = (row.status === "open" || row.status === "checkin" ? playerRows.rows.slice(0, 300) : placed).map((p) => ({
    userId: Number(p.user_id),
    slot: p.slot,
    teamSeat: p.team_seat || 0,
    partnerUserId: p.partner_user_id == null ? null : Number(p.partner_user_id),
    name: p.full_name || "",
    imageUrl: p.image_url || null,
    person: p.person || "shab",
    out: p.out,
    checkedIn: Boolean(p.checked_in_at),
    me: Number(p.user_id) === Number(userId),
  }));
  // A side of the bracket: one player, or a team named after both partners.
  const bySlot = new Map();
  for (const p of placed) bySlot.set(p.slot, [...(bySlot.get(p.slot) || []), p]);
  const side = (slot) => {
    if (slot == null) return null;
    const team = (bySlot.get(slot) || []).sort((x, y) => (x.team_seat || 0) - (y.team_seat || 0));
    return { slot, name: team.map((p) => p.full_name || "").filter(Boolean).join(" و"),
      members: team.map((p) => ({ name: p.full_name || "", imageUrl: p.image_url || null, person: p.person || "shab" })) };
  };
  // Live from the talk minute before the first deal until the match is decided.
  const isLive = (m) => m.winner_slot == null && ["lobby", "active"].includes(m.room_status);
  const rounds = row.size ? roundsFor(row.size) : 0;
  const mySlot = mineRow?.slot ?? null;
  const open = matchRows.rows.filter((m) => m.winner_slot == null);
  const mine = mySlot == null ? null : open.find((m) => m.slot_a === mySlot || m.slot_b === mySlot);
  const final = matchRows.rows.find((m) => m.round === rounds);
  return {
    event,
    myRoomId: mine && isLive(mine) ? Number(mine.room_id) : null,
    myNext: mine && !mine.started_at
      ? {
          startsInMs: until(mine.starts_at),
          waiting: mine.starts_at == null,
          round: roundLabel(mine.round, rounds),
          opponent: side(mine.slot_a === mySlot ? mine.slot_b : mine.slot_a)?.name || null,
        }
      : null,
    finalRoomId: final && isLive(final) ? Number(final.room_id) : null,
    currentRound: open.length ? roundLabel(Math.min(...open.map((m) => m.round)), rounds) : null,
    players,
    rounds: Array.from({ length: rounds }, (_, i) => ({
      round: i + 1,
      label: roundLabel(i + 1, rounds),
      matches: matchRows.rows.filter((m) => m.round === i + 1).map((m) => ({
        idx: m.idx,
        a: side(m.slot_a),
        b: side(m.slot_b),
        scoreA: isLive(m) ? m.scores?.[0] ?? 0 : m.score_a,
        scoreB: isLive(m) ? m.scores?.[1] ?? 0 : m.score_b,
        winnerSlot: m.winner_slot,
        walkover: m.walkover,
        roomId: m.room_id == null ? null : Number(m.room_id),
        live: isLive(m),
        lastRound: isLive(m) && m.last_round,
        startsInMs: m.started_at ? null : until(m.starts_at),
      })),
    })),
  };
}

// ---- admin

function eventInput(body = {}, { partial = false } = {}) {
  const out = {};
  const has = (k) => body[k] !== undefined;
  if (!partial || has("title")) {
    const title = String(body.title ?? "").trim();
    if (title.length < 3 || title.length > 80) return null;
    out.title = title;
  }
  if (!partial || has("prize")) {
    const prize = String(body.prize ?? "").trim();
    if (prize.length > 240) return null;
    out.prize = prize;
  }
  if (!partial || has("startsAt")) {
    const at = new Date(String(body.startsAt ?? ""));
    if (Number.isNaN(at.getTime()) || at.getTime() < Date.now() + 60_000) return null;
    out.starts_at = at;
  }
  const pick = (k, column, ok, fallback) => {
    if (has(k)) {
      const n = Number(body[k]);
      if (!ok(n)) return false;
      out[column] = n;
    } else if (!partial) out[column] = fallback;
    return true;
  };
  const ok = [
    pick("maxPlayers", "max_players", (n) => Number.isInteger(n) && n >= 4 && n <= 128, 64),
    pick("teamSize", "team_size", (n) => n === 1 || n === 2, 1),
    pick("target", "target", (n) => EVENT_TARGETS.includes(n), 51),
    pick("finalTarget", "final_target", (n) => EVENT_TARGETS.includes(n), 101),
    pick("matchMinutes", "match_minutes", (n) => Number.isInteger(n) && n >= 5 && n <= 60, 20),
    pick("checkinMinutes", "checkin_minutes", (n) => Number.isInteger(n) && n >= 5 && n <= 60, 15),
  ].every(Boolean);
  if (has("requireVerified")) {
    if (typeof body.requireVerified !== "boolean") return null;
    out.require_verified = body.requireVerified;
  } else if (!partial) out.require_verified = false;
  if (has("inviteOnly")) {
    if (typeof body.inviteOnly !== "boolean") return null;
    out.invite_only = body.inviteOnly;
  } else if (!partial) out.invite_only = false;
  // Teams of two need an even number of places.
  if (out.team_size === 2 && out.max_players != null && out.max_players % 2) return null;
  return ok ? out : null;
}

function adminRow(row) {
  const s = summary(row, null);
  delete s.me;
  return { ...s, createdAt: row.created_at, announcedAt: row.announced_at };
}

export async function adminList({ hostId = null } = {}) {
  const r = hostId
    ? await q(`${eventRowsSql} WHERE e.host_user_id=$1 ORDER BY e.starts_at DESC LIMIT 50`, [hostId])
    : await q(`${eventRowsSql} ORDER BY e.starts_at DESC LIMIT 50`);
  return { events: r.rows.map(adminRow) };
}

/** The event row for permission checks (host ownership). */
export async function eventRow(eventId) {
  const r = await q(`SELECT * FROM domino_event WHERE id=$1`, [eventId]);
  if (!r.rows[0]) throw new AppError("DOMINO_EVENT_NOT_FOUND", { status: 404 });
  return r.rows[0];
}

/** [hostId]: a tournament host's own event (game_tournament_host). */
export async function adminCreate(adminId, body, { hostId = null } = {}) {
  const input = eventInput(body);
  if (!input) throw new AppError("VALIDATION_ERROR", { status: 400 });
  if (hostId) input.host_user_id = hostId;
  const cols = Object.keys(input);
  const r = await q(
    `INSERT INTO domino_event(${cols.join(",")},created_by) VALUES(${cols.map((_, i) => `$${i + 1}`).join(",")},$${cols.length + 1})
     RETURNING id`,
    [...cols.map((c) => input[c]), adminId]
  );
  wake();
  return adminOne(r.rows[0].id);
}

export async function adminUpdate(eventId, body) {
  const input = eventInput(body, { partial: true });
  if (!input || !Object.keys(input).length) throw new AppError("VALIDATION_ERROR", { status: 400 });
  await transaction(async (client) => {
    const event = await lockEvent(client, eventId);
    if (event.status !== "open") throw new AppError("DOMINO_EVENT_STARTED", { status: 409 });
    const cols = Object.keys(input);
    await client.query(
      `UPDATE domino_event SET ${cols.map((c, i) => `${c}=$${i + 2}`).join(",")} WHERE id=$1`,
      [eventId, ...cols.map((c) => input[c])]
    );
  });
  wake();
  return adminOne(eventId);
}

export async function adminCancel(eventId) {
  const notes = [];
  await transaction(async (client) => {
    const event = await lockEvent(client, eventId);
    if (!["open", "checkin", "active"].includes(event.status)) throw new AppError("DOMINO_EVENT_CLOSED", { status: 409 });
    await client.query(`UPDATE domino_event SET status='cancelled',completed_at=NOW() WHERE id=$1`, [eventId]);
    await client.query(`UPDATE domino_event_player SET out=TRUE WHERE event_id=$1`, [eventId]);
    // Detached: leaving one is no longer a concession.
    await client.query(`UPDATE domino_room SET event_id=NULL WHERE event_id=$1 AND status IN ('lobby','active')`, [eventId]);
    const all = await client.query(`SELECT user_id FROM domino_event_player WHERE event_id=$1`, [eventId]);
    notes.push(() => notifyMany(all.rows.map((x) => Number(x.user_id)), {
      title: `${event.title}: أُلغيت`, body: "أُلغيت البطولة. نعتذر منكم وننتظركم بالبطولة الجاية.",
      titleEn: `${event.title}: cancelled`, bodyEn: "The tournament was cancelled.",
    }, eventId));
  });
  // Tables already running finish as ordinary games.
  for (const note of notes) note();
  return adminOne(eventId);
}

/** Tells every active customer about the event. At most once every few hours. */
export async function adminAnnounce(eventId) {
  // One at a time, and no domino broadcast at all within the last hours.
  const r = await q(
    `UPDATE domino_event SET announced_at=NOW() WHERE id=$1 AND status='open'
        AND pg_try_advisory_xact_lock(719255)
        AND NOT EXISTS (SELECT 1 FROM domino_event o WHERE o.announced_at>NOW()-$2*INTERVAL '1 millisecond')
      RETURNING *`,
    [eventId, ANNOUNCE_EVERY_MS]
  );
  const event = r.rows[0];
  if (!event) throw new AppError("DOMINO_EVENT_ANNOUNCE_LIMIT", { status: 429 });
  const people = await q(
    `SELECT id FROM app_user WHERE role='user' AND COALESCE(is_account_disabled,FALSE)=FALSE
        AND COALESCE(account_deleted,FALSE)=FALSE
        AND id NOT IN (SELECT user_id FROM domino_event_player WHERE event_id=$1) ORDER BY id`,
    [eventId]
  );
  const when = new Date(event.starts_at).toLocaleString("ar-IQ", {
    timeZone: "Asia/Baghdad", weekday: "long", hour: "numeric", minute: "2-digit",
  });
  void sendPaged(people.rows.map((x) => Number(x.id)), {
    title: `🏆 ${event.title}`,
    body: `بطولة دومينو مفتوحة للكل ${when}.${event.prize ? ` الجائزة: ${event.prize}.` : ""} سجّل هسة.`,
    titleEn: `🏆 ${event.title}`,
    bodyEn: "A domino tournament open to everyone. Register now.",
  }, eventId);
  return { ...(await adminOne(eventId)), notified: people.rows.length };
}

/** A broadcast in pages, so thousands of pushes do not leave at once. */
async function sendPaged(userIds, text, eventId) {
  for (let i = 0; i < userIds.length; i += ANNOUNCE_PAGE) {
    const page = userIds.slice(i, i + ANNOUNCE_PAGE);
    await createManyNotifications(page.map((userId) => ({
      userId, type: "domino_event", title: text.title, body: text.body,
      textEn: { title: text.titleEn, body: text.bodyEn }, payload: eventPayload(eventId),
    }))).catch((error) =>
      console.warn(JSON.stringify({ event: "domino_event_notify_failed", code: error?.code || "FAILED" })));
    if (i + ANNOUNCE_PAGE < userIds.length) await new Promise((r) => setTimeout(r, ANNOUNCE_PAUSE_MS));
  }
}

async function adminOne(eventId) {
  const r = await q(`${eventRowsSql} WHERE e.id=$1`, [eventId]);
  if (!r.rows[0]) throw new AppError("DOMINO_EVENT_NOT_FOUND", { status: 404 });
  return { event: adminRow(r.rows[0]) };
}
