import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import test from "node:test";

import { pool, q } from "../config/db.js";
import * as chathabEvents from "../modules/games/chathab.event.js";
import * as ev from "../modules/games/domino.event.js";
import * as rules from "../modules/games/domino.logic.js";
import * as domino from "../modules/games/domino.service.js";
import { dominoTalkOpen, dominoVoiceAllowed } from "../modules/games/domino.voice.js";
import * as knowledge from "../modules/games/knowledge.service.js";
import * as monitor from "../modules/games/games.monitor.js";
import * as t from "../modules/games/tournaments.js";

const created = [];
async function user(name = "Tournament QA") {
  const key = randomUUID().replaceAll("-", "").slice(0, 18);
  const r = await q(
    `INSERT INTO app_user(full_name,phone,pin_hash,block,building_number,apartment,username,role,phone_verified_at)
     VALUES($2,$1,'x','A','1','1',$1,'user',NOW()) RETURNING id`,
    [key, `${name} ${created.length + 1}`]
  );
  created.push(Number(r.rows[0].id));
  return created.at(-1);
}
const users = (n, name) => Promise.all(Array.from({ length: n }, () => user(name)));
const code = (c) => (e) => e.message === c;
const cmd = () => randomUUID();
const later = () => new Date(Date.now() + 3 * 3600_000).toISOString();
const hostActor = (userId) => ({ userId, isAdmin: false });

test.after(async () => {
  await q(`DELETE FROM game_tournament_invite`);
  await q(`DELETE FROM domino_event`);
  await q(`DELETE FROM chathab_event`);
  await q(`DELETE FROM maslaki_quiz_event WHERE host_user_id IS NOT NULL`);
  await q(`DELETE FROM app_user WHERE id=ANY($1::bigint[])`, [created]);
  await pool.end();
});

// ---- domino helpers (as in domino.event.db.test.js)
const eventRow = async (id) => (await q(`SELECT * FROM domino_event WHERE id=$1`, [id])).rows[0];
const room = async (id) => (await q(`SELECT * FROM domino_room WHERE id=$1`, [id])).rows[0];
const openCheckIn = (id) => q(`UPDATE domino_event SET starts_at=NOW()+INTERVAL '1 minute' WHERE id=$1`, [id]);
const startNow = (id) => q(`UPDATE domino_event SET starts_at=NOW()-INTERVAL '1 second' WHERE id=$1`, [id]);
const rush = (id) => q(`UPDATE domino_event_match SET starts_at=NOW() WHERE event_id=$1 AND starts_at>NOW()`, [id]);
const talkOver = async (id) => {
  await q(`UPDATE domino_room SET due_at=NOW() WHERE event_id=$1 AND status='lobby'`, [id]);
  await domino.runDominoDue();
};
// A new match may still be in its talk minute: end it, then list the tables in play.
const liveRooms = async (id) => (await talkOver(id), await q(
  `SELECT m.room_id FROM domino_event_match m JOIN domino_room r ON r.id=m.room_id
    WHERE m.event_id=$1 AND m.winner_slot IS NULL AND r.status='active' ORDER BY 1`, [id]
)).rows.map((r) => Number(r.room_id));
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
  for (let i = 0; i < 4000; i += 1) if (await step(id)) return room(id);
  throw new Error("game did not finish");
}
const nearEnd = (roomId) => q(
  `UPDATE domino_room SET state=jsonb_set(state,'{scores}',to_jsonb(ARRAY[target-1,target-1])) WHERE id=$1`, [roomId]);

// ---- tests

test("teams of two: chosen partners stay together, the rest are paired by lot, an odd one waits", () => {
  const partner = new Map([[1, 2], [2, 1], [3, 9], [4, null], [5, 6], [6, 7]]);
  const teams = ev.formTeams([1, 2, 3, 4, 5, 6, 7], partner, (n) => n - 1);
  assert.deepEqual(teams[0], [1, 2]);
  assert.equal(teams.length, 3);
  const placed = teams.flat();
  assert.equal(new Set(placed).size, 6);
  assert.ok(placed.includes(1) && placed.includes(2));
});

