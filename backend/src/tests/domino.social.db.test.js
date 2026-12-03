import assert from "node:assert/strict";
import { randomInt, randomUUID } from "node:crypto";
import fs from "node:fs/promises";
import http from "node:http";
import test from "node:test";
import express from "express";

import { env } from "../config/env.js";
import { pool, q } from "../config/db.js";
import { pickBots } from "../modules/games/domino.bots.js";
import { dominoDay, findItem } from "../modules/games/domino.catalog.js";
import * as cup from "../modules/games/domino.cup.js";
import * as lg from "../modules/games/domino.league.js";
import * as rules from "../modules/games/domino.logic.js";
import { dominoRouter } from "../modules/games/domino.routes.js";
import * as domino from "../modules/games/domino.service.js";
import * as social from "../modules/games/domino.social.js";
import { dominoVoiceGrant } from "../modules/games/domino.voice.js";
import { dominoPass } from "../modules/games/domino.worker.js";

const created = [];
async function user(name = "Domino QA") {
  const key = randomUUID().replaceAll("-", "").slice(0, 18);
  const r = await q(
    `INSERT INTO app_user(full_name,phone,pin_hash,block,building_number,apartment,username,role)
     VALUES($2,$1,'x','A','1','1',$1,'user') RETURNING id`,
    [key, name]
  );
  created.push(Number(r.rows[0].id));
  return created.at(-1);
}
const users = (n) => Promise.all(Array.from({ length: n }, () => user()));
const relate = (a, b, status) => q(
  `INSERT INTO social_user_relation(user_a_id,user_b_id,initiator_user_id,status) VALUES($1,$2,$3,$4)
   ON CONFLICT (user_a_id,user_b_id) DO UPDATE SET status=EXCLUDED.status`,
  [Math.min(a, b), Math.max(a, b), a, status]
);
const room = async (id) => (await q(`SELECT * FROM domino_room WHERE id=$1`, [id])).rows[0];
const row = async (id) => (await q(`SELECT * FROM domino_profile WHERE user_id=$1`, [id])).rows[0];
const due = (id) => q(`UPDATE domino_room SET due_at=NOW() WHERE id=$1 AND due_at IS NOT NULL`, [id]);
const cmd = () => randomUUID();
const code = (c) => (e) => e.message === c;

test.after(async () => {
  await q(`DELETE FROM app_user WHERE id=ANY($1::bigint[])`, [created]);
  await pool.end();
});

async function step(id, { play = true } = {}) {
  const r = await room(id);
  if (["completed", "cancelled"].includes(r.status)) return r;
  const seats = (await q(`SELECT seat,user_id FROM domino_seat WHERE room_id=$1`, [id])).rows;
  const seat = r.state.phase === "playing" && seats.find((s) => s.seat === r.state.turn);
  if (seat?.user_id && play) {
    const m = rules.chooseMove(r.state, seat.seat, { level: 2 });
    const uid = Number(seat.user_id);
    if (m.kind === "play") await domino.playTile(uid, id, { tile: m.tile, end: m.end, commandId: cmd() });
    else if (m.kind === "draw") await domino.drawTile(uid, id, { commandId: cmd() });
    else await domino.passTurn(uid, id, { commandId: cmd() });
  } else {
    await due(id);
    await domino.runDominoDue();
  }
  return null;
}
async function finish(id, options) {
  for (let i = 0; i < 3000; i += 1) {
    const done = await step(id, options);
    if (done) return done;
  }
  throw new Error("game did not finish");
}

/** A started public duel (or other mode) between these people, about to be won. */
async function publicGame(people, mode = "duel") {
  const made = await domino.createRoom(people[0], { mode, visibility: "public", target: 51, botLevel: 1 });
  for (const p of people.slice(1)) await domino.joinRoom(p, made.room.inviteCode);
  const id = made.room.id;
  if ((await room(id)).status === "lobby") {
    await due(id);
    await domino.runDominoDue();
  }
  const sides = rules.sideCount(mode);
  await q(`UPDATE domino_room SET state=jsonb_set(state,'{scores}',$2::jsonb) WHERE id=$1`, [
    id, JSON.stringify(Array(sides).fill(50)),
  ]);
  return id;
}

// ---- rules and bots

test("every persona always plays legally, to the end, with and without drawing", () => {
  for (const persona of ["haji", "fast", "fox", "joker", "nobody"]) {
    for (const mode of ["duel", "trio", "pairs"]) {
      for (const noDraw of [false, true]) {
        for (const level of [1, 2, 3]) {
          const state = rules.newGame({ mode, target: 51, noDraw });
          let guard = 0;
          while (state.phase !== "game_over") {
            assert.ok((guard += 1) < 20000, `${persona} ${mode} never ends`);
            if (state.phase !== "playing") { rules.dealRound(state, (n) => randomInt(n)); continue; }
            const seat = state.turn;
            const size = state.boneyard.length;
            const m = rules.chooseMove(state, seat, { level, persona });
            if (m.kind === "play") {
              assert.ok(rules.legalMoves(state, seat).some((x) => rules.sameTile(x.tile, m.tile) && x.end === m.end));
              rules.play(state, seat, m.tile, m.end);
            } else if (m.kind === "draw") rules.draw(state, seat);
            else rules.pass(state, seat);
            if (noDraw) assert.ok(state.phase !== "playing" || state.boneyard.length === size);
          }
        }
      }
    }
  }
});

test("without drawing: no draw, a pass while tiles remain, locked when all pass", () => {
  const state = rules.newGame({ mode: "duel", target: 101, noDraw: true });
  Object.assign(state, {
    phase: "playing", round: 1, turn: 0, opener: 0,
    chain: [{ t: [6, 6], s: 1 }], ends: [6, 6], hands: [[[0, 1]], [[0, 2], [3, 3]]], boneyard: [[1, 6]],
  });
  assert.equal(rules.viewFor(state, 0).noDraw, true);
  assert.throws(() => rules.draw(state, 0), /BONEYARD_EMPTY/);
  rules.pass(state, 0);
  rules.pass(state, 1);
  assert.equal(state.result.reason, "locked");
  assert.equal(state.result.side, 0);
  assert.equal(state.boneyard.length, 1);
});

test("the fox uses only what was shown: passes and draws", () => {
  const state = rules.newGame({ mode: "duel", target: 101 });
  Object.assign(state, {
    phase: "playing", round: 1, turn: 0, opener: 1, ends: [4, 5], chain: [{ t: [4, 5], s: 1 }],
    hands: [[[4, 2], [4, 3]], [[1, 1]]], boneyard: [],
    events: [
      { seq: 1, type: "deal" },
      { seq: 2, type: "play", seat: 0, tile: [2, 2], end: "start" },
      { seq: 3, type: "pass", seat: 1 },
      { seq: 4, type: "play", seat: 0, tile: [4, 2], end: "left" },
    ],
  });
  assert.deepEqual([...rules.shortNumbers(state)[1]], [2]);
  const before = JSON.stringify(rules.shortNumbers(state)[1]);
  state.hands[1] = [[2, 6]];
  assert.equal(JSON.stringify(rules.shortNumbers(state)[1]), before, "never reads the other hand");
  let twos = 0;
  for (let i = 0; i < 100; i += 1) twos += rules.chooseMove(state, 0, { level: 3, persona: "fox" }).tile.includes(2);
  assert.ok(twos > 80, `left the 2 open ${twos} times`);
});

