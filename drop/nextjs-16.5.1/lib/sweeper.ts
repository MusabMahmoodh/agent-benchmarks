import { q } from "./db";
import { reconcile } from "./checkout";
import { reconcileResale } from "./resale";
import { startRevocationListener } from "./auth";

type G = typeof globalThis & { __dropSweeper?: boolean };

/** Expires overdue holds and gives back their seats, stock and limit; one replica at a time does it (advisory lock). */
export async function sweepOnce(): Promise<number> {
  let total = 0;
  for (let i = 0; i < 20; i++) {
    const n = (await q("SELECT expire_holds() AS n")).rows[0].n as number;
    total += n;
    if (n < 2000) break;
  }
  return total;
}

function every(ms: number, what: string, fn: () => Promise<unknown>) {
  let busy = false;
  setInterval(async () => {
    if (busy) return;
    busy = true;
    try { await fn(); } catch (e) { console.error(what, String(e)); } finally { busy = false; }
  }, ms);
}

export function startSweeper() {
  const g = globalThis as G;
  if (g.__dropSweeper) return;
  g.__dropSweeper = true;
  startRevocationListener();
  every(500, "sweeper", sweepOnce);
  every(1000, "reconciler", reconcile);
  every(2000, "resale reconciler", reconcileResale);
  // waiting-room admission: the database decides whether a batch is due, so the rate does not depend on how many replicas ask
  every(100, "admission", () => q("SELECT admit_tick()"));
}
