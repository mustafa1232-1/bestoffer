/**
 * Scheduled «چاي وچذب» tournaments ("events"): people register ahead, check in
 * shortly before the start, and play rounds of tables of up to four. The winner
 * of each table goes through; the last table's winner is the champion. No bots.
 *
 * Status: open -> checkin -> active -> completed (or cancelled).
 *
 * Lock order: player advisory -> event -> event players/tables -> profile.
 * An event never locks a room while holding the event: rooms are read, and
 * the few room writes (time up, no-show) run in their own room transaction.
 */
import { q } from "../../config/db.js";
import { AppError } from "../../shared/utils/errors.js";
import { createManyNotifications, createNotification } from "../notifications/notifications.repo.js";
import * as rules from "./chathab.logic.js";
import {
  activeRoomId, announce, finishTx, grantChampion, insertRoom, loadSeats, lockPlayer, randomInt, saveRoom,
  settleTx, startTx, takeSeat, transaction, wake,
} from "./chathab.service.js";
import { removeChathabVoiceParticipant } from "./chathab.voice.js";

export const EVENT_SIZES = [4, 8, 16, 32, 64, 128];
const TABLE_MAX = 4;
const BETWEEN_SECONDS = 90;
const FINAL_PAUSE_SECONDS = 180;
/** After the deadline, how long a table may run on before the glasses decide it. */
const OVERTIME_MS = 6 * 60_000;
/** A player who never acted and is not looking this long into the game is out. */
const NO_SHOW_MS = 3 * 60_000;
const CHAMPION_XP = 500;
const WAITLIST = 2;
const ANNOUNCE_EVERY_MS = 6 * 3600_000;
const ANNOUNCE_PAGE = 200;
const ANNOUNCE_PAUSE_MS = process.env.NODE_ENV === "test" ? 0 : 1500;

const inSeconds = (s) => new Date(Date.now() + s * 1000);
const until = (at) => (at ? Math.max(0, new Date(at).getTime() - Date.now()) : null);

/**
 * Remaining players in balanced tables of up to four: sizes differ by one at
 * most and are at least two. A lone player (only ever the last one) is a bye.
 */
export function groupTables(slots) {
  if (slots.length < 2) return slots.length ? [[slots[0]]] : [];
  const count = Math.ceil(slots.length / TABLE_MAX);
  const base = Math.floor(slots.length / count);
  const extra = slots.length % count;
  const out = [];
  let at = 0;
  for (let i = 0; i < count; i += 1) {
    const size = base + (i < extra ? 1 : 0);
    out.push(slots.slice(at, at + size));
    at += size;
  }
  return out;
}

/** Arabic name of a round from how many tables it has. */
export function roundLabel(round, tables) {
  if (tables === 1) return "النهائي";
  if (tables === 2) return "نصف النهائي";
  return `الجولة ${round}`;
}

// ---- reads shared by views and guards

async function lockEvent(client, eventId) {
  const r = await client.query(`SELECT * FROM chathab_event WHERE id=$1 FOR UPDATE`, [eventId]);
  if (!r.rows[0]) throw new AppError("CHATHAB_EVENT_NOT_FOUND", { status: 404 });
  return r.rows[0];
}

/** The event this player is playing in now (checked in, not out). */
export async function playingEvent(client, userId) {
  const r = await client.query(
    `SELECT e.id FROM chathab_event_player p JOIN chathab_event e ON e.id=p.event_id
      WHERE p.user_id=$1 AND NOT p.out AND p.checked_in_at IS NOT NULL
        AND (e.status='active' AND p.slot IS NOT NULL OR e.status='checkin') LIMIT 1`,
    [userId]
  );
  return r.rows[0] ? Number(r.rows[0].id) : null;
}

export async function assertNotInEvent(client, userId) {
  const eventId = await playingEvent(client, userId);
  if (eventId) throw new AppError("CHATHAB_IN_EVENT", { status: 409, details: { eventId } });
}

// ---- registration

async function eligible(client, userId, event) {
  const r = await client.query(
    `SELECT phone_verified_at,COALESCE(is_account_disabled,FALSE) AS disabled FROM app_user WHERE id=$1`, [userId]);
  const u = r.rows[0];
  if (!u || u.disabled) throw new AppError("CHATHAB_EVENT_FORBIDDEN", { status: 403 });
  // One person, one place: a verified phone stands for the person.
  if (event.require_verified && !u.phone_verified_at) throw new AppError("CHATHAB_EVENT_PHONE_REQUIRED", { status: 403 });
}

/** Checking in means being free when the draw is made: no other table or event. */
async function assertFree(client, userId, eventId) {
  const roomId = await activeRoomId(client, userId);
  if (roomId) throw new AppError("CHATHAB_ALREADY_PLAYING", { status: 409, details: { roomId } });
  const other = await playingEvent(client, userId);
  if (other && other !== Number(eventId)) throw new AppError("CHATHAB_IN_EVENT", { status: 409, details: { eventId: other } });
}

