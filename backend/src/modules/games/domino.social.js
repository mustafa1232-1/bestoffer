/** Domino with other people: friends, invites, watching, history and voice. */
import { q } from "../../config/db.js";
import { AppError } from "../../shared/utils/errors.js";
import { createNotification } from "../notifications/notifications.repo.js";
import { levelForXp } from "./domino.catalog.js";
import { DOMINO_MODES, sideOf } from "./domino.logic.js";
import { issueDominoVoiceToken, dominoVoiceAllowed } from "./domino.voice.js";
import { loadSeats, lockPlayer, lockRoom, present, seatOf, transaction, watchersSql } from "./domino.service.js";
import { assertNoBlockedMembers } from "./games.safety.js";

const ENABLED = `COALESCE(u.is_account_disabled,FALSE)=FALSE AND COALESCE(u.account_deleted,FALSE)=FALSE`;
const INVITE_MINUTES = 30;
const INVITE_GAP_SECONDS = 60;
const INVITES_PER_HOUR = 20;
const WATCH_AFTER_END_MINUTES = 15;

const notBlocked = (other, me) => `NOT EXISTS (SELECT 1 FROM social_user_relation b
  WHERE b.status='blocked' AND b.user_a_id=LEAST(${other},${me}) AND b.user_b_id=GREATEST(${other},${me}))`;

// ---- friends

export async function friends(userId) {
  const r = await q(
    `SELECT u.id,u.full_name,u.image_url,p.xp,p.tier,(seat.user_id IS NOT NULL) AS online,
            COALESCE(seat.playing,FALSE) AS playing
       FROM social_user_relation f
       JOIN app_user u ON u.id=CASE WHEN f.user_a_id=$1 THEN f.user_b_id ELSE f.user_a_id END
       LEFT JOIN domino_profile p ON p.user_id=u.id
       LEFT JOIN LATERAL (
         SELECT s.user_id,BOOL_OR(r.status IN ('lobby','active')) AS playing
           FROM domino_seat s JOIN domino_room r ON r.id=s.room_id
          WHERE s.user_id=u.id AND s.last_seen_at > NOW() - INTERVAL '2 minutes' GROUP BY 1) seat ON TRUE
      WHERE f.status='accepted' AND $1 IN (f.user_a_id,f.user_b_id) AND ${ENABLED}
      ORDER BY online DESC,p.xp DESC NULLS LAST,u.full_name,u.id LIMIT 100`,
    [userId]
  );
  return {
    friends: r.rows.map((x) => ({
      userId: Number(x.id), name: x.full_name, imageUrl: x.image_url || null,
      level: levelForXp(x.xp || 0), tier: x.tier || 1, online: x.online, playing: x.playing,
    })),
  };
}

// ---- invites

export async function invite(userId, roomId, targetId) {
  const out = await transaction(async (client) => {
    await lockPlayer(client, userId);
    const room = await lockRoom(client, roomId);
    const seats = await loadSeats(client, roomId);
    const mine = seatOf(seats, userId);
    if (room.visibility !== "private") throw new AppError("DOMINO_ROOM_FORBIDDEN", { status: 403 });
    if (room.status !== "lobby") throw new AppError("DOMINO_ROOM_STARTED", { status: 409 });
    const friend = await client.query(
      `SELECT 1 FROM social_user_relation f JOIN app_user u ON u.id=$2
        WHERE f.user_a_id=LEAST($1::bigint,$2::bigint) AND f.user_b_id=GREATEST($1::bigint,$2::bigint)
          AND f.status='accepted' AND ${ENABLED}`,
      [userId, targetId]
    );
    if (!friend.rows[0]) throw new AppError("DOMINO_FRIEND_REQUIRED", { status: 403 });
    if (seats.some((s) => Number(s.user_id) === Number(targetId))) return null;
    if (seats.length >= DOMINO_MODES[room.mode]) throw new AppError("DOMINO_ROOM_FULL", { status: 409 });
    await assertNoBlockedMembers(client, targetId, seats.map((s) => s.user_id), "DOMINO_ROOM_BLOCKED");
    const used = await client.query(
      `SELECT COUNT(*) FILTER (WHERE from_user_id=$1 AND created_at > NOW()-INTERVAL '1 hour')::int AS hour,
              COUNT(*) FILTER (WHERE room_id=$2 AND to_user_id=$3
                AND created_at > NOW()-INTERVAL '${INVITE_GAP_SECONDS} seconds')::int AS again
         FROM domino_invite WHERE (from_user_id=$1 AND created_at > NOW()-INTERVAL '1 hour')
            OR (room_id=$2 AND to_user_id=$3)`,
      [userId, roomId, targetId]
    );
    if (used.rows[0].again > 0 || used.rows[0].hour >= INVITES_PER_HOUR) {
      throw new AppError("DOMINO_INVITE_LIMIT", { status: 429 });
    }
    await client.query(`INSERT INTO domino_invite(room_id,from_user_id,to_user_id) VALUES($1,$2,$3)`, [
      roomId, userId, targetId,
    ]);
    return { name: mine.full_name || "صديقك", code: room.invite_code };
  });
  if (out) {
    // The invite is saved and shown at home; a push failure must not undo it.
    await createNotification({
      userId: targetId,
      type: "domino_invite",
      title: "دعوة دومينو",
      body: `${out.name} يدعوك تلعب دومينو وياه.`,
      textEn: { title: "Domino invite", body: `${out.name} invited you to a domino table.` },
      payload: {
        target: "domino_invite", targetEntity: "domino_room", entityId: Number(roomId),
        roomId: Number(roomId), code: out.code, actorUserId: Number(userId),
      },
    }).catch((error) =>
      console.warn(JSON.stringify({ event: "domino_invite_notify_failed", code: error?.code || "FAILED" })));
  }
  return { ok: true };
}

