import { q } from "./db";
import { reconcile } from "./checkout";

type G = typeof globalThis & { __dropSweeper?: boolean };

/** Expires overdue holds and frees their seats; runs in every replica, rows are shared out with SKIP LOCKED. */
export async function sweepOnce(): Promise<number> {
  let total = 0;
  for (let i = 0; i < 20; i++) {
    const r = await q(
      `WITH ex AS (
         UPDATE holds SET status = 'expired'
          WHERE id IN (SELECT id FROM holds WHERE status = 'active' AND expires_at <= now() AND pay_lease_until IS NULL
                        ORDER BY expires_at LIMIT 2000 FOR UPDATE SKIP LOCKED)
          RETURNING id)
       DELETE FROM seat_claims c USING ex WHERE c.hold_id = ex.id AND NOT c.sold`);
    total += r.rowCount || 0;
    if ((r.rowCount || 0) < 2000) break;
  }
  return total;
}

export function startSweeper() {
  const g = globalThis as G;
  if (g.__dropSweeper) return;
  g.__dropSweeper = true;
  let busy = false;
  setInterval(async () => {
    if (busy) return;
    busy = true;
    try { await sweepOnce(); await reconcile(); } catch (e) { console.error("sweeper", String(e)); } finally { busy = false; }
  }, 1000);
}