/** An invite-only event takes only people its host added or invited. */
async function assertInvited(client, userId, event) {
  if (!event.invite_only) return;
  const r = await client.query(
    `UPDATE game_tournament_invite SET status='accepted',responded_at=COALESCE(responded_at,NOW())
      WHERE game='chathab' AND event_id=$1 AND user_id=$2 AND status IN ('pending','accepted') RETURNING id`,
    [event.id, userId]
  );
  if (!r.rows[0]) throw new AppError("CHATHAB_EVENT_INVITE_ONLY", { status: 403 });
}

/** [byHost]: the host adds this person; no invitation needed. */
export async function register(userId, eventId, { byHost = false } = {}) {
  await transaction(async (client) => {
    await lockPlayer(client, userId);
    const event = await lockEvent(client, eventId);
    if (!["open", "checkin"].includes(event.status)) throw new AppError("CHATHAB_EVENT_CLOSED", { status: 409 });
    const mine = await client.query(`SELECT 1 FROM chathab_event_player WHERE event_id=$1 AND user_id=$2`, [eventId, userId]);
    if (mine.rows[0]) return;
    if (!byHost) await assertInvited(client, userId, event);
    await eligible(client, userId, event);
    if (event.status === "checkin") await assertFree(client, userId, eventId);
    const count = await client.query(`SELECT COUNT(*)::int AS n FROM chathab_event_player WHERE event_id=$1`, [eventId]);
    if (count.rows[0].n >= event.max_players * WAITLIST) throw new AppError("CHATHAB_EVENT_FULL", { status: 409 });
    // Registering during check-in is checking in.
    await client.query(
      `INSERT INTO chathab_event_player(event_id,user_id,checked_in_at) VALUES($1,$2,$3)`,
      [eventId, userId, event.status === "checkin" ? new Date() : null]
    );
  });
  return eventView(userId, eventId);
}

export async function unregister(userId, eventId) {
  await transaction(async (client) => {
    await lockPlayer(client, userId);
    const event = await lockEvent(client, eventId);
    if (!["open", "checkin"].includes(event.status)) throw new AppError("CHATHAB_EVENT_STARTED", { status: 409 });
    await client.query(`DELETE FROM chathab_event_player WHERE event_id=$1 AND user_id=$2`, [eventId, userId]);
  });
  return eventView(userId, eventId);
}

/** The host takes someone off the list before the draw. */
export async function removePlayer(eventId, userId) {
  await transaction(async (client) => {
    await lockPlayer(client, userId);
    const event = await lockEvent(client, eventId);
    if (!["open", "checkin"].includes(event.status)) throw new AppError("CHATHAB_EVENT_STARTED", { status: 409 });
    await client.query(`DELETE FROM chathab_event_player WHERE event_id=$1 AND user_id=$2`, [eventId, userId]);
  });
  return { ok: true };
}

export async function checkIn(userId, eventId) {
  await transaction(async (client) => {
    await lockPlayer(client, userId);
    const event = await lockEvent(client, eventId);
    if (event.status !== "checkin") throw new AppError("CHATHAB_EVENT_NOT_CHECKIN", { status: 409 });
    await assertFree(client, userId, eventId);
    const r = await client.query(
      `UPDATE chathab_event_player SET checked_in_at=COALESCE(checked_in_at,NOW()) WHERE event_id=$1 AND user_id=$2`,
      [eventId, userId]
    );
    if (!r.rowCount) throw new AppError("CHATHAB_EVENT_NOT_REGISTERED", { status: 409 });
  });
  return eventView(userId, eventId);
}

// ---- notifications (never undo the change that caused them)

const eventPayload = (eventId) => ({
  target: "chathab_event", targetEntity: "chathab_event", entityId: Number(eventId), eventId: Number(eventId),
});
const noteRow = (userId, text, eventId) => ({
  userId, type: "chathab_event", title: text.title, body: text.body,
  textEn: { title: text.titleEn, body: text.bodyEn }, payload: eventPayload(eventId),
});
const notifyFailed = (error) =>
  console.warn(JSON.stringify({ event: "chathab_event_notify_failed", code: error?.code || "FAILED" }));

function notifyMany(userIds, text, eventId) {
  if (!userIds.length) return;
  void createManyNotifications(userIds.map((userId) => noteRow(userId, text, eventId))).catch(notifyFailed);
}

function notifyOne(userId, text, eventId) {
  void createNotification(noteRow(userId, text, eventId)).catch(notifyFailed);
}

// ---- schedule

async function openCheckIn(client, event, notes) {
  await client.query(`UPDATE chathab_event SET status='checkin' WHERE id=$1`, [event.id]);
  const r = await client.query(`SELECT user_id FROM chathab_event_player WHERE event_id=$1 AND checked_in_at IS NULL`, [event.id]);
  notes.push(() => notifyMany(r.rows.map((x) => Number(x.user_id)), {
    title: `${event.title}: أكّد حضورك`,
    body: `تبدأ بطولة چاي وچذب بعد ${event.checkin_minutes} دقيقة. افتحها واضغط «أنا حاضر» حتى تدخل القرعة.`,
    titleEn: `${event.title}: check in`,
    bodyEn: `The tournament starts in ${event.checkin_minutes} minutes. Check in to enter the draw.`,
  }, event.id));
}

