import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import test from "node:test";
import express from "express";

import { pool, q } from "../config/db.js";
import { dominoDay, DOMINO_ITEMS, DOMINO_BADGES, DOMINO_DEFAULTS, tasksFor } from "../modules/games/domino.catalog.js";
import * as rules from "../modules/games/domino.logic.js";
import { dominoRouter } from "../modules/games/domino.routes.js";
import * as domino from "../modules/games/domino.service.js";

const created = [];
async function user() {
  const key = randomUUID().replaceAll("-", "").slice(0, 18);
  const r = await q(
    `INSERT INTO app_user(full_name,phone,pin_hash,block,building_number,apartment,username,role)
     VALUES('Domino QA',$1,'x','A','1','1',$1,'user') RETURNING id`,
    [key]
  );
  created.push(Number(r.rows[0].id));
  return created.at(-1);
}
const room = async (id) => (await q(`SELECT * FROM domino_room WHERE id=$1`, [id])).rows[0];
const due = (id) => q(`UPDATE domino_room SET due_at=NOW() WHERE id=$1 AND due_at IS NOT NULL`, [id]);
const cmd = () => randomUUID();
const code = (c) => (e) => e.message === c;

test.after(async () => {
  await q(`DELETE FROM app_user WHERE id=ANY($1::bigint[])`, [created]);
  await pool.end();
});

/** Plays the whole game: humans choose with the same legal-move helper. */
async function finish(id, { play = true } = {}) {
  for (let i = 0; i < 3000; i += 1) {
    const row = await room(id);
    if (row.status === "completed") return row;
    const seats = (await q(`SELECT seat,user_id FROM domino_seat WHERE room_id=$1`, [id])).rows;
    const seat = row.state.phase === "playing" && seats.find((s) => s.seat === row.state.turn);
    if (seat?.user_id && play) {
      const m = rules.chooseMove(row.state, seat.seat, { level: 2 });
      const uid = Number(seat.user_id);
      if (m.kind === "play") await domino.playTile(uid, id, { tile: m.tile, end: m.end, commandId: cmd() });
      else if (m.kind === "draw") await domino.drawTile(uid, id, { commandId: cmd() });
      else await domino.passTurn(uid, id, { commandId: cmd() });
    } else {
      await due(id);
      await domino.runDominoDue();
    }
  }
  throw new Error("game did not finish");
}

test("a solo game starts at once, plays against bots to the end and pays XP once", async () => {
  const me = await user();
  const snap = await domino.createRoom(me, { mode: "pairs", visibility: "solo", target: 51, botLevel: 2 });
  assert.equal(snap.room.status, "active");
  assert.equal(snap.seats.length, 4);
  assert.equal(snap.seats.filter((s) => s.isBot).length, 3);
  assert.equal(snap.game.hand.length, 7);
  assert.equal(snap.game.hands, null);
  const row = await finish(snap.room.id);
  assert.ok(row.winner_side != null);
  const end = await domino.snapshot(me, snap.room.id);
  const profile = await domino.getProfile(me);
  assert.equal(profile.games, 1);
  assert.equal(profile.xp, end.reward.gained);
  assert.ok(profile.xp > 0);
  // Nothing moves after the end.
  await assert.rejects(domino.drawTile(me, snap.room.id, { commandId: cmd() }), code("DOMINO_NOT_PLAYING"));
  assert.equal((await domino.getProfile(me)).xp, profile.xp);
});

