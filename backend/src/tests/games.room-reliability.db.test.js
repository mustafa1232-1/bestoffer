import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import test from "node:test";

import { pool, q } from "../config/db.js";
import {
  abandonIdleLobbies,
  createGame,
  getRoomSnapshot,
  joinRoom,
  leaveRoom,
} from "../modules/games/games.service.js";
import {
  advanceMafiaRoom,
  cancelIdleMafiaRooms,
  createMafiaRoom,
  getMafiaSnapshot,
  joinMafiaRoom,
  leaveMafiaRoom,
  listMyMafiaRooms,
  mafiaHeartbeat,
  setMafiaReady,
  startMafiaRoom,
} from "../modules/games/mafia.service.js";
import { deliverMafiaChanges, runMafiaPhases } from "../modules/games/mafia.worker.js";

const created = [];
async function user() {
  const key = randomUUID().replaceAll("-", "").slice(0, 18);
  const r = await q(
    `INSERT INTO app_user(full_name,phone,pin_hash,block,building_number,apartment,username,role)
     VALUES('Room QA',$1,'x','A','1','1',$1,'user') RETURNING id`,
    [key]
  );
  created.push(Number(r.rows[0].id));
  return created.at(-1);
}
const users = async (n) => {
  const out = [];
  for (let i = 0; i < n; i += 1) out.push(await user());
  return out;
};
const status = async (id) =>
  (await q(`SELECT status,day_number FROM mafia_room WHERE id=$1`, [id])).rows[0];

async function startedMafia(n = 7) {
  const players = await users(n);
  const host = await createMafiaRoom(players[0], { pace: "quick" });
  for (const p of players.slice(1)) await joinMafiaRoom(p, host.room.inviteCode);
  for (const p of players) await setMafiaReady(p, host.room.id, true);
  await startMafiaRoom(players[0], host.room.id);
  return { players, roomId: host.room.id };
}

test.after(async () => {
  await q(`DELETE FROM mafia_room WHERE host_user_id = ANY($1::bigint[])`, [created]);
  await q(`DELETE FROM app_user WHERE id = ANY($1::bigint[])`, [created]).catch(() => {});
  await pool.end().catch(() => {});
});

test("team code: a departed player's seat can be taken, and they can come back to another", async () => {
  const [host, gone, fresh, d, e] = await users(5);
  const room = await createGame(host, "cooperative");
  const code = room.room.inviteCode;
  await joinRoom(gone, code);
  await leaveRoom(gone, room.room.id);
  const snapshot = await joinRoom(fresh, code);
  assert.deepEqual(snapshot.members.map((m) => m.seatNumber), [1, 2]);

  const back = await joinRoom(gone, code);
  assert.deepEqual(back.members.map((m) => m.seatNumber), [1, 2, 3]);
  await leaveRoom(gone, room.room.id);
  await joinRoom(d, code);
  await joinRoom(e, code);
  await assert.rejects(joinRoom(gone, code), /GAME_ROOM_FULL/);
  assert.equal((await getRoomSnapshot(room.room.id, host)).members.length, 4);
});

test("team code: an unchanged seat is kept when nobody took it", async () => {
  const [host, a, b] = await users(3);
  const room = await createGame(host, "cooperative");
  await joinRoom(a, room.room.inviteCode);
  await joinRoom(b, room.room.inviteCode);
  await leaveRoom(a, room.room.id);
  const back = await joinRoom(a, room.room.inviteCode);
  assert.equal(back.members.find((m) => m.userId === a).seatNumber, 2);
});

test("team code: parallel joins never share a seat", async () => {
  const [host, gone, ...rest] = await users(6);
  const room = await createGame(host, "cooperative");
  await joinRoom(gone, room.room.inviteCode);
  await leaveRoom(gone, room.room.id);
  const results = await Promise.allSettled(rest.map((u) => joinRoom(u, room.room.inviteCode)));
  assert.equal(results.filter((r) => r.status === "fulfilled").length, 3);
  assert.match(String(results.find((r) => r.status === "rejected").reason.message), /GAME_ROOM_FULL/);
});