test("only hosts create tournaments; an admin grants and revokes; search by name or number", async () => {
  const [admin, host, someone] = await users(3, "Host QA");
  await assert.rejects(t.createEvent(hostActor(host), "domino", { title: "بطولة", startsAt: later() }), code("TOURNAMENT_HOST_REQUIRED"));
  await t.grantHost(admin, host, "منظم البسماية");
  assert.equal((await t.myStatus(host)).isHost, true);
  assert.equal((await t.listHosts()).hosts.some((h) => h.userId === host), true);
  const byId = await t.searchUsers(String(someone), host);
  assert.equal(byId.users[0].userId, someone);
  assert.ok(!("phone" in byId.users[0]));
  const byName = await t.searchUsers("Host QA", host);
  assert.ok(byName.users.some((u) => u.userId === someone));
  assert.ok(!byName.users.some((u) => u.userId === host), "never yourself");
  assert.deepEqual((await t.searchUsers("x", host)).users, []);
  await t.revokeHost(host);
  assert.equal((await t.myStatus(host)).isHost, false);
});

test("invite-only: nobody gets in alone; an invitation is accepted or declined; added by number at once", async () => {
  const [admin, host, a, b, c, stranger] = await users(6, "Invite QA");
  await t.grantHost(admin, host);
  const made = await t.createEvent(hostActor(host), "domino", { title: "دوري الجيران", startsAt: later(), maxPlayers: 8, teamSize: 2 });
  const id = made.event.id;
  assert.equal(made.event.inviteOnly, true);
  assert.equal(made.event.teamSize, 2);
  // Hidden from those who were not asked; nobody registers alone.
  assert.equal((await ev.listEvents(stranger)).events.some((e) => e.id === id), false);
  await assert.rejects(ev.eventView(stranger, id), code("DOMINO_EVENT_NOT_FOUND"));
  await assert.rejects(ev.register(stranger, id), code("DOMINO_EVENT_INVITE_ONLY"));
  // Another host's event is not yours.
  const [other] = await users(1);
  await t.grantHost(admin, other);
  await assert.rejects(t.addPlayer(hostActor(other), "domino", id, a), code("TOURNAMENT_NOT_YOURS"));

  await t.addPlayer(hostActor(host), "domino", id, a);
  await t.invite(hostActor(host), "domino", id, b);
  await t.invite(hostActor(host), "domino", id, c);
  assert.equal((await t.myStatus(b)).pendingInvites, 1);
  assert.equal((await ev.listEvents(b)).events.some((e) => e.id === id), true, "an invitee sees it");
  const [inv] = (await t.myInvites(b)).invites;
  assert.equal(inv.eventId, id);
  assert.equal(inv.game, "domino");
  assert.equal((await t.respond(b, inv.id, true)).status, "accepted");
  const cInv = (await t.myInvites(c)).invites[0];
  assert.equal((await t.respond(c, cInv.id, false)).status, "declined");
  await assert.rejects(ev.register(c, id), code("DOMINO_EVENT_INVITE_ONLY"));
  const view = await t.hostView(hostActor(host), "domino", id);
  assert.deepEqual(view.players.map((p) => p.userId).sort(), [a, b].sort());
  assert.equal(view.invites.find((x) => x.userId === c).status, "declined");
  // Partners: chosen together, or by the host.
  await ev.choosePartner(a, id, b);
  await ev.choosePartner(b, id, a);
  assert.equal((await ev.eventView(a, id)).event.me.partnerUserId, b);
  await t.pair(hostActor(host), "domino", id, a, null);
  assert.equal((await ev.eventView(a, id)).event.me.partnerUserId, null);
  await t.removePlayer(hostActor(host), "domino", id, b);
  assert.equal((await t.hostView(hostActor(host), "domino", id)).players.length, 1);
  assert.equal((await t.listHosted(hostActor(host))).events.some((e) => e.id === id && e.game === "domino"), true);
  await t.cancelEvent(hostActor(host), "domino", id);
  assert.equal((await eventRow(id)).status, "cancelled");
});