test("the same command is played once", async () => {
  const me = await user();
  const snap = await domino.createRoom(me, { mode: "duel", visibility: "solo", target: 51, botLevel: 1 });
  const id = snap.room.id;
  let row = await room(id);
  for (let i = 0; i < 40 && row.state.turn !== 0; i += 1) {
    await due(id);
    await domino.runDominoDue();
    row = await room(id);
  }
  while (!rules.legalMoves(row.state, 0).length) {
    await domino.drawTile(me, id, { commandId: cmd() });
    row = await room(id);
  }
  const m = rules.legalMoves(row.state, 0)[0];
  const commandId = cmd();
  const before = row.state.hands[0].length;
  const [a, b] = await Promise.all([1, 2].map(() =>
    domino.playTile(me, id, { tile: m.tile, end: m.end, commandId })));
  assert.equal(a.game.hand.length, before - 1);
  assert.equal(b.game.hand.length, before - 1);
  await assert.rejects(
    domino.playTile(me, id, { tile: m.tile, end: m.end, commandId: cmd() }),
    (e) => e.status === 409
  );
  await domino.leaveRoom(me, id);
  assert.equal((await room(id)).status, "cancelled");
});

test("friends join by code; leaving hands the seat to a bot and the host role over", async () => {
  const [a, b, c] = [await user(), await user(), await user()];
  const made = await domino.createRoom(a, { mode: "trio", visibility: "private", target: 101, botLevel: 2 });
  const id = made.room.id;
  assert.equal(made.room.status, "lobby");
  await domino.joinRoom(b, made.room.inviteCode.toLowerCase());
  // Joining twice is the same seat.
  const again = await domino.joinRoom(b, made.room.inviteCode);
  assert.equal(again.seats.length, 2);
  await assert.rejects(domino.startRoom(b, id), code("DOMINO_HOST_REQUIRED"));
  await assert.rejects(domino.snapshot(c, id), code("DOMINO_ROOM_FORBIDDEN"));
  const started = await domino.startRoom(a, id);
  assert.equal(started.seats.length, 3);
  await assert.rejects(domino.joinRoom(c, made.room.inviteCode), code("DOMINO_ROOM_STARTED"));
  await domino.leaveRoom(a, id);
  const after = await domino.snapshot(b, id);
  assert.equal(after.room.hostUserId, b);
  assert.equal(after.seats.filter((s) => s.isBot).length, 2);
  await assert.rejects(domino.snapshot(a, id), code("DOMINO_ROOM_FORBIDDEN"));
  await finish(id);
  assert.equal((await domino.getProfile(a)).games, 1, "leaving counts as played");
  assert.equal((await domino.getProfile(a)).xp, 0);
  assert.equal((await domino.getProfile(b)).games, 1);
});

test("many players at once: quick match fills tables without seating anyone twice", async () => {
  const people = await Promise.all(Array.from({ length: 8 }, user));
  await Promise.all(people.map((u) => domino.quickMatch(u, { mode: "duel", target: 151, botLevel: 2 })));
  const rows = (await q(
    `SELECT s.user_id,COUNT(*)::int n FROM domino_seat s JOIN domino_room r ON r.id=s.room_id
      WHERE s.user_id=ANY($1::bigint[]) AND r.status IN ('lobby','active') GROUP BY 1`,
    [people]
  )).rows;
  assert.equal(rows.length, 8);
  assert.ok(rows.every((r) => r.n === 1));
  // The same player pressing twice stays at one table.
  const two = await Promise.all([1, 2].map(() =>
    domino.quickMatch(people[0], { mode: "duel", target: 151, botLevel: 2 })));
  assert.equal(two[0].room.id, two[1].room.id);
  // A table nobody joined is completed by bots.
  const lone = await user();
  const mine = await domino.createRoom(lone, { mode: "trio", visibility: "public", target: 101, botLevel: 2 });
  assert.equal(mine.room.status, "lobby");
  await due(mine.room.id);
  await domino.runDominoDue();
  assert.equal((await domino.snapshot(lone, mine.room.id)).room.status, "active");
});