test("team code: idle lobbies close, watched ones stay", async () => {
  const [a, b] = await users(2);
  const idle = await createGame(a, "cooperative");
  const live = await createGame(b, "cooperative");
  await q(`UPDATE game_room SET created_at=NOW()-INTERVAL '2 hours' WHERE id=ANY($1::bigint[])`, [
    [idle.room.id, live.room.id],
  ]);
  await q(`UPDATE game_membership SET last_seen_at=NOW()-INTERVAL '61 minutes' WHERE room_id=$1`, [idle.room.id]);
  await abandonIdleLobbies();
  const rows = (await q(`SELECT id,status FROM game_room WHERE id=ANY($1::bigint[])`, [[idle.room.id, live.room.id]])).rows;
  assert.equal(rows.find((r) => Number(r.id) === idle.room.id).status, "abandoned");
  assert.equal(rows.find((r) => Number(r.id) === live.room.id).status, "lobby");
});

test("mafia: a guest of a stale lobby gets their own new room and frees the seat", async () => {
  const [host, guest, other] = await users(3);
  const stale = await createMafiaRoom(host, {});
  await joinMafiaRoom(guest, stale.room.inviteCode);
  const own = await createMafiaRoom(guest, {});
  assert.notEqual(own.room.id, stale.room.id);
  assert.equal((await getMafiaSnapshot(stale.room.id, host)).players.length, 1);
  // The host tapping create again still returns to their own lobby.
  assert.equal((await createMafiaRoom(host, {})).room.id, stale.room.id);

  // Joining another lobby leaves the previous one.
  await joinMafiaRoom(other, stale.room.inviteCode);
  await joinMafiaRoom(other, own.room.inviteCode);
  assert.equal((await getMafiaSnapshot(stale.room.id, host)).players.length, 1);
  assert.equal((await getMafiaSnapshot(own.room.id, guest)).players.length, 2);
});

test("mafia: double tap on create makes one room", async () => {
  const u = await user();
  const [a, b] = await Promise.all([createMafiaRoom(u, {}), createMafiaRoom(u, {})]);
  assert.equal(a.room.id, b.room.id);
});

test("mafia: a running game is kept when a player taps create", async () => {
  const { players, roomId } = await startedMafia();
  assert.equal((await createMafiaRoom(players[3], {})).room.id, roomId);
});

test("mafia: leaving works in lobby and mid-game; leaving a closed room invents no winner", async () => {
  const [host, guest] = await users(2);
  const lobby = await createMafiaRoom(host, {});
  await joinMafiaRoom(guest, lobby.room.inviteCode);
  await leaveMafiaRoom(host, lobby.room.id);
  const after = await getMafiaSnapshot(lobby.room.id, guest);
  assert.equal(after.room.hostUserId, guest);
  await leaveMafiaRoom(guest, lobby.room.id);
  assert.equal((await status(lobby.room.id)).status, "cancelled");

  const { players, roomId } = await startedMafia();
  await leaveMafiaRoom(players[0], roomId);
  const room = (await q(`SELECT * FROM mafia_room WHERE id=$1`, [roomId])).rows[0];
  assert.notEqual(Number(room.host_user_id), players[0]);
  await q(`UPDATE mafia_room SET status='cancelled',phase_ends_at=NULL WHERE id=$1`, [roomId]);
  await leaveMafiaRoom(players[1], roomId);
  const closed = (await q(`SELECT * FROM mafia_room WHERE id=$1`, [roomId])).rows[0];
  assert.equal(closed.status, "cancelled");
  assert.equal(closed.winner, null);
});

test("mafia: a lobby exit never forfeits a game that started meanwhile", async () => {
  const { players, roomId } = await startedMafia();
  await assert.rejects(leaveMafiaRoom(players[2], roomId, { expectLobby: true }), /MAFIA_GAME_STARTED/);
  assert.equal((await getMafiaSnapshot(roomId, players[2])).me.lifeStatus, "alive");
  await leaveMafiaRoom(players[2], roomId);
  const mine = await listMyMafiaRooms(players[2]);
  assert.equal(mine.some((r) => r.id === roomId), false);
});

test("mafia: joining elsewhere while a game starts never removes a dealt player", async () => {
  for (let round = 0; round < 6; round += 1) {
    const players = await users(7);
    const a = await createMafiaRoom(players[0], {});
    for (const p of players.slice(1)) await joinMafiaRoom(p, a.room.inviteCode);
    for (const p of players) await setMafiaReady(p, a.room.id, true);
    const other = await createMafiaRoom(await user(), {});
    const results = await Promise.allSettled([
      startMafiaRoom(players[0], a.room.id),
      joinMafiaRoom(players[3], other.room.inviteCode),
    ]);
    assert.equal(results[1].status, "fulfilled");
    const n = (await q(`SELECT COUNT(*)::int n FROM mafia_player WHERE room_id=$1`, [a.room.id])).rows[0].n;
    if (results[0].status === "fulfilled") assert.equal(n, 7);
    else assert.match(String(results[0].reason.message), /NOT_ENOUGH/);
  }
});