test("40 people, domino 2 v 2: twenty teams, a talk minute with ready and voice, played to one champion team", async () => {
  const [admin, host] = await users(2, "Host");
  const people = await users(40, "لاعب");
  await t.grantHost(admin, host);
  const { event: e } = await t.createEvent(hostActor(host), "domino", {
    title: "بطولة الـ40", startsAt: later(), maxPlayers: 40, teamSize: 2, target: 31, finalTarget: 31,
  });
  for (const p of people) await t.addPlayer(hostActor(host), "domino", e.id, p);
  await t.pair(hostActor(host), "domino", e.id, people[0], people[1]);
  await openCheckIn(e.id);
  await ev.runEventsDue();
  for (const p of people) await ev.checkIn(p, e.id);
  await startNow(e.id);
  await ev.runEventsDue();
  const started = await eventRow(e.id);
  assert.equal(started.status, "active");
  assert.equal(started.size, 32);
  const placed = (await q(`SELECT user_id,slot,team_seat FROM domino_event_player WHERE event_id=$1 AND slot IS NOT NULL`, [e.id])).rows;
  assert.equal(placed.length, 40);
  assert.equal(new Set(placed.map((p) => p.slot)).size, 20, "twenty teams");
  const slotOf = (id) => placed.find((p) => Number(p.user_id) === id).slot;
  assert.equal(slotOf(people[0]), slotOf(people[1]), "the host's pair plays together");

  // First round: 12 byes go through, 4 tables of four people in a talk minute.
  await ev.runEventsDue();
  const view = await ev.eventView(people[0], e.id);
  assert.equal(view.rounds.length, 5);
  const firsts = view.rounds[0].matches;
  assert.equal(firsts.filter((m) => m.walkover).length, 12);
  const live = firsts.filter((m) => m.live);
  assert.equal(live.length, 4);
  assert.ok(live.every((m) => m.a.name.includes(" و") && m.b.name.includes(" و")), "teams are named after both");
  const lobby = await room(live[0].roomId);
  assert.equal(lobby.status, "lobby");
  assert.equal(lobby.mode, "pairs");
  const seats = (await q(`SELECT * FROM domino_seat WHERE room_id=$1 ORDER BY seat`, [lobby.id])).rows;
  assert.equal(seats.length, 4);
  assert.ok(seats.every((s) => s.user_id), "four people, no bots");
  assert.equal(seats[0].user_id && slotOf(Number(seats[0].user_id)), slotOf(Number(seats[2].user_id)), "partners sit opposite");
  assert.equal(dominoTalkOpen(lobby), true);
  // Moderators see tables in their talk minute too.
  assert.ok((await monitor.gameLive("domino")).tables.some((x) => x.roomId === Number(lobby.id)));
  assert.equal((await monitor.gameEvent("domino", e.id)).rounds[0].matches.filter((m) => m.live).length, 4);
  assert.equal(dominoVoiceAllowed(lobby, seats), true);
  const snap = await domino.snapshot(Number(seats[0].user_id), lobby.id);
  assert.equal(snap.talk.open, true);
  assert.ok(snap.talk.endsInMs > 50_000, "a minute to talk");
  // Everyone ready: the deal comes after a short beat.
  for (const s of seats) await domino.ready(Number(s.user_id), lobby.id);
  const after = await room(lobby.id);
  assert.ok(new Date(after.due_at).getTime() - Date.now() < 4000);
  // "Always ready" counts as ready from the start.
  await domino.setAlwaysReady(Number(seats[1].user_id), true);
  const snap2 = await domino.snapshot(Number(seats[1].user_id), lobby.id);
  assert.equal(snap2.talk.alwaysReady, true);
  await domino.setAlwaysReady(Number(seats[1].user_id), false);

  // While tiles move the table is closed to voice; between hands it opens again.
  await talkOver(e.id);
  const playing = await room(lobby.id);
  assert.equal(playing.status, "active");
  assert.equal(dominoTalkOpen(playing), false);
  assert.equal((await domino.snapshot(Number(seats[0].user_id), lobby.id)).talk.open, false);
  for (let i = 0; i < 2000; i += 1) {
    const r = await room(lobby.id);
    if (r.state.phase !== "playing") break;
    await step(lobby.id);
  }
  const between = await room(lobby.id);
  if (between.status === "active" && between.state.phase === "round_over") {
    assert.equal(dominoTalkOpen(between), true);
    const left = new Date(between.due_at).getTime() - Date.now();
    assert.ok(left > 10_000 && left <= 15_500, `a 15-second talk between hands, got ${left}ms`);
  }

  // The whole event, to one champion team.
  for (let i = 0; i < 120; i += 1) {
    await rush(e.id);
    await ev.runEventsDue();
    await talkOver(e.id);
    const row = await eventRow(e.id);
    if (["completed", "cancelled"].includes(row.status)) break;
    for (const r of await liveRooms(e.id)) {
      await nearEnd(r);
      await finish(r);
    }
  }
  const done = await eventRow(e.id);
  assert.equal(done.status, "completed");
  const champions = placed.filter((p) => p.slot === done.winner_slot).map((p) => Number(p.user_id));
  assert.equal(champions.length, 2);
  const out = await q(`SELECT user_id FROM domino_event_player WHERE event_id=$1 AND NOT out`, [e.id]);
  assert.deepEqual(out.rows.map((r) => Number(r.user_id)).sort(), champions.sort());
  const xp = await q(`SELECT xp FROM domino_profile WHERE user_id=ANY($1::bigint[])`, [champions]);
  assert.ok(xp.rows.every((r) => r.xp >= 1000), "both partners are champions");
});