test("friends who play again meet in one lobby, as partners in pairs", async () => {
  const [a, b] = [await user(), await user()];
  const made = await domino.createRoom(a, { mode: "pairs", visibility: "private", target: 51, botLevel: 2 });
  const joined = await domino.joinRoom(b, made.room.inviteCode);
  assert.deepEqual(joined.seats.map((s) => s.side), [0, 0]);
  await assert.rejects(domino.playAgain(a, made.room.id), code("DOMINO_ROOM_STARTED"));
  await domino.startRoom(a, made.room.id);
  await finish(made.room.id);
  const [x, y] = await Promise.all([a, b].map((u) => domino.playAgain(u, made.room.id)));
  assert.equal(x.room.id, y.room.id);
  assert.notEqual(x.room.id, made.room.id);
  assert.equal((await domino.snapshot(a, x.room.id)).seats.length, 2);
  // Pressing again stays there; after it closes a new lobby is opened.
  assert.equal((await domino.playAgain(a, made.room.id)).room.id, x.room.id);
  await domino.leaveRoom(a, x.room.id);
  await domino.leaveRoom(b, x.room.id);
  assert.notEqual((await domino.playAgain(b, made.room.id)).room.id, x.room.id);
});

test("a second account that never plays does not lift the daily cap", async () => {
  const [a, b] = [await user(), await user()];
  const made = await domino.createRoom(a, { mode: "duel", visibility: "private", target: 51, botLevel: 2 });
  await domino.joinRoom(b, made.room.inviteCode);
  await domino.startRoom(a, made.room.id);
  const today = new Date(Date.now() + 3 * 3600_000).toISOString().slice(0, 10);
  await q(`UPDATE domino_profile SET bot_xp_day=$2::date,bot_xp_today=400 WHERE user_id=$1`, [a, today]);
  await finish(made.room.id);
  assert.equal((await domino.getProfile(a)).xp, 0);
  assert.ok((await domino.getProfile(b)).xp > 0);
});

test("a blocked player cannot sit down", async () => {
  const [a, b] = [await user(), await user()];
  const made = await domino.createRoom(a, { mode: "duel", visibility: "private", target: 101, botLevel: 2 });
  await q(
    `INSERT INTO social_user_relation(user_a_id,user_b_id,initiator_user_id,status) VALUES($1,$2,$3,'blocked')`,
    [Math.min(a, b), Math.max(a, b), a]
  );
  await assert.rejects(domino.joinRoom(b, made.room.inviteCode), code("DOMINO_ROOM_BLOCKED"));
});

test("an absent player is played for, and earns nothing", async () => {
  const me = await user();
  const snap = await domino.createRoom(me, { mode: "duel", visibility: "solo", target: 51, botLevel: 3 });
  await finish(snap.room.id, { play: false });
  const profile = await domino.getProfile(me);
  assert.equal(profile.games, 1);
  assert.equal(profile.xp, 0);
});

test("drawing several tiles after a timeout counts as one missed turn", async () => {
  const me = await user();
  const snap = await domino.createRoom(me, { mode: "duel", visibility: "solo", target: 101, botLevel: 1 });
  const { state } = await room(snap.room.id);
  Object.assign(state, {
    chain: [{ t: [6, 6], s: 1 }], startIndex: 0, ends: [6, 6], mustOpen: null, turn: 0,
    hands: [[[0, 1]], [[0, 2], [0, 3]]],
    boneyard: [[1, 2], [2, 3], [1, 6]],
  });
  await q(`UPDATE domino_room SET state=$2::jsonb WHERE id=$1`, [snap.room.id, JSON.stringify(state)]);
  let seat;
  for (let i = 0; i < 6; i += 1) {
    await due(snap.room.id);
    await domino.runDominoDue();
    seat = (await q(`SELECT missed_turns FROM domino_seat WHERE room_id=$1 AND seat=0`, [snap.room.id])).rows[0];
    if (seat.missed_turns) break;
  }
  assert.equal(seat.missed_turns, 1);
});

