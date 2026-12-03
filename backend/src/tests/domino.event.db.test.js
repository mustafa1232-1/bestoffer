import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import fs from "node:fs/promises";
import test from "node:test";
import express from "express";

import { pool, q } from "../config/db.js";
import * as cup from "../modules/games/domino.cup.js";
import * as ev from "../modules/games/domino.event.js";
import * as rules from "../modules/games/domino.logic.js";
import * as social from "../modules/games/domino.social.js";
import { dominoAdminRouter, dominoRouter } from "../modules/games/domino.routes.js";
import * as domino from "../modules/games/domino.service.js";
import { dominoPass } from "../modules/games/domino.worker.js";

const created = [];
async function user(name = "Event QA") {
  const key = randomUUID().replaceAll("-", "").slice(0, 18);
  const r = await q(
    `INSERT INTO app_user(full_name,phone,pin_hash,block,building_number,apartment,username,role)
     VALUES($2,$1,'x','A','1','1',$1,'user') RETURNING id`,
    [key, `${name} ${created.length + 1}`]
  );
  created.push(Number(r.rows[0].id));
  return created.at(-1);
}
const users = (n) => Promise.all(Array.from({ length: n }, () => user()));
const code = (c) => (e) => e.message === c;
const cmd = () => randomUUID();
/** Notifications go out after the change commits, without waiting: count until they land. */
async function noticeCount(sql, params, want) {
  let n = -1;
  for (let i = 0; i < 100 && n !== want; i += 1) {
    if (i) await new Promise((r) => setTimeout(r, 50));
    n = (await q(sql, params)).rows[0].n;
  }
  return n;
}
const NOTICES = `SELECT COUNT(*)::int n FROM app_notification WHERE type='domino_event' AND user_id=ANY($1::bigint[])`;

test.after(async () => {
  await q(`DELETE FROM domino_event`);
  await q(`DELETE FROM app_user WHERE id=ANY($1::bigint[])`, [created]);
  await pool.end();
});

const soon = () => new Date(Date.now() + 2 * 3600_000).toISOString();
async function event(input = {}) {
  const admin = await user("Admin");
  const { event: e } = await ev.adminCreate(admin, { title: "بطولة البسماية", prize: "وجبة", startsAt: soon(), ...input });
  return e.id;
}
const eventRow = async (id) => (await q(`SELECT * FROM domino_event WHERE id=$1`, [id])).rows[0];
const room = async (id) => (await q(`SELECT * FROM domino_room WHERE id=$1`, [id])).rows[0];
/** Moves the clock: check-in opens now, or the event starts now. */
const openCheckIn = (id) => q(`UPDATE domino_event SET starts_at=NOW()+INTERVAL '1 minute' WHERE id=$1`, [id]);
const startNow = (id) => q(`UPDATE domino_event SET starts_at=NOW()-INTERVAL '1 second' WHERE id=$1`, [id]);
const rush = (id) => q(`UPDATE domino_event_match SET starts_at=NOW() WHERE event_id=$1 AND starts_at>NOW()`, [id]);
// A new match may still be in its talk minute: end it, then list the tables in play.
const liveRooms = async (id) => (await talkOver(id), await q(
  `SELECT m.room_id FROM domino_event_match m JOIN domino_room r ON r.id=m.room_id
    WHERE m.event_id=$1 AND m.winner_slot IS NULL AND r.status='active' ORDER BY 1`, [id]
)).rows.map((r) => Number(r.room_id));

/** Ends the talk minute of an event's new tables (nobody here is "always ready"). */
async function talkOver(id) {
  await q(`UPDATE domino_room SET due_at=NOW() WHERE event_id=$1 AND status='lobby'`, [id]);
  await domino.runDominoDue();
}

