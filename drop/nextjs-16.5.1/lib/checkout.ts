// Checkout: turns a hold into an order with exactly one charge.
//
// A payment attempt takes a lease on the hold (holds.pay_lease_until). While the lease is set the hold can neither
// expire nor be released, so a charge that succeeds always finds its seats. The provider is always called with
// Idempotency-Key = hold id, so however many times (and from however many replicas) a hold is paid, money moves once.
// An attempt whose outcome is unknown (timeout, crash) is driven to a definite answer with the same key, by this
// process or, when the lease lapses, by any replica's reconciler.
import crypto from "node:crypto";
import { pool, q, paymentUrl } from "./db";

export type Order = { orderId: string; eventId: number; seatNos: number[]; amountCents: number; createdAt: string };
export type PayResult = { status: 201; order: Order } | { status: 402 } | { status: 503 } | { status: 410 };

const LEASE_S = 40;
const WAIT_MS = +(process.env.CHECKOUT_WAIT_MS || 15000);      // how long one request waits for the provider
const ATTEMPT_MS = +(process.env.PAYMENT_ATTEMPT_MS || 30000); // how long one provider call may take

type G = typeof globalThis & { __dropFlights?: Map<string, Promise<PayResult>> };
const g = globalThis as G;
const flights = (g.__dropFlights ||= new Map());
const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));

const toOrder = (r: { id: string; event_id: number; seats: number[]; amount_cents: number; created_at: Date }): Order =>
  ({ orderId: r.id, eventId: r.event_id, seatNos: r.seats, amountCents: r.amount_cents, createdAt: new Date(r.created_at).toISOString() });

export async function orderForHold(holdId: string): Promise<Order | null> {
  const r = await q("SELECT id, event_id, seats, amount_cents, created_at FROM orders WHERE hold_id = $1", [holdId]);
  return r.rows.length ? toOrder(r.rows[0]) : null;
}

async function finalize(holdId: string, chargeId: string | null): Promise<Order> {
  const c = await pool().connect();
  try {
    await c.query("BEGIN");
    const h = await c.query("UPDATE holds SET status = 'purchased', pay_lease_until = NULL WHERE id = $1 AND status = 'active' RETURNING user_id, event_id, seats, amount_cents", [holdId]);
    if (h.rows.length) {
      const x = h.rows[0];
      await c.query("INSERT INTO orders (id, hold_id, user_id, event_id, seats, amount_cents, charge_id) VALUES ($1,$2,$3,$4,$5,$6,$7) ON CONFLICT (hold_id) DO NOTHING",
        ["ord_" + crypto.randomBytes(12).toString("hex"), holdId, x.user_id, x.event_id, x.seats, x.amount_cents, chargeId]);
      await c.query("UPDATE seat_claims SET sold = true WHERE hold_id = $1", [holdId]);
    }
    const o = await c.query("SELECT id, event_id, seats, amount_cents, created_at FROM orders WHERE hold_id = $1", [holdId]);
    await c.query("COMMIT");
    if (!o.rows.length) throw new Error("charged hold " + holdId + " is not active and has no order");
    return toOrder(o.rows[0]);
  } catch (e) {
    try { await c.query("ROLLBACK"); } catch {}
    throw e;
  } finally { c.release(); }
}

async function finalizeWithRetry(holdId: string, chargeId: string | null): Promise<Order | null> {
  for (let i = 0; i < 8; i++) {
    try { return await finalize(holdId, chargeId); } catch (e) { console.error("finalize", holdId, String(e)); await sleep(250 * (i + 1)); }
  }
  return null; // the lease stays; the reconciler replays the charge (same key, no new money) and finalizes
}

const clearLease = async (holdId: string) => {
  for (let i = 0; i < 5; i++) {
    try { await q("UPDATE holds SET pay_lease_until = NULL WHERE id = $1 AND status = 'active'", [holdId]); return; } catch { await sleep(300 * (i + 1)); }
  }
};