test("bots have a face and a manner, and react sometimes, decently", async () => {
  for (const b of pickBots(9, (n) => randomInt(n))) {
    assert.ok(findItem("person", b.look.person), b.look.person);
    if (/^(أم|دكتورة)/.test(b.name)) assert.ok(["khala", "doctora"].includes(b.look.person));
    else assert.ok(!["khala", "doctora"].includes(b.look.person));
  }
  const me = await user();
  let seen = 0;
  for (let i = 0; i < 4 && seen < 3; i += 1) {
    const snap = await domino.createRoom(me, { mode: "pairs", visibility: "solo", target: 51, botLevel: 2 });
    for (const s of snap.seats) {
      if (s.isBot) assert.ok(["haji", "fast", "fox", "joker"].includes(s.persona));
      else assert.equal(s.persona, null);
      assert.ok(findItem("person", s.look.person));
    }
    assert.equal(new Set(snap.seats.map((s) => s.name)).size, 4);
    const mine = snap.seats.find((s) => !s.isBot);
    assert.equal(mine.level, 1);
    assert.equal(mine.tier, 1);
    const end = await finish(snap.room.id, { play: false });
    for (const e of end.state.events.filter((x) => x.type === "react")) {
      seen += 1;
      assert.notEqual(e.seat, mine.seat);
      const item = findItem("reaction", e.reaction) || findItem("phrase", e.reaction);
      assert.ok(item && !item.adult, e.reaction);
    }
  }
  assert.ok(seen > 0, "bots never reacted");
});

test("rules.draw=false is kept to the end of a room and by playing again; quick match always draws", async () => {
  const [a, b] = await users(2);
  const made = await domino.createRoom(a, { mode: "duel", visibility: "private", target: 51, botLevel: 2, rules: { draw: false } });
  assert.deepEqual(made.room.rules, { draw: false });
  await domino.joinRoom(b, made.room.inviteCode);
  await domino.startRoom(a, made.room.id);
  const end = await finish(made.room.id);
  assert.ok(!end.state.events.some((e) => e.type === "draw"));
  assert.equal(end.state.boneyard.length, 14);
  assert.equal((await domino.playAgain(a, made.room.id)).room.rules.draw, false);
  const c = await user();
  const quick = await domino.quickMatch(c, { mode: "trio", target: 151, botLevel: 2, rules: { draw: false } });
  assert.equal(quick.room.rules.draw, true);
  assert.equal(quick.game.noDraw, false);
});

test("the character is equipped by level and shown at the table", async () => {
  const me = await user();
  await assert.rejects(domino.equip(me, { kind: "person", id: "pasha" }), code("DOMINO_ITEM_LOCKED"));
  await assert.rejects(domino.equip(me, { kind: "person", id: "champ" }), code("DOMINO_ITEM_LOCKED"));
  await assert.rejects(domino.equip(me, { kind: "tiles", id: "fire" }), code("DOMINO_ITEM_LOCKED"));
  assert.equal((await domino.equip(me, { kind: "person", id: "haji" })).look.person, "haji");
  const snap = await domino.createRoom(me, { mode: "duel", visibility: "solo", target: 51, botLevel: 1 });
  assert.equal(snap.seats.find((s) => s.userId === me).look.person, "haji");
});

// ---- friends and invites

test("friends: accepted only, never blocked or disabled, with presence", async () => {
  const [me, yes, pending, blocked, off] = await users(5);
  await relate(me, yes, "accepted");
  await relate(me, pending, "pending");
  await relate(me, blocked, "blocked");
  await relate(me, off, "accepted");
  await q(`UPDATE app_user SET is_account_disabled=TRUE WHERE id=$1`, [off]);
  let { friends } = await social.friends(me);
  assert.deepEqual(friends.map((f) => f.userId), [yes]);
  assert.deepEqual([friends[0].online, friends[0].playing, friends[0].level, friends[0].tier], [false, false, 1, 1]);
  const snap = await domino.createRoom(yes, { mode: "duel", visibility: "solo", target: 51, botLevel: 1 });
  ({ friends } = await social.friends(me));
  assert.deepEqual([friends[0].online, friends[0].playing], [true, true]);
  await q(`UPDATE domino_seat SET last_seen_at=NOW()-INTERVAL '3 minutes' WHERE room_id=$1`, [snap.room.id]);
  ({ friends } = await social.friends(me));
  assert.equal(friends[0].online, false);
});

test("an invite: friends only, once a minute even when pressed together, notified, listed, dismissed", async () => {
  const [a, b, c, d] = await Promise.all([user("أحمد"), user(), user(), user()]);
  const made = await domino.createRoom(a, { mode: "trio", visibility: "private", target: 101, botLevel: 2 });
  const id = made.room.id;
  await assert.rejects(social.invite(a, id, b), code("DOMINO_FRIEND_REQUIRED"));
  await relate(a, b, "blocked");
  await assert.rejects(social.invite(a, id, b), code("DOMINO_FRIEND_REQUIRED"));
  await relate(a, b, "accepted");
  await assert.rejects(social.invite(c, id, b), code("DOMINO_ROOM_FORBIDDEN"));
  const both = await Promise.allSettled([1, 2, 3].map(() => social.invite(a, id, b)));
  assert.equal(both.filter((r) => r.status === "fulfilled").length, 1);
  assert.ok(both.filter((r) => r.status === "rejected").every((r) => r.reason.message === "DOMINO_INVITE_LIMIT"));
  const notes = (await q(`SELECT * FROM app_notification WHERE user_id=$1 AND type='domino_invite'`, [b])).rows;
  assert.equal(notes.length, 1);
  assert.equal(notes[0].payload.roomId, id);
  assert.equal(notes[0].payload.code, made.room.inviteCode);
  assert.equal(notes[0].payload.target, "domino_invite");
  assert.equal(notes[0].payload.appSurface, "user");
  assert.ok(notes[0].body.includes("أحمد"));
  let [inv] = (await domino.home(b)).invites;
  assert.deepEqual([inv.roomId, inv.code, inv.fromName, inv.mode, inv.target], [id, made.room.inviteCode, "أحمد", "trio", 101]);
  await social.dismissInvite(b, id);
  assert.equal((await domino.home(b)).invites.length, 0);
  // A minute later it may be repeated, and it expires after half an hour.
  await q(`UPDATE domino_invite SET created_at=NOW()-INTERVAL '2 minutes' WHERE room_id=$1`, [id]);
  await social.invite(a, id, b);
  assert.equal((await domino.home(b)).invites.length, 1);
  await q(`UPDATE domino_invite SET created_at=NOW()-INTERVAL '31 minutes' WHERE room_id=$1`, [id]);
  assert.equal((await domino.home(b)).invites.length, 0);
  // Someone blocked at the table cannot be brought to it.
  await relate(a, c, "accepted");
  await relate(b, c, "blocked");
  await domino.joinRoom(b, made.room.inviteCode);
  await assert.rejects(social.invite(a, id, c), code("DOMINO_ROOM_BLOCKED"));
  // Full, then started.
  await domino.joinRoom(d, made.room.inviteCode);
  await relate(b, c, "cancelled");
  await assert.rejects(social.invite(a, id, c), code("DOMINO_ROOM_FULL"));
  await domino.startRoom(a, id);
  await assert.rejects(social.invite(a, id, c), code("DOMINO_ROOM_STARTED"));
  assert.equal((await domino.home(c)).invites.length, 0);
});