async function addTables(client, event, round, slots, startsAt) {
  for (const [idx, group] of groupTables(slots).entries()) {
    await client.query(
      `INSERT INTO chathab_event_table(event_id,round,idx,slots,starts_at) VALUES($1,$2,$3,$4::smallint[],$5)`,
      [event.id, round, idx, group, startsAt]
    );
  }
}

async function startEvent(client, event, notes) {
  const r = await client.query(
    `SELECT p.user_id FROM chathab_event_player p JOIN app_user u ON u.id=p.user_id
      WHERE p.event_id=$1 AND p.checked_in_at IS NOT NULL AND COALESCE(u.is_account_disabled,FALSE)=FALSE
      ORDER BY p.registered_at,p.user_id LIMIT $2`,
    [event.id, event.max_players]
  );
  const people = r.rows.map((x) => Number(x.user_id));
  if (people.length < 2) {
    await client.query(`UPDATE chathab_event SET status='cancelled',completed_at=NOW() WHERE id=$1`, [event.id]);
    notes.push(() => notifyMany(people, {
      title: `${event.title}: أُلغيت`, body: "ما اكتمل عدد الحاضرين، فأُلغيت البطولة.",
      titleEn: `${event.title}: cancelled`, bodyEn: "Not enough players checked in.",
    }, event.id));
    return;
  }
  // A fair draw: random order; tables are filled in slot order.
  for (let i = people.length - 1; i > 0; i -= 1) {
    const j = randomInt(i + 1);
    [people[i], people[j]] = [people[j], people[i]];
  }
  for (const [slot, userId] of people.entries()) {
    await client.query(`UPDATE chathab_event_player SET slot=$3 WHERE event_id=$1 AND user_id=$2`, [event.id, userId, slot]);
  }
  // Checked in too late for a place: free to play elsewhere.
  await client.query(`UPDATE chathab_event_player SET out=TRUE WHERE event_id=$1 AND slot IS NULL`, [event.id]);
  await addTables(client, event, 1, people.map((_, slot) => slot), new Date());
  await client.query(`UPDATE chathab_event SET status='active',size=$2,started_at=NOW() WHERE id=$1`, [event.id, people.length]);
  event.status = "active";
  event.size = people.length;
}

// ---- tables

const occupant = (players, slot) => players.find((p) => p.slot === slot) || null;

async function startTable(client, event, table, players, final) {
  const people = table.slots.map((slot) => occupant(players, slot));
  if (people.length < 2 || people.some((p) => !p)) {
    // A bye: whoever is there goes through without playing.
    await resolveTable(client, event, table, people.find(Boolean)?.slot ?? table.slots[0], { bye: true });
    return null;
  }
  const room = await insertRoom(client, {
    host_user_id: people[0].user_id, visibility: "cup", event_id: event.id, event_round: table.round,
  });
  // Seat i is slots[i]: the table's verdict maps back by index.
  for (const [seat, p] of people.entries()) await takeSeat(client, room.id, seat, p.user_id);
  const started = await startTx(client, room, await loadSeats(client, room.id), people.length);
  const minutes = final ? event.match_minutes * 1.5 : event.match_minutes;
  await client.query(
    `UPDATE chathab_event_table SET room_id=$4,started_at=NOW(),deadline_at=NOW()+$5*INTERVAL '1 minute'
      WHERE event_id=$1 AND round=$2 AND idx=$3`,
    [event.id, table.round, table.idx, room.id, minutes]
  );
  return { ...started, people, final };
}

async function resolveTable(client, event, table, winnerSlot, { bye = false } = {}) {
  await client.query(
    `UPDATE chathab_event_table SET winner_slot=$4,bye=$5,started_at=COALESCE(started_at,NOW())
      WHERE event_id=$1 AND round=$2 AND idx=$3`,
    [event.id, table.round, table.idx, winnerSlot, bye]
  );
  table.winner_slot = winnerSlot;
  const losers = table.slots.filter((s) => s !== winnerSlot);
  if (losers.length) {
    await client.query(`UPDATE chathab_event_player SET out=TRUE WHERE event_id=$1 AND slot=ANY($2::smallint[])`, [event.id, losers]);
  }
}

/** A table decided with nobody through: no one at it ever made a move. */
export const NO_WINNER = -1;

/**
 * Who goes through from a finished (or closed) table. Only someone who really
 * played: the game's winner if they acted, else the best who acted and stayed,
 * else the winner someone walked out on. A table nobody touched sends no one.
 */
function verdict(room, seats, table) {
  const played = room?.state?.played || {};
  const acted = (s) => Boolean(played[s.seat]);
  const people = seats.filter((s) => s.user_id);
  if (!people.some(acted)) return NO_WINNER;
  // Still in first, then the fewest glasses drunk, then the fewest missed turns.
  const out = room.state.out || [];
  const drunk = room.state.drunk || [];
  const best = (list) => list.sort((a, b) =>
    Number(out[a.seat] === true) - Number(out[b.seat] === true) || (drunk[a.seat] ?? 0) - (drunk[b.seat] ?? 0) ||
    a.missed_turns - b.missed_turns || a.seat - b.seat)[0];
  const won = room.status === "completed" && room.winner_seat != null ? people.find((s) => s.seat === room.winner_seat) : null;
  if (won && acted(won)) return table.slots[won.seat];
  const pick = best(people.filter((s) => acted(s) && !s.gone)) || (won && !won.gone ? won : null) || best(people.filter(acted));
  return table.slots[pick.seat];
}

