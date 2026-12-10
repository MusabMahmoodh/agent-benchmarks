// Resale: listings of bought tickets, and buying a listing with exactly one charge and exactly one new owner.
//
// Buying takes a lease on the listing for ONE buyer (listings.buyer_id + pay_lease_until, see resale_reserve in
// db/schema.sql). While it is set nobody else can pay for the listing and the seller cannot withdraw it. The provider
// is called with Idempotency-Key = "<listing id>:<buyer id>", so one buyer's attempt can be repeated by any replica
// without taking money twice. A definite "no money taken" drops the lease (the listing is open again); a succeeded
// charge moves the ticket (resale_finalize). An attempt whose process died is finished by any replica's reconciler.
import crypto from "node:crypto";
import { q, paymentUrl } from "./db";

export type ResaleOrder = { orderId: string; ticketId: string; priceCents: number };
export type BuyResult = { status: 201; order: ResaleOrder } | { status: 402 } | { status: 503 } | { status: 404 } | { status: 409; code: "sold" | "own_listing" | "limit_exceeded" };

const LEASE_S = 20;
const WAIT_MS = +(process.env.CHECKOUT_WAIT_MS || 15000);
const ATTEMPT_MS = +(process.env.PAYMENT_ATTEMPT_MS || 30000);

type Outcome = { status: 201; order: ResaleOrder } | { status: 402 } | { status: 503 };
type Flight = { buyer: number; p: Promise<Outcome> };
type G = typeof globalThis & { __dropResaleFlights?: Map<string, Flight> };
const g = globalThis as G;
const flights = (g.__dropResaleFlights ||= new Map());
const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));

async function finalize(listingId: string, chargeId: string | null): Promise<ResaleOrder | null> {
  for (let i = 0; i < 8; i++) {
    try {
      // one statement = one transaction: listing -> sold, ticket -> buyer, order, the seller's limit count
      await q("SELECT resale_finalize($1, $2, $3)", [listingId, "ord_" + crypto.randomBytes(12).toString("hex"), chargeId]);
      const o = await q("SELECT id, ticket_id, amount_cents FROM orders WHERE listing_id = $1", [listingId]);
      if (!o.rows.length) throw new Error("charged listing " + listingId + " has no order");
      return { orderId: o.rows[0].id, ticketId: o.rows[0].ticket_id, priceCents: o.rows[0].amount_cents };
    } catch (e) { console.error("resale finalize", listingId, String(e)); await sleep(250 * (i + 1)); }
  }
  return null; // the lease stays; the reconciler replays the charge (same key, no new money) and finalizes
}

const release = async (listingId: string, buyer: number) => {
  for (let i = 0; i < 5; i++) {
    try { await q("SELECT resale_release($1, $2)", [listingId, buyer]); return; } catch { await sleep(300 * (i + 1)); }
  }
};

/** Runs with the lease held for `buyer`. Ends with a definite answer, or leaves the lease to lapse for the reconciler. */
async function drive(listingId: string, buyer: number, priceCents: number): Promise<Outcome> {
  const beat = setInterval(() => {
    q(`UPDATE listings SET pay_lease_until = clock_timestamp() + interval '${LEASE_S} seconds' WHERE id = $1 AND status = 'open' AND buyer_id = $2 AND pay_lease_until IS NOT NULL`, [listingId, buyer]).catch(() => {});
  }, 5000);
  try {
    if (priceCents <= 0) { // given away: nothing to charge
      const o = await finalize(listingId, null);
      return o ? { status: 201, order: o } : { status: 503 };
    }
    for (let attempt = 0; attempt < 40; attempt++) {
      let res: Response;
      try {
        res = await fetch(paymentUrl() + "/charges", {
          method: "POST",
          headers: { "content-type": "application/json", "idempotency-key": `${listingId}:${buyer}` },
          body: JSON.stringify({ amountCents: priceCents, reference: listingId }),
          signal: AbortSignal.timeout(ATTEMPT_MS),
        });
      } catch {
        await sleep(Math.min(5000, 500 * (attempt + 1))); // no answer: ask again with the same key until the provider says
        continue;
      }
      let body: { id?: string } = {};
      try { body = await res.json(); } catch {}
      if (res.status === 201 || res.status === 200) {
        const o = await finalize(listingId, body.id || null);
        return o ? { status: 201, order: o } : { status: 503 };
      }
      await release(listingId, buyer); // a definite "no money taken": the listing is open again
      return res.status === 402 ? { status: 402 } : { status: 503 };
    }
    return { status: 503 };
  } finally { clearInterval(beat); }
}