test("twenty invites an hour, and only for private lobbies", async () => {
  const [a, b] = await users(2);
  await relate(a, b, "accepted");
  const made = await domino.createRoom(a, { mode: "pairs", visibility: "private", target: 101, botLevel: 2 });
  await q(`INSERT INTO domino_invite(room_id,from_user_id,to_user_id,created_at)
    SELECT $1,$2,$3,NOW()-INTERVAL '10 minutes' FROM generate_series(1,20)`, [made.room.id, a, b]);
  await assert.rejects(social.invite(a, made.room.id, b), code("DOMINO_INVITE_LIMIT"));
  await q(`UPDATE domino_invite SET created_at=NOW()-INTERVAL '2 hours' WHERE from_user_id=$1`, [a]);
  assert.deepEqual(await social.invite(a, made.room.id, b), { ok: true });
  await domino.leaveRoom(a, made.room.id);
  const pub = await domino.createRoom(a, { mode: "pairs", visibility: "public", target: 101, botLevel: 2 });
  await assert.rejects(social.invite(a, pub.room.id, b), code("DOMINO_ROOM_FORBIDDEN"));
});

// ---- league

test("a league week starts on Saturday in Baghdad", () => {
  assert.equal(lg.leagueWeek(Date.parse("2026-11-20T20:59:59Z")), "2026-11-14");
  assert.equal(lg.leagueWeek(Date.parse("2026-11-20T21:00:00Z")), "2026-11-21");
  assert.equal(lg.leagueWeekEnd("2026-11-21"), Date.parse("2026-11-27T21:00:00Z"));
});

test("public games rate, three a day against the same person, private and solo never", async () => {
  const [a, b] = await users(2);
  let total = 0;
  for (let i = 0; i < 4; i += 1) {
    const id = await publicGame([a, b]);
    const end = await finish(id);
    const points = await Promise.all([a, b].map(async (u) => (await domino.snapshot(u, id)).reward.leaguePoints));
    assert.deepEqual([...points].sort(), i < 3 ? [1, 3] : [0, 0], `game ${i}`);
    if (i < 3) assert.equal(points[end.winner_side], 3);
    total += points[0] + points[1];
  }
  const made = await domino.createRoom(a, { mode: "duel", visibility: "private", target: 51, botLevel: 2 });
  await domino.joinRoom(b, made.room.inviteCode);
  await domino.startRoom(a, made.room.id);
  await finish(made.room.id);
  assert.equal((await domino.snapshot(a, made.room.id)).reward.leaguePoints, 0);
  const sum = (await q(`SELECT SUM(points)::int AS n FROM domino_league_week WHERE user_id=ANY($1::bigint[])`, [[a, b]])).rows[0].n;
  assert.equal(sum, total);
  assert.equal(sum, 12);
  const view = await lg.league(a);
  assert.equal(view.tierName, "برونزي");
  assert.ok(view.players.some((p) => p.me && p.userId === a && p.points === view.points));
  assert.equal((await domino.home(a)).league.points, view.points);
});

test("the pair limit holds for games ending together; a trio pays 4; leavers and absentees get nothing", async () => {
  const [a, b, c] = await users(3);
  const [x, y] = a < b ? [a, b] : [b, a];
  await q(`INSERT INTO domino_pair_day VALUES($1::date,$2,$3,2)`, [dominoDay(), x, y]);
  const state = { mode: "duel" };
  const seats = [{ seat: 0, user_id: a, missed_turns: 0 }, { seat: 1, user_id: b, missed_turns: 0 }];
  const rate = () => domino.transaction((client) =>
    lg.ratePoints(client, { visibility: "public", winner_side: 0 }, seats, state));
  const maps = await Promise.all([rate(), rate(), rate()]);
  assert.equal(maps.filter((m) => m.size).length, 1);
  // Trio: an exceeded pair does not spoil it for the third, nor count again.
  const trio = [...seats, { seat: 2, user_id: c, missed_turns: 0 }];
  const some = await domino.transaction((cl) => lg.ratePoints(cl, { visibility: "public", winner_side: 2 }, trio, { mode: "trio" }));
  assert.deepEqual([some.get(c), some.get(a), some.get(b)], [4, 1, 1]);
  assert.equal((await q(`SELECT games FROM domino_pair_day WHERE day=$1::date AND user_a_id=$2 AND user_b_id=$3`,
    [dominoDay(), x, y])).rows[0].games, 3);
  await q(`DELETE FROM domino_pair_day WHERE $1 IN (user_a_id,user_b_id)`, [c]);
  const ok = await domino.transaction((cl) => lg.ratePoints(cl, { visibility: "public", winner_side: 2 }, trio.slice(1), { mode: "trio" }));
  assert.deepEqual([ok.get(c), ok.get(b)], [4, 1]);
  // Partners against bots are limited as a pair too.
  const partners = [{ seat: 0, user_id: a, missed_turns: 0 }, { seat: 2, user_id: c, missed_turns: 0 }];
  const runs = [];
  for (let i = 0; i < 4; i += 1) {
    runs.push((await domino.transaction((cl) =>
      lg.ratePoints(cl, { visibility: "public", winner_side: 0 }, partners, { mode: "pairs" }))).size);
  }
  assert.deepEqual(runs, [2, 2, 2, 0]);
  const gone = [seats[0], { seat: 1, user_id: c, missed_turns: 2 }];
  assert.equal((await domino.transaction((cl) =>
    lg.ratePoints(cl, { visibility: "public", winner_side: 0 }, gone, state))).size, 0);
  const [d, e] = await users(2);
  const id = await publicGame([d, e]);
  await domino.leaveRoom(e, id);
  await finish(id);
  assert.equal((await domino.snapshot(d, id)).reward.leaguePoints, 0);
  assert.equal((await q(`SELECT 1 FROM domino_league_week WHERE user_id=ANY($1::bigint[])`, [[d, e]])).rowCount, 0);
});

