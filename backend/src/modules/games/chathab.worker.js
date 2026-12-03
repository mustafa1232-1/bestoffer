import { createWorkerLoop } from "./games.worker-loop.js";
import { nextChathabEventDueMs, runChathabEventsDue } from "./chathab.event.js";
import {
  cancelIdleChathabRooms,
  nextChathabDueMs,
  onChathabChange,
  runChathabDue,
} from "./chathab.service.js";

export async function chathabPass() {
  const rooms = await runChathabDue();
  const events = await runChathabEventsDue();
  const failed = rooms.failed + events.failed;
  if (rooms.changed || events.changed) return { busy: true, failed };
  if (failed) return { failed, nextDueMs: 1000 };
  // An event backing off is still past due: its deadline would spin the loop.
  const next = (await Promise.all([nextChathabDueMs(), events.waiting ? 1000 : nextChathabEventDueMs()]))
    .filter((ms) => ms != null);
  return { failed, nextDueMs: next.length ? Math.min(...next) : null };
}

const loop = createWorkerLoop("chathab", chathabPass);

let sweep = null;
export function startChathabWorker() {
  onChathabChange(() => loop.wake());
  loop.start();
  sweep ??= setInterval(() => {
    void cancelIdleChathabRooms().catch((error) =>
      console.warn(JSON.stringify({ event: "chathab_sweep_failed", code: error?.code || "FAILED" })));
  }, 60_000);
  sweep.unref?.();
}

export async function stopChathabWorker() {
  clearInterval(sweep);
  sweep = null;
  await loop.stop();
}
