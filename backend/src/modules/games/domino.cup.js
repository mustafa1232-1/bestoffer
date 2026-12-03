/**
 * Eight-player knockout of duels to 51. Bots fill the empty slots.
 *
 * Lock order: player advisory -> lobby advisory -> cup -> players/matches ->
 * profile. A cup never locks an existing room: it only reads finished ones.
 */
import { q } from "../../config/db.js";
import { AppError } from "../../shared/utils/errors.js";
import { pickBots } from "./domino.bots.js";
import { dominoDay } from "./domino.catalog.js";
import { newGame } from "./domino.logic.js";
import {
  activeRoomId, announce, grantTx, loadSeats, lockPlayer, lookOf, profileRow, randomInt, startTx, takeSeat,
  transaction, wake,
} from "./domino.service.js";
import { assertNotInEvent } from "./domino.event.js";
import { assertNoBlockedMembers } from "./games.safety.js";

const SIZE = 8;
const TARGET = 51;
const WAIT_SECONDS = 60;
const NEXT_MATCH_SECONDS = 10;
const CHAMPION_XP = 200;
const ROUNDS = ["qf", "sf", "f"];
const LAST = ROUNDS.length;
// People meet as late as possible.
const SEEDS = [0, 4, 2, 6, 1, 5, 3, 7];

const inSeconds = (s) => new Date(Date.now() + s * 1000);

/** The cup this player is still in, if any. */
export async function openCup(client, userId) {
  const r = await client.query(
    `SELECT c.id,c.status FROM domino_cup_player p JOIN domino_cup c ON c.id=p.cup_id
      WHERE p.user_id=$1 AND NOT p.done AND c.status IN ('lobby','active') LIMIT 1`,
    [userId]
  );
  return r.rows[0] ? { id: Number(r.rows[0].id), status: r.rows[0].status } : null;
}

export async function assertNotInCup(client, userId) {
  const cup = await openCup(client, userId);
  if (cup) throw new AppError("DOMINO_IN_CUP", { status: 409, details: { cupId: cup.id } });
}

/** Someone left their cup game: the bot in their chair carries the slot on. */
export async function replaceCupPlayer(client, cupId, userId, bot) {
  await client.query(
    `UPDATE domino_cup_player SET user_id=NULL,bot_name=$3,look=$4::jsonb WHERE cup_id=$1 AND user_id=$2`,
    [cupId, userId, bot.name, JSON.stringify(bot.look)]
  );
}

const loadPlayers = async (client, cupId) =>
  (await client.query(`SELECT * FROM domino_cup_player WHERE cup_id=$1 ORDER BY slot`, [cupId])).rows;

// ---- lobby

export async function joinCup(userId) {
  const id = await transaction(async (client) => {
    await lockPlayer(client, userId);
    const mine = await openCup(client, userId);
    if (mine) return mine.id;
    await assertNotInEvent(client, userId);
    const roomId = await activeRoomId(client, userId);
    if (roomId) throw new AppError("DOMINO_ALREADY_PLAYING", { status: 409, details: { roomId } });
    // One at a time through the door: no two lobbies, no ninth player.
    await client.query(`SELECT pg_advisory_xact_lock(719254)`);
    const open = await client.query(
      `SELECT * FROM domino_cup WHERE status='lobby' AND due_at>clock_timestamp() ORDER BY id FOR UPDATE`);
    let cup = null;
    let players = [];
    for (const row of open.rows) {
      players = await loadPlayers(client, row.id);
      if (players.length >= SIZE) continue;
      try {
        await assertNoBlockedMembers(client, userId, players.map((p) => p.user_id), "DOMINO_ROOM_BLOCKED");
      } catch (error) {
        if (error?.message === "DOMINO_ROOM_BLOCKED") continue;
        throw error;
      }
      cup = row;
      break;
    }
    if (!cup) {
      players = [];
      cup = (await client.query(`INSERT INTO domino_cup(due_at) VALUES($1) RETURNING *`, [inSeconds(WAIT_SECONDS)])).rows[0];
    }
    const slot = SEEDS.find((s) => !players.some((p) => p.slot === s));
    const look = lookOf(await profileRow(client, userId));
    await client.query(
      `INSERT INTO domino_cup_player(cup_id,slot,user_id,look) VALUES($1,$2,$3,$4::jsonb)`,
      [cup.id, slot, userId, JSON.stringify(look)]
    );
    if (players.length + 1 === SIZE) await startCup(client, cup);
    return Number(cup.id);
  });
  wake();
  return cupView(userId, id);
}