test("settlement: promotes, demotes and pays exactly once, even from several instances", async () => {
  await q(`DELETE FROM domino_league_week`);
  const week = "2026-01-03"; // a Saturday
  const now = Date.parse("2026-01-10T12:00:00Z");
  const bronze = await users(6);
  const gold = await users(5);
  const put = async (u, tier, points) => {
    await domino.getProfile(u);
    await q(`UPDATE domino_profile SET tier=$2 WHERE user_id=$1`, [u, tier]);
    await q(`INSERT INTO domino_league_week(week,user_id,tier,points) VALUES($1,$2,$3,$4)`, [week, u, tier, points]);
  };
  for (const [i, u] of bronze.entries()) await put(u, 1, [30, 20, 9, 8, 7, 1][i]);
  for (const [i, u] of gold.entries()) await put(u, 3, [40, 12, 11, 10, 3][i]);
  // Too few points to rise; too few players to fall.
  const [poor, low] = await users(2);
  await put(poor, 2, 9);
  await put(low, 4, 1);
  // Already playing in the new week when the old one is settled.
  await q(`INSERT INTO domino_league_week(week,user_id,tier,points) VALUES('2026-01-10',$1,3,3)`, [gold[0]]);
  const open = await Promise.all(Array.from({ length: 4 }, () => lg.settleLeague(now)));
  assert.equal(open.reduce((a, b) => a + b, 0), 13);
  assert.equal(await lg.settleLeague(now), 0);
  const p = async (u) => row(u);
  assert.deepEqual([(await p(bronze[0])).tier, (await p(bronze[0])).xp], [2, 150]);
  assert.deepEqual([(await p(bronze[1])).tier, (await p(bronze[1])).xp], [2, 100]);
  assert.deepEqual([(await p(bronze[2])).tier, (await p(bronze[2])).xp], [1, 60]);
  assert.deepEqual([(await p(bronze[5])).tier, (await p(bronze[5])).xp], [1, 0]);
  const top = await p(gold[0]);
  assert.equal(top.tier, 4);
  assert.equal(top.stats.bestTier, 4);
  assert.ok(top.badges.includes("tier4"));
  assert.equal((await domino.equip(gold[0], { kind: "person", id: "champ" })).look.person, "champ");
  assert.equal((await p(gold[4])).tier, 2);
  assert.equal((await p(gold[4])).stats.bestTier, 2);
  assert.equal((await p(poor)).tier, 2);
  assert.equal((await p(low)).tier, 4);
  const moved = (await q(`SELECT tier FROM domino_league_week WHERE week='2026-01-10' AND user_id=$1`, [gold[0]])).rows[0];
  assert.equal(moved.tier, 4);
  const view = await lg.league(gold[0], now);
  assert.deepEqual(view.last, { tier: 3, rank: 1, result: "up", prizeXp: 150 });
  assert.equal(view.week, "2026-01-10");
  assert.deepEqual([view.rank, view.points, view.tierName], [1, 3, "أسطورة"]);
  assert.equal((await lg.league(gold[0], now + 8 * 86_400_000)).last, null);
  // The running week is never settled.
  assert.equal(await lg.settleLeague(Date.parse("2026-01-16T20:59:00Z")), 0);
});

/** Both have played a move and the game is in its second round. */
async function underWay(id) {
  await setScores(id, "[0,0]"); // far from the end
  for (let i = 0; i < 400; i += 1) {
    const { state } = await room(id);
    if (state.phase === "playing" && state.played?.[0] && state.played?.[1]) break;
    await step(id);
  }
  await q(`UPDATE domino_room SET state=jsonb_set(state,'{round}','2') WHERE id=$1`, [id]);
  await setScores(id, "[50,50]");
  assert.equal((await room(id)).status, "active");
}
const setScores = (id, scores) =>
  q(`UPDATE domino_room SET state=jsonb_set(state,'{scores}',$2::jsonb) WHERE id=$1`, [id, scores]);

test("leaving or going idle late does not void the winner's league points", async () => {
  for (const how of ["leave", "idle", "deleted"]) {
    const [a, b] = await users(2);
    const id = await publicGame([a, b]);
    await underWay(id);
    if (how === "idle") await q(`UPDATE domino_seat SET missed_turns=2 WHERE room_id=$1 AND user_id=$2`, [id, b]);
    else await domino.leaveRoom(b, id);
    if (how === "deleted") await q(`DELETE FROM app_user WHERE id=$1`, [b]);
    let end;
    for (let i = 0; i < 3000 && !end; i += 1) {
      const { state } = await room(id);
      // Only [a], in seat 0, still moves.
      end = await step(id, { play: state.turn === 0 });
    }
    const points = (await domino.snapshot(a, id)).reward.leaguePoints;
    assert.equal(points, how === "deleted" ? 0 : end.winner_side === 0 ? 3 : 1, how);
    assert.equal((await q(`SELECT 1 FROM domino_league_week WHERE user_id=$1`, [b])).rowCount, 0, how);
    const pair = (await q(`SELECT games FROM domino_pair_day WHERE $1 IN (user_a_id,user_b_id)`, [a])).rows;
    assert.deepEqual(pair.map((r) => r.games), how === "deleted" ? [] : [1], how);
  }
});

test("the daily XP cap holds for an idle leaver, against bots only, and for a repeated pair", async () => {
  const spent = (u) => q(
    `UPDATE domino_profile SET bot_xp_day=$2::date,bot_xp_today=400 WHERE user_id=$1`, [u, dominoDay()]);
  const gained = async (u, id) => (await domino.snapshot(u, id)).reward.gained;
  // Never played a move, then left in round 2.
  const [a, b] = await users(2);
  let id = await publicGame([a, b]);
  await spent(a);
  await q(`UPDATE domino_room SET state=jsonb_set(state,'{round}','2') WHERE id=$1`, [id]);
  await domino.leaveRoom(b, id);
  await finish(id);
  assert.equal(await gained(a, id), 0);
  assert.equal((await row(a)).stats.onlineWins, undefined);
  // Really played, then left: bots finished the game.
  const [c, d] = await users(2);
  id = await publicGame([c, d]);
  await spent(c);
  await underWay(id);
  await domino.leaveRoom(d, id);
  await finish(id);
  assert.equal(await gained(c, id), 0);
  // The same two people all day.
  const [e, f] = await users(2);
  for (let i = 0; i < 4; i += 1) {
    id = await publicGame([e, f]);
    await Promise.all([e, f].map(spent));
    await finish(id);
    const xp = await Promise.all([e, f].map((u) => gained(u, id)));
    assert.ok(xp.every((n) => (i < 3 ? n > 0 : n === 0)), `game ${i}`);
  }
  const wins = (await Promise.all([e, f].map(row))).map((r) => r.stats.onlineWins || 0);
  assert.equal(wins[0] + wins[1], 3);
});

