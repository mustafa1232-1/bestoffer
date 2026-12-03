/**
 * Microphone-only voice for the players of a «چاي وچذب» table (same LiveKit as
 * Team Code), plus a hidden listen-only token for moderators of public and
 * tournament tables. Monitoring is disclosed to the players (`monitored`).
 */
import { AccessToken, RoomServiceClient, TrackSource } from "livekit-server-sdk";

import { env } from "../../config/env.js";
import { AppError } from "../../shared/utils/errors.js";
import { teamCodeVoiceConfigured } from "./team-code.voice.js";

export const chathabVoiceRoomName = (roomId) => `maslaki-chathab-${Number(roomId)}`;
export const chathabVoiceIdentity = (roomId, userId) =>
  `chathab:${Number(roomId)}:user:${Number(userId)}`;
export const chathabMonitorIdentity = (roomId, adminId) =>
  `chathab:${Number(roomId)}:monitor:${Number(adminId)}`;

/** Four players and room for two hidden moderators. */
const MAX_PARTICIPANTS = 6;
/**
 * A token is only for joining now (the app asks again to reconnect): someone
 * who left the table, or was taken out of it, cannot come back to listen.
 */
const JOIN_TTL_SECONDS = 60;

const service = () =>
  new RoomServiceClient(
    String(env.livekitUrl).trim().replace(/^wss:/i, "https:").replace(/^ws:/i, "http:"),
    env.livekitApiKey,
    env.livekitApiSecret
  );

/** Every table but a solo one, while it is on, with two people at least. */
export const chathabVoiceAllowed = (room, seats) =>
  room.visibility !== "solo" && ["lobby", "active"].includes(room.status) &&
  seats.filter((s) => s.user_id && !s.gone).length >= 2;

export const chathabVoiceAvailable = (room, seats) =>
  chathabVoiceAllowed(room, seats) && teamCodeVoiceConfigured();

export function chathabVoiceGrant(roomId) {
  return {
    roomJoin: true,
    room: chathabVoiceRoomName(roomId),
    canPublish: true,
    canSubscribe: true,
    canPublishData: false,
    canPublishSources: [TrackSource.MICROPHONE],
  };
}

/** Hears everyone, says nothing, and does not show up in the player list. */
export function chathabMonitorGrant(roomId) {
  return {
    roomJoin: true,
    room: chathabVoiceRoomName(roomId),
    canPublish: false,
    canSubscribe: true,
    canPublishData: false,
    hidden: true,
  };
}

const unavailable = () => new AppError("CHATHAB_VOICE_UNAVAILABLE", { status: 503 });

async function ensureRoom(roomId) {
  try {
    await service().createRoom({
      name: chathabVoiceRoomName(roomId),
      maxParticipants: MAX_PARTICIPANTS,
      emptyTimeout: 10 * 60,
      departureTimeout: 3 * 60,
    });
  } catch (error) {
    if (!/exist|already/i.test(String(error?.message || error))) {
      console.warn("[chathab-voice] room failed", error?.message || error);
      throw unavailable();
    }
  }
}

async function tokenFor(identity, name, grant) {
  const token = new AccessToken(env.livekitApiKey, env.livekitApiSecret, {
    identity,
    name,
    ttl: Math.min(JOIN_TTL_SECONDS, Number(env.livekitTokenTtlSec || 900)),
  });
  token.addGrant(grant);
  return { url: env.livekitUrl, token: await token.toJwt() };
}

export async function issueChathabVoiceToken(room, userId, name) {
  if (!teamCodeVoiceConfigured()) throw unavailable();
  await ensureRoom(room.id);
  return tokenFor(chathabVoiceIdentity(room.id, userId), String(name || "").trim() || "لاعب", chathabVoiceGrant(room.id));
}

export async function issueChathabMonitorToken(roomId, adminId) {
  if (!teamCodeVoiceConfigured()) throw unavailable();
  await ensureRoom(roomId);
  return tokenFor(chathabMonitorIdentity(roomId, adminId), "مشرف", chathabMonitorGrant(roomId));
}

const quietly = (what) => (error) => {
  if (!/not.?found|does not exist/i.test(`${error?.code ?? ""} ${error?.message ?? ""}`)) {
    console.warn(`[chathab-voice] ${what} failed`, error?.message || error);
  }
};

/** Fire and forget: leaving a table must not wait for, or fail with, LiveKit. */
export function removeChathabVoiceParticipant(roomId, userId) {
  if (!teamCodeVoiceConfigured()) return;
  service()
    .removeParticipant(chathabVoiceRoomName(roomId), chathabVoiceIdentity(roomId, userId))
    .catch(quietly("participant removal"));
}

/** A table that is over (or closed) has no call: everyone, moderators too, is let go. */
export function closeChathabVoiceRoom(roomId) {
  if (!teamCodeVoiceConfigured()) return;
  service().deleteRoom(chathabVoiceRoomName(roomId)).catch(quietly("room close"));
}