test("40 people, chathab: a host's invite-only event draws ten tables of four", async () => {
  const [admin, host] = await users(2, "Host");
  const people = await users(40, "لاعبة");
  await t.grantHost(admin, host);
  const { event: e } = await t.createEvent(hostActor(host), "chathab", { title: "چذّاب الـ40", startsAt: later(), maxPlayers: 40 });
  assert.equal(e.inviteOnly, true);
  for (const p of people) await t.addPlayer(hostActor(host), "chathab", e.id, p);
  await q(`UPDATE chathab_event SET starts_at=NOW()+INTERVAL '1 minute' WHERE id=$1`, [e.id]);
  await chathabEvents.runChathabEventsDue();
  for (const p of people) await chathabEvents.checkIn(p, e.id);
  await q(`UPDATE chathab_event SET starts_at=NOW()-INTERVAL '1 second' WHERE id=$1`, [e.id]);
  await chathabEvents.runChathabEventsDue();
  await chathabEvents.runChathabEventsDue();
  const view = await t.hostView(hostActor(host), "chathab", e.id);
  assert.equal(view.event.status, "active");
  assert.equal(view.rounds[0].tables.length, 10);
  assert.ok(view.rounds[0].tables.every((x) => x.players.length === 4));
});

test("40 people, knowledge 1 v 1: added by the host, drawn when the clock says so", async () => {
  const [admin, host] = await users(2, "Host");
  const people = await users(40, "عارف");
  await t.grantHost(admin, host);
  const made = await t.createEvent(hostActor(host), "knowledge", { title: "تحدي المعرفة", startsAt: later(), maxPlayers: 40 });
  const id = made.event.id;
  await assert.rejects(knowledge.registerTeam(people[0], id, "x"), code("TOURNAMENT_INVITE_ONLY"));
  for (const p of people) await t.addPlayer(hostActor(host), "knowledge", id, p);
  const before = await t.hostView(hostActor(host), "knowledge", id);
  assert.equal(before.players.length, 40);
  assert.equal(before.event.registered, 40);
  await q(`UPDATE maslaki_quiz_event SET starts_at=NOW()-INTERVAL '1 second' WHERE id=$1`, [id]);
  await t.runKnowledgeStarts();
  const started = await t.hostView(hostActor(host), "knowledge", id);
  assert.equal(started.event.status, "active");
  assert.equal(started.bracket.rounds.length, 6);
  assert.equal(started.bracket.rounds[0].matches.length, 32);
  const real = started.bracket.rounds[0].matches.filter((m) => m.teamA && m.teamB);
  assert.equal(real.length, 8, "40 in 64 places: 8 real first-round duels, 24 byes");
  // The admin monitor follows it like the other games: card, list, bracket, live matches, one match.
  const cards = await monitor.gameCards();
  assert.ok(cards.find((c) => c.game === "knowledge").activeEvents >= 1);
  assert.ok((await monitor.gameEvents("knowledge")).events.some((x) => x.id === id && x.host?.userId === host));
  const seen = await monitor.gameEvent("knowledge", id);
  assert.equal(seen.kind, "knowledge");
  assert.equal(seen.players.length, 40);
  assert.equal(seen.bracket.rounds.length, 6);
  const live = await monitor.gameLive("knowledge");
  const match = live.tables.find((x) => x.eventId === id);
  assert.ok(match, "a live first-round match is listed");
  const watched = await monitor.gameRoom("knowledge", match.roomId, admin);
  assert.equal(watched.kind, "knowledge");
  assert.equal(watched.match.a.members.length, 1);
  assert.equal(watched.match.b.members.length, 1);
});

