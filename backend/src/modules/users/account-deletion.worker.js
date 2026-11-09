import crypto from "node:crypto";

import { hashPin } from "../../shared/utils/hash.js";
import {
  deleteMyAccountData,
  listDueAccountDeletions,
} from "./users.repo.js";

let timer = null;
let running = null;

async function sweep() {
  const due = await listDueAccountDeletions(25);
  for (const row of due) {
    try {
      const disposablePin = crypto.randomBytes(24).toString("base64url");
      await deleteMyAccountData({
        userId: Number(row.id),
        note: "Account deletion grace period completed",
        anonymizedPinHash: await hashPin(disposablePin),
      });
    } catch (error) {
      console.error(
        `[account-deletion-worker] user=${row.id} failed:`,
        error?.message || error,
      );
    }
  }
}

export function startAccountDeletionWorker({ intervalMs = 5 * 60_000 } = {}) {
  if (timer) return false;
  const tick = () => {
    if (running) return;
    running = sweep().finally(() => { running = null; });
  };
  timer = setInterval(tick, intervalMs);
  timer.unref?.();
  setTimeout(tick, 10_000).unref?.();
  return true;
}

export async function stopAccountDeletionWorker() {
  if (timer) clearInterval(timer);
  timer = null;
  await running;
}