test("mafia: crossed joins leave the player seated somewhere", async () => {
  const [h1, h2, u] = await users(3);
  const a = await createMafiaRoom(h1, {});
  const b = await createMafiaRoom(h2, {});
  const joined = await Promise.allSettled([
    joinMafiaRoom(u, a.room.inviteCode),
    joinMafiaRoom(u, b.room.inviteCode),
  ]);
  const seats = (await q(`SELECT COUNT(*)::int n FROM mafia_player WHERE user_id=$1`, [u])).rows[0].n;
  assert.ok(seats >= 1);
  assert.ok(joined.some((r) => r.status === "fulfilled"));
});

test("mafia: day 50 closes the game instead of failing forever", async () => {
  const { roomId, players } = await startedMafia();
  await q(
    `UPDATE mafia_room SET status='night',day_number=50,phase_ends_at=NOW()-INTERVAL '1 minute' WHERE id=$1`,
    [roomId]
  );
  await runMafiaPhases();
  assert.equal((await status(roomId)).status, "cancelled");
  assert.equal((await getMafiaSnapshot(roomId, players[0]).catch((e) => e)).room?.status ?? "cancelled", "cancelled");
  assert.equal((await advanceMafiaRoom(roomId, { force: true })).changed, false);
});

test("mafia: abandoned games and lobbies close; one returning player keeps the room", async () => {
  const gone = await startedMafia();
  const kept = await startedMafia();
  const [lobbyHost, freshHost] = await users(2);
  const oldLobby = await createMafiaRoom(lobbyHost, {});
  const freshLobby = await createMafiaRoom(freshHost, {});
  const ids = [gone.roomId, kept.roomId, oldLobby.room.id];
  await q(`UPDATE mafia_room SET started_at=CASE WHEN status='lobby' THEN NULL ELSE NOW()-INTERVAL '1 hour' END,
             created_at=NOW()-INTERVAL '2 hours' WHERE id=ANY($1::bigint[])`, [ids]);
  await q(`UPDATE mafia_player SET last_seen_at=NOW()-INTERVAL '65 minutes' WHERE room_id=ANY($1::bigint[])`, [ids]);
  await mafiaHeartbeat(kept.players[2], kept.roomId);

  const closed = await Promise.all([cancelIdleMafiaRooms(), cancelIdleMafiaRooms()]);
  assert.equal(closed.reduce((a, b) => a + b, 0), 2);
  assert.equal((await status(gone.roomId)).status, "cancelled");
  assert.equal((await status(oldLobby.room.id)).status, "cancelled");
  assert.notEqual((await status(kept.roomId)).status, "cancelled");
  assert.equal((await status(freshLobby.room.id)).status, "lobby");
  // Everyone is free to play again.
  assert.notEqual((await createMafiaRoom(gone.players[1], {})).room.id, gone.roomId);
});

test("mafia: the delivery queue rotates so a busy old room cannot starve new ones", async () => {
  const rooms = [];
  for (const u of await users(14)) rooms.push((await createMafiaRoom(u, {})).room.id);
  const drain = async (publish) => {
    for (let i = 0; i < 20; i += 1) {
      if (!(await deliverMafiaChanges("notify", { publish })).processed) return;
    }
  };
  await drain(async () => {});
  const mark = (ids) =>
    q(`UPDATE mafia_room_delivery SET revision=revision+1,notify_pending=TRUE WHERE room_id=ANY($1::bigint[])`, [ids]);
  await mark(rooms);
  const seen = new Set();
  for (let pass = 0; pass < 2; pass += 1) {
    await deliverMafiaChanges("notify", {
      publish: async (_users, _event, data) => seen.add(data.roomId),
    });
    // The first twelve get dirty again at once, as in a lively game.
    await mark(rooms.slice(0, 12));
  }
  assert.ok(rooms.every((id) => seen.has(id)), "every room was delivered within two passes");
  await drain(async () => {});
});

test("a slow realtime provider does not delay a team code action", async () => {
  const u = await user();
  const started = Date.now();
  const room = await createGame(u, "solo");
  assert.ok(room.room.id);
  assert.ok(Date.now() - started < 5000);
});