/** Nobody is left to play on (every table of the round went unplayed). */
async function abandonEvent(client, event, notes) {
  await client.query(`UPDATE chathab_event SET status='cancelled',completed_at=NOW() WHERE id=$1`, [event.id]);
  event.status = "cancelled";
  const all = await client.query(`SELECT user_id FROM chathab_event_player WHERE event_id=$1`, [event.id]);
  notes.push(() => notifyMany(all.rows.map((x) => Number(x.user_id)), {
    title: `${event.title}: انتهت بلا بطل`, body: "ما حضر أحد يكمّل البطولة، فانتهت بلا بطل. نشوفكم بالبطولة الجاية!",
    titleEn: `${event.title}: ended without a champion`, bodyEn: "Nobody showed up to play on, so the tournament ended.",
  }, event.id));
}

async function completeEvent(client, event, winnerSlot, players, notes) {
  const champion = occupant(players, winnerSlot);
  await client.query(
    `UPDATE chathab_event SET status='completed',winner_slot=$2,winner_user_id=$3,completed_at=NOW() WHERE id=$1`,
    [event.id, winnerSlot, champion?.user_id || null]
  );
  event.status = "completed";
  if (champion) await grantChampion(client, champion.user_id, CHAMPION_XP);
  const named = await client.query(`SELECT full_name FROM app_user WHERE id=$1`, [champion?.user_id || 0]);
  const all = await client.query(`SELECT user_id FROM chathab_event_player WHERE event_id=$1`, [event.id]);
  const name = named.rows[0]?.full_name || "البطل";
  notes.push(() => notifyMany(all.rows.map((x) => Number(x.user_id)), {
    title: `${event.title}: عندنا بطل 🏆`, body: `${name} فاز ببطولة چاي وچذب. مبروك له!`,
    titleEn: `${event.title}: we have a champion`, bodyEn: `${name} won the tournament.`,
  }, event.id));
}

async function advanceEvent(eventId) {
  const notes = [];
  const out = await transaction(async (client) => {
    const r = await client.query(
      `SELECT * FROM chathab_event WHERE id=$1 AND status IN ('open','checkin','active') FOR UPDATE SKIP LOCKED`, [eventId]);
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
    if (event.status !== "active") return { changed, started: [], event };
    const started = [];
    const players = (await client.query(
      `SELECT user_id,slot,out FROM chathab_event_player WHERE event_id=$1 AND slot IS NOT NULL`, [eventId])).rows
      .map((p) => ({ ...p, user_id: Number(p.user_id) }));
    const tables = (await client.query(
      `SELECT * FROM chathab_event_table WHERE event_id=$1 AND round=(SELECT MAX(round) FROM chathab_event_table WHERE event_id=$1)
        ORDER BY idx`, [eventId])).rows;
    const final = tables.length === 1;
    for (const table of tables) {
      if (table.winner_slot != null) continue;
      if (table.started_at) {
        const room = table.room_id == null
          ? null
          : (await client.query(`SELECT * FROM chathab_room WHERE id=$1`, [table.room_id])).rows[0] || null;
        if (room && !["completed", "cancelled"].includes(room.status)) continue;
        await resolveTable(client, event, table, verdict(room, room ? await loadSeats(client, room.id) : [], table));
      } else if (table.starts_at && new Date(table.starts_at).getTime() <= now) {
        const game = await startTable(client, event, table, players, final);
        if (game) started.push(game);
      } else continue;
      changed = true;
    }
    // The whole round is done: the champion, or the next round shortly.
    if (tables.length && tables.every((t) => t.winner_slot != null)) {
      const winners = tables.map((t) => t.winner_slot).filter((slot) => slot !== NO_WINNER);
      if (!winners.length) await abandonEvent(client, event, notes);
      else if (final) await completeEvent(client, event, winners[0], players, notes);
      else {
        const next = groupTables(winners).length === 1 ? FINAL_PAUSE_SECONDS : BETWEEN_SECONDS;
        await addTables(client, event, tables[0].round + 1, winners, inSeconds(next));
      }
      changed = true;
    }
    return { changed, started, event };
  });
  for (const game of out?.started || []) {
    announce(game.room, game.seats);
    const label = game.final ? "النهائي" : "جولتك";
    for (const p of game.people) {
      notifyOne(p.user_id, {
        title: `${out.event.title}: طاولتك بدأت`,
        body: `${label} بدأت. ادخل هسة، الغياب يطلّعك من الطاولة.`,
        titleEn: `${out.event.title}: your table started`,
        bodyEn: "Join now: a no-show is out of the table.",
      }, eventId);
    }
    if (game.final) void announceFinal(out.event).catch((error) =>
      console.warn(JSON.stringify({ event: "chathab_event_final_announce_failed", code: error?.code || "FAILED" })));
  }
  for (const note of notes) note();
  return Boolean(out?.changed);
}