async function step(id) {
  const r = await room(id);
  if (["completed", "cancelled"].includes(r.status)) return r;
  const seats = (await q(`SELECT seat,user_id FROM domino_seat WHERE room_id=$1`, [id])).rows;
  const seat = r.state.phase === "playing" && seats.find((s) => s.seat === r.state.turn);
  if (seat?.user_id) {
    const m = rules.chooseMove(r.state, seat.seat, { level: 2 });
    const uid = Number(seat.user_id);
    if (m.kind === "play") await domino.playTile(uid, id, { tile: m.tile, end: m.end, commandId: cmd() });
    else if (m.kind === "draw") await domino.drawTile(uid, id, { commandId: cmd() });
    else await domino.passTurn(uid, id, { commandId: cmd() });
  } else {
    await q(`UPDATE domino_room SET due_at=NOW() WHERE id=$1 AND due_at IS NOT NULL`, [id]);
    await domino.runDominoDue();
  }
  return null;
}
async function finish(id) {
  for (let i = 0; i < 3000; i += 1) if (await step(id)) return room(id);
  throw new Error("game did not finish");
}
const nearEnd = (roomId) => q(
  `UPDATE domino_room SET state=jsonb_set(state,'{scores}',to_jsonb(ARRAY[target-1,target-1])) WHERE id=$1`, [roomId]);
async function playEvent(id) {
  for (let i = 0; i < 80; i += 1) {
    await rush(id);
    await ev.runEventsDue();
    await talkOver(id);
    const e = await eventRow(id);
    if (["completed", "cancelled"].includes(e.status)) return e;
    for (const r of await liveRooms(id)) {
      await nearEnd(r);
      await finish(r);
    }
  }
  throw new Error("event did not finish");
}
async function ready(people, input) {
  const id = await event(input);
  for (const p of people) await ev.register(p, id);
  await openCheckIn(id);
  await ev.runEventsDue();
  for (const p of people) await ev.checkIn(p, id);
  await startNow(id);
  await ev.runEventsDue();
  await talkOver(id);
  return id;
}

test("seeding puts the top seeds apart and byes against players; rounds are named from the end", () => {
  assert.deepEqual(ev.seedOrder(8), [1, 8, 4, 5, 2, 7, 3, 6]);
  assert.equal(ev.seedOrder(128).length, 128);
  assert.deepEqual([...ev.seedOrder(64)].sort((a, b) => a - b), Array.from({ length: 64 }, (_, i) => i + 1));
  // With 33..64 players in 64 places, no first-round match is two byes.
  const order = ev.seedOrder(64);
  for (let i = 0; i < 64; i += 2) assert.ok(Math.min(order[i], order[i + 1]) <= 32);
  assert.deepEqual([1, 2, 3, 4, 5, 6].map((r) => ev.roundLabel(r, 6)),
    ["دور الـ64", "دور الـ32", "دور الـ16", "ربع النهائي", "نصف النهائي", "النهائي"]);
});

test("time up: the next round that leaves someone ahead ends the game for the side ahead", () => {
  for (let run = 0; run < 40; run += 1) {
    const state = rules.newGame({ mode: "duel", target: 101 });
    rules.dealRound(state, (n) => Math.floor(Math.random() * n));
    state.scores = [30, 12];
    state.finalRound = true;
    while (state.phase === "playing") {
      const m = rules.chooseMove(state, state.turn, { level: 2 });
      if (m.kind === "play") rules.play(state, state.turn, m.tile, m.end);
      else if (m.kind === "draw") rules.draw(state, state.turn);
      else rules.pass(state, state.turn);
    }
    const [a, b] = state.scores;
    if (a === b || state.result.side == null && a === b) {
      assert.equal(state.phase, "round_over");
      continue;
    }
    assert.equal(state.phase, "game_over");
    assert.equal(state.winner, a > b ? 0 : 1);
    assert.equal(rules.viewFor(state, 0).lastRound, true);
  }
});