export async function invites(userId) {
  const r = await q(
    `SELECT * FROM (
       SELECT DISTINCT ON (i.room_id) i.room_id,i.created_at,r.invite_code,r.mode,r.target,u.full_name,u.image_url
         FROM domino_invite i JOIN domino_room r ON r.id=i.room_id JOIN app_user u ON u.id=i.from_user_id
        WHERE i.to_user_id=$1 AND i.dismissed_at IS NULL AND i.created_at > NOW()-INTERVAL '${INVITE_MINUTES} minutes'
          AND r.status='lobby' AND r.visibility='private' AND ${ENABLED} AND ${notBlocked("i.from_user_id", "$1::bigint")}
          AND NOT EXISTS (SELECT 1 FROM domino_seat s WHERE s.room_id=r.id AND s.user_id=$1)
          AND EXISTS (SELECT 1 FROM domino_seat s WHERE s.room_id=r.id AND s.user_id IS NOT NULL)
          AND (SELECT COUNT(*) FROM domino_seat s WHERE s.room_id=r.id)
              < CASE r.mode WHEN 'duel' THEN 2 WHEN 'trio' THEN 3 ELSE 4 END
        ORDER BY i.room_id,i.created_at DESC) t
      ORDER BY created_at DESC LIMIT 10`,
    [userId]
  );
  return r.rows.map((x) => ({
    roomId: Number(x.room_id), code: x.invite_code, fromName: x.full_name, fromImageUrl: x.image_url || null,
    mode: x.mode, target: x.target, createdAt: x.created_at,
  }));
}

export async function dismissInvite(userId, roomId) {
  await q(
    `UPDATE domino_invite SET dismissed_at=NOW() WHERE room_id=$1 AND to_user_id=$2 AND dismissed_at IS NULL`,
    [roomId, userId]
  );
  return { ok: true };
}

// ---- watching

// Cup quarter-finals stay private; every tournament (event) table can be watched.
const WATCHABLE = `(r.visibility='public' OR (r.visibility='cup' AND (r.cup_round>=2 OR r.event_id IS NOT NULL)))`;

export async function live(userId) {
  const r = await q(
    `SELECT r.id,r.mode,r.target,r.cup_id,r.state->'scores' AS scores,r.state->'round' AS round,${watchersSql}
       FROM domino_room r
      WHERE r.status='active' AND ${WATCHABLE}
        AND EXISTS (SELECT 1 FROM domino_seat s WHERE s.room_id=r.id AND s.user_id IS NOT NULL
                      AND s.last_seen_at > NOW()-INTERVAL '1 minute')
        AND NOT EXISTS (SELECT 1 FROM domino_seat s WHERE s.room_id=r.id AND s.user_id=$1)
        AND NOT EXISTS (SELECT 1 FROM domino_seat s JOIN social_user_relation b
              ON b.status='blocked' AND b.user_a_id=LEAST(s.user_id,$1::bigint)
                 AND b.user_b_id=GREATEST(s.user_id,$1::bigint)
            WHERE s.room_id=r.id AND s.user_id IS NOT NULL)
      ORDER BY watchers DESC,r.started_at DESC LIMIT 30`,
    [userId]
  );
  const seats = await q(
    `SELECT s.room_id,s.user_id,s.bot_name,s.look,u.full_name,p.xp FROM domino_seat s
       LEFT JOIN app_user u ON u.id=s.user_id LEFT JOIN domino_profile p ON p.user_id=s.user_id
      WHERE s.room_id=ANY($1::bigint[]) ORDER BY s.seat`,
    [r.rows.map((x) => x.id)]
  );
  return {
    tables: r.rows.map((x) => ({
      roomId: Number(x.id), mode: x.mode, target: x.target, scores: x.scores, round: x.round,
      cupId: x.cup_id == null ? null : Number(x.cup_id),
      players: seats.rows.filter((s) => s.room_id === x.id).map((s) => ({
        name: s.user_id ? s.full_name : s.bot_name || "لاعب آلي",
        isBot: !s.user_id,
        person: s.look?.person || "shab",
        level: s.user_id ? levelForXp(s.xp || 0) : null,
      })),
      watchers: x.watchers,
    })),
  };
}