/** The final is the show: tell everyone who registered that it is live. */
async function announceFinal(event) {
  const r = await q(`UPDATE chathab_event SET final_announced=TRUE WHERE id=$1 AND NOT final_announced RETURNING id`, [event.id]);
  if (!r.rows[0]) return;
  const all = await q(`SELECT user_id FROM chathab_event_player WHERE event_id=$1 AND (out OR slot IS NULL)`, [event.id]);
  notifyMany(all.rows.map((x) => Number(x.user_id)), {
    title: `${event.title}: النهائي بدأ 🔴`, body: "نهائي چاي وچذب مباشر هسة. ادخل وتفرّج على الطاولة.",
    titleEn: `${event.title}: the final is live`, bodyEn: "Watch the final table now.",
  }, event.id);
}

/** Ends a table now: the fewest glasses drunk among those still in, then the lowest seat. */
function endNow(state) {
  const alive = rules.aliveSeats(state);
  const least = Math.min(...alive.map((s) => state.drunk[s]));
  state.winner = alive.find((s) => state.drunk[s] === least) ?? 0;
  state.turn = null;
  state.lastPlay = null;
  state.phase = "game_over";
  rules.pushEvent(state, { type: "game_over", winner: state.winner });
}

/**
 * Room-side rules of a timed table, each in its own short room transaction:
 * time up -> last round; a no-show -> out; far over time -> decided now.
 */
async function policeRooms() {
  const r = await q(
    `SELECT t.room_id,t.deadline_at,t.started_at FROM chathab_event_table t
       JOIN chathab_event e ON e.id=t.event_id AND e.status='active'
       JOIN chathab_room r ON r.id=t.room_id
      WHERE t.winner_slot IS NULL AND r.status='active'
        AND ((t.deadline_at<=clock_timestamp() AND NOT COALESCE((r.state->>'finalRound')::boolean,FALSE))
          OR t.deadline_at+$2*INTERVAL '1 millisecond'<=clock_timestamp()
          OR (t.started_at<=clock_timestamp()-$1*INTERVAL '1 millisecond' AND EXISTS (
            SELECT 1 FROM chathab_seat s WHERE s.room_id=r.id AND s.user_id IS NOT NULL AND NOT s.gone
               AND NOT COALESCE((r.state->'out'->>(s.seat::int))::boolean,FALSE)
               AND NOT COALESCE((r.state->'played'->>(s.seat::text))::boolean,FALSE)
               AND s.last_seen_at<clock_timestamp()-INTERVAL '30 seconds')))
      LIMIT 128`,
    [NO_SHOW_MS, OVERTIME_MS]
  );
  let changed = 0;
  for (const row of r.rows) {
    try {
      const out = await transaction(async (client) => {
        const locked = await client.query(`SELECT * FROM chathab_room WHERE id=$1 FOR UPDATE SKIP LOCKED`, [row.room_id]);
        const room = locked.rows[0];
        if (!room || room.status !== "active") return null;
        const seats = await loadSeats(client, room.id);
        const { state } = room;
        const now = Date.now();
        const played = state.played || {};
        const alive = rules.aliveSeats(state);
        // Gone: never acted, and not even looking at the table.
        const ghosts = seats.filter((s) => s.user_id && !s.gone && alive.includes(s.seat) && !played[s.seat] &&
          now - new Date(s.last_seen_at).getTime() > 30_000);
        if (now - new Date(row.started_at).getTime() >= NO_SHOW_MS && ghosts.length && ghosts.length < alive.length) {
          const { seq } = state;
          for (const g of ghosts) {
            rules.retire(state, g.seat);
            g.gone = true;
            await client.query(`UPDATE chathab_seat SET gone=TRUE WHERE room_id=$1 AND seat=$2`, [room.id, g.seat]);
          }
          return { room: await settleTx(client, room, seats, seq), seats, gone: ghosts.map((g) => g.user_id) };
        }
        const deadline = new Date(row.deadline_at).getTime();
        if (now >= deadline + OVERTIME_MS) {
          endNow(state);
          return { room: await finishTx(client, room, seats), seats };
        }
        if (now >= deadline && !state.finalRound) {
          state.finalRound = true;
          return { room: await saveRoom(client, room), seats };
        }
        return null;
      });
      if (out) {
        changed += 1;
        announce(out.room, out.seats);
        // Out of the table is out of its call too.
        for (const userId of out.gone || []) removeChathabVoiceParticipant(out.room.id, userId);
      }
    } catch (error) {
      console.warn(JSON.stringify({ event: "chathab_event_room_failed", roomId: Number(row.room_id), code: error?.code || error?.message }));
    }
  }
  return changed;
}