export async function leaveCup(userId, cupId) {
  await transaction(async (client) => {
    await lockPlayer(client, userId);
    const r = await client.query(`SELECT * FROM domino_cup WHERE id=$1 FOR UPDATE`, [cupId]);
    if (!r.rows[0]) throw new AppError("DOMINO_CUP_NOT_FOUND", { status: 404 });
    const players = await loadPlayers(client, cupId);
    if (!players.some((p) => Number(p.user_id) === Number(userId))) return;
    if (r.rows[0].status !== "lobby") throw new AppError("DOMINO_CUP_STARTED", { status: 409 });
    await client.query(`DELETE FROM domino_cup_player WHERE cup_id=$1 AND user_id=$2`, [cupId, userId]);
    if (players.length === 1) await closeCup(client, cupId, "cancelled");
  });
  return { ok: true };
}

const closeCup = async (client, cupId, status, winnerSlot = null) => {
  await client.query(
    `UPDATE domino_cup SET status=$2,winner_slot=$3,due_at=NULL,completed_at=NOW() WHERE id=$1`,
    [cupId, status, winnerSlot]
  );
  await client.query(`UPDATE domino_cup_player SET done=TRUE WHERE cup_id=$1 AND NOT done`, [cupId]);
};

// ---- rounds

async function startCup(client, cup) {
  const players = await loadPlayers(client, cup.id);
  if (!players.some((p) => p.user_id)) return closeCup(client, cup.id, "cancelled");
  const bots = pickBots(SIZE, randomInt);
  for (let slot = 0; slot < SIZE; slot += 1) {
    if (players.some((p) => p.slot === slot)) continue;
    const bot = bots.pop();
    await client.query(
      `INSERT INTO domino_cup_player(cup_id,slot,bot_name,look,done) VALUES($1,$2,$3,$4::jsonb,TRUE)`,
      [cup.id, slot, bot.name, JSON.stringify(bot.look)]
    );
  }
  for (let round = 1; round <= LAST; round += 1) {
    for (let idx = 0; idx < SIZE >> round; idx += 1) {
      await client.query(
        `INSERT INTO domino_cup_match(cup_id,round,idx,slot_a,slot_b,starts_at) VALUES($1,$2,$3,$4,$5,$6)`,
        [cup.id, round, idx, ...(round === 1 ? [idx * 2, idx * 2 + 1, new Date()] : [null, null, null])]
      );
    }
  }
  await client.query(`UPDATE domino_cup SET status='active',started_at=NOW(),due_at=NULL WHERE id=$1`, [cup.id]);
  return undefined;
}

async function startMatch(client, cup, match, players) {
  const pair = [match.slot_a, match.slot_b].map((slot) => players.find((p) => p.slot === slot));
  const host = pair.find((p) => p.user_id);
  if (!host) {
    const winner = randomInt(2);
    const scores = [0, 1].map((i) => (i === winner ? TARGET + randomInt(20) : randomInt(TARGET)));
    await resolve(client, cup, match, players, { winner, scores });
    return null;
  }
  const state = newGame({ mode: "duel", target: TARGET });
  const room = (await client.query(
    `INSERT INTO domino_room(host_user_id,mode,visibility,target,bot_level,state,cup_id,cup_round)
     VALUES($1,'duel','cup',$2,$3,$4::jsonb,$5,$6) RETURNING *`,
    [host.user_id, TARGET, match.round === LAST ? 3 : 2, JSON.stringify(state), cup.id, match.round]
  )).rows[0];
  for (const [seat, p] of pair.entries()) {
    if (p.user_id) await takeSeat(client, room.id, seat, p.user_id);
    else {
      await client.query(
        `INSERT INTO domino_seat(room_id,seat,user_id,bot_name,look) VALUES($1,$2,NULL,$3,$4::jsonb)`,
        [room.id, seat, p.bot_name, JSON.stringify(p.look)]
      );
    }
  }
  const started = await startTx(client, room, await loadSeats(client, room.id));
  await client.query(
    `UPDATE domino_cup_match SET room_id=$4,started_at=NOW() WHERE cup_id=$1 AND round=$2 AND idx=$3`,
    [cup.id, match.round, match.idx, room.id]
  );
  return started;
}