test("the prize is the admin's: a host's prize is ignored, the admin sets it for any game", async () => {
  const [admin, host] = await users(2, "Prize QA");
  await t.grantHost(admin, host);
  const adminActor = { userId: admin, isAdmin: true };
  const d = await t.createEvent(hostActor(host), "domino", { title: "بطولة الجائزة", startsAt: later(), prize: "مليون دينار" });
  assert.equal(d.event.prize, "");
  await t.updateEvent(hostActor(host), "domino", d.event.id, { prize: "سيارة" });
  assert.equal((await eventRow(d.event.id)).prize, "");
  await assert.rejects(t.setPrize(hostActor(host), "domino", d.event.id, "x"), code("FORBIDDEN"));
  const set = await t.setPrize(adminActor, "domino", d.event.id, "كأس وميداليات");
  assert.equal(set.event.prize, "كأس وميداليات");
  const c = await t.createEvent(hostActor(host), "chathab", { title: "چذّاب الجائزة", startsAt: later(), prize: "x" });
  assert.equal(c.event.prize, "");
  assert.equal((await t.setPrize(adminActor, "chathab", c.event.id, "صينية")).event.prize, "صينية");
  const k = await t.createEvent(hostActor(host), "knowledge", { title: "معرفة الجائزة", startsAt: later(), maxPlayers: 8, prize: "x" });
  assert.equal((await t.hostView(hostActor(host), "knowledge", k.event.id)).event.prize, "");
  assert.equal((await t.setPrize(adminActor, "knowledge", k.event.id, "رحلة")).event.prize, "رحلة");
});