const retryAt = new Map();
export async function runChathabEventsDue() {
  const policed = await policeRooms();
  const due = await q(
    `SELECT id FROM chathab_event WHERE status='open' AND starts_at-checkin_minutes*INTERVAL '1 minute'<=clock_timestamp()
     UNION SELECT id FROM chathab_event WHERE status='checkin' AND starts_at<=clock_timestamp()
     UNION
     SELECT t.event_id FROM chathab_event e JOIN chathab_event_table t ON t.event_id=e.id
       LEFT JOIN chathab_room r ON r.id=t.room_id
      WHERE e.status='active' AND t.winner_slot IS NULL
        AND ((t.started_at IS NULL AND t.starts_at<=clock_timestamp())
          OR (t.started_at IS NOT NULL AND (r.id IS NULL OR r.status IN ('completed','cancelled'))))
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
      console.warn(JSON.stringify({ event: "chathab_event_failed", eventId: Number(id), code: error?.code || error?.message }));
    }
  }
  return { changed, failed, waiting };
}

export async function nextChathabEventDueMs() {
  const r = await q(
    `SELECT CASE WHEN MIN(at) IS NOT NULL THEN GREATEST(0,EXTRACT(EPOCH FROM MIN(at)-clock_timestamp())*1000)::int END AS ms FROM (
       SELECT starts_at-checkin_minutes*INTERVAL '1 minute' AS at FROM chathab_event WHERE status='open'
       UNION ALL SELECT starts_at FROM chathab_event WHERE status='checkin'
       UNION ALL SELECT t.starts_at FROM chathab_event e JOIN chathab_event_table t ON t.event_id=e.id
        WHERE e.status='active' AND t.winner_slot IS NULL AND t.started_at IS NULL AND t.starts_at IS NOT NULL) t`
  );
  const ms = r.rows[0]?.ms == null ? null : Number(r.rows[0].ms);
  // Running tables (time up, no-shows) are looked at every 15 seconds.
  const live = await q(
    `SELECT 1 FROM chathab_event_table t JOIN chathab_room r ON r.id=t.room_id
      WHERE t.winner_slot IS NULL AND r.status='active' LIMIT 1`);
  return live.rows[0] ? Math.min(ms ?? 15_000, 15_000) : ms;
}

// ---- views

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
    inviteOnly: Boolean(row.invite_only),
    host: row.host_user_id == null ? null : { userId: Number(row.host_user_id), name: row.host_name || "" },
    rules: { matchMinutes: row.match_minutes, checkinMinutes: row.checkin_minutes, requireVerified: row.require_verified },
    champion: row.winner_name || row.status === "completed"
      ? { name: row.winner_name || "", imageUrl: row.winner_image || null, person: row.winner_person || "shab" }
      : null,
    me: mine
      ? { registered: true, checkedIn: Boolean(mine.checked_in_at), slot: mine.slot, out: mine.out,
          champion: row.status === "completed" && mine.slot != null && mine.slot === row.winner_slot }
      : { registered: false, checkedIn: false, slot: null, out: false, champion: false },
  };
}

const eventRowsSql = `SELECT e.*,
    (SELECT COUNT(*) FROM chathab_event_player p WHERE p.event_id=e.id) AS registered,
    (SELECT COUNT(*) FROM chathab_event_player p WHERE p.event_id=e.id AND p.checked_in_at IS NOT NULL) AS checked_in,
    u.full_name AS winner_name,u.image_url AS winner_image,d.look->>'person' AS winner_person,h.full_name AS host_name
  FROM chathab_event e LEFT JOIN app_user u ON u.id=e.winner_user_id
  LEFT JOIN chathab_profile d ON d.user_id=e.winner_user_id
  LEFT JOIN app_user h ON h.id=e.host_user_id`;

/** Who may see an event: everyone, or for invite-only ones its people, invitees and host. */
const visibleSql = (userParam) => `(NOT e.invite_only OR e.host_user_id=${userParam}
  OR EXISTS (SELECT 1 FROM chathab_event_player vp WHERE vp.event_id=e.id AND vp.user_id=${userParam})
  OR EXISTS (SELECT 1 FROM game_tournament_invite vi WHERE vi.game='chathab' AND vi.event_id=e.id
             AND vi.user_id=${userParam} AND vi.status IN ('pending','accepted')))`;

/** Upcoming, running and recently finished events, soonest first. */
export async function listEvents(userId) {
  const r = await q(
    `${eventRowsSql} WHERE (e.status IN ('open','checkin','active')
        OR (e.status='completed' AND e.completed_at>NOW()-INTERVAL '7 days')) AND ${visibleSql("$1")}
      ORDER BY (e.status='completed'), e.starts_at LIMIT 6`, [userId]
  );
  const mine = await q(
    `SELECT * FROM chathab_event_player WHERE user_id=$1 AND event_id=ANY($2::bigint[])`, [userId, r.rows.map((x) => x.id)]);
  return { events: r.rows.map((row) => summary(row, mine.rows.find((m) => String(m.event_id) === String(row.id)))) };
}

/** The one event to show on the home, if any. */
export async function featuredEvent(userId) {
  const { events } = await listEvents(userId);
  return events.find((e) => e.status !== "completed")
    || events.find((e) => e.status === "completed" && Date.now() - new Date(e.startsAt).getTime() < 3 * 86_400_000)
    || null;
}

/** The bracket: rounds of tables. `admin` drops everything about "me". */
export async function eventView(userId, eventId, { admin = false } = {}) {
  const r = await q(`${eventRowsSql} WHERE e.id=$1 AND ($3::boolean OR ${visibleSql("$2")})`, [eventId, userId, admin]);
  const row = r.rows[0];
  if (!row) throw new AppError("CHATHAB_EVENT_NOT_FOUND", { status: 404 });
  const [playerRows, tableRows] = await Promise.all([
    q(
      `SELECT p.user_id,p.slot,p.out,p.checked_in_at,u.full_name,u.image_url,d.look->>'person' AS person
         FROM chathab_event_player p JOIN app_user u ON u.id=p.user_id
         LEFT JOIN chathab_profile d ON d.user_id=p.user_id
        WHERE p.event_id=$1 ORDER BY p.slot NULLS LAST,p.registered_at LIMIT 300`,
      [eventId]
    ),
    q(
      `SELECT t.*,r.status AS room_status,r.state->'drunk' AS drunk,r.state->'out' AS seats_out,r.state->'left' AS seats_left,
              COALESCE((r.state->>'finalRound')::boolean,FALSE) AS last_round
         FROM chathab_event_table t LEFT JOIN chathab_room r ON r.id=t.room_id
        WHERE t.event_id=$1 ORDER BY t.round,t.idx`,
      [eventId]
    ),
  ]);
  const mineRow = admin ? null : playerRows.rows.find((p) => Number(p.user_id) === Number(userId));
  const event = summary(row, mineRow);
  const placed = playerRows.rows.filter((p) => p.slot != null);
  const shown = row.status === "open" || row.status === "checkin" ? playerRows.rows.slice(0, 300) : placed;
  const players = shown.map((p) => ({
    userId: Number(p.user_id),
    slot: p.slot,
    name: p.full_name || "",
    imageUrl: p.image_url || null,
    person: p.person || "shab",
    out: p.out,
    checkedIn: Boolean(p.checked_in_at),
    ...(admin ? {} : { me: Number(p.user_id) === Number(userId) }),
  }));
  const nameOf = new Map(placed.map((p) => [p.slot, p.full_name || ""]));
  const isLive = (t) => t.winner_slot == null && t.room_status === "active";
  const roundsNo = tableRows.rows.length ? Math.max(...tableRows.rows.map((t) => t.round)) : 0;
  const inRound = (n) => tableRows.rows.filter((t) => t.round === n);
  const current = inRound(roundsNo);
  const mySlot = mineRow?.slot ?? null;
  const mine = mySlot == null ? null : current.find((t) => t.slots.includes(mySlot) && t.winner_slot == null);
  const stillIn = mineRow && mySlot != null && !mineRow.out && row.status === "active";
  const finalTable = current.length === 1 ? current[0] : null;
  if (admin) delete event.me;
  return {
    event,
    myRoomId: mine && isLive(mine) ? Number(mine.room_id) : null,
    myNext: !stillIn ? null
      : mine && !mine.started_at
        ? {
            startsInMs: until(mine.starts_at), waiting: false, round: roundLabel(mine.round, current.length),
            opponents: mine.slots.filter((s) => s !== mySlot).map((s) => nameOf.get(s) || ""),
          }
        : !mine ? { startsInMs: null, waiting: true, round: null, opponents: [] } : null,
    finalRoomId: finalTable && isLive(finalTable) ? Number(finalTable.room_id) : null,
    currentRound: row.status === "active" && current.length ? roundLabel(roundsNo, current.length) : null,
    players,
    rounds: Array.from({ length: roundsNo }, (_, i) => {
      const tables = inRound(i + 1);
      return {
        round: i + 1,
        label: roundLabel(i + 1, tables.length),
        tables: tables.map((t) => ({
          idx: t.idx,
          roomId: t.room_id == null ? null : Number(t.room_id),
          live: isLive(t),
          players: t.slots.map((slot, seat) => ({
            slot, name: nameOf.get(slot) || "", drunk: t.drunk ? t.drunk[seat] ?? null : null,
            out: t.seats_out ? t.seats_out[seat] === true : null, left: t.seats_left?.[seat] === true,
            winner: t.winner_slot === slot,
          })),
          winnerSlot: t.winner_slot,
          bye: t.bye,
          startsInMs: t.started_at ? null : until(t.starts_at),
          lastRound: isLive(t) && t.last_round,
        })),
      };
    }),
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
    pick("matchMinutes", "match_minutes", (n) => Number.isInteger(n) && n >= 5 && n <= 60, 15),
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
  return ok ? out : null;
}

function adminRow(row) {
  const s = summary(row, null);
  delete s.me;
  return { ...s, createdAt: row.created_at, announcedAt: row.announced_at };
}

/** Newest first; `limit` up to 50. */
export async function adminList({ limit = 50, hostId = null } = {}) {
  const r = hostId
    ? await q(`${eventRowsSql} WHERE e.host_user_id=$2 ORDER BY e.starts_at DESC LIMIT $1`, [limit, hostId])
    : await q(`${eventRowsSql} ORDER BY e.starts_at DESC LIMIT $1`, [limit]);
  return { events: r.rows.map(adminRow) };
}

/** The event row for permission checks (host ownership). */
export async function eventRow(eventId) {
  const r = await q(`SELECT * FROM chathab_event WHERE id=$1`, [eventId]);
  if (!r.rows[0]) throw new AppError("CHATHAB_EVENT_NOT_FOUND", { status: 404 });
  return r.rows[0];
}

/** Counts for the monitor's game card. */
export async function eventCounts() {
  const r = await q(
    `SELECT COUNT(*) FILTER (WHERE status IN ('checkin','active'))::int AS active,
            COUNT(*) FILTER (WHERE status='open')::int AS upcoming FROM chathab_event`);
  return r.rows[0];
}

async function adminOne(eventId) {
  const r = await q(`${eventRowsSql} WHERE e.id=$1`, [eventId]);
  if (!r.rows[0]) throw new AppError("CHATHAB_EVENT_NOT_FOUND", { status: 404 });
  return { event: adminRow(r.rows[0]) };
}

/** [hostId]: a tournament host's own event (game_tournament_host). */
export async function adminCreate(adminId, body, { hostId = null } = {}) {
  const input = eventInput(body);
  if (!input) throw new AppError("VALIDATION_ERROR", { status: 400 });
  if (hostId) input.host_user_id = hostId;
  const cols = Object.keys(input);
  const r = await q(
    `INSERT INTO chathab_event(${cols.join(",")},created_by) VALUES(${cols.map((_, i) => `$${i + 1}`).join(",")},$${cols.length + 1})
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
    if (event.status !== "open") throw new AppError("CHATHAB_EVENT_STARTED", { status: 409 });
    const cols = Object.keys(input);
    await client.query(
      `UPDATE chathab_event SET ${cols.map((c, i) => `${c}=$${i + 2}`).join(",")} WHERE id=$1`,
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
    if (!["open", "checkin", "active"].includes(event.status)) throw new AppError("CHATHAB_EVENT_CLOSED", { status: 409 });
    await client.query(`UPDATE chathab_event SET status='cancelled',completed_at=NOW() WHERE id=$1`, [eventId]);
    await client.query(`UPDATE chathab_event_player SET out=TRUE WHERE event_id=$1`, [eventId]);
    // Detached: tables already running finish as ordinary games.
    await client.query(`UPDATE chathab_room SET event_id=NULL WHERE event_id=$1 AND status IN ('lobby','active')`, [eventId]);
    const all = await client.query(`SELECT user_id FROM chathab_event_player WHERE event_id=$1`, [eventId]);
    notes.push(() => notifyMany(all.rows.map((x) => Number(x.user_id)), {
      title: `${event.title}: أُلغيت`, body: "أُلغيت البطولة. نعتذر منكم وننتظركم بالبطولة الجاية.",
      titleEn: `${event.title}: cancelled`, bodyEn: "The tournament was cancelled.",
    }, eventId));
  });
  for (const note of notes) note();
  return adminOne(eventId);
}

