/**
 * One public text chat per tournament (domino, «چاي وچذب», knowledge): no
 * voice. Its players and its host read and write; anyone who may see the
 * event (a public one, or an invited person) reads; moderators read
 * everything, write as the organisers and hide messages. Every body is masked;
 * what was typed is kept only when flagged, for moderators. Clients poll.
 */
import { q } from "../../config/db.js";
import { AppError } from "../../shared/utils/errors.js";
import { maskOffensiveText } from "./games.safety.js";

export const TOURNAMENT_CHAT_MAX = 300;
const CHAT_GAP_MS = 1500;
const PAGE = 60;

const EVENTS = {
  domino: { table: "domino_event", players: "domino_event_player", where: "" },
  chathab: { table: "chathab_event", players: "chathab_event_player", where: "" },
  knowledge: { table: "maslaki_quiz_event", players: "maslaki_quiz_team_member", where: " AND e.event_type='tournament'" },
};

/** What this person may do in the event's chat. */
async function access(game, eventId, userId, { admin = false } = {}) {
  const t = EVENTS[game];
  const r = await q(
    `SELECT e.status,e.host_user_id,e.invite_only,
            EXISTS(SELECT 1 FROM ${t.players} p WHERE p.event_id=e.id AND p.user_id=$2) AS player,
            EXISTS(SELECT 1 FROM game_tournament_invite i WHERE i.game=$3 AND i.event_id=e.id
                   AND i.user_id=$2 AND i.status IN ('pending','accepted')) AS invited
       FROM ${t.table} e WHERE e.id=$1${t.where}`,
    [eventId, userId || 0, game]
  );
  const e = r.rows[0];
  if (!e) throw new AppError("TOURNAMENT_NOT_FOUND", { status: 404 });
  const host = e.host_user_id != null && Number(e.host_user_id) === Number(userId);
  const canPost = e.status !== "cancelled" && (admin || host || e.player);
  const canRead = admin || host || e.player || e.invited || !e.invite_only;
  if (!canRead) throw new AppError("TOURNAMENT_NOT_FOUND", { status: 404 });
  return { canPost, hostUserId: e.host_user_id == null ? null : Number(e.host_user_id) };
}

const notBlocked = `NOT EXISTS (SELECT 1 FROM social_user_relation b
  WHERE b.status='blocked' AND b.user_a_id=LEAST(m.user_id,$3::bigint) AND b.user_b_id=GREATEST(m.user_id,$3::bigint))`;

/** The latest messages (or those after `after`), oldest first. */
export async function listChat(userId, game, eventId, { after = 0, admin = false } = {}) {
  const { canPost, hostUserId } = await access(game, eventId, userId, { admin });
  const r = await q(
    `SELECT m.id,m.user_id,m.body,m.flagged,m.original,m.hidden,m.created_at,u.full_name
       FROM game_tournament_chat m LEFT JOIN app_user u ON u.id=m.user_id
      WHERE m.game=$1 AND m.event_id=$2 AND m.id>$4
        AND ($5::boolean OR (NOT m.hidden AND (m.user_id IS NULL OR m.user_id=$3 OR ${notBlocked})))
      ORDER BY m.id DESC LIMIT ${PAGE}`,
    [game, eventId, userId || 0, Number(after) || 0, admin]
  );
  return {
    canPost,
    maxLength: TOURNAMENT_CHAT_MAX,
    messages: r.rows.reverse().map((m) => ({
      id: Number(m.id),
      userId: m.user_id == null ? null : Number(m.user_id),
      name: m.full_name || "لاعب",
      body: m.body,
      at: m.created_at,
      mine: m.user_id != null && Number(m.user_id) === Number(userId),
      host: m.user_id != null && Number(m.user_id) === hostUserId,
      ...(admin ? { hidden: m.hidden, flagged: m.flagged, original: m.original } : {}),
    })),
  };
}

export async function postChat(userId, game, eventId, text, { admin = false } = {}) {
  const raw = String(text ?? "").replace(/\s+/g, " ").trim();
  if (!raw || [...raw].length > TOURNAMENT_CHAT_MAX) return undefined;
  const { canPost } = await access(game, eventId, userId, { admin });
  if (!canPost) throw new AppError("TOURNAMENT_CHAT_PLAYERS_ONLY", { status: 403 });
  const recent = await q(
    `SELECT 1 FROM game_tournament_chat WHERE user_id=$1 AND created_at > NOW()-$2*INTERVAL '1 millisecond' LIMIT 1`,
    [userId, CHAT_GAP_MS]
  );
  if (recent.rows[0]) throw new AppError("TOURNAMENT_CHAT_TOO_FAST", { status: 429 });
  const { text: body, flagged } = maskOffensiveText(raw);
  await q(
    `INSERT INTO game_tournament_chat(game,event_id,user_id,body,flagged,original) VALUES($1,$2,$3,$4,$5,$6)`,
    [game, eventId, userId, body, flagged, flagged ? raw : null]
  );
  return listChat(userId, game, eventId, { admin });
}

/** Moderators: hide (or show again) one message. */
export async function hideChat(messageId, hidden = true) {
  const r = await q(`UPDATE game_tournament_chat SET hidden=$2 WHERE id=$1 RETURNING id`, [messageId, Boolean(hidden)]);
  if (!r.rows[0]) throw new AppError("TOURNAMENT_CHAT_NOT_FOUND", { status: 404 });
  return { id: Number(messageId), hidden: Boolean(hidden) };
}
