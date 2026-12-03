import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import fs from "node:fs/promises";
import http from "node:http";
import test from "node:test";
import express from "express";

import { env } from "../config/env.js";
import { pool, q } from "../config/db.js";
import * as ev from "../modules/games/chathab.event.js";
import * as rules from "../modules/games/chathab.logic.js";
import { chathabAdminRouter, chathabRouter } from "../modules/games/chathab.routes.js";
import * as chathab from "../modules/games/chathab.service.js";
import { chathabPass } from "../modules/games/chathab.worker.js";
import * as dominoEvents from "../modules/games/domino.event.js";
import * as domino from "../modules/games/domino.service.js";
import { gamesMonitorRouter } from "../modules/games/games.monitor.js";

const created = [];
async function user(name = "Chathab QA") {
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
const room = async (id) => (await q(`SELECT * FROM chathab_room WHERE id=$1`, [id])).rows[0];
const seatRows = async (id) => (await q(`SELECT * FROM chathab_seat WHERE room_id=$1 ORDER BY seat`, [id])).rows;
const due = (id) => q(`UPDATE chathab_room SET due_at=NOW() WHERE id=$1 AND due_at IS NOT NULL`, [id]);
/** Lets one flood-limited message after another through without waiting. */
const ageChat = (userId) => q(`UPDATE chathab_message SET created_at=created_at-INTERVAL '3 seconds' WHERE user_id=$1`, [userId]);
/**
 * The trays' sour glasses never leave the server: no key that could hold them,
 * anywhere in [value] (a view, snapshot, list, bracket, monitor answer or log).
 */
function assertNoTray(value, label = "") {
  const text = typeof value === "string" ? value : JSON.stringify(value);
  assert.ok(!/sour_?at|"trays?"|"sourGlass/i.test(text), `tray leaked ${label}: ${text.slice(0, 300)}`);
  // The raw state is never sent either.
  assert.ok(!/"hands"|"pile":\[|"loser"/.test(text), `raw state leaked ${label}`);
}
/** Volatile clocks aside, two answers are the same. */
const steady = (x) => JSON.stringify(x, (k, v) => (["serverTime", "turnEndsInMs", "nextDealInMs", "startsInMs"].includes(k) ? 0 : v));
const closeLobbies = () => q(`UPDATE chathab_room SET status='cancelled',due_at=NULL WHERE status IN ('lobby','active')`);

test.after(async () => {
  await q(`DELETE FROM chathab_event`);
  await q(`DELETE FROM app_user WHERE id=ANY($1::bigint[])`, [created]);
  await pool.end();
});

/** One move: the person whose turn it is plays like a sharp bot; bots and pauses go through the worker. */
async function step(id) {
  const r = await room(id);
  if (["completed", "cancelled"].includes(r.status)) return r;
  const seats = await seatRows(id);
  const seat = r.state.phase === "playing" && seats.find((s) => s.seat === r.state.turn);
  if (seat?.user_id) {
    const m = rules.chooseMove(r.state, seat.seat, { persona: "sharp", randomInt: (n) => Math.floor(Math.random() * n) });
    const uid = Number(seat.user_id);
    if (m.kind === "call") await chathab.callBluff(uid, id, { commandId: cmd() });
    else await chathab.playCards(uid, id, { cardIds: m.cardIds, commandId: cmd() });
  } else {
    await due(id);
    await chathab.runChathabDue();
  }
  return null;
}
async function finish(id) {
  for (let i = 0; i < 3000; i += 1) if (await step(id)) return room(id);
  throw new Error("game did not finish");
}

// ---- rooms

test("solo: bots fill the table, the first round is dealt, and only my hand is ever sent", async () => {
  const [a] = await users(1);
  const snap = await chathab.createRoom(a, { visibility: "solo", bots: 2 });
  assert.equal(snap.room.status, "active");
  assert.equal(snap.room.inviteCode, null);
  assert.equal(snap.seats.length, 3);
  assert.equal(snap.seats.filter((s) => s.isBot).length, 2);
  assert.ok(snap.seats.every((s) => s.drunk === 0 && !s.out && s.look.person && !("lives" in s)));
  assert.equal(snap.game.glasses, 6);
  assert.deepEqual(snap.game.drunk, [0, 0, 0]);
  assert.ok(["ace", "king", "queen"].includes(snap.game.symbol));
  assert.ok(snap.game.hand.every((c) => ["ace", "king", "queen", "joker"].includes(c.kind)));
  assertNoTray(snap, "solo snapshot");
  assert.equal(snap.mySeat, 0);
  assert.equal(snap.game.phase, "playing");
  assert.equal(snap.game.hand.length, 5);
  assert.equal(snap.voiceAvailable, false);
  assert.equal(snap.monitored, false);
  assert.ok(snap.seats.every((s) => !("persona" in s.look)), "how a bot plays stays on the server");
  const r = await room(snap.room.id);
  const text = JSON.stringify(snap);
  for (const seat of [1, 2]) for (const card of r.state.hands[seat]) assert.ok(!text.includes(`"${card}"`), card);
  assert.ok(!("hands" in snap.game));
  // The trays are drawn at the start, kept in the room's state, and never sent.
  assert.equal(r.state.sourAt.length, 3);
  assert.ok(r.state.sourAt.every((at) => at >= 0 && at < 6));
  // Asking again while seated returns the same table.
  const again = await chathab.createRoom(a, { visibility: "private" });
  assert.equal(again.room.id, snap.room.id);
  const finished = await finish(snap.room.id);
  assert.equal(finished.status, "completed");
  assert.ok(finished.winner_seat >= 0 && finished.winner_seat <= 2);
  const end = await chathab.snapshot(a, snap.room.id);
  assert.equal(end.game.phase, "game_over");
  assertNoTray(end, "finished snapshot");
  // Everyone but the winner is out; an out seat drank its sour glass last.
  assert.deepEqual(end.seats.map((s) => s.out), [0, 1, 2].map((s) => s !== finished.winner_seat));
  for (const s of end.seats.filter((x) => x.out)) assert.equal(s.drunk - 1, finished.state.sourAt[s.seat]);
  assert.ok(end.reward.gained >= 0);
  const profile = (await q(`SELECT games,xp FROM chathab_profile WHERE user_id=$1`, [a])).rows[0];
  assert.equal(profile.games, 1);
});

test("private: join by code, the host starts with bots filling, a retried tap is played once", async () => {
  await closeLobbies();
  const [host, friend, late] = await users(3);
  const made = await chathab.createRoom(host, { visibility: "private" });
  assert.equal(made.room.status, "lobby");
  assert.match(made.room.inviteCode, /^[A-HJ-NP-Z2-9]{6}$/);
  const joined = await chathab.joinRoom(friend, made.room.inviteCode.toLowerCase());
  assert.equal(joined.mySeat, 1);
  assert.equal(joined.room.inviteCode, made.room.inviteCode);
  await assert.rejects(chathab.startRoom(friend, made.room.id), code("CHATHAB_HOST_REQUIRED"));
  await assert.rejects(chathab.joinRoom(late, "ZZZZZZ"), code("CHATHAB_ROOM_NOT_FOUND"));
  const started = await chathab.startRoom(host, made.room.id, { fill: true });
  assert.equal(started.room.status, "active");
  assert.equal(started.seats.length, 4);
  assert.equal(started.seats.filter((s) => s.isBot).length, 2);
  await assert.rejects(chathab.joinRoom(late, made.room.inviteCode), code("CHATHAB_ROOM_STARTED"));
  await assert.rejects(chathab.snapshot(late, made.room.id), code("CHATHAB_ROOM_FORBIDDEN"));

  // Make it a person's turn, then tap twice with one command id.
  let r = await room(made.room.id);
  for (let i = 0; i < 200 && !(r.state.phase === "playing" && [0, 1].includes(r.state.turn)); i += 1) {
    await step(made.room.id);
    r = await room(made.room.id);
  }
  const uid = r.state.turn === 0 ? host : friend;
  const mine = await chathab.snapshot(uid, made.room.id);
  const other = await chathab.snapshot(uid === host ? friend : host, made.room.id);
  assert.ok(!JSON.stringify(other).includes(`"${mine.game.hand[0].id}"`));
  if (mine.game.mustCall) {
    await chathab.callBluff(uid, made.room.id, { commandId: "same-command-1" });
  } else {
    const card = mine.game.hand[0].id;
    await chathab.playCards(uid, made.room.id, { cardIds: [card], commandId: "same-command-1" });
    const back = await chathab.playCards(uid, made.room.id, { cardIds: [card], commandId: "same-command-1" });
    assert.equal(back.game.counts[r.state.turn], mine.game.hand.length - 1);
  }
  await assert.rejects(
    chathab.playCards(uid, made.room.id, { cardIds: ["c0"], commandId: cmd() }),
    (e) => e.status === 409 && e.message.startsWith("CHATHAB_")
  );
  // An ordinary table: whoever leaves is replaced by a bot.
  await chathab.leaveRoom(friend, made.room.id);
  const seats = await seatRows(made.room.id);
  assert.equal(seats.find((s) => s.seat === 1).user_id, null);
  assert.ok(seats.find((s) => s.seat === 1).bot_name);
  assert.equal((await room(made.room.id)).status, "active");
  assert.equal(await chathab.activeRoomId({ query: q }, friend), null);
  await chathab.leaveRoom(host, made.room.id);
  assert.equal((await room(made.room.id)).status, "cancelled");
});

test("quick match: joins the waiting public table, bots complete it after the wait, timeouts speed up", async () => {
  await closeLobbies();
  const [a, b] = await users(2);
  const first = await chathab.quickMatch(a);
  assert.equal(first.room.visibility, "public");
  assert.equal(first.monitored, true);
  assert.equal(first.viewerId, Number(a));
  assert.equal(first.room.status, "lobby");
  assert.ok(first.startsInMs > 0 && first.startsInMs <= 20_000);
  const second = await chathab.quickMatch(b);
  assert.equal(second.room.id, first.room.id);
  await due(first.room.id);
  await chathab.runChathabDue();
  let r = await room(first.room.id);
  assert.equal(r.status, "active");
  assert.equal(r.players, 4);
  // A human who lets the timer run is played for, and gets short turns after two misses.
  for (let i = 0; i < 400; i += 1) {
    r = await room(first.room.id);
    if (r.status !== "active") break;
    await due(first.room.id);
    await chathab.runChathabDue();
    const missed = (await seatRows(first.room.id)).find((s) => Number(s.user_id) === a)?.missed_turns || 0;
    if (missed >= 2) break;
  }
  const snap = await chathab.snapshot(a, first.room.id);
  if (snap.room.status === "active" && snap.game.turn === snap.mySeat) assert.equal(snap.turnSeconds, 6);
  assert.ok((await seatRows(first.room.id)).find((s) => Number(s.user_id) === a).missed_turns >= 1);
  const { tables } = await chathab.live((await users(1))[0]);
  assertNoTray(tables, "live tables");
  if (snap.room.status === "active") assert.ok(tables.find((t) => t.roomId === first.room.id).players.every((p) =>
    Number.isInteger(p.drunk) && typeof p.out === "boolean" && !("lives" in p)));
  if (snap.room.status === "active") assert.ok(tables.some((t) => t.roomId === first.room.id && t.players.length === 4));
});

// ---- chat, reports, watching

test("chat: masked words, originals kept only for moderators, flood limit, auto mute after three", async () => {
  await closeLobbies();
  const [a, b, fan, stranger] = await users(4);
  const made = await chathab.createRoom(a, { visibility: "private" });
  await chathab.joinRoom(b, made.room.inviteCode);
  const ok = await chathab.chat(a, made.room.id, { text: "هلا شباب" });
  assert.equal(ok.ok, true);
  assert.equal(ok.flagged, false);
  await assert.rejects(chathab.chat(a, made.room.id, { text: "مرة ثانية" }), code("CHATHAB_CHAT_TOO_FAST"));
  await ageChat(a);
  const bad = await chathab.chat(a, made.room.id, { text: "انت كلب" });
  assert.equal(bad.flagged, true);
  let snap = await chathab.snapshot(b, made.room.id);
  assert.deepEqual(snap.messages.map((m) => m.kind), ["text", "text"]);
  assert.ok(snap.messages[1].body.includes("•"));
  assert.ok(!JSON.stringify(snap).includes("كلب"));
  assert.equal(snap.messages[1].seat, 0);
  const stored = (await q(`SELECT original,flagged FROM chathab_message WHERE id=$1`, [bad.messageId])).rows[0];
  assert.equal(stored.original, "انت كلب");
  // Private tables are not for strangers, even phrases.
  await assert.rejects(chathab.chat(stranger, made.room.id, { phrase: "luck" }), code("CHATHAB_ROOM_FORBIDDEN"));
  await assert.rejects(chathab.chat(b, made.room.id, { phrase: "nope" }), code("CHATHAB_ITEM_INVALID"));
  for (const word of ["حمار", "زباله"]) {
    await ageChat(a);
    await chathab.chat(a, made.room.id, { text: word });
  }
  await ageChat(a);
  await assert.rejects(chathab.chat(a, made.room.id, { phrase: "nice" }), (e) =>
    e.message === "CHATHAB_CHAT_MUTED" && e.status === 403 && e.details.mutedForMs > 9 * 60_000);
  assert.ok((await chathab.getProfile(a)).chatMutedForMs > 0);

  // Reports: a message, or a player at the table; twice is once; never oneself.
  await chathab.report(b, made.room.id, { messageId: bad.messageId, reason: "سب" });
  await chathab.report(b, made.room.id, { messageId: bad.messageId, reason: "سب" });
  await assert.rejects(chathab.report(a, made.room.id, { messageId: bad.messageId, reason: "x" }), code("CHATHAB_REPORT_INVALID"));
  await assert.rejects(chathab.report(b, made.room.id, { userId: stranger, reason: "x" }), code("CHATHAB_REPORT_INVALID"));
  await chathab.report(b, made.room.id, { userId: a, reason: "إزعاج" });
  const reports = (await q(`SELECT * FROM chathab_report WHERE room_id=$1`, [made.room.id])).rows;
  assert.equal(reports.length, 2);
  assert.ok(reports.every((r) => Number(r.reported_user_id) === a));

  // The stands of a public table: phrases only.
  const pub = await chathab.quickMatch((await users(1))[0]);
  await due(pub.room.id);
  await chathab.runChathabDue();
  await assert.rejects(chathab.chat(fan, pub.room.id, { text: "يلا" }), code("CHATHAB_CHAT_PHRASES_ONLY"));
  const cheer = await chathab.chat(fan, pub.room.id, { phrase: "luck" });
  assert.equal(cheer.ok, true);
  const watched = await chathab.watch(fan, pub.room.id);
  assert.equal(watched.watching, true);
  assert.equal(watched.mySeat, null);
  assert.deepEqual(watched.game.hand, []);
  assert.equal(watched.voiceAvailable, false);
  assert.equal(watched.messages.at(-1).body, "حظ أوفر 🍀");
  assert.equal(watched.messages.at(-1).seat, null);
  assertNoTray(watched, "watcher snapshot");
  // Another tray layout that fits what was seen gives the same watcher view and player view.
  const before = await room(pub.room.id);
  const seen = steady(await chathab.watch(fan, pub.room.id));
  const other = before.state.sourAt.map((at, s) => (before.state.out[s] ? at : before.state.drunk[s] + ((at + 1 - before.state.drunk[s]) % (6 - before.state.drunk[s]))));
  await q(`UPDATE chathab_room SET state=jsonb_set(state,'{sourAt}',$2::jsonb) WHERE id=$1`, [pub.room.id, JSON.stringify(other)]);
  assert.equal(steady(await chathab.watch(fan, pub.room.id)), seen);
  assert.equal((await chathab.watch(fan, pub.room.id)).watchers, 1);
  await assert.rejects(chathab.watch(fan, made.room.id), code("CHATHAB_ROOM_NOT_FOUND"));
  const hands = (await room(pub.room.id)).state.hands.flat();
  const text = JSON.stringify(watched);
  assert.ok(hands.every((card) => !text.includes(`"${card}"`)));
});

test("blocked people: no joining their table, and their messages are not shown", async () => {
  await closeLobbies();
  const [a, b, c] = await users(3);
  const made = await chathab.createRoom(a, { visibility: "private" });
  await chathab.joinRoom(b, made.room.inviteCode);
  await chathab.chat(b, made.room.id, { text: "مرحبا" });
  await q(
    `INSERT INTO social_user_relation(user_a_id,user_b_id,initiator_user_id,status) VALUES($1,$2,$1,'blocked')`,
    [Math.min(a, c), Math.max(a, c)]
  );
  await assert.rejects(chathab.joinRoom(c, made.room.inviteCode), code("CHATHAB_ROOM_BLOCKED"));
  await q(
    `INSERT INTO social_user_relation(user_a_id,user_b_id,initiator_user_id,status) VALUES($1,$2,$1,'blocked')`,
    [Math.min(a, b), Math.max(a, b)]
  );
  assert.equal((await chathab.snapshot(a, made.room.id)).messages.length, 0);
  assert.equal((await chathab.snapshot(b, made.room.id)).messages.length, 1);
});

test("looks: Maslaki items open by level, wins and a tournament; equipping shows at the table", async () => {
  const [a] = await users(1);
  await assert.rejects(chathab.equip(a, { kind: "hat", id: "maslaki" }), code("CHATHAB_ITEM_LOCKED"));
  await assert.rejects(chathab.equip(a, { kind: "hat", id: "fez" }), code("CHATHAB_ITEM_INVALID"));
  await q(`UPDATE chathab_profile SET xp=5000,wins=10 WHERE user_id=$1`, [a]);
  for (const kind of ["frame", "hat", "scarf"]) await chathab.equip(a, { kind, id: "maslaki" });
  await assert.rejects(chathab.equip(a, { kind: "crown", id: "champ" }), code("CHATHAB_ITEM_LOCKED"));
  const profile = await chathab.getProfile(a);
  assert.deepEqual(profile.look, { person: "shab", frame: "maslaki", hat: "maslaki", scarf: "maslaki", crown: "none" });
  assert.equal(profile.items.crown.find((i) => i.id === "champ").unlocked, false);
  const solo = await chathab.createRoom(a, { visibility: "solo", bots: 1 });
  assert.equal(solo.seats[0].look.scarf, "maslaki");
  await chathab.equip(a, { kind: "person", id: "haji" });
  assert.equal((await chathab.snapshot(a, solo.room.id)).seats[0].look.person, "haji");
  const home = await chathab.home(a);
  assert.equal(home.activeRoomId, solo.room.id);
  assert.ok(home.items.reactions.some((r) => r.id === "laugh"));
  assert.ok(home.items.phrases.some((p) => p.text.startsWith("صدگني")));
  assert.ok(Array.isArray(home.live));
  await chathab.react(a, solo.room.id, { reaction: "tea" });
  await assert.rejects(chathab.react(a, solo.room.id, { reaction: "clap" }), code("CHATHAB_REACTION_TOO_FAST"));
  const events = (await chathab.snapshot(a, solo.room.id)).game.events;
  assert.ok(events.some((e) => e.type === "react" && e.reaction === "tea" && e.seat === 0));
  await chathab.leaveRoom(a, solo.room.id);
});

// ---- head sync (v5)

test("head sync: seated players only, clamped and rounded, 4 a second, sent to the other players, 10 s in snapshots", async () => {
  await closeLobbies();
  const [a, b, w] = await users(3);
  const made = await chathab.createRoom(a, { visibility: "private" });
  await chathab.joinRoom(b, made.room.inviteCode);
  const started = await chathab.startRoom(a, made.room.id, { fill: true });
  const id = started.room.id;
  // Watchable, so the stands can see heads in their snapshot.
  await q(`UPDATE chathab_room SET visibility='public' WHERE id=$1`, [id]);
  const saved = { ...chathab.lookDeps };
  let clock = 5_000_000;
  const sent = [];
  chathab.lookDeps.now = () => clock;
  chathab.lookDeps.emit = async (...args) => { sent.push(args); };
  const flush = () => new Promise((r) => setImmediate(r));
  chathab.resetLooks();
  try {
    // Clamped to -1..1 and rounded to 0.05.
    const out = await chathab.look(a, id, { yaw: 0.512, pitch: -3 });
    assert.deepEqual(out, { ok: true, seat: 0, yaw: 0.5, pitch: -1 });
    await flush();
    assert.equal(sent.length, 1);
    assert.deepEqual(sent[0].slice(0, 3), [[b], "chathab_look", { roomId: id, seat: 0, yaw: 0.5, pitch: -1 }]);
    clock += 300;
    const tiny = await chathab.look(a, id, { yaw: -0.01, pitch: 7 });
    assert.ok(Object.is(tiny.yaw, 0), "no -0");
    assert.equal(tiny.pitch, 1);
    for (const bad of [{ yaw: "1", pitch: 0 }, { yaw: NaN, pitch: 0 }, { yaw: 0, pitch: Infinity }, { yaw: 0 }]) {
      await assert.rejects(chathab.look(a, id, bad), code("VALIDATION_ERROR"));
    }
    // Watchers, strangers and unknown rooms cannot post.
    await assert.rejects(chathab.look(w, id, { yaw: 0, pitch: 0 }), code("CHATHAB_ROOM_FORBIDDEN"));
    await assert.rejects(chathab.look(a, 999_999_999, { yaw: 0, pitch: 0 }), code("CHATHAB_ROOM_NOT_FOUND"));
    // Snapshots (players and watchers) carry the fresh look next to the cosmetics.
    const seen = await chathab.snapshot(b, id);
    assert.equal(seen.seats[0].look.yaw, 0);
    assert.equal(seen.seats[0].look.pitch, 1);
    assert.ok(seen.seats[0].look.person, "cosmetics stay");
    assert.ok(seen.seats.slice(1).every((s) => !("yaw" in s.look)), "no look yet, bots never");
    const stands = await chathab.watch(w, id);
    assert.deepEqual([stands.seats[0].look.yaw, stands.seats[0].look.pitch], [0, 1]);
    // At most 4 a second per player; a refused one does not count; others have their own budget.
    chathab.resetLooks();
    clock += 5000;
    const t0 = clock;
    for (let i = 0; i < 4; i += 1) {
      clock = t0 + i * 10;
      await chathab.look(a, id, { yaw: i / 10, pitch: 0 });
    }
    clock = t0 + 40;
    await assert.rejects(chathab.look(a, id, { yaw: 0.9, pitch: 0 }), code("CHATHAB_LOOK_TOO_FAST"));
    await chathab.look(b, id, { yaw: -0.4, pitch: 0.2 });
    clock = t0 + 1001;
    assert.equal((await chathab.look(a, id, { yaw: 0.6, pitch: 0 })).yaw, 0.6);
    await flush();
    assert.ok(sent.some(([to, , data]) => to.length === 1 && to[0] === a && data.seat === 1 && data.yaw === -0.4));
    // TTL: 10 s later the heads are no longer in snapshots.
    clock += 9_000;
    assert.equal((await chathab.snapshot(a, id)).seats[0].look.yaw, 0.6);
    clock += 1_500;
    const late = await chathab.snapshot(a, id);
    assert.ok(late.seats.every((s) => !("yaw" in s.look) && !("pitch" in s.look)));
    // Someone who left: a bot has the chair, and their old look is not shown or accepted.
    await chathab.look(b, id, { yaw: 0.25, pitch: 0 });
    await chathab.leaveRoom(b, id);
    assert.ok(!("yaw" in (await chathab.snapshot(a, id)).seats[1].look));
    clock += 2000;
    await assert.rejects(chathab.look(b, id, { yaw: 0, pitch: 0 }), code("CHATHAB_ROOM_FORBIDDEN"));
    // A finished table takes no more looks.
    await q(`UPDATE chathab_room SET status='completed',due_at=NULL WHERE id=$1`, [id]);
    await assert.rejects(chathab.look(a, id, { yaw: 0, pitch: 0 }), code("CHATHAB_NOT_PLAYING"));
  } finally {
    Object.assign(chathab.lookDeps, saved);
    chathab.resetLooks();
  }
});

// ---- voice

test("voice: players of a shared table only, microphone only; moderators get a hidden listen-only token", async (t) => {
  await closeLobbies();
  const [a, b, c] = await users(3);
  const made = await chathab.createRoom(a, { visibility: "private" });
  const id = made.room.id;
  const saved = { url: env.livekitUrl, key: env.livekitApiKey, secret: env.livekitApiSecret };
  t.after(() => Object.assign(env, { livekitUrl: saved.url, livekitApiKey: saved.key, livekitApiSecret: saved.secret }));
  Object.assign(env, { livekitUrl: "", livekitApiKey: "", livekitApiSecret: "" });
  await assert.rejects(chathab.voice(c, id), code("CHATHAB_ROOM_FORBIDDEN"));
  await assert.rejects(chathab.voice(a, id), code("CHATHAB_VOICE_UNAVAILABLE"), "alone");
  await chathab.joinRoom(b, made.room.inviteCode);
  await assert.rejects(chathab.voice(a, id), (e) => e.message === "CHATHAB_VOICE_UNAVAILABLE" && e.status === 503);
  assert.equal((await chathab.snapshot(a, id)).voiceAvailable, false);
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
  assert.equal((await chathab.snapshot(a, id)).voiceAvailable, true);
  const out = await chathab.voice(a, id);
  assert.deepEqual(Object.keys(out).sort(), ["token", "url"]);
  const grant = JSON.parse(Buffer.from(out.token.split(".")[1], "base64url").toString());
  assert.equal(grant.sub, `chathab:${id}:user:${a}`);
  assert.deepEqual(grant.video.canPublishSources, ["microphone"]);
  assert.equal(grant.video.canPublishData, false);
  assert.equal(grant.video.room, `maslaki-chathab-${id}`);
  assert.ok(grant.exp - grant.nbf <= 60, "a token is for joining now, not for coming back later");
  assert.ok(calls[0][1].includes("6"), "maxParticipants 6");
  await chathab.leaveRoom(b, id);
  for (let i = 0; i < 40 && calls.length < 2; i += 1) await new Promise((r) => setTimeout(r, 25));
  assert.deepEqual(calls.map((x) => x[0]), ["CreateRoom", "RemoveParticipant"]);
  const solo = await chathab.createRoom(c, { visibility: "solo", bots: 1 });
  await assert.rejects(chathab.voice(c, solo.room.id), code("CHATHAB_VOICE_UNAVAILABLE"));

  // The monitor: public tables only, hidden, can hear but never speak.
  const app = monitorApp(a);
  const base = await listenOn(app, t);
  const post = async (p, body = {}) => {
    const r = await fetch(base + p, { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify(body) });
    return [r.status, await r.json()];
  };
  assert.equal((await post(`/chathab/rooms/${id}/listen`))[1].message, "CHATHAB_MONITOR_FORBIDDEN");
  assert.equal((await post(`/chathab/rooms/${solo.room.id}/listen`))[0], 403);
  const pub = await chathab.quickMatch(b);
  assert.equal(pub.monitored, true, "listening is never secret");
  const [st, token] = await post(`/chathab/rooms/${pub.room.id}/listen`);
  assert.equal(st, 200);
  const monitor = JSON.parse(Buffer.from(token.token.split(".")[1], "base64url").toString());
  assert.equal(monitor.sub, `chathab:${pub.room.id}:monitor:${a}`);
  assert.equal(monitor.video.hidden, true);
  assert.equal(monitor.video.canPublish, false);
  assert.equal(monitor.video.canSubscribe, true);
  Object.assign(env, { livekitUrl: "", livekitApiKey: "", livekitApiSecret: "" });
  assert.equal((await post(`/chathab/rooms/${pub.room.id}/listen`))[0], 503);
});

// ---- tournaments

const soon = () => new Date(Date.now() + 2 * 3600_000).toISOString();
async function event(input = {}) {
  const admin = await user("Admin");
  const { event: e } = await ev.adminCreate(admin, { title: "بطولة چذّاب", prize: "كيكة", startsAt: soon(), ...input });
  return e.id;
}
const eventRow = async (id) => (await q(`SELECT * FROM chathab_event WHERE id=$1`, [id])).rows[0];
const openCheckIn = (id) => q(`UPDATE chathab_event SET starts_at=NOW()+INTERVAL '1 minute' WHERE id=$1`, [id]);
const startNow = (id) => q(`UPDATE chathab_event SET starts_at=NOW()-INTERVAL '1 second' WHERE id=$1`, [id]);
const rush = (id) => q(`UPDATE chathab_event_table SET starts_at=NOW() WHERE event_id=$1 AND starts_at>NOW()`, [id]);
const liveRooms = async (id) => (await q(
  `SELECT t.room_id FROM chathab_event_table t JOIN chathab_room r ON r.id=t.room_id
    WHERE t.event_id=$1 AND t.winner_slot IS NULL AND r.status='active' ORDER BY 1`, [id]
)).rows.map((r) => Number(r.room_id));
async function ready(people, input) {
  const id = await event(input);
  for (const p of people) await ev.register(p, id);
  await openCheckIn(id);
  await ev.runChathabEventsDue();
  for (const p of people) await ev.checkIn(p, id);
  await startNow(id);
  await ev.runChathabEventsDue();
  return id;
}
async function playEvent(id) {
  for (let i = 0; i < 40; i += 1) {
    await rush(id);
    await ev.runChathabEventsDue();
    const e = await eventRow(id);
    if (["completed", "cancelled"].includes(e.status)) return e;
    for (const r of await liveRooms(id)) await finish(r);
  }
  throw new Error("event did not finish");
}

test("tables are balanced: sizes differ by one at most, at least two", () => {
  const sizes = (n) => ev.groupTables(Array.from({ length: n }, (_, i) => i)).map((g) => g.length);
  assert.deepEqual(sizes(9), [3, 3, 3]);
  assert.deepEqual(sizes(5), [3, 2]);
  assert.deepEqual(sizes(4), [4]);
  assert.deepEqual(sizes(2), [2]);
  assert.deepEqual(sizes(1), [1]);
  assert.deepEqual(sizes(13), [4, 3, 3, 3]);
  for (let n = 2; n <= 128; n += 1) {
    const s = sizes(n);
    assert.equal(s.reduce((a, b) => a + b, 0), n);
    assert.ok(Math.max(...s) - Math.min(...s) <= 1 && Math.min(...s) >= 2 && Math.max(...s) <= 4, String(n));
  }
  assert.equal(ev.roundLabel(1, 1), "النهائي");
  assert.equal(ev.roundLabel(2, 2), "نصف النهائي");
  assert.equal(ev.roundLabel(1, 3), "الجولة 1");
});

test("a tournament of nine: three tables of three, a final of three, one champion with the crown", async () => {
  const people = await users(9);
  const id = await event({ maxPlayers: 16 });
  for (const p of people) await ev.register(p, id);
  await ev.register(people[0], id); // twice is once
  let view = await ev.eventView(people[0], id);
  assert.equal(view.event.registered, 9);
  assert.equal(view.event.me.registered, true);
  await assert.rejects(ev.checkIn(people[0], id), code("CHATHAB_EVENT_NOT_CHECKIN"));
  await openCheckIn(id);
  await ev.runChathabEventsDue();
  assert.equal((await eventRow(id)).status, "checkin");
  for (const p of people) await ev.checkIn(p, id);
  await assert.rejects(chathab.quickMatch(people[0]), code("CHATHAB_IN_EVENT"));
  await assert.rejects(chathab.createRoom(people[1], { visibility: "solo", bots: 1 }), code("CHATHAB_IN_EVENT"));
  await startNow(id);
  await ev.runChathabEventsDue();
  assert.equal((await eventRow(id)).status, "active");
  await ev.runChathabEventsDue();
  view = await ev.eventView(people[0], id);
  assert.equal(view.rounds.length, 1);
  assert.deepEqual(view.rounds[0].tables.map((t) => t.players.length), [3, 3, 3]);
  assert.ok(view.rounds[0].tables.every((t) => t.live && t.roomId));
  assert.equal(view.rounds[0].label, "الجولة 1");
  assert.equal(view.currentRound, "الجولة 1");
  assert.ok(view.myRoomId);
  const snap = await chathab.snapshot(people[0], view.myRoomId);
  assert.equal(snap.room.visibility, "cup");
  assert.equal(snap.room.eventId, id);
  assert.equal(snap.monitored, true);
  assert.ok(snap.seats.every((s) => !s.isBot));
  await assert.rejects(ev.register(await user(), id), code("CHATHAB_EVENT_CLOSED"));
  await assert.rejects(ev.unregister(people[0], id), code("CHATHAB_EVENT_STARTED"));
  const told = `SELECT COUNT(*)::int n FROM app_notification WHERE type='chathab_event' AND title LIKE '%طاولتك بدأت%'`;
  for (let i = 0; i < 100 && (await q(told)).rows[0].n < 9; i += 1) await new Promise((r) => setTimeout(r, 50));
  assert.equal((await q(told)).rows[0].n, 9);

  // Round one ends; the final waits three minutes, then three play it.
  for (const r of await liveRooms(id)) await finish(r);
  await ev.runChathabEventsDue();
  view = await ev.eventView(people[0], id);
  assert.equal(view.rounds.length, 2);
  assert.equal(view.rounds[1].label, "النهائي");
  assert.equal(view.rounds[1].tables[0].players.length, 3);
  assert.ok(view.rounds[1].tables[0].startsInMs > 170_000);
  const finalists = view.rounds[1].tables[0].players.map((p) => p.slot);
  assert.deepEqual(finalists, view.rounds[0].tables.map((t) => t.winnerSlot));
  const done = await playEvent(id);
  assert.equal(done.status, "completed");
  const champ = Number(done.winner_user_id);
  assert.ok(people.includes(champ));
  view = await ev.eventView(champ, id);
  assert.equal(view.event.me.champion, true);
  assert.equal(view.rounds[1].tables[0].winnerSlot, view.event.me.slot);
  assert.equal((await chathab.getProfile(champ)).items.crown.find((i) => i.id === "champ").unlocked, true);
  await chathab.equip(champ, { kind: "crown", id: "champ" });
  const out = (await q(`SELECT COUNT(*)::int n FROM chathab_event_player WHERE event_id=$1 AND out`, [id])).rows[0].n;
  assert.equal(out, 8);
  // Out of the event: free again.
  await chathab.createRoom(champ, { visibility: "solo", bots: 1 });
  assert.equal((await chathab.home(champ)).event.id, id);
});

test("tournament tables: walking out is out, a no-show is out, time up makes the next call the last", async () => {
  const [a, b, c] = await users(3);
  const id = await ready([a, b, c], { maxPlayers: 4 });
  await ev.runChathabEventsDue();
  const [roomId] = await liveRooms(id);
  assert.ok(roomId);
  await chathab.leaveRoom(a, roomId);
  let r = await room(roomId);
  assert.equal(r.status, "active");
  const seatA = (await seatRows(roomId)).find((s) => Number(s.user_id) === a);
  assert.equal(seatA.gone, true);
  assert.equal(r.state.out[seatA.seat], true);
  assert.equal(r.state.drunk[seatA.seat], 0, "walking out is not a drink");
  assert.equal(await chathab.activeRoomId({ query: q }, a), null);
  assert.equal((await chathab.snapshot(a, roomId)).seats[seatA.seat].out, true);

  // A no-show: never acted, not looking, three minutes in.
  const ghost = (await seatRows(roomId)).find((s) => !s.gone);
  await q(`UPDATE chathab_room SET state=jsonb_set(state,'{played}','{}') WHERE id=$1`, [roomId]);
  await q(`UPDATE chathab_seat SET last_seen_at=NOW()-INTERVAL '1 minute' WHERE room_id=$1 AND seat=$2`, [roomId, ghost.seat]);
  await ev.runChathabEventsDue();
  assert.equal((await room(roomId)).status, "active", "not before three minutes");
  await q(`UPDATE chathab_event_table SET started_at=NOW()-INTERVAL '4 minutes' WHERE room_id=$1`, [roomId]);
  await q(`UPDATE chathab_room SET state=jsonb_set(state,'{played}',$2::jsonb) WHERE id=$1`,
    [roomId, JSON.stringify({ [String(3 - ghost.seat - seatA.seat)]: true })]);
  await ev.runChathabEventsDue();
  r = await room(roomId);
  assert.equal(r.status, "completed");
  const winner = (await seatRows(roomId)).find((s) => s.seat === r.winner_seat);
  assert.equal(Number(winner.user_id), [b, c].find((u) => u !== Number(ghost.user_id)));
  const done = await playEvent(id);
  assert.equal(Number(done.winner_user_id), Number(winner.user_id));

  const [d, e] = await users(2);
  const id2 = await ready([d, e], { maxPlayers: 4, matchMinutes: 5 });
  await ev.runChathabEventsDue();
  const [r2] = await liveRooms(id2);
  await q(`UPDATE chathab_room SET state=jsonb_set(state,'{played}','{"0":true,"1":true}') WHERE id=$1`, [r2]);
  await q(`UPDATE chathab_event_table SET deadline_at=NOW()-INTERVAL '1 second' WHERE room_id=$1`, [r2]);
  await ev.runChathabEventsDue();
  assert.equal((await room(r2)).state.finalRound, true);
  assert.equal((await chathab.snapshot(d, r2)).game.lastRound, true);
  assert.equal((await ev.eventView(d, id2)).rounds[0].tables[0].lastRound, true);
  // Far over time: the fewest glasses drunk decide now.
  await q(`UPDATE chathab_room SET state=jsonb_set(jsonb_set(state,'{drunk}','[4,1]'),'{out}','[false,false]') WHERE id=$1`, [r2]);
  const bracket = await ev.eventView(d, id2);
  assert.deepEqual(bracket.rounds[0].tables[0].players.map((p) => [p.drunk, p.out]), [[4, false], [1, false]]);
  assert.ok(bracket.rounds[0].tables[0].players.every((p) => !("lives" in p)));
  assertNoTray(bracket, "bracket");
  await q(`UPDATE chathab_event_table SET deadline_at=NOW()-INTERVAL '7 minutes' WHERE room_id=$1`, [r2]);
  await ev.runChathabEventsDue();
  const ended = await room(r2);
  assert.equal(ended.status, "completed");
  assert.equal(ended.winner_seat, 1);
  assert.equal(Number((await playEvent(id2)).winner_user_id), Number((await seatRows(r2))[1].user_id));
});

test("tournament tables: someone already out can leave without resetting the clock, and talks from the stands", async () => {
  const [a, b, c] = await users(3);
  const id = await ready([a, b, c], { maxPlayers: 4 });
  await ev.runChathabEventsDue();
  const [roomId] = await liveRooms(id);
  const seatA = (await seatRows(roomId)).find((s) => Number(s.user_id) === a);
  await q(`UPDATE chathab_room SET state=jsonb_set(state,ARRAY['out',$2::text],'true'),due_at=NOW()+INTERVAL '10 minutes' WHERE id=$1`,
    [roomId, String(seatA.seat)]);
  const before = (await room(roomId)).due_at.getTime();
  await chathab.leaveRoom(a, roomId);
  const after = await room(roomId);
  assert.equal(after.status, "active");
  assert.equal(after.due_at.getTime(), before, "the turn's clock keeps running");
  assert.equal((await seatRows(roomId)).find((s) => s.seat === seatA.seat).gone, true);
  // Gone from the table: phrases only, no reactions.
  await assert.rejects(chathab.chat(a, roomId, { text: "هلا" }), code("CHATHAB_CHAT_PHRASES_ONLY"));
  await chathab.chat(a, roomId, { phrase: "nice" });
  await assert.rejects(chathab.react(a, roomId, { reaction: "clap" }), code("CHATHAB_NOT_PLAYING"));
});

test("tournament tables nobody played send nobody through; one who played beats an absent winner", async () => {
  const [a, b] = await users(2);
  const id = await ready([a, b], { maxPlayers: 4 });
  await ev.runChathabEventsDue();
  const [roomId] = await liveRooms(id);
  // Both absent: the bots played their turns until the room was closed.
  await q(`UPDATE chathab_room SET status='cancelled',due_at=NULL,state=jsonb_set(state,'{played}','{}') WHERE id=$1`, [roomId]);
  await ev.runChathabEventsDue();
  const e = await eventRow(id);
  assert.equal(e.status, "cancelled");
  assert.equal(e.winner_user_id, null);
  assert.equal((await ev.eventView(a, id)).rounds[0].tables[0].winnerSlot, ev.NO_WINNER);
  assert.ok((await ev.eventView(a, id)).players.every((p) => p.out));

  const [c, d] = await users(2);
  const id2 = await ready([c, d], { maxPlayers: 4 });
  await ev.runChathabEventsDue();
  const [r2] = await liveRooms(id2);
  // Seat 1 "won" on autopilot; seat 0 really played.
  await q(`UPDATE chathab_room SET status='completed',winner_seat=1,due_at=NULL,state=jsonb_set(state,'{played}','{"0":true}') WHERE id=$1`, [r2]);
  await ev.runChathabEventsDue();
  const e2 = await eventRow(id2);
  assert.equal(e2.status, "completed");
  assert.equal(Number(e2.winner_user_id), Number((await seatRows(r2))[0].user_id));

  // A closed table without a winner: whoever is still in with the fewest glasses goes through.
  const [f, g, h] = await users(3);
  const id3 = await ready([f, g, h], { maxPlayers: 4 });
  await ev.runChathabEventsDue();
  const [r3] = await liveRooms(id3);
  await q(`UPDATE chathab_room SET status='cancelled',due_at=NULL,state=state||$2::jsonb WHERE id=$1`,
    [r3, JSON.stringify({ played: { 0: true, 1: true, 2: true }, drunk: [1, 3, 0], out: [false, false, true] })]);
  await ev.runChathabEventsDue();
  const e3 = await eventRow(id3);
  assert.equal(e3.status, "completed");
  assert.equal(Number(e3.winner_user_id), Number((await seatRows(r3))[0].user_id), "seat 2 drank least but is out");
});

test("too few at check-in cancels; check-in needs a free player; admin input is validated", async () => {
  const [a] = await users(1);
  const id = await ready([a], { maxPlayers: 4 });
  assert.equal((await eventRow(id)).status, "cancelled");

  const [b, c] = await users(2);
  const id2 = await event({ maxPlayers: 4 });
  await ev.register(b, id2);
  const casual = await chathab.createRoom(b, { visibility: "private" });
  await openCheckIn(id2);
  await ev.runChathabEventsDue();
  await assert.rejects(ev.checkIn(b, id2), code("CHATHAB_ALREADY_PLAYING"));
  await chathab.leaveRoom(b, casual.room.id);
  await ev.checkIn(b, id2);
  await assert.rejects(ev.checkIn(c, id2), code("CHATHAB_EVENT_NOT_REGISTERED"));
  await ev.adminCancel(id2);
  await assert.rejects(ev.adminCancel(id2), code("CHATHAB_EVENT_CLOSED"));

  const admin = await user("Admin");
  await assert.rejects(ev.adminCreate(admin, { title: "x", startsAt: soon() }), code("VALIDATION_ERROR"));
  await assert.rejects(ev.adminCreate(admin, { title: "بطولة", startsAt: soon(), maxPlayers: 200 }), code("VALIDATION_ERROR"));
  const { event: made } = await ev.adminCreate(admin, { title: "بطولة الجمعة", startsAt: soon(), maxPlayers: 32 });
  assert.equal(made.rules.matchMinutes, 15);
  const { event: edited } = await ev.adminUpdate(made.id, { prize: "كارت", matchMinutes: 10 });
  assert.equal(edited.prize, "كارت");
  assert.equal(edited.rules.matchMinutes, 10);
  const sent = await ev.adminAnnounce(made.id);
  assert.ok(sent.notified >= 1);
  await assert.rejects(ev.adminAnnounce(made.id), code("CHATHAB_EVENT_ANNOUNCE_LIMIT"));
  await q(`UPDATE app_user SET phone_verified_at=NULL WHERE id=$1`, [c]);
  await ev.adminUpdate(made.id, { requireVerified: true });
  await assert.rejects(ev.register(c, made.id), code("CHATHAB_EVENT_PHONE_REQUIRED"));
});

test("the worker runs a whole event by itself and goes quiet afterwards", async () => {
  const people = await users(4);
  const id = await ready(people, { maxPlayers: 4 });
  for (let i = 0; i < 30; i += 1) {
    await rush(id);
    await chathabPass();
    if ((await eventRow(id)).status === "completed") break;
    for (const r of await liveRooms(id)) await finish(r);
  }
  assert.equal((await eventRow(id)).status, "completed");
  await closeLobbies();
  await q(`UPDATE chathab_event SET status='cancelled' WHERE status IN ('open','checkin','active')`);
  await chathabPass();
  const pass = await chathabPass();
  assert.notEqual(pass.nextDueMs, 0);
});

test("migration 257 applies twice", async () => {
  const sql = await fs.readFile("sql/257_chathab.sql", "utf8");
  for (const part of sql.split("-- @SPLIT")) {
    if (part.trim()) await q(`BEGIN; ${part} COMMIT;`);
  }
});

// ---- HTTP

function monitorApp(adminId) {
  const app = express();
  app.use(express.json());
  app.use((req, _res, next) => { req.userId = adminId; next(); });
  app.use(gamesMonitorRouter);
  app.use((error, _req, res, _next) => res.status(error.status || 500).json({ message: error.message, details: error.details }));
  return app;
}
async function listenOn(app, t) {
  const server = app.listen(0, "127.0.0.1");
  await new Promise((resolve) => server.once("listening", resolve));
  t.after(() => server.close());
  return `http://127.0.0.1:${server.address().port}`;
}

test("HTTP: player endpoints answer and refuse bad input", async (t) => {
  await closeLobbies();
  await q(`UPDATE chathab_event SET status='cancelled' WHERE status IN ('open','checkin','active')`);
  const [me] = await users(1);
  const app = express();
  app.use(express.json());
  app.use((req, _res, next) => { req.userId = me; next(); });
  app.use(chathabRouter);
  app.use("/admin", chathabAdminRouter);
  app.use((error, _req, res, _next) => res.status(error.status || 500).json({ message: error.message, details: error.details }));
  const base = await listenOn(app, t);
  const call = async (method, p, body) => {
    const r = await fetch(base + p, { method, headers: { "content-type": "application/json" }, body: body ? JSON.stringify(body) : undefined });
    return [r.status, await r.json()];
  };
  const [, home] = await call("GET", "/home");
  assert.deepEqual(Object.keys(home).sort(), ["activeRoomId", "event", "items", "live", "profile"]);
  assert.equal((await call("POST", "/rooms", { visibility: "solo", bots: 5 }))[0], 400);
  assert.equal((await call("POST", "/rooms", { visibility: "cup" }))[0], 400);
  const [st, made] = await call("POST", "/rooms", { visibility: "solo", bots: 3 });
  assert.equal(st, 200);
  const rid = made.room.id;
  assert.equal((await call("POST", `/rooms/${rid}/play`, { cardIds: ["c0"], commandId: "x" }))[0], 400);
  assert.equal((await call("POST", `/rooms/${rid}/play`, { cardIds: ["c0", "c1", "c2", "c3"], commandId: cmd() }))[0], 400);
  assert.equal((await call("POST", `/rooms/${rid}/play`, { cardIds: ["d1"], commandId: cmd() }))[0], 400);
  assert.equal((await call("POST", `/rooms/${rid}/call`, {}))[0], 400);
  assert.equal((await call("POST", `/rooms/${rid}/chat`, {}))[0], 400);
  assert.equal((await call("POST", `/rooms/${rid}/chat`, { text: "a".repeat(121) }))[0], 400);
  assert.equal((await call("POST", `/rooms/${rid}/chat`, { text: "هلا", phrase: "luck" }))[0], 400);
  assert.deepEqual((await call("POST", `/rooms/${rid}/chat`, { text: "  هلا   بالحجي  " }))[1].ok, true);
  assert.equal((await call("GET", `/rooms/${rid}`))[1].messages.at(-1).body, "هلا بالحجي");
  assert.equal((await call("POST", `/rooms/${rid}/report`, { reason: "x" }))[0], 400);
  assert.equal((await call("GET", "/rooms/abc"))[0], 400);
  assert.equal((await call("GET", "/rooms/999999999"))[0], 404);
  assert.equal((await call("GET", `/rooms/${rid}/watch`))[0], 404);
  assert.equal((await call("POST", `/rooms/${rid}/react`, { reaction: "nope" }))[0], 400);
  assert.equal((await call("POST", `/rooms/${rid}/look`, { yaw: "0.2", pitch: 0 }))[0], 400);
  assert.equal((await call("POST", `/rooms/${rid}/look`, { yaw: 0.2 }))[0], 400);
  const [lookStatus, looked] = await call("POST", `/rooms/${rid}/look`, { yaw: 0.33, pitch: -0.12 });
  assert.equal(lookStatus, 200);
  assert.deepEqual(looked, { ok: true, seat: 0, yaw: 0.35, pitch: -0.1 });
  assert.equal((await call("GET", `/rooms/${rid}`))[1].seats[0].look.yaw, 0.35);
  assert.equal((await call("PUT", "/look", { kind: "hat", id: "maslaki" }))[1].message, "CHATHAB_ITEM_LOCKED");
  assert.ok(Array.isArray((await call("GET", "/live"))[1].tables));
  const [, again] = await call("POST", "/quick", {});
  assert.equal(again.room.id, rid, "already at a table");
  assert.equal((await call("POST", `/rooms/${rid}/again`))[1].message, "CHATHAB_ROOM_STARTED");
  assert.equal((await call("POST", `/rooms/${rid}/leave`))[0], 200);
  // Tournaments.
  const [, ev1] = await call("POST", "/admin/events", { title: "بطولة HTTP", startsAt: soon(), maxPlayers: 8 });
  assert.equal((await call("POST", "/admin/events", { title: "" }))[0], 400);
  assert.equal((await call("PATCH", "/admin/events/abc", {}))[0], 400);
  const [, list] = await call("GET", "/events");
  assert.ok(list.events.some((e) => e.id === ev1.event.id));
  const [, reg] = await call("POST", `/events/${ev1.event.id}/register`);
  assert.equal(reg.event.me.registered, true);
  assert.equal(reg.players[0].me, true);
  assert.equal((await call("POST", `/events/${ev1.event.id}/checkin`))[1].message, "CHATHAB_EVENT_NOT_CHECKIN");
  assert.equal((await call("GET", "/home"))[1].event.id, ev1.event.id);
  assert.equal((await call("POST", `/admin/events/${ev1.event.id}/cancel`))[0], 200);
});

test("HTTP monitor: game cards, events, the bracket, a live table with chat originals and reports, mute", async (t) => {
  const [admin, a, b, c] = await users(4);
  const id = await ready([a, b, c], { maxPlayers: 4 });
  await ev.runChathabEventsDue();
  const [roomId] = await liveRooms(id);
  const said = await chathab.chat(a, roomId, { text: "يا حمار" });
  await chathab.report(b, roomId, { messageId: said.messageId, reason: "سب" });
  const base = await listenOn(monitorApp(admin), t);
  const get = async (p) => { const r = await fetch(base + p); return [r.status, await r.json()]; };
  const post = async (p, body = {}) => {
    const r = await fetch(base + p, { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify(body) });
    return [r.status, await r.json()];
  };
  const logged = [];
  const info = console.info;
  console.info = (line) => logged.push(line);
  t.after(() => { console.info = info; });

  const [, cards] = await get("/games");
  assert.deepEqual(cards.games.map((g) => g.game), ["domino", "chathab", "knowledge"]);
  const card = cards.games.find((g) => g.game === "chathab");
  assert.ok(card.liveTables >= 1 && card.activeEvents >= 1);
  assert.equal(card.title, "چاي وچذب");
  assertNoTray(cards, "monitor cards");
  assert.equal((await get("/chess/events"))[0], 404);
  const [, list] = await get("/chathab/events");
  assert.ok(list.events.some((e) => e.id === id && e.status === "active"));
  assert.ok(list.events.length <= 30);
  const [, bracket] = await get(`/chathab/events/${id}`);
  assert.equal(bracket.event.me, undefined);
  assert.ok(bracket.players.every((p) => !("me" in p)));
  assert.equal(bracket.rounds[0].tables[0].roomId, roomId);
  assert.equal(bracket.rounds[0].tables[0].live, true);
  assertNoTray(bracket, "monitor bracket");
  assertNoTray(list, "monitor events");
  const [, liveList] = await get("/chathab/live");
  assertNoTray(liveList, "monitor live");
  assert.ok(liveList.tables.some((x) => x.roomId === roomId));
  const [st, table] = await get(`/chathab/rooms/${roomId}`);
  assert.equal(st, 200);
  assertNoTray(table, "monitor table");
  assert.ok(Array.isArray((await room(roomId)).state.sourAt), "the server has the trays");
  assert.ok(table.seats.every((s) => Number.isInteger(s.drunk) && !("lives" in s)));
  assert.equal(table.watching, true);
  assert.deepEqual(table.game.hand, []);
  assert.equal(table.watchers, 0, "moderators are not counted as watchers");
  assert.equal(table.chat.length, 1);
  assert.equal(table.chat[0].flagged, true);
  assert.equal(table.chat[0].original, "يا حمار");
  assert.ok(!table.messages[0].body.includes("حمار"));
  assert.equal(table.reports.length, 1);
  assert.equal(table.reports[0].reportedUserId, a);
  const hands = (await room(roomId)).state.hands.flat();
  assert.ok(hands.every((card) => !JSON.stringify(table).includes(`"${card}"`)));
  assert.equal((await post(`/chathab/rooms/${roomId}/mute`, { userId: a, minutes: 9999 }))[0], 400);
  assert.equal((await post(`/chathab/rooms/${roomId}/mute`, { userId: admin, minutes: 5 }))[0], 404);
  const [, muted] = await post(`/chathab/rooms/${roomId}/mute`, { userId: a, minutes: 30 });
  assert.equal(muted.ok, true);
  await ageChat(a);
  await assert.rejects(chathab.chat(a, roomId, { phrase: "nice" }), code("CHATHAB_CHAT_MUTED"));
  assert.equal((await get(`/chathab/rooms/${roomId}`))[1].muted[0].userId, a);
  await post(`/chathab/rooms/${roomId}/mute`, { userId: a, minutes: 0 });
  await chathab.chat(a, roomId, { phrase: "nice" });
  assert.equal((await post(`/chathab/reports/${table.reports[0].id}/resolve`))[0], 200);
  assert.ok((await get(`/chathab/rooms/${roomId}`))[1].reports[0].resolvedAt);
  // A private table opens to moderators only once it was reported.
  const priv = await chathab.createRoom(admin, { visibility: "private" });
  assert.equal((await get(`/chathab/rooms/${priv.room.id}`))[1].message, "CHATHAB_MONITOR_FORBIDDEN");
  // Reported: the reports and the reported message only, no table, no whole chat, no listening.
  const [friend] = await users(1);
  await chathab.joinRoom(friend, priv.room.inviteCode);
  await chathab.chat(admin, priv.room.id, { text: "هلا بيكم" });
  const rude = await chathab.chat(friend, priv.room.id, { text: "يا حمار" });
  await chathab.report(admin, priv.room.id, { messageId: rude.messageId, reason: "سب" });
  const [pst, ptable] = await get(`/chathab/rooms/${priv.room.id}`);
  assert.equal(pst, 200);
  assert.equal(ptable.reportOnly, true);
  assert.deepEqual(ptable.chat.map((m) => m.id), [rude.messageId]);
  assert.equal(ptable.chat[0].original, "يا حمار");
  assert.deepEqual(ptable.messages, []);
  assert.deepEqual(ptable.game, {});
  assert.ok(ptable.seats.every((s) => !("lives" in s) && !("drunk" in s)));
  assertNoTray(ptable, "report-only table");
  assert.ok(!JSON.stringify(ptable).includes("هلا بيكم"));
  assert.equal(ptable.reports.length, 1);
  assert.equal(table.reportOnly, false);
  assert.equal((await post(`/chathab/rooms/${priv.room.id}/listen`))[0], 403);
  await chathab.leaveRoom(friend, priv.room.id);
  await chathab.leaveRoom(admin, priv.room.id);
  // Domino: the same cards, events and a watcher's table.
  const [, dEvents] = await get("/domino/events");
  assert.ok(Array.isArray(dEvents.events));
  const { event: dEvent } = await dominoEvents.adminCreate(admin, { title: "دومينو المراقبة", startsAt: soon(), maxPlayers: 4 });
  const [, dView] = await get(`/domino/events/${dEvent.id}`);
  assert.equal(dView.event.id, dEvent.id);
  assert.equal(dView.event.me, undefined);
  await dominoEvents.adminCancel(dEvent.id);
  const dRoom = await domino.quickMatch(c, { mode: "duel", target: 51, botLevel: 1 });
  const [dst, dTable] = await get(`/domino/rooms/${dRoom.room.id}`);
  assert.equal(dst, 200);
  assert.equal(dTable.watching, true);
  assert.equal(dTable.chat, undefined);
  await domino.leaveRoom(c, dRoom.room.id);
  const solo = await domino.createRoom(b, { mode: "duel", visibility: "solo", target: 51, botLevel: 1 });
  assert.equal((await get(`/domino/rooms/${solo.room.id}`))[0], 404);
  await domino.leaveRoom(b, solo.room.id);
  // Nothing about a tray reaches the logs either.
  assertNoTray(logged.join(" "), "logs");
  const lines = logged.flatMap((l) => { try { return [JSON.parse(l)]; } catch { return []; } })
    .filter((l) => l.event === "admin_game_monitor");
  assert.ok(lines.some((l) => l.action === "view_room" && l.roomId === roomId && l.adminId === admin));
  assert.ok(lines.some((l) => l.action === "mute" && l.userId === a));
});