/** [winner] is 0 or 1. An absent human who still wins is carried on by a bot. */
async function resolve(client, cup, match, players, { winner, scores, absent = false }) {
  const [won, lost] = winner === 0 ? [match.slot_a, match.slot_b] : [match.slot_b, match.slot_a];
  await client.query(
    `UPDATE domino_cup_match SET winner_slot=$4,score_a=$5,score_b=$6,started_at=COALESCE(started_at,NOW())
      WHERE cup_id=$1 AND round=$2 AND idx=$3`,
    [cup.id, match.round, match.idx, won, scores[0], scores[1]]
  );
  match.winner_slot = won;
  await client.query(`UPDATE domino_cup_player SET out=TRUE,done=TRUE WHERE cup_id=$1 AND slot=$2`, [cup.id, lost]);
  const champion = players.find((p) => p.slot === won);
  if (absent && champion.user_id) {
    const [bot] = pickBots(1, randomInt, players.map((p) => p.bot_name));
    await replaceCupPlayer(client, cup.id, champion.user_id, bot);
    Object.assign(champion, { user_id: null, bot_name: bot.name, look: bot.look });
  }
  if (match.round === LAST) {
    await closeCup(client, cup.id, "completed", won);
    cup.status = "completed";
    if (champion.user_id) {
      // The first cup of the day pays in full; bots can fill the rest of them.
      const today = dominoDay();
      await grantTx(client, champion.user_id, CHAMPION_XP,
        (stats) => ({ ...stats, cups: (stats.cups || 0) + 1, cupDay: today }),
        { capped: (stats) => stats.cupDay === today });
    }
    return;
  }
  await client.query(
    `UPDATE domino_cup_match SET ${match.idx % 2 ? "slot_b" : "slot_a"}=$4 WHERE cup_id=$1 AND round=$2 AND idx=$3`,
    [cup.id, match.round + 1, match.idx >> 1, won]
  );
  await client.query(
    `UPDATE domino_cup_match SET starts_at=$4 WHERE cup_id=$1 AND round=$2 AND idx=$3
        AND slot_a IS NOT NULL AND slot_b IS NOT NULL AND starts_at IS NULL`,
    [cup.id, match.round + 1, match.idx >> 1, inSeconds(NEXT_MATCH_SECONDS)]
  );
}

/** How a room that ended decides its match. */
function verdict(room, seats, players, match) {
  const scores = room?.state?.scores || [0, 0];
  if (room?.status === "completed") {
    const seat = seats.find((s) => s.seat === room.winner_side);
    return { winner: room.winner_side, scores, absent: Boolean(seat?.user_id) && seat.missed_turns >= 2 };
  }
  // Cancelled (or gone): whoever is still there. 2 = a person, 1 = a bot, 0 = absent.
  const standing = [match.slot_a, match.slot_b].map((slot, i) => {
    if (room?.state?.lastLeaver === i) return 0;
    const player = players.find((p) => p.slot === slot);
    if (!player.user_id) return 1;
    const seat = seats.find((s) => Number(s.user_id) === Number(player.user_id));
    if (!room) return 2;
    return seat && Date.now() - new Date(seat.last_seen_at).getTime() < 60_000 ? 2 : 0;
  });
  const winner = standing[0] === standing[1] ? randomInt(2) : standing[0] > standing[1] ? 0 : 1;
  return { winner, scores, absent: standing[winner] === 0 };
}

async function advanceCup(cupId) {
  const out = await transaction(async (client) => {
    const r = await client.query(
      `SELECT * FROM domino_cup WHERE id=$1 AND status IN ('lobby','active') FOR UPDATE SKIP LOCKED`, [cupId]);
    const cup = r.rows[0];
    if (!cup) return null;
    if (cup.status === "lobby") {
      if (new Date(cup.due_at) > new Date()) return null;
      await startCup(client, cup);
    }
    const started = [];
    const matches = (await client.query(
      `SELECT * FROM domino_cup_match WHERE cup_id=$1 AND winner_slot IS NULL AND slot_a IS NOT NULL
          AND slot_b IS NOT NULL ORDER BY round,idx`,
      [cupId]
    )).rows;
    const players = await loadPlayers(client, cupId);
    let changed = cup.status === "lobby";
    for (const match of matches) {
      if (match.started_at) {
        const room = match.room_id == null
          ? null
          : (await client.query(`SELECT * FROM domino_room WHERE id=$1`, [match.room_id])).rows[0] || null;
        if (room && !["completed", "cancelled"].includes(room.status)) continue;
        const seats = room ? await loadSeats(client, room.id) : [];
        await resolve(client, cup, match, players, verdict(room, seats, players, match));
      } else if (match.starts_at && new Date(match.starts_at) <= new Date()) {
        const game = await startMatch(client, cup, match, players);
        if (game) started.push(game);
      } else continue;
      changed = true;
      if (cup.status === "completed") break;
    }
    return { changed, started };
  });
  for (const { room, seats } of out?.started || []) announce(room, seats);
  return Boolean(out?.changed);
}