test("a full event: register, check in, a fair draw with byes, timed rounds to one champion", async () => {
  const people = await users(6);
  const id = await event({ maxPlayers: 8 });
  for (const p of people) await ev.register(p, id);
  await ev.register(people[0], id); // twice is once
  await ev.unregister(people[5], id);
  let view = await ev.eventView(people[0], id);
  assert.equal(view.event.registered, 5);
  assert.equal(view.event.me.registered, true);
  assert.equal(view.event.status, "open");
  assert.ok(view.event.checkinOpensInMs > 0);
  await assert.rejects(ev.checkIn(people[0], id), code("DOMINO_EVENT_NOT_CHECKIN"));
  // Registered but not yet checked in: free to play.
  const casual = await domino.createRoom(people[0], { mode: "duel", visibility: "solo", target: 51, botLevel: 1 });
  await domino.leaveRoom(people[0], casual.room.id);

  await openCheckIn(id);
  await ev.runEventsDue();
  assert.equal((await eventRow(id)).status, "checkin");
  assert.equal(await noticeCount(NOTICES, [people], 5), 5);
  for (const p of people.slice(0, 4)) await ev.checkIn(p, id);
  // Late registration during check-in checks in at once.
  await ev.register(people[5], id);
  await assert.rejects(domino.quickMatch(people[0], { mode: "duel", target: 51, botLevel: 1 }), code("DOMINO_IN_EVENT"));
  await assert.rejects(cup.joinCup(people[0]), code("DOMINO_IN_EVENT"));
  // people[4] never checked in.
  await startNow(id);
  await ev.runEventsDue();
  const e = await eventRow(id);
  assert.equal(e.status, "active");
  assert.equal(e.size, 8);
  const placed = (await q(`SELECT user_id,slot,out FROM domino_event_player WHERE event_id=$1 ORDER BY slot`, [id])).rows;
  assert.equal(placed.filter((p) => p.slot != null).length, 5);
  assert.equal(placed.find((p) => Number(p.user_id) === people[4]).out, true);
  await assert.rejects(ev.register(await user(), id), code("DOMINO_EVENT_CLOSED"));
  await assert.rejects(ev.unregister(people[0], id), code("DOMINO_EVENT_STARTED"));

  // Three byes go through at once; one real first-round match.
  await ev.runEventsDue();
  view = await ev.eventView(people[0], id);
  assert.equal(view.rounds.length, 3);
  assert.deepEqual(view.rounds.map((r) => r.label), ["ربع النهائي", "نصف النهائي", "النهائي"]);
  const first = view.rounds[0].matches;
  assert.equal(first.filter((m) => m.walkover).length, 3);
  assert.equal(first.filter((m) => m.live).length, 1);
  const live = first.find((m) => m.live);
  const snap = await domino.snapshot(placed.find((p) => p.slot === live.a.slot).user_id, live.roomId);
  assert.equal(snap.room.eventId, id);
  assert.equal(snap.room.visibility, "cup");
  const told = `SELECT COUNT(*)::int n FROM app_notification WHERE type='domino_event' AND title LIKE '%مباراتك بدأت%'`;
  assert.equal(await noticeCount(told, [], 2), 2);

  const before = await q(`SELECT user_id,xp FROM domino_profile WHERE user_id=ANY($1::bigint[])`, [people]);
  const done = await playEvent(id);
  assert.equal(done.status, "completed");
  assert.ok(done.winner_user_id);
  const champ = Number(done.winner_user_id);
  const profile = (await q(`SELECT xp,stats FROM domino_profile WHERE user_id=$1`, [champ])).rows[0];
  const xpBefore = Number(before.rows.find((r) => Number(r.user_id) === champ)?.xp || 0);
  assert.ok(profile.xp - xpBefore >= 1000);
  assert.equal(profile.stats.events, 1);
  view = await ev.eventView(champ, id);
  assert.equal(view.event.me.champion, true);
  assert.ok(view.event.champion.name.startsWith("Event QA"));
  assert.equal(view.rounds[2].matches[0].winnerSlot, view.event.me.slot);
  const final = await q(`SELECT room_id FROM domino_event_match WHERE event_id=$1 AND round=3`, [id]);
  assert.equal((await room(final.rows[0].room_id)).target, 101);
  // Out of the event: free again.
  await domino.createRoom(champ, { mode: "duel", visibility: "solo", target: 51, botLevel: 1 });
  const home = await domino.home(champ);
  assert.equal(home.event.id, id);
  assert.equal(home.event.status, "completed");
});

test("leaving a match concedes it; a no-show loses after three minutes", async () => {
  const [a, b] = await users(2);
  const id = await ready([a, b], { maxPlayers: 4 });
  await ev.runEventsDue();
  const [roomId] = await liveRooms(id);
  assert.ok(roomId);
  await domino.leaveRoom(a, roomId);
  assert.equal((await room(roomId)).status, "cancelled");
  const done = await playEvent(id);
  assert.equal(Number(done.winner_user_id), b);
  const m = (await q(`SELECT walkover FROM domino_event_match WHERE event_id=$1`, [id])).rows[0];
  assert.equal(m.walkover, true);

  const [c, d] = await users(2);
  const id2 = await ready([c, d], { maxPlayers: 4 });
  await ev.runEventsDue();
  const [r2] = await liveRooms(id2);
  const seats = (await q(`SELECT seat,user_id FROM domino_seat WHERE room_id=$1 ORDER BY seat`, [r2])).rows;
  const ghost = seats[0];
  await q(`UPDATE domino_seat SET missed_turns=2,last_seen_at=NOW()-INTERVAL '1 minute' WHERE room_id=$1 AND seat=$2`, [r2, ghost.seat]);
  await q(`UPDATE domino_room SET state=jsonb_set(state,'{played}','{"1":true}') WHERE id=$1`, [r2]);
  await ev.runEventsDue();
  assert.equal((await room(r2)).status, "active", "not before three minutes");
  await q(`UPDATE domino_event_match SET started_at=NOW()-INTERVAL '4 minutes' WHERE room_id=$1`, [r2]);
  await ev.runEventsDue();
  assert.equal((await room(r2)).status, "cancelled");
  const done2 = await playEvent(id2);
  assert.equal(Number(done2.winner_user_id), Number(seats[1].user_id));
});