test("tournament public chat: players and host write, the public reads, admin hides; no voice", async () => {
  const [admin, host, a, b, outsider] = await users(5, "Chat");
  const { postChat, listChat, hideChat } = await import("../modules/games/tournament-chat.js");
  await t.grantHost(admin, host);
  const { event: e } = await t.createEvent(hostActor(host), "chathab", { title: "شات", startsAt: later(), maxPlayers: 8 });
  await t.addPlayer(hostActor(host), "chathab", e.id, a);
  await t.addPlayer(hostActor(host), "chathab", e.id, b);
  // Invite-only: an outsider sees nothing.
  await assert.rejects(listChat(outsider, "chathab", e.id), code("TOURNAMENT_NOT_FOUND"));
  await postChat(host, "chathab", e.id, "أهلاً بالكل");
  await postChat(a, "chathab", e.id, "  جاهزين   ");
  await assert.rejects(postChat(a, "chathab", e.id, "مرة ثانية"), code("TOURNAMENT_CHAT_TOO_FAST"));
  assert.equal(await postChat(b, "chathab", e.id, "   "), undefined);
  assert.equal(await postChat(b, "chathab", e.id, "x".repeat(301)), undefined);
  const seen = await listChat(b, "chathab", e.id);
  assert.equal(seen.canPost, true);
  assert.deepEqual(seen.messages.map((m) => m.body), ["أهلاً بالكل", "جاهزين"]);
  assert.equal(seen.messages[0].host, true);
  assert.equal(seen.messages[1].mine, false);
  const after = await listChat(b, "chathab", e.id, { after: seen.messages[0].id });
  assert.equal(after.messages.length, 1);
  // A public event: anyone reads, only players write.
  await q(`UPDATE chathab_event SET invite_only=FALSE WHERE id=$1`, [e.id]);
  const pub = await listChat(outsider, "chathab", e.id);
  assert.equal(pub.canPost, false);
  await assert.rejects(postChat(outsider, "chathab", e.id, "هلو"), code("TOURNAMENT_CHAT_PLAYERS_ONLY"));
  // Moderators write and hide.
  await q(`UPDATE game_tournament_chat SET created_at=NOW()-INTERVAL '10 seconds'`);
  await postChat(admin, "chathab", e.id, "تنبيه من الإدارة", { admin: true });
  await hideChat(seen.messages[1].id);
  assert.deepEqual((await listChat(b, "chathab", e.id)).messages.map((m) => m.body), ["أهلاً بالكل", "تنبيه من الإدارة"]);
  assert.equal((await listChat(admin, "chathab", e.id, { admin: true })).messages.length, 3);
  // Same chat for the other games; unknown events are not found.
  const { event: d } = await t.createEvent(hostActor(host), "domino", { title: "شات دومينو", startsAt: later(), maxPlayers: 8 });
  await q(`UPDATE game_tournament_chat SET created_at=NOW()-INTERVAL '10 seconds'`);
  await postChat(host, "domino", d.id, "دومينو");
  assert.equal((await listChat(host, "domino", d.id)).messages.length, 1);
  await assert.rejects(listChat(host, "knowledge", 999999999), code("TOURNAMENT_NOT_FOUND"));
});

test("domino: four players each for themselves, and a 15-second talk break between hands at a friends' table", async () => {
  const people = await users(4, "Quad");
  const made = await domino.createRoom(people[0], { mode: "quad", visibility: "private", target: 51, botLevel: 1 });
  const roomId = made.room.id;
  for (const p of people.slice(1)) await domino.joinRoom(p, made.room.inviteCode);
  // The friends' lobby talks freely; "ready" there does not start the game.
  const lobby = await room(roomId);
  assert.equal(dominoTalkOpen(lobby), true);
  await domino.ready(people[1], roomId);
  assert.equal((await room(roomId)).status, "lobby");
  await domino.startRoom(people[0], roomId);
  let r = await room(roomId);
  assert.equal(r.mode, "quad");
  assert.equal(dominoTalkOpen(r), false);
  assert.ok(dominoVoiceAllowed(r, (await q(`SELECT * FROM domino_seat WHERE room_id=$1`, [roomId])).rows));
  assert.equal(r.state.scores.length, 4);
  assert.equal(r.state.boneyard.length, 0);
  assert.ok(r.state.hands.every((h) => h.length === 7));
  for (let i = 0; i < 400 && r.state.phase === "playing"; i++) {
    await step(roomId);
    r = await room(roomId);
  }
  r = await room(roomId);
  if (r.state.phase === "round_over") {
    assert.equal(dominoTalkOpen(r), true);
    const left = new Date(r.due_at).getTime() - Date.now();
    assert.ok(left > 10_000 && left <= 15_500, `break ${left}ms`);
    const snap = await domino.snapshot(people[0], roomId);
    assert.equal(snap.talk.open, true);
    assert.equal(snap.talk.seconds, 15);
    for (const p of people) await domino.ready(p, roomId);
    assert.ok(new Date((await room(roomId)).due_at).getTime() - Date.now() <= 3000);
  } else {
    assert.equal(r.status, "completed");
  }
});