// ---- watching

test("a watcher sees the table and never a hand", async () => {
  const [a, b, w, foe] = await users(4);
  const id = await publicGame([a, b]);
  await relate(foe, a, "blocked");
  const { tables } = await social.live(w);
  const table = tables.find((t) => t.roomId === id);
  assert.equal(table.players.length, 2);
  assert.ok(table.players.every((p) => !p.isBot && p.level === 1 && p.person === "shab"));
  assert.ok(!(await social.live(foe)).tables.some((t) => t.roomId === id));
  assert.ok(!(await social.live(a)).tables.some((t) => t.roomId === id));
  await assert.rejects(social.watch(foe, id), code("DOMINO_ROOM_BLOCKED"));
  for (let i = 0; i < 400; i += 1) {
    const r = await room(id);
    const snap = await social.watch(w, id);
    assert.equal(snap.mySeat, null);
    assert.equal(snap.watching, true);
    assert.equal(snap.reward, null);
    assert.equal(snap.room.inviteCode, null);
    assert.deepEqual(snap.game.hand, []);
    assert.deepEqual(snap.game.moves, []);
    if (r.state.phase === "playing") {
      assert.equal(snap.game.hands, null);
      assert.equal(snap.game.mustOpen, null);
      // Nothing about this round carries a tile that has not been played.
      const from = r.state.events.findLastIndex((e) => e.type === "deal");
      const text = JSON.stringify({ ...snap, game: { ...snap.game, events: snap.game.events.slice(from + 1),
        result: null, counts: null, ends: null, scores: null } });
      for (const tile of [...r.state.hands.flat(), ...r.state.boneyard]) {
        for (const t of [tile, [tile[1], tile[0]]]) {
          assert.ok(!text.includes(`[${t.join(",")}]`), "a hidden tile leaked");
        }
      }
      for (const e of snap.game.events) if (["draw", "deal", "pass"].includes(e.type)) assert.equal(e.tile, undefined);
    }
    if (await step(id)) break;
  }
  assert.equal((await room(id)).status, "completed");
  assert.equal((await social.watch(w, id)).room.status, "completed");
  assert.equal((await domino.snapshot(a, id)).watchers, 1);
  await q(`UPDATE domino_room SET updated_at=NOW()-INTERVAL '1 hour' WHERE id=$1`, [id]);
  await assert.rejects(social.watch(w, id), code("DOMINO_ROOM_NOT_FOUND"));
});

test("private and solo tables, and lobbies, cannot be watched", async () => {
  const [a, b, w] = await users(3);
  const made = await domino.createRoom(a, { mode: "duel", visibility: "private", target: 101, botLevel: 2 });
  await domino.joinRoom(b, made.room.inviteCode);
  await domino.startRoom(a, made.room.id);
  await assert.rejects(social.watch(w, made.room.id), code("DOMINO_ROOM_NOT_FOUND"));
  const solo = await domino.createRoom(w, { mode: "duel", visibility: "solo", target: 51, botLevel: 1 });
  await assert.rejects(social.watch(a, solo.room.id), code("DOMINO_ROOM_NOT_FOUND"));
  const c = await user();
  const lobby = await domino.createRoom(c, { mode: "pairs", visibility: "public", target: 151, botLevel: 1 });
  await assert.rejects(social.watch(w, lobby.room.id), code("DOMINO_ROOM_NOT_FOUND"));
  const ids = (await social.live(w)).tables.map((t) => t.roomId);
  assert.ok(![made.room.id, solo.room.id, lobby.room.id].some((x) => ids.includes(x)));
});

// ---- cup

const rush = (id) => q(`UPDATE domino_cup_match SET starts_at=NOW() WHERE cup_id=$1 AND starts_at>NOW()`, [id]);
const liveRooms = async (id) => (await q(
  `SELECT m.room_id FROM domino_cup_match m JOIN domino_room r ON r.id=m.room_id
    WHERE m.cup_id=$1 AND m.winner_slot IS NULL AND r.status='active' ORDER BY 1`, [id]
)).rows.map((r) => Number(r.room_id));
const nearEnd = (roomId) => q(
  `UPDATE domino_room SET state=jsonb_set(state,'{scores}','[50,50]') WHERE id=$1`, [roomId]);
async function playCup(id, options) {
  for (let i = 0; i < 60; i += 1) {
    await rush(id);
    await cup.runCupsDue();
    const c = (await q(`SELECT * FROM domino_cup WHERE id=$1`, [id])).rows[0];
    if (c.status === "completed") return c;
    for (const r of await liveRooms(id)) {
      await nearEnd(r);
      await finish(r, options);
    }
  }
  throw new Error("cup did not finish");
}
const closeLobbies = async () => {
  await q(`UPDATE domino_cup_player SET done=TRUE`);
  await q(`UPDATE domino_cup SET status='cancelled' WHERE status='lobby'`);
};