test("time up marks the last round; far over time the score decides", async () => {
  const [a, b] = await users(2);
  const id = await ready([a, b], { maxPlayers: 4, matchMinutes: 5 });
  await ev.runEventsDue();
  const [roomId] = await liveRooms(id);
  await q(`UPDATE domino_room SET state=jsonb_set(state,'{played}','{"0":true,"1":true}') WHERE id=$1`, [roomId]);
  await q(`UPDATE domino_event_match SET deadline_at=NOW()-INTERVAL '1 second' WHERE room_id=$1`, [roomId]);
  await ev.runEventsDue();
  let r = await room(roomId);
  assert.equal(r.state.finalRound, true);
  assert.equal((await domino.snapshot(a, roomId)).game.lastRound, true);
  const view = await ev.eventView(a, id);
  assert.equal(view.rounds[0].matches[0].lastRound, true);
  await q(`UPDATE domino_room SET state=jsonb_set(state,'{scores}','[20,7]') WHERE id=$1`, [roomId]);
  await q(`UPDATE domino_event_match SET deadline_at=NOW()-INTERVAL '9 minutes' WHERE room_id=$1`, [roomId]);
  await ev.runEventsDue();
  r = await room(roomId);
  assert.equal(r.status, "completed");
  assert.equal(r.winner_side, 0);
  const seat0 = (await q(`SELECT user_id FROM domino_seat WHERE room_id=$1 AND seat=0`, [roomId])).rows[0];
  const done = await playEvent(id);
  assert.equal(Number(done.winner_user_id), Number(seat0.user_id));
});

test("too few at check-in cancels; places are first come; a full list refuses", async () => {
  const [a] = await users(1);
  const id = await ready([a], { maxPlayers: 4 });
  assert.equal((await eventRow(id)).status, "cancelled");

  const five = await users(5);
  const id2 = await ready(five, { maxPlayers: 4 });
  const late = (await q(`SELECT slot,out FROM domino_event_player WHERE event_id=$1 AND user_id=$2`, [id2, five[4]])).rows[0];
  assert.equal(late.slot, null);
  assert.equal(late.out, true);
  assert.equal((await eventRow(id2)).size, 4);

  const id3 = await event({ maxPlayers: 4 });
  const many = await users(9);
  for (const p of many.slice(0, 8)) await ev.register(p, id3);
  await assert.rejects(ev.register(many[8], id3), code("DOMINO_EVENT_FULL"));
  await q(`UPDATE domino_event SET require_verified=TRUE WHERE id=$1`, [id3]);
  await ev.unregister(many[0], id3);
  await assert.rejects(ev.register(many[8], id3), code("DOMINO_EVENT_PHONE_REQUIRED"));
  await q(`UPDATE app_user SET phone_verified_at=NOW() WHERE id=$1`, [many[8]]);
  await ev.register(many[8], id3);
});