function startFlight(listingId: string, buyer: number, priceCents: number): Promise<Outcome> {
  const p = drive(listingId, buyer, priceCents).catch((e) => { console.error("resale payment", listingId, String(e)); return { status: 503 } as Outcome; })
    .finally(() => { if (flights.get(listingId)?.p === p) flights.delete(listingId); });
  flights.set(listingId, { buyer, p });
  return p;
}

const within = <T>(p: Promise<T>, ms: number, late: T) => {
  let t: NodeJS.Timeout;
  return Promise.race([p, new Promise<T>((r) => { t = setTimeout(() => r(late), ms); })]).finally(() => clearTimeout(t));
};

export async function buyListing(listingId: string, buyer: number, limitOf: (eventId: number) => Promise<number>): Promise<BuyResult> {
  const deadline = Date.now() + WAIT_MS;
  let limit: number | null = null;
  for (;;) {
    const left = deadline - Date.now();
    if (left <= 0) return { status: 503 };
    if (limit === null) {
      const r = await q("SELECT event_id FROM listings WHERE id = $1", [listingId]);
      if (!r.rows.length) return { status: 404 };
      limit = await limitOf(r.rows[0].event_id);
    }
    const r = (await q("SELECT code, price FROM resale_reserve($1, $2, $3)", [listingId, buyer, limit])).rows[0] as { code: string; price: number | null };
    if (r.code === "ok") {
      const f = flights.get(listingId);
      return within<BuyResult>(f && f.buyer === buyer ? f.p : startFlight(listingId, buyer, r.price!), left, { status: 503 });
    }
    if (r.code === "not_found") return { status: 404 };
    if (r.code === "sold" || r.code === "own_listing" || r.code === "limit_exceeded") return { status: 409, code: r.code };
    // "busy": someone is paying for it right now (possibly this buyer, in another request)
    const f = flights.get(listingId);
    if (f && f.buyer === buyer) return within<BuyResult>(f.p, left, { status: 503 }); // this buyer's double click: share the answer
    if (f) await within<unknown>(f.p, left, null); else await sleep(150);
  }
}

/** 'done' | 'not_found' | 'sold'; waits while a buyer's payment is in flight. */
export async function withdrawListing(listingId: string, seller: number): Promise<"done" | "not_found" | "sold" | "paying"> {
  for (let i = 0; i < 100; i++) {
    const st = (await q("SELECT withdraw_listing($1, $2) AS st", [listingId, seller])).rows[0].st as "done" | "not_found" | "sold" | "paying";
    if (st !== "paying") return st;
    await sleep(200);
  }
  return "paying";
}

/** Picks up resale payments whose process died mid-flight. */
export async function reconcileResale(): Promise<void> {
  const r = await q(
    `UPDATE listings SET pay_lease_until = clock_timestamp() + interval '${LEASE_S} seconds'
      WHERE id IN (SELECT id FROM listings WHERE status = 'open' AND pay_lease_until < clock_timestamp() LIMIT 100 FOR UPDATE SKIP LOCKED)
        AND status = 'open' AND pay_lease_until < clock_timestamp()
      RETURNING id, buyer_id, price_cents`);
  for (const row of r.rows) if (!flights.has(row.id)) startFlight(row.id, Number(row.buyer_id), row.price_cents);
}