test("looks and reactions stay locked until their level", async () => {
  const me = await user();
  await assert.rejects(domino.equip(me, { kind: "tiles", id: "gold" }), code("DOMINO_ITEM_LOCKED"));
  await assert.rejects(domino.equip(me, { kind: "xp", id: "gold" }), code("DOMINO_ITEM_INVALID"));
  const snap = await domino.createRoom(me, { mode: "duel", visibility: "solo", target: 101, botLevel: 1 });
  await assert.rejects(domino.react(me, snap.room.id, { reaction: "cigarette" }), code("DOMINO_ITEM_LOCKED"));
  await q(`UPDATE domino_profile SET xp=1000000 WHERE user_id=$1`, [me]);
  const profile = await domino.equip(me, { kind: "tiles", id: "gold" });
  assert.equal(profile.look.tiles, "gold");
  const now = await domino.snapshot(me, snap.room.id);
  assert.equal(now.seats.find((s) => s.userId === me).look.tiles, "gold");
  const other = await user();
  await assert.rejects(domino.react(other, snap.room.id, { reaction: "thumb" }), code("DOMINO_ROOM_FORBIDDEN"));
});

test("the daily gift is paid once, grows with the streak and restarts after a gap", async () => {
  const me = await user();
  const both = await Promise.allSettled([domino.claimGift(me), domino.claimGift(me)]);
  assert.equal(both.filter((r) => r.status === "fulfilled").length, 1);
  assert.equal((await domino.getProfile(me)).xp, 20);
  const yesterday = dominoDay(Date.now() - 86_400_000);
  await q(`UPDATE domino_profile SET gift_day=$2,gift_streak=6 WHERE user_id=$1`, [me, yesterday]);
  const seventh = await domino.claimGift(me);
  assert.equal(seventh.reward.gained, 80);
  assert.ok(seventh.profile.badges.find((b) => b.id === "gift7").done);
  assert.deepEqual(seventh.reward.unlocked.filter((i) => i.badge).map((i) => i.id), ["kilim"]);
  assert.equal((await domino.equip(me, { kind: "table", id: "kilim" })).look.table, "kilim");
  await q(`UPDATE domino_profile SET gift_day='2020-01-01' WHERE user_id=$1`, [me]);
  assert.equal((await domino.claimGift(me)).reward.gained, 20);
});

test("tasks pay once, only when finished, and start empty on a new day", async () => {
  const me = await user();
  const [task] = tasksFor(dominoDay());
  await domino.getProfile(me);
  await assert.rejects(domino.claimTask(me, task.id), code("DOMINO_TASK_OPEN"));
  await assert.rejects(domino.claimTask(me, "zz"), code("DOMINO_ITEM_INVALID"));
  const put = (day) => q(`UPDATE domino_profile SET daily=$2::jsonb WHERE user_id=$1`,
    [me, JSON.stringify({ day, m: { [task.metric]: 99 }, claimed: [] })]);
  await put("2020-01-01");
  await assert.rejects(domino.claimTask(me, task.id), code("DOMINO_TASK_OPEN"));
  await put(dominoDay());
  const both = await Promise.allSettled([domino.claimTask(me, task.id), domino.claimTask(me, task.id)]);
  assert.equal(both.filter((r) => r.status === "fulfilled").length, 1);
  assert.equal((await domino.getProfile(me)).xp, task.xp);
});

test("a finished game moves tasks and achievements; leaving ends a streak", async () => {
  const me = await user();
  await domino.getProfile(me);
  await q(`UPDATE domino_profile SET wins=9 WHERE user_id=$1`, [me]);
  const snap = await domino.createRoom(me, { mode: "duel", visibility: "solo", target: 51, botLevel: 3 });
  await q(`UPDATE domino_room SET state=jsonb_set(state,'{scores}','[50,0]') WHERE id=$1`, [snap.room.id]);
  const row = await finish(snap.room.id);
  const { daily, stats, badges } = (await q(`SELECT * FROM domino_profile WHERE user_id=$1`, [me])).rows[0];
  assert.equal(daily.m.games, 1);
  if (row.winner_side === 0) {
    assert.equal(stats.winStreak, 1);
    assert.ok(badges.includes("wins10"));
    assert.ok((await domino.snapshot(me, snap.room.id)).reward.unlocked.some((i) => i.id === "turquoise"));
  }
  assert.equal("tally" in (await domino.snapshot(me, snap.room.id)).game, false);
  await q(`UPDATE domino_profile SET stats='{"winStreak":4}' WHERE user_id=$1`, [me]);
  const next = await domino.createRoom(me, { mode: "duel", visibility: "solo", target: 51, botLevel: 3 });
  await domino.leaveRoom(me, next.room.id);
  assert.equal((await domino.getProfile(me)).streak, 0);
});