test("admin: validated input, edits only before check-in, announce at most every six hours, cancel tells everyone", async () => {
  const admin = await user("Admin");
  await assert.rejects(ev.adminCreate(admin, { title: "x", startsAt: soon() }), code("VALIDATION_ERROR"));
  await assert.rejects(ev.adminCreate(admin, { title: "بطولة", startsAt: new Date().toISOString() }), code("VALIDATION_ERROR"));
  await assert.rejects(ev.adminCreate(admin, { title: "بطولة", startsAt: soon(), maxPlayers: 200 }), code("VALIDATION_ERROR"));
  const { event: made } = await ev.adminCreate(admin, { title: "بطولة الجمعة", startsAt: soon(), maxPlayers: 32, matchMinutes: 15 });
  assert.equal(made.maxPlayers, 32);
  assert.equal(made.rules.matchMinutes, 15);
  assert.equal(made.rules.target, 51);
  const { event: edited } = await ev.adminUpdate(made.id, { prize: "كارت 25 ألف", finalTarget: 51 });
  assert.equal(edited.prize, "كارت 25 ألف");
  assert.equal(edited.rules.finalTarget, 51);
  const fans = await users(3);
  const sent = await ev.adminAnnounce(made.id);
  assert.ok(sent.notified >= 3);
  assert.equal(await noticeCount(NOTICES, [fans], 3), 3);
  await assert.rejects(ev.adminAnnounce(made.id), code("DOMINO_EVENT_ANNOUNCE_LIMIT"));
  await ev.register(fans[0], made.id);
  await openCheckIn(made.id);
  await ev.runEventsDue();
  await assert.rejects(ev.adminUpdate(made.id, { prize: "x" }), code("DOMINO_EVENT_STARTED"));
  await ev.adminCancel(made.id);
  assert.equal((await eventRow(made.id)).status, "cancelled");
  await assert.rejects(ev.adminCancel(made.id), code("DOMINO_EVENT_CLOSED"));
  const { events } = await ev.adminList();
  assert.ok(events.some((x) => x.id === made.id && x.status === "cancelled"));
});

test("the worker runs a whole event by itself and goes quiet afterwards", async () => {
  const people = await users(4);
  const id = await ready(people, { maxPlayers: 4 });
  for (let i = 0; i < 40; i += 1) {
    await rush(id);
    await dominoPass();
    await talkOver(id);
    const e = await eventRow(id);
    if (e.status === "completed") break;
    for (const r of await liveRooms(id)) {
      await nearEnd(r);
      await finish(r);
    }
  }
  assert.equal((await eventRow(id)).status, "completed");
  await q(`UPDATE domino_room SET status='cancelled' WHERE status IN ('lobby','active')`);
  await q(`UPDATE domino_event SET status='cancelled' WHERE status IN ('open','checkin','active')`);
  await dominoPass();
  const pass = await dominoPass();
  assert.notEqual(pass.nextDueMs, 0);
});

test("migration 256 applies twice", async () => {
  const sql = await fs.readFile("sql/256_domino_events.sql", "utf8");
  for (const part of sql.split("-- @SPLIT")) {
    if (part.trim()) await q(`BEGIN; ${part} COMMIT;`);
  }
});

test("every tournament table can be watched, never a hand; the final is listed live", async () => {
  const [a, b, fan] = await users(3);
  const id = await ready([a, b], { maxPlayers: 4 });
  await ev.runEventsDue();
  const [roomId] = await liveRooms(id);
  const view = await social.watch(fan, roomId);
  assert.equal(view.watching, true);
  assert.equal(view.room.eventId, id);
  assert.deepEqual(view.game.hand, []);
  assert.equal(view.game.hands, null);
  const { tables } = await social.live(fan);
  assert.ok(tables.some((t) => t.roomId === roomId));
  assert.equal((await ev.eventView(fan, id)).finalRoomId, roomId);
});

test("check-in needs a free player: no other table or cup", async () => {
  const [a, b] = await users(2);
  const id = await event({ maxPlayers: 4 });
  await ev.register(a, id);
  await ev.register(b, id);
  const casual = await domino.createRoom(a, { mode: "duel", visibility: "private", target: 51, botLevel: 1 });
  await openCheckIn(id);
  await ev.runEventsDue();
  await assert.rejects(ev.checkIn(a, id), code("DOMINO_ALREADY_PLAYING"));
  await domino.leaveRoom(a, casual.room.id);
  await ev.checkIn(a, id);
  const late = await user();
  await cup.joinCup(late);
  await assert.rejects(ev.register(late, id), code("DOMINO_IN_CUP"));
  await q(`UPDATE domino_event SET status='cancelled' WHERE id=$1`, [id]);
  await q(`UPDATE domino_cup_player SET done=TRUE`);
  await q(`UPDATE domino_cup SET status='cancelled' WHERE status='lobby'`);
});