const watchedAt = new Map();
export async function watch(userId, roomId) {
  const load = () => q(`SELECT r.*,${watchersSql} FROM domino_room r WHERE r.id=$1 AND ${WATCHABLE}
      AND (r.status='active' OR (r.status IN ('completed','cancelled')
        AND r.started_at IS NOT NULL AND r.updated_at > NOW()-INTERVAL '${WATCH_AFTER_END_MINUTES} minutes'))`, [roomId]);
  const [found, seats] = await Promise.all([load(), loadSeats({ query: q }, roomId)]);
  let room = found.rows[0];
  if (!room) throw new AppError("DOMINO_ROOM_NOT_FOUND", { status: 404 });
  await assertNoBlockedMembers({ query: q }, userId, seats.map((s) => s.user_id), "DOMINO_ROOM_BLOCKED");
  const key = `${roomId}:${userId}`;
  if (Date.now() - (watchedAt.get(key) || 0) > 8000) {
    if (watchedAt.size > 5000) watchedAt.clear();
    watchedAt.set(key, Date.now());
    await q(
      `INSERT INTO domino_watch(room_id,user_id) VALUES($1,$2)
       ON CONFLICT (room_id,user_id) DO UPDATE SET seen_at=NOW()`,
      [roomId, userId]
    );
    room = (await load()).rows[0] || room;
  }
  return present(room, seats, userId, { watch: true });
}

export async function clearOldWatchers() {
  await q(`DELETE FROM domino_watch WHERE seen_at < NOW()-INTERVAL '10 minutes'`);
  await q(`DELETE FROM domino_invite WHERE created_at < NOW()-INTERVAL '1 day'`);
}

// ---- history

export async function history(userId) {
  const [games, rivals] = await Promise.all([
    q(
      `SELECT r.id,r.mode,r.completed_at,r.winner_side,r.state->'scores' AS scores,s.seat,
          (SELECT json_agg(json_build_object('name',COALESCE(u.full_name,o.bot_name,'لاعب آلي'),
              'isBot',o.user_id IS NULL,'person',COALESCE(o.look->>'person','shab')) ORDER BY o.seat)
             FROM domino_seat o LEFT JOIN app_user u ON u.id=o.user_id
            WHERE o.room_id=r.id AND o.seat<>s.seat) AS others
         FROM domino_seat s JOIN domino_room r ON r.id=s.room_id
        WHERE s.user_id=$1 AND r.status='completed' ORDER BY r.completed_at DESC LIMIT 20`,
      [userId]
    ),
    q(
      `WITH g AS (
         SELECT r.id,r.winner_side,r.mode,r.completed_at,
            CASE r.mode WHEN 'pairs' THEN s.seat%2 ELSE s.seat END AS side
           FROM domino_seat s JOIN domino_room r ON r.id=s.room_id
          WHERE s.user_id=$1 AND r.status='completed'),
       o AS (
         SELECT t.user_id,g.side,g.winner_side,g.completed_at,
            CASE g.mode WHEN 'pairs' THEN t.seat%2 ELSE t.seat END AS their_side
           FROM g JOIN domino_seat t ON t.room_id=g.id
          WHERE t.user_id IS NOT NULL AND t.user_id<>$1)
       SELECT o.user_id,u.full_name,u.image_url,p.person,COUNT(*)::int AS games,
          COUNT(*) FILTER (WHERE o.winner_side=o.side)::int AS wins,
          COUNT(*) FILTER (WHERE o.winner_side=o.their_side)::int AS losses
         FROM o JOIN app_user u ON u.id=o.user_id LEFT JOIN domino_profile p ON p.user_id=u.id
        WHERE o.side<>o.their_side AND ${ENABLED} AND ${notBlocked("o.user_id", "$1::bigint")}
        GROUP BY 1,2,3,4 ORDER BY games DESC,MAX(o.completed_at) DESC LIMIT 20`,
      [userId]
    ),
  ]);
  return {
    games: games.rows.map((r) => {
      const mySide = sideOf(r.mode, r.seat);
      return {
        roomId: Number(r.id), mode: r.mode, endedAt: r.completed_at, won: r.winner_side === mySide,
        scores: r.scores, mySide, others: r.others || [],
      };
    }),
    rivals: rivals.rows.map((r) => ({
      userId: Number(r.user_id), name: r.full_name, imageUrl: r.image_url || null, person: r.person || "shab",
      games: r.games, wins: r.wins, losses: r.losses,
    })),
  };
}

// ---- voice

export async function voice(userId, roomId) {
  const [found, seats] = await Promise.all([
    q(`SELECT * FROM domino_room WHERE id=$1`, [roomId]),
    loadSeats({ query: q }, roomId),
  ]);
  const room = found.rows[0];
  if (!room) throw new AppError("DOMINO_ROOM_NOT_FOUND", { status: 404 });
  const mine = seatOf(seats, userId);
  if (!dominoVoiceAllowed(room, seats)) throw new AppError("DOMINO_VOICE_UNAVAILABLE", { status: 409 });
  await assertNoBlockedMembers({ query: q }, userId, seats.map((s) => s.user_id), "DOMINO_ROOM_BLOCKED");
  return issueDominoVoiceToken(room, userId, mine.full_name);
}