const retryAt = new Map();
export async function runCupsDue() {
  const due = await q(
    `SELECT c.id FROM domino_cup c WHERE c.status='lobby' AND c.due_at<=clock_timestamp()
     UNION
     SELECT m.cup_id FROM domino_cup c JOIN domino_cup_match m ON m.cup_id=c.id
       LEFT JOIN domino_room r ON r.id=m.room_id
      WHERE c.status='active' AND m.winner_slot IS NULL AND m.slot_a IS NOT NULL AND m.slot_b IS NOT NULL
        AND ((m.started_at IS NULL AND m.starts_at<=clock_timestamp())
          OR (m.started_at IS NOT NULL AND (r.id IS NULL OR r.status IN ('completed','cancelled'))))
     LIMIT 64`
  );
  let changed = 0;
  let failed = 0;
  let waiting = 0;
  for (const { id } of due.rows) {
    // Never spin on a broken cup.
    if ((retryAt.get(id) || 0) > Date.now()) {
      waiting += 1;
      continue;
    }
    try {
      if (await advanceCup(id)) changed += 1;
      retryAt.delete(id);
    } catch (error) {
      failed += 1;
      retryAt.set(id, Date.now() + 5000);
      console.warn(JSON.stringify({ event: "domino_cup_failed", cupId: Number(id), code: error?.code || error?.message }));
    }
  }
  return { changed, failed, waiting };
}

export async function nextCupDueMs() {
  const r = await q(
    `SELECT CASE WHEN MIN(at) IS NOT NULL THEN GREATEST(0,EXTRACT(EPOCH FROM MIN(at)-clock_timestamp())*1000)::int END AS ms FROM (
       SELECT due_at AS at FROM domino_cup WHERE status='lobby'
       UNION ALL
       SELECT m.starts_at FROM domino_cup c JOIN domino_cup_match m ON m.cup_id=c.id
        WHERE c.status='active' AND m.winner_slot IS NULL AND m.started_at IS NULL) t`
  );
  return r.rows[0]?.ms == null ? null : Number(r.rows[0].ms);
}

// ---- view

export async function cupView(userId, cupId) {
  const [cups, playerRows, matchRows] = await Promise.all([
    q(`SELECT * FROM domino_cup WHERE id=$1`, [cupId]),
    q(
      `SELECT p.slot,p.user_id,p.bot_name,p.look,p.out,u.full_name,u.image_url,d.person
         FROM domino_cup_player p LEFT JOIN app_user u ON u.id=p.user_id
         LEFT JOIN domino_profile d ON d.user_id=p.user_id WHERE p.cup_id=$1 ORDER BY p.slot`,
      [cupId]
    ),
    q(
      `SELECT m.*,r.status AS room_status,r.state->'scores' AS scores FROM domino_cup_match m
         LEFT JOIN domino_room r ON r.id=m.room_id WHERE m.cup_id=$1 ORDER BY m.round,m.idx`,
      [cupId]
    ),
  ]);
  const cup = cups.rows[0];
  if (!cup) throw new AppError("DOMINO_CUP_NOT_FOUND", { status: 404 });
  const players = playerRows.rows.map((p) => ({
    slot: p.slot,
    name: p.user_id ? p.full_name : p.bot_name || "لاعب آلي",
    imageUrl: p.image_url || null,
    isBot: p.user_id == null,
    me: p.user_id != null && Number(p.user_id) === Number(userId),
    person: (p.user_id ? p.person : p.look?.person) || "shab",
    out: p.out,
  }));
  const me = players.find((p) => p.me);
  const side = (slot) => (slot == null ? null : { slot, name: players.find((p) => p.slot === slot)?.name || "" });
  const open = matchRows.rows.filter((m) => m.winner_slot == null);
  const mine = me && open.find((m) => m.slot_a === me.slot || m.slot_b === me.slot);
  const until = (at) => (at ? Math.max(0, new Date(at).getTime() - Date.now()) : null);
  const isLive = (m) => m.winner_slot == null && m.room_status === "active";
  return {
    cup: {
      id: Number(cup.id),
      status: cup.status,
      startsInMs: cup.status === "lobby" ? until(cup.due_at) : mine && !mine.started_at ? until(mine.starts_at) : null,
      round: cup.status === "lobby" || !matchRows.rows.length
        ? null
        : ROUNDS[(open.length ? Math.min(...open.map((m) => m.round)) : LAST) - 1],
      winnerName: cup.winner_slot == null ? null : side(cup.winner_slot).name,
      champion: Boolean(me) && cup.winner_slot === me.slot,
    },
    myRoomId: mine && isLive(mine) ? Number(mine.room_id) : null,
    players,
    matches: matchRows.rows.map((m) => ({
      idx: m.idx,
      round: ROUNDS[m.round - 1],
      a: side(m.slot_a),
      b: side(m.slot_b),
      scoreA: isLive(m) ? m.scores?.[0] ?? 0 : m.score_a,
      scoreB: isLive(m) ? m.scores?.[1] ?? 0 : m.score_b,
      winnerSlot: m.winner_slot,
      roomId: m.room_id == null ? null : Number(m.room_id),
      live: isLive(m),
    })),
  };
}
