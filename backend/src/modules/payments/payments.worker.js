import { fibCardConfigFromEnv } from "./fib-card.client.js";
import { fibConfigFromEnv } from "./fib.client.js";
import { paymentsService } from "./payments.controller.js";
import { zaincashConfigFromEnv } from "./zaincash.client.js";

/**
 * Keeps electronic payments moving even when the customer closed the app:
 * expiries, late payments, crashed steps, refunds and cancelled paid orders.
 */
let timer = null;
let running = null;

export function startPaymentsWorker({ intervalMs = 15_000 } = {}) {
  if (timer || (!fibConfigFromEnv().enabled && !fibCardConfigFromEnv().enabled && !zaincashConfigFromEnv().enabled)) {
    return false;
  }
  const tick = () => {
    if (running) return;
    running = paymentsService()
      .sweep()
      .catch((error) => console.error("[payments-worker] sweep failed:", error?.message || error))
      .finally(() => {
        running = null;
      });
  };
  timer = setInterval(tick, intervalMs);
  timer.unref?.();
  setTimeout(tick, 5_000).unref?.();
  return true;
}

export async function stopPaymentsWorker() {
  if (timer) clearInterval(timer);
  timer = null;
  await running;
}
