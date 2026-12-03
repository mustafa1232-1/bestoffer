import { createWorkerLoop } from "./games.worker-loop.js";
import { nextCupDueMs, runCupsDue } from "./domino.cup.js";
import { nextEventDueMs, runEventsDue } from "./domino.event.js";
import { settleLeague } from "./domino.league.js";
import { clearOldWatchers } from "./domino.social.js";
import {
  cancelIdleDominoRooms,
  nextDominoDueMs,
  onDominoChange,
  runDominoDue,
} from "./domino.service.js";

export async function dominoPass() {
  const rooms = await runDominoDue();
  const cups = await runCupsDue();
  const events = await runEventsDue();
  const failed = rooms.failed + cups.failed + events.failed;
  if (rooms.changed || cups.changed || events.changed) return { busy: true, failed };
  if (failed) return { failed, nextDueMs: 1000 };
  // A cup backing off is still past due: its deadline would spin the loop.
  const next = (await Promise.all([
    nextDominoDueMs(), cups.waiting ? 1000 : nextCupDueMs(), events.waiting ? 1000 : nextEventDueMs(),
  ])).filter((ms) => ms != null);
  return { failed, nextDueMs: next.length ? Math.min(...next) : null };
}

const loop = createWorkerLoop("domino", dominoPass);

let sweep = null;
export function startDominoWorker() {
  onDominoChange(() => loop.wake());
  loop.start();
  sweep ??= setInterval(() => {
    for (const job of [cancelIdleDominoRooms, () => settleLeague(), clearOldWatchers]) {
      void job().catch((error) =>
        console.warn(JSON.stringify({ event: "domino_sweep_failed", code: error?.code || "FAILED" }))
      );
    }
  }, 60_000);
  sweep.unref?.();
}

export async function stopDominoWorker() {
  clearInterval(sweep);
  sweep = null;
  await loop.stop();
}