test("eight people pressing together (twice each) share one full cup and play to one champion", async () => {
  const people = await users(8);
  const views = await Promise.all([...people, ...people].map((u) => cup.joinCup(u)));
  const ids = new Set(views.map((v) => v.cup.id));
  assert.equal(ids.size, 1);
  const [id] = ids;
  const seated = (await q(`SELECT user_id FROM domino_cup_player WHERE cup_id=$1`, [id])).rows.map((r) => Number(r.user_id));
  assert.deepEqual([...seated].sort(), [...people].sort());
  assert.equal((await q(`SELECT status FROM domino_cup WHERE id=$1`, [id])).rows[0].status, "active");
  await Promise.all([cup.runCupsDue(), cup.runCupsDue(), cup.runCupsDue()]);
  assert.equal((await liveRooms(id)).length, 4);
  assert.equal((await q(`SELECT COUNT(*)::int n FROM domino_room WHERE cup_id=$1`, [id])).rows[0].n, 4);
  await assert.rejects(cup.leaveCup(people[0], id), code("DOMINO_CUP_STARTED"));
  const view = await cup.cupView(people[0], id);
  assert.ok(view.myRoomId);
  assert.equal(view.players.filter((p) => p.me).length, 1);
  assert.deepEqual(view.matches.map((m) => m.round), ["qf", "qf", "qf", "qf", "sf", "sf", "f"]);
  const snap = await domino.snapshot(people[0], view.myRoomId);
  assert.equal(snap.room.cupId, id);
  assert.equal(snap.room.visibility, "cup");
  // No other table meanwhile; quarter finals are not for watching.
  for (const call of [
    () => domino.createRoom(people[0], { mode: "duel", visibility: "solo", target: 51, botLevel: 1 }),
    () => domino.quickMatch(people[0], { mode: "duel", target: 51, botLevel: 1 }),
  ]) {
    await assert.rejects(call(), (e) => e.message === "DOMINO_IN_CUP" && e.status === 409 && e.details.cupId === id);
  }
  const outsider = await user();
  await assert.rejects(social.watch(outsider, view.myRoomId), code("DOMINO_ROOM_NOT_FOUND"));
  for (const r of await liveRooms(id)) { await nearEnd(r); await finish(r); }
  await cup.runCupsDue();
  // Ten seconds of rest before the semi-finals.
  assert.equal((await liveRooms(id)).length, 0);
  const rest = await cup.cupView(people[0], id);
  assert.equal(rest.cup.round, "sf");
  const through = rest.players.filter((p) => !p.out).length;
  assert.equal(through, 4);
  // Those who lost are free; those who won are not.
  const out = [];
  for (const u of people) {
    const v = await cup.cupView(u, id);
    if (v.players.find((p) => p.me).out) out.push(u);
    else assert.ok(v.cup.startsInMs > 0 && v.cup.startsInMs <= 10_000);
  }
  assert.equal(out.length, 4);
  assert.equal((await domino.home(out[0])).cup, null);
  const solo = await domino.createRoom(out[0], { mode: "duel", visibility: "solo", target: 51, botLevel: 1 });
  await domino.leaveRoom(out[0], solo.room.id);
  await rush(id);
  await cup.runCupsDue();
  const semi = (await liveRooms(id))[0];
  assert.equal((await social.watch(outsider, semi)).room.cupId, id);
  assert.ok((await social.live(outsider)).tables.some((t) => t.roomId === semi));
  const done = await playCup(id);
  await Promise.all([cup.runCupsDue(), cup.runCupsDue()]);
  const players = (await q(`SELECT * FROM domino_cup_player WHERE cup_id=$1`, [id])).rows;
  assert.ok(players.every((p) => p.done));
  const winner = Number(players.find((p) => p.slot === done.winner_slot).user_id);
  let champions = 0;
  for (const u of people) {
    const r = await row(u);
    champions += r.stats.cups || 0;
    if (u === winner) {
      assert.equal(r.stats.cups, 1);
      assert.ok(r.badges.includes("cup1"));
      assert.ok(r.xp >= 200);
      assert.equal((await domino.equip(u, { kind: "tiles", id: "fire" })).look.tiles, "fire");
      assert.equal((await cup.cupView(u, id)).cup.champion, true);
    } else assert.equal((await cup.cupView(u, id)).cup.champion, false);
  }
  assert.equal(champions, 1);
  assert.equal((await domino.home(winner)).cup, null);
});

test("a ninth player opens the next cup; leaving works only in the lobby; bots fill up after a minute", async () => {
  await closeLobbies();
  const [a, b, c] = await users(3);
  const playing = await domino.createRoom(a, { mode: "duel", visibility: "solo", target: 51, botLevel: 1 });
  await assert.rejects(cup.joinCup(a), code("DOMINO_ALREADY_PLAYING"));
  await domino.leaveRoom(a, playing.room.id);
  const one = await cup.joinCup(a);
  assert.equal(one.cup.status, "lobby");
  assert.ok(one.cup.startsInMs > 50_000);
  assert.deepEqual((await domino.home(a)).cup, { id: one.cup.id, status: "lobby" });
  assert.equal((await cup.joinCup(b)).cup.id, one.cup.id);
  // Someone blocked meets in another cup.
  await relate(b, c, "blocked");
  const other = await cup.joinCup(c);
  assert.notEqual(other.cup.id, one.cup.id);
  await cup.leaveCup(c, other.cup.id);
  assert.equal((await cup.cupView(c, other.cup.id)).cup.status, "cancelled");
  await cup.leaveCup(b, one.cup.id);
  assert.equal((await domino.home(b)).cup, null);
  await q(`UPDATE domino_cup SET due_at=NOW()-INTERVAL '1 second' WHERE id=$1`, [one.cup.id]);
  await Promise.all([cup.runCupsDue(), cup.runCupsDue()]);
  const started = await cup.cupView(a, one.cup.id);
  assert.equal(started.cup.status, "active");
  assert.equal(started.players.filter((p) => p.isBot).length, 7);
  assert.equal(new Set(started.players.map((p) => p.name)).size, 8);
  assert.equal((await liveRooms(one.cup.id)).length, 1);
  // The three bot pairs are already decided.
  assert.equal(started.matches.filter((m) => m.round === "qf" && m.winnerSlot != null).length, 3);
  await assert.rejects(cup.cupView(a, 999999999), code("DOMINO_CUP_NOT_FOUND"));
  // The only human walks out: the bots finish the cup without them.
  await domino.leaveRoom(a, started.myRoomId);
  assert.equal((await domino.home(a)).cup, null);
  const end = await playCup(one.cup.id);
  assert.ok(end.winner_slot != null);
  const view = await cup.cupView(a, one.cup.id);
  assert.equal(view.players.some((p) => p.me), false);
  assert.ok(view.players.every((p) => p.isBot));
  const match = view.matches.find((m) => m.round === "qf" && m.roomId === started.myRoomId);
  const mine = one.players.find((p) => p.me).slot;
  assert.notEqual(match.winnerSlot, mine);
  assert.equal((await row(a)).stats.cups, undefined);
});

test("a leaver's bot carries the slot; an abandoned room never stops the cup", async () => {
  await closeLobbies();
  const people = await users(8);
  let id;
  for (const u of people) id = (await cup.joinCup(u)).cup.id;
  await cup.runCupsDue();
  const rooms = await liveRooms(id);
  const seatsOf = async (r) => (await q(`SELECT * FROM domino_seat WHERE room_id=$1 ORDER BY seat`, [r])).rows;
  // 1: one leaves, the game goes on against the bot.
  const [x, y] = (await seatsOf(rooms[0])).map((s) => Number(s.user_id));
  const slotX = (await cup.cupView(x, id)).players.find((p) => p.me).slot;
  await domino.leaveRoom(x, rooms[0]);
  assert.equal((await room(rooms[0])).status, "active");
  const afterLeave = (await cup.cupView(y, id)).players.find((p) => p.slot === slotX);
  assert.equal(afterLeave.isBot, true);
  assert.equal((await domino.home(x)).cup, null, "a leaver is free");
  // 2: both leave one after the other; the one who stayed longer is not the loser's side.
  const [m, n] = (await seatsOf(rooms[1])).map((s) => Number(s.user_id));
  const slotN = (await cup.cupView(n, id)).players.find((p) => p.me).slot;
  await domino.leaveRoom(m, rooms[1]);
  await domino.leaveRoom(n, rooms[1]);
  assert.equal((await room(rooms[1])).status, "cancelled");
  // 3: everyone goes idle and the sweep closes the room.
  const [k, l] = (await seatsOf(rooms[2])).map((s) => Number(s.user_id));
  await q(`UPDATE domino_room SET created_at=NOW()-INTERVAL '1 hour' WHERE id=$1`, [rooms[2]]);
  await q(`UPDATE domino_seat SET last_seen_at=NOW()-INTERVAL '1 hour' WHERE room_id=$1`, [rooms[2]]);
  await domino.cancelIdleDominoRooms();
  assert.equal((await room(rooms[2])).status, "cancelled");
  // 4: the account holding a room is deleted with it.
  const [g] = (await seatsOf(rooms[3])).map((s) => Number(s.user_id));
  await q(`DELETE FROM app_user WHERE id=$1`, [g]);
  assert.equal(await room(rooms[3]), undefined);
  await cup.runCupsDue();
  const view = await cup.cupView(y, id);
  const qf = (i) => view.matches.find((v) => v.round === "qf" && v.roomId === rooms[i]);
  assert.notEqual(qf(1).winnerSlot, slotN);
  assert.ok(qf(2).winnerSlot != null);
  // Whoever won an abandoned room is a bot now, and both are free.
  assert.ok(view.players.find((p) => p.slot === qf(2).winnerSlot).isBot);
  assert.equal((await domino.home(k)).cup, null);
  assert.equal((await domino.home(l)).cup, null);
  const fourth = view.matches.find((v) => v.round === "qf" && v.roomId == null);
  assert.ok(fourth.winnerSlot != null);
  assert.equal(view.players.find((p) => p.slot === fourth.winnerSlot).isBot, false, "the one still there goes on");
  await playCup(id);
  const end = await cup.cupView(y, id);
  assert.equal(end.cup.status, "completed");
  assert.ok(end.cup.winnerName);
});