/** Tells every active customer about the event. At most once every few hours. */
export async function adminAnnounce(eventId) {
  const r = await q(
    `UPDATE chathab_event SET announced_at=NOW() WHERE id=$1 AND status='open'
        AND pg_try_advisory_xact_lock(719258)
        AND NOT EXISTS (SELECT 1 FROM chathab_event o WHERE o.announced_at>NOW()-$2*INTERVAL '1 millisecond')
      RETURNING *`,
    [eventId, ANNOUNCE_EVERY_MS]
  );
  const event = r.rows[0];
  if (!event) throw new AppError("CHATHAB_EVENT_ANNOUNCE_LIMIT", { status: 429 });
  const people = await q(
    `SELECT id FROM app_user WHERE role='user' AND COALESCE(is_account_disabled,FALSE)=FALSE
        AND COALESCE(account_deleted,FALSE)=FALSE
        AND id NOT IN (SELECT user_id FROM chathab_event_player WHERE event_id=$1) ORDER BY id`,
    [eventId]
  );
  const when = new Date(event.starts_at).toLocaleString("ar-IQ", {
    timeZone: "Asia/Baghdad", weekday: "long", hour: "numeric", minute: "2-digit",
  });
  void sendPaged(people.rows.map((x) => Number(x.id)), {
    title: `🏆 ${event.title}`,
    body: `بطولة چاي وچذب عائلية مفتوحة للكل ${when}.${event.prize ? ` الجائزة: ${event.prize}.` : ""} سجّل هسة.`,
    titleEn: `🏆 ${event.title}`,
    bodyEn: "A family bluffing-cards tournament open to everyone. Register now.",
  }, eventId).catch(notifyFailed);
  return { ...(await adminOne(eventId)), notified: people.rows.length };
}

/** A broadcast in pages, so thousands of pushes do not leave at once. */
async function sendPaged(userIds, text, eventId) {
  for (let i = 0; i < userIds.length; i += ANNOUNCE_PAGE) {
    const page = userIds.slice(i, i + ANNOUNCE_PAGE);
    await createManyNotifications(page.map((userId) => noteRow(userId, text, eventId))).catch(notifyFailed);
    if (i + ANNOUNCE_PAGE < userIds.length) await new Promise((r) => setTimeout(r, ANNOUNCE_PAUSE_MS));
  }
}