test("the catalogue is consistent", () => {
  const badges = DOMINO_BADGES.map((b) => b.id);
  for (const [kind, items] of Object.entries(DOMINO_ITEMS)) {
    assert.equal(new Set(items.map((i) => i.id)).size, items.length, kind);
    for (const i of items) assert.ok(i.badge ? badges.includes(i.badge) : i.level >= 1, i.id);
    if (kind in DOMINO_DEFAULTS) assert.equal(items.find((i) => i.id === DOMINO_DEFAULTS[kind]).level, 1);
  }
  for (let d = 0; d < 20; d += 1) {
    const day = dominoDay(Date.now() + d * 86_400_000);
    assert.equal(new Set(tasksFor(day).map((t) => t.id)).size, 3);
  }
});

test("tables everyone walked away from are closed", async () => {
  const me = await user();
  const snap = await domino.createRoom(me, { mode: "duel", visibility: "solo", target: 101, botLevel: 1 });
  await q(`UPDATE domino_room SET created_at=NOW()-INTERVAL '1 hour' WHERE id=$1`, [snap.room.id]);
  await domino.cancelIdleDominoRooms();
  assert.equal((await room(snap.room.id)).status, "active");
  await q(`UPDATE domino_seat SET last_seen_at=NOW()-INTERVAL '1 hour' WHERE room_id=$1`, [snap.room.id]);
  await domino.cancelIdleDominoRooms();
  assert.equal((await room(snap.room.id)).status, "cancelled");
  assert.equal((await domino.home(me)).activeRoomId, null);
});

test("HTTP: bad input is refused before it reaches the table", async (t) => {
  const me = await user();
  const app = express();
  app.use(express.json());
  app.use((req, _res, next) => { req.userId = me; next(); });
  app.use(dominoRouter);
  app.use((error, _req, res, _next) => res.status(error.status || 500).json({ message: error.message }));
  const server = app.listen(0, "127.0.0.1");
  await new Promise((resolve) => server.once("listening", resolve));
  t.after(() => server.close());
  const base = `http://127.0.0.1:${server.address().port}`;
  const post = (path, body) => fetch(base + path, {
    method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify(body),
  });
  assert.equal((await post("/rooms", { mode: "__proto__", visibility: "solo" })).status, 400);
  assert.equal((await post("/rooms", { mode: "duel", visibility: "public" })).status, 400);
  assert.equal((await post("/rooms", { mode: "duel", visibility: "solo", target: 1 })).status, 400);
  assert.equal((await post("/rooms/join", { code: "bad" })).status, 400);
  const made = await (await post("/rooms", { mode: "duel", visibility: "solo" })).json();
  const id = made.room.id;
  assert.equal((await post(`/rooms/${id}/play`, { tile: [7, 1], end: "left", commandId: cmd() })).status, 400);
  assert.equal((await post(`/rooms/${id}/play`, { tile: [1, 1], end: "up", commandId: cmd() })).status, 400);
  assert.equal((await post(`/rooms/${id}/play`, { tile: [1, 1], end: "left" })).status, 400);
  assert.equal((await post(`/rooms/${id}/react`, { reaction: "constructor" })).status, 400);
  assert.equal((await fetch(`${base}/rooms/999999999`)).status, 404);
  const home = await (await fetch(`${base}/home`)).json();
  assert.equal(home.activeRoomId, id);
  assert.ok(home.profile.items.tiles.length > 3);
});
