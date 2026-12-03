/**
 * Microphone-only voice (same LiveKit as Team Code): friends at a private
 * table talk all game; at a tournament table people talk only in the "talk
 * window" (before the first deal and between hands), never while tiles move.
 */
import { AccessToken, RoomServiceClient, TrackSource } from "livekit-server-sdk";

import { env } from "../../config/env.js";
import { AppError } from "../../shared/utils/errors.js";
import { teamCodeVoiceConfigured } from "./team-code.voice.js";

export const dominoVoiceRoomName = (roomId) => `maslaki-domino-${Number(roomId)}`;
export const dominoVoiceIdentity = (roomId, userId) =>
  `domino:${Number(roomId)}:user:${Number(userId)}`;

const service = () =>
  new RoomServiceClient(
    String(env.livekitUrl).trim().replace(/^wss:/i, "https:").replace(/^ws:/i, "http:"),
    env.livekitApiKey,
    env.livekitApiSecret
  );

/** Tables with people talking: tournament matches and friends' private tables. */
export const dominoTalkTable = (room) => room?.event_id != null || room?.visibility === "private";

/** Such a table before the first deal, or in the break between hands. */
export const dominoTalkOpen = (room) =>
  dominoTalkTable(room) && (room.status === "lobby" || (room.status === "active" && room.state?.phase === "round_over"));

export const dominoVoiceAllowed = (room, seats) =>
  seats.filter((s) => s.user_id).length >= 2 && (
    (room.visibility === "private" && room.status !== "cancelled") ||
    (room.event_id != null && ["lobby", "active"].includes(room.status)));

export const dominoVoiceAvailable = (room, seats) =>
  dominoVoiceAllowed(room, seats) && teamCodeVoiceConfigured();

export function dominoVoiceGrant(roomId, canPublish = true) {
  return {
    roomJoin: true,
    room: dominoVoiceRoomName(roomId),
    canPublish,
    canSubscribe: true,
    canPublishData: false,
    canPublishSources: [TrackSource.MICROPHONE],
  };
}

const unavailable = () => new AppError("DOMINO_VOICE_UNAVAILABLE", { status: 503 });

export async function issueDominoVoiceToken(room, userId, name) {
  if (!teamCodeVoiceConfigured()) throw unavailable();
  try {
    await service().createRoom({
      name: dominoVoiceRoomName(room.id),
      maxParticipants: 4,
      emptyTimeout: 10 * 60,
      departureTimeout: 3 * 60,
    });
  } catch (error) {
    if (!/exist|already/i.test(String(error?.message || error))) {
      console.warn("[domino-voice] room failed", error?.message || error);
      throw unavailable();
    }
  }
  const token = new AccessToken(env.livekitApiKey, env.livekitApiSecret, {
    identity: dominoVoiceIdentity(room.id, userId),
    name: String(name || "").trim() || "لاعب",
    ttl: Number(env.livekitTokenTtlSec || 900),
  });
  // The microphone opens only in the talk window (before the first deal and
  // between hands); the server flips it for everyone connected.
  const open = !dominoTalkTable(room) || dominoTalkOpen(room);
  token.addGrant(dominoVoiceGrant(room.id, open));
  if (dominoTalkTable(room)) talkState.set(Number(room.id), open);
  return { url: env.livekitUrl, token: await token.toJwt(), canPublish: open };
}

/** Fire and forget: leaving a table must not wait for, or fail with, LiveKit. */
export function removeDominoVoiceParticipant(roomId, userId) {
  if (!teamCodeVoiceConfigured()) return;
  service()
    .removeParticipant(dominoVoiceRoomName(roomId), dominoVoiceIdentity(roomId, userId))
    .catch((error) => {
      if (!/not.?found|does not exist/i.test(`${error?.code ?? ""} ${error?.message ?? ""}`)) {
        console.warn("[domino-voice] participant removal failed", error?.message || error);
      }
    });
}

// ---- talk windows of tournament tables

const talkState = new Map();
const MICROPHONE_ONLY = [TrackSource.MICROPHONE];

/**
 * Called after every change of a tournament table: when its talk window
 * opens or closes, everyone connected may (or may no longer) publish. Fire and
 * forget; a slow LiveKit never holds the game.
 */
export function syncDominoTalkVoice(room) {
  if (!dominoTalkTable(room) || !teamCodeVoiceConfigured()) return;
  const roomId = Number(room.id);
  if (["completed", "cancelled"].includes(room.status)) {
    talkState.delete(roomId);
    service().deleteRoom(dominoVoiceRoomName(roomId)).catch(() => {});
    return;
  }
  const open = dominoTalkOpen(room);
  if (talkState.get(roomId) === open) return;
  if (talkState.size > 5000) talkState.clear();
  talkState.set(roomId, open);
  const name = dominoVoiceRoomName(roomId);
  const client = service();
  client.listParticipants(name)
    .then((people) => Promise.all(people.map((p) => client.updateParticipant(name, p.identity, undefined, {
      canPublish: open, canSubscribe: true, canPublishData: false, canPublishSources: MICROPHONE_ONLY,
    }))))
    .catch((error) => {
      if (!/not.?found|does not exist/i.test(`${error?.code ?? ""} ${error?.message ?? ""}`)) {
        talkState.delete(roomId);
        console.warn("[domino-voice] talk window sync failed", error?.message || error);
      }
    });
}