/** Runs with the lease held. Ends with a definite answer, or leaves the lease to lapse for the reconciler. */
async function drive(holdId: string, amountCents: number): Promise<PayResult> {
  const beat = setInterval(() => {
    q(`UPDATE holds SET pay_lease_until = clock_timestamp() + interval '${LEASE_S} seconds' WHERE id = $1 AND status = 'active' AND pay_lease_until IS NOT NULL`, [holdId]).catch(() => {});
  }, 10000);
  try {
    if (amountCents <= 0) { // free tickets: nothing to charge
      const o = await finalizeWithRetry(holdId, null);
      return o ? { status: 201, order: o } : { status: 503 };
    }
    for (let attempt = 0; attempt < 40; attempt++) {
      let res: Response;
      try {
        res = await fetch(paymentUrl() + "/charges", {
          method: "POST",
          headers: { "content-type": "application/json", "idempotency-key": holdId },
          body: JSON.stringify({ amountCents, reference: holdId }),
          signal: AbortSignal.timeout(ATTEMPT_MS),
        });
      } catch {
        // no answer: the charge may or may not exist. Ask again with the same key until the provider says.
        await sleep(Math.min(5000, 500 * (attempt + 1)));
        continue;
      }
      let body: { id?: string; status?: string } = {};
      try { body = await res.json(); } catch {}
      if (res.status === 201 || res.status === 200) {
        const o = await finalizeWithRetry(holdId, body.id || null);
        return o ? { status: 201, order: o } : { status: 503 };
      }
      await clearLease(holdId); // a definite "no money taken": the hold is as it was
      return res.status === 402 ? { status: 402 } : { status: 503 };
    }
    return { status: 503 };
  } finally { clearInterval(beat); }
}

async function takeLease(holdId: string, userId: number | null): Promise<number | null> {
  // a fresh attempt needs an unexpired hold; a lapsed lease (unknown outcome) can be taken over at any time
  const r = await q(
    `UPDATE holds SET pay_lease_until = clock_timestamp() + interval '${LEASE_S} seconds'
      WHERE id = $1 AND status = 'active' AND ($2::bigint IS NULL OR user_id = $2)
        AND ((pay_lease_until IS NULL AND expires_at > clock_timestamp()) OR pay_lease_until < clock_timestamp())
      RETURNING amount_cents`, [holdId, userId]);
  return r.rows.length ? r.rows[0].amount_cents : null;
}

function startFlight(holdId: string, amountCents: number): Promise<PayResult> {
  const p = drive(holdId, amountCents).catch((e) => { console.error("payment", holdId, String(e)); return { status: 503 } as PayResult; })
    .finally(() => flights.delete(holdId));
  flights.set(holdId, p);
  return p;
}

const within = (p: Promise<PayResult>, ms: number) => {
  let t: NodeJS.Timeout;
  return Promise.race([p, new Promise<PayResult>((r) => { t = setTimeout(() => r({ status: 503 }), ms); })]).finally(() => clearTimeout(t));
};

/** null: no such hold for this user. */
export async function checkout(holdId: string, userId: number): Promise<PayResult | null> {
  const deadline = Date.now() + WAIT_MS;
  for (;;) {
    const left = deadline - Date.now();
    if (left <= 0) return { status: 503 };
    const f = flights.get(holdId);
    if (f) {
      // same hold already being paid in this process (double click): share its answer. Check the owner first.
      const own = await q("SELECT 1 FROM holds WHERE id = $1 AND user_id = $2", [holdId, userId]);
      if (!own.rows.length) return null;
      return within(f, left);
    }
    const amount = await takeLease(holdId, userId);
    if (amount !== null) {
      const again = flights.get(holdId);
      return within(again || startFlight(holdId, amount), left);
    }
    const r = await q("SELECT status, pay_lease_until IS NOT NULL AS paying, expires_at > clock_timestamp() AS live FROM holds WHERE id = $1 AND user_id = $2", [holdId, userId]);
    if (!r.rows.length) return null;
    const h = r.rows[0];
    if (h.status === "purchased") { const o = await orderForHold(holdId); if (o) return { status: 201, order: o }; }
    else if (h.status !== "active") return { status: 410 };       // expired or released
    else if (!h.paying && !h.live) return { status: 410 };        // past its time and not being paid
    else if (!h.paying) continue;                                 // the other attempt just ended without a charge: try now
    await sleep(200); // another replica is paying for it: wait for its answer
  }
}

/** Picks up payments whose process died mid-flight. */
export async function reconcile(): Promise<void> {
  const r = await q("SELECT id FROM holds WHERE status = 'active' AND pay_lease_until IS NOT NULL AND pay_lease_until < clock_timestamp() LIMIT 200");
  for (const row of r.rows) {
    if (flights.has(row.id)) continue;
    const amount = await takeLease(row.id, null);
    if (amount !== null && !flights.has(row.id)) startFlight(row.id, amount);
  }
}