test("a player who played and then dropped keeps a won game; one who never played does not", async () => {
  for (const playedWinner of [true, false]) {
    const [a, b] = await users(2);
    const id = await ready([a, b], { maxPlayers: 4 });
    await ev.runEventsDue();
    const [roomId] = await liveRooms(id);
    const played = playedWinner ? '{"0":true,"1":true}' : '{"1":true}';
    await q(
      `UPDATE domino_room SET status='completed',winner_side=0,
          state=jsonb_set(jsonb_set(state,'{played}',$2::jsonb),'{scores}','[51,40]') WHERE id=$1`,
      [roomId, played]
    );
    await q(`UPDATE domino_seat SET missed_turns=3 WHERE room_id=$1 AND seat=0`, [roomId]);
    const seat0 = Number((await q(`SELECT user_id FROM domino_seat WHERE room_id=$1 AND seat=0`, [roomId])).rows[0].user_id);
    const done = await playEvent(id);
    if (playedWinner) assert.equal(Number(done.winner_user_id), seat0);
    else assert.notEqual(Number(done.winner_user_id), seat0);
  }
});

test("a tie long after time is up is still decided; cancelling frees the running tables", async () => {
  const [a, b] = await users(2);
  const id = await ready([a, b], { maxPlayers: 4 });
  await ev.runEventsDue();
  const [roomId] = await liveRooms(id);
  await q(`UPDATE domino_room SET state=jsonb_set(jsonb_set(state,'{played}','{"0":true,"1":true}'),'{scores}','[30,30]') WHERE id=$1`, [roomId]);
  await q(`UPDATE domino_event_match SET deadline_at=NOW()-INTERVAL '9 minutes' WHERE room_id=$1`, [roomId]);
  await ev.runEventsDue();
  assert.equal((await room(roomId)).status, "active", "a tie waits a little longer");
  await q(`UPDATE domino_event_match SET deadline_at=NOW()-INTERVAL '17 minutes' WHERE room_id=$1`, [roomId]);
  await ev.runEventsDue();
  assert.equal((await room(roomId)).status, "completed");
  assert.equal((await playEvent(id)).status, "completed");

  const [c, d] = await users(2);
  const id2 = await ready([c, d], { maxPlayers: 4 });
  await ev.runEventsDue();
  const [r2] = await liveRooms(id2);
  await ev.adminCancel(id2);
  assert.equal((await room(r2)).event_id, null);
  await domino.leaveRoom(c, r2);
  assert.equal((await room(r2)).status, "active", "now an ordinary game: a bot takes the seat");
});

test("HTTP: events for players and admins", async (t) => {
  await q(`UPDATE domino_event SET status='cancelled' WHERE status IN ('open','checkin','active')`);
  const [me] = await users(1);
  const app = express();
  app.use(express.json());
  app.use((req, _res, next) => { req.userId = me; next(); });
  app.use(dominoRouter);
  app.use("/admin", dominoAdminRouter);
  app.use((error, _req, res, _next) => res.status(error.status || 500).json({ message: error.message, details: error.details }));
  const server = app.listen(0, "127.0.0.1");
  await new Promise((resolve) => server.once("listening", resolve));
  t.after(() => server.close());
  const base = `http://127.0.0.1:${server.address().port}`;
  const call = async (method, p, body) => {
    const r = await fetch(base + p, {
      method, headers: { "content-type": "application/json" }, body: body ? JSON.stringify(body) : undefined,
    });
    return [r.status, await r.json()];
  };
  const [st, made] = await call("POST", "/admin/events", { title: "بطولة HTTP", startsAt: soon(), maxPlayers: 16 });
  assert.equal(st, 200);
  assert.equal((await call("POST", "/admin/events", { title: "" }))[0], 400);
  assert.equal((await call("PATCH", "/admin/events/abc", {}))[0], 400);
  const [, list] = await call("GET", "/events");
  assert.ok(list.events.some((e) => e.id === made.event.id));
  assert.equal((await call("GET", "/events/xyz"))[0], 400);
  assert.equal((await call("GET", "/events/999999999"))[0], 404);
  const [, reg] = await call("POST", `/events/${made.event.id}/register`);
  assert.equal(reg.event.me.registered, true);
  assert.equal(reg.players.length, 1);
  assert.equal((await call("POST", `/events/${made.event.id}/checkin`))[1].message, "DOMINO_EVENT_NOT_CHECKIN");
  const [, home] = await call("GET", "/home");
  assert.equal(home.event.id, made.event.id);
  assert.equal((await call("POST", `/admin/events/${made.event.id}/cancel`))[0], 200);
});