test("someone who never plays does not become champion", async () => {
  await closeLobbies();
  const me = await user();
  const { cup: c } = await cup.joinCup(me);
  await q(`UPDATE domino_cup SET due_at=NOW() WHERE id=$1`, [c.id]);
  await cup.runCupsDue();
  await playCup(c.id, { play: false });
  assert.equal((await row(me)).stats.cups, undefined);
  assert.equal((await domino.home(me)).cup, null);
});

test("only the first cup of the day pays past the daily cap", async () => {
  const me = await user();
  const win = async () => {
    await closeLobbies();
    const { cup: c, players } = await cup.joinCup(me);
    const { slot } = players.find((p) => p.me);
    // Only a final remains, and it was won.
    await q(`INSERT INTO domino_cup_player(cup_id,slot,bot_name,done) VALUES($1,7,'bot',TRUE)`, [c.id]);
    await q(`UPDATE domino_cup SET status='active',due_at=NULL WHERE id=$1`, [c.id]);
    const game = (await q(
      `INSERT INTO domino_room(host_user_id,mode,visibility,status,target,state,winner_side,cup_id,cup_round)
       VALUES($1,'duel','cup','completed',51,'{"scores":[51,0]}',0,$2,3) RETURNING id`, [me, c.id])).rows[0].id;
    await q(`INSERT INTO domino_seat(room_id,seat,user_id) VALUES($1,0,$2)`, [game, me]);
    await q(`INSERT INTO domino_cup_match(cup_id,round,idx,slot_a,slot_b,room_id,started_at)
      VALUES($1,3,0,$2,7,$3,NOW())`, [c.id, slot, game]);
    const before = (await row(me)).xp;
    await cup.runCupsDue();
    assert.equal((await cup.cupView(me, c.id)).cup.champion, true);
    return (await row(me)).xp - before;
  };
  await domino.getProfile(me);
  await q(`UPDATE domino_profile SET bot_xp_day=$2::date,bot_xp_today=250 WHERE user_id=$1`, [me, dominoDay()]);
  assert.equal(await win(), 200);
  assert.equal(await win(), 150, "what is left of the cap");
  assert.equal(await win(), 0);
  assert.equal((await row(me)).stats.cups, 3);
});

test("a broken cup backs off without spinning the worker", async (t) => {
  await closeLobbies();
  await q(`UPDATE domino_room SET status='cancelled',due_at=NULL WHERE status IN ('lobby','active')`);
  await q(`UPDATE domino_cup SET status='cancelled' WHERE status='active'`);
  // Nothing to do at all is not something due now.
  assert.deepEqual(await dominoPass(), { failed: 0, nextDueMs: null });
  const me = await user();
  const { cup: c } = await cup.joinCup(me);
  // The bracket already exists: starting this cup fails.
  await q(`INSERT INTO domino_cup_match(cup_id,round,idx) VALUES($1,1,0)`, [c.id]);
  await q(`UPDATE domino_cup SET due_at=NOW()-INTERVAL '1 second' WHERE id=$1`, [c.id]);
  t.after(closeLobbies);
  assert.deepEqual(await dominoPass(), { failed: 1, nextDueMs: 1000 });
  for (let i = 0; i < 3; i += 1) assert.deepEqual(await dominoPass(), { failed: 0, nextDueMs: 1000 });
});

test("migration 255 cannot deadlock with a running game, nor stall accounts behind it", async () => {
  const sql = await fs.readFile("sql/255_domino_social.sql", "utf8");
  const parts = sql.split(/^\s*--\s*@SPLIT\s*$/gim);
  const [a, b] = await users(2);
  const id = await publicGame([a, b]);
  const game = await pool.connect();
  const migration = await pool.connect();
  try {
    await game.query("BEGIN");
    await domino.lockRoom(game, id);
    const { pid } = (await migration.query("SELECT pg_backend_pid() AS pid")).rows[0];
    const run = (async () => { for (const part of parts) await migration.query(part); })();
    run.catch(() => {});
    let waits = false;
    for (let i = 0; i < 100 && !waits; i += 1) {
      waits = (await q(`SELECT wait_event_type='Lock' AS w FROM pg_stat_activity WHERE pid=$1`, [pid])).rows[0].w;
      if (!waits) await new Promise((r) => setTimeout(r, 20));
    }
    assert.ok(waits);
    await game.query("SET LOCAL lock_timeout='5s'");
    assert.equal((await domino.loadSeats(game, id)).length, 2);
    await game.query(`UPDATE app_user SET full_name=full_name WHERE id=$1`, [a]);
    await game.query("COMMIT");
    await run;
  } finally {
    await game.query("ROLLBACK").catch(() => {});
    game.release();
    migration.release();
  }
});

// ---- history and voice

test("history lists finished games and the people played against", async () => {
  const [a, b, c] = await users(3);
  const id = await publicGame([a, b]);
  const end = await finish(id);
  const solo = await domino.createRoom(a, { mode: "trio", visibility: "solo", target: 51, botLevel: 1 });
  await q(`UPDATE domino_room SET state=jsonb_set(state,'{scores}','[50,50,50]') WHERE id=$1`, [solo.room.id]);
  await finish(solo.room.id);
  const made = await domino.createRoom(a, { mode: "pairs", visibility: "private", target: 51, botLevel: 1 });
  await domino.joinRoom(c, made.room.inviteCode); // partners are not rivals
  await domino.startRoom(a, made.room.id);
  await finish(made.room.id);
  const h = await social.history(a);
  assert.deepEqual(h.games.map((g) => g.roomId), [made.room.id, solo.room.id, id]);
  const first = h.games.at(-1);
  assert.equal(first.won, end.winner_side === 0);
  assert.equal(first.mySide, 0);
  assert.equal(first.others.length, 1);
  assert.ok(h.games[1].others.every((o) => o.isBot && o.name && o.person));
  assert.deepEqual(h.rivals.map((r) => [r.userId, r.games, r.wins, r.losses]), [[b, 1, +(end.winner_side === 0), +(end.winner_side === 1)]]);
  await relate(a, b, "blocked");
  assert.equal((await social.history(a)).rivals.length, 0);
});

test("voice: friends at a private table only, microphone only, 503 when not configured", async (t) => {
  const [a, b, c] = await users(3);
  const made = await domino.createRoom(a, { mode: "trio", visibility: "private", target: 51, botLevel: 2 });
  const id = made.room.id;
  const saved = { url: env.livekitUrl, key: env.livekitApiKey, secret: env.livekitApiSecret };
  t.after(() => Object.assign(env, { livekitUrl: saved.url, livekitApiKey: saved.key, livekitApiSecret: saved.secret }));
  Object.assign(env, { livekitUrl: "", livekitApiKey: "", livekitApiSecret: "" });
  await assert.rejects(social.voice(c, id), code("DOMINO_ROOM_FORBIDDEN"));
  await assert.rejects(social.voice(a, id), code("DOMINO_VOICE_UNAVAILABLE"), "alone");
  await domino.joinRoom(b, made.room.inviteCode);
  await assert.rejects(social.voice(a, id), (e) => e.message === "DOMINO_VOICE_UNAVAILABLE" && e.status === 503);
  assert.equal((await domino.snapshot(a, id)).voiceAvailable, false);
  const calls = [];
  const server = http.createServer((req, res) => {
    let body = "";
    req.on("data", (d) => { body += d; });
    req.on("end", () => {
      calls.push([req.url.split("/").at(-1), body]);
      res.setHeader("content-type", "application/json");
      res.end("{}");
    });
  }).listen(0, "127.0.0.1");
  await new Promise((resolve) => server.once("listening", resolve));
  t.after(() => server.close());
  Object.assign(env, {
    livekitUrl: `http://127.0.0.1:${server.address().port}`, livekitApiKey: "qa", livekitApiSecret: "qa-secret-qa-secret-qa-secret-qa",
  });
  assert.equal((await domino.snapshot(a, id)).voiceAvailable, true);
  const out = await social.voice(a, id);
  assert.deepEqual(Object.keys(out).sort(), ["canPublish", "token", "url"]);
  assert.equal(out.canPublish, true);
  const grant = JSON.parse(Buffer.from(out.token.split(".")[1], "base64url").toString());
  assert.equal(grant.sub, `domino:${id}:user:${a}`);
  assert.deepEqual(grant.video.canPublishSources, ["microphone"]);
  assert.equal(grant.video.canPublishData, false);
  assert.equal(grant.video.room, `maslaki-domino-${id}`);
  assert.equal(dominoVoiceGrant(1).roomJoin, true);
  await domino.leaveRoom(b, id);
  for (let i = 0; i < 40 && calls.length < 2; i += 1) await new Promise((r) => setTimeout(r, 25));
  assert.deepEqual(calls.map((x) => x[0]), ["CreateRoom", "RemoveParticipant"]);
  assert.ok(calls[1][1].includes(`domino:${id}:user:${b}`));
  const solo = await domino.createRoom(c, { mode: "duel", visibility: "solo", target: 51, botLevel: 1 });
  assert.equal(solo.voiceAvailable, false);
  await assert.rejects(social.voice(c, solo.room.id), code("DOMINO_VOICE_UNAVAILABLE"));
});

test("HTTP: the new endpoints answer and refuse bad input", async (t) => {
  await closeLobbies();
  const [me, other] = await users(2);
  const app = express();
  app.use(express.json());
  app.use((req, _res, next) => { req.userId = me; next(); });
  app.use(dominoRouter);
  app.use((error, _req, res, _next) => res.status(error.status || 500).json({ message: error.message, details: error.details }));
  const server = app.listen(0, "127.0.0.1");
  await new Promise((resolve) => server.once("listening", resolve));
  t.after(() => server.close());
  const base = `http://127.0.0.1:${server.address().port}`;
  const get = async (p) => { const r = await fetch(base + p); return [r.status, await r.json()]; };
  const post = async (p, body = {}) => {
    const r = await fetch(base + p, { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify(body) });
    return [r.status, await r.json()];
  };
  for (const [path, key] of [["/friends", "friends"], ["/live", "tables"], ["/history", "games"], ["/league", "players"]]) {
    const [status, body] = await get(path);
    assert.equal(status, 200, path);
    assert.ok(Array.isArray(body[key]), path);
  }
  for (const rulesValue of ["no", 1, { draw: "no" }]) {
    assert.equal((await post("/rooms", { mode: "duel", visibility: "solo", rules: rulesValue }))[0], 400);
  }
  const [, home] = await get("/home");
  assert.equal(home.cup, null);
  assert.deepEqual(home.invites, []);
  assert.deepEqual(Object.keys(home.league).sort(), ["endsInMs", "points", "rank", "tier", "tierName"]);
  const [ok, made] = await post("/rooms", { mode: "duel", visibility: "private", rules: { draw: false } });
  assert.equal(ok, 200);
  assert.equal(made.room.rules.draw, false);
  assert.equal((await post(`/rooms/${made.room.id}/invite`, { userId: "x" }))[0], 400);
  assert.deepEqual((await post(`/rooms/${made.room.id}/invite`, { userId: other }))[1].message, "DOMINO_FRIEND_REQUIRED");
  assert.equal((await post("/invites/abc/dismiss"))[0], 400);
  assert.deepEqual(await post(`/invites/${made.room.id}/dismiss`), [200, { ok: true }]);
  assert.equal((await get(`/rooms/${made.room.id}/watch`))[0], 404);
  assert.equal((await post("/cups/join"))[1].message, "DOMINO_ALREADY_PLAYING");
  await post(`/rooms/${made.room.id}/leave`);
  const [, joined] = await post("/cups/join");
  assert.equal(joined.cup.status, "lobby");
  assert.equal((await get(`/cups/${joined.cup.id}`))[0], 200);
  const [status, blocked] = await post("/quick", { mode: "duel" });
  assert.equal(status, 409);
  assert.deepEqual(blocked, { message: "DOMINO_IN_CUP", details: { cupId: joined.cup.id } });
  assert.equal((await post(`/cups/${joined.cup.id}/leave`))[0], 200);
  assert.equal((await get("/cups/999999999"))[0], 404);
});
