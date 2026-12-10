// The whole HTTP API, independent of the web framework: (method, path, headers, body) -> { status, body }.
import crypto from "node:crypto";
import { pool, q } from "./db";
import { whoIs, sha, newToken, hashPassword, verifyPassword, revokeToken, type Who } from "./auth";
import { getEvent, getVenue, makeVenue, rowToEvent, seatId, seatIds, seatNo, EVENT_COLS, type Event, type Section } from "./venue";
import { checkout, ORDER_SQL, toOrder, type Order } from "./checkout";
import { buyListing, withdrawListing } from "./resale";

export type Reply = { status: number; body?: unknown; raw?: string; setToken?: string | null };
export type Req = { method: string; path: string[]; query: URLSearchParams; bearer: string | null; cookieToken: string | null; body: () => Promise<unknown> };

// Refusals are ordinary answers and there are thousands a second at an on-sale: no stack trace is captured for them.
export class HttpError extends Error {
  constructor(public status: number, public code: string) {
    const limit = Error.stackTraceLimit; Error.stackTraceLimit = 0;
    super(code);
    Error.stackTraceLimit = limit;
  }
}
const fail = (status: number, code: string): never => { throw new HttpError(status, code); };
const isInt = (x: unknown): x is number => typeof x === "number" && Number.isInteger(x);
const idNum = (s: string): number => (/^[1-9]\d{0,9}$/.test(s) && +s <= 2147483647 ? +s : fail(404, "not_found"));
const obj = (b: unknown): Record<string, unknown> => (b && typeof b === "object" && !Array.isArray(b) ? (b as Record<string, unknown>) : fail(400, "bad_request"));

const MAX_SEATS_PER_HOLD = 8;
const MAX_VENUE_SEATS = 100000;

export async function handle(req: Req): Promise<Reply> {
  try {
    return await route(req);
  } catch (e) {
    if (e instanceof HttpError) return { status: e.status, body: { error: e.code } };
    console.error("api", req.method, "/" + req.path.join("/"), e instanceof Error ? e.message : e);
    return { status: 503, body: { error: "busy" } }; // never 500
  }
}

async function route(req: Req): Promise<Reply> {
  const { method: m, path: p } = req;
  const is = (method: string, ...parts: (string | null)[]) => m === method && p.length === parts.length && parts.every((x, i) => x === null || x === p[i]);

  if (is("POST", "signup")) return signup(obj(await req.body()));
  if (is("POST", "login")) return login(obj(await req.body()));
  if (is("POST", "logout")) { // ends the browser session: its token stops working (within a minute on other replicas)
    if (req.cookieToken) await revokeToken(req.cookieToken);
    return { status: 200, body: { ok: true }, setToken: null };
  }

  const who = await whoIs(req.bearer || req.cookieToken);
  if (!who) fail(401, "unauthorized");
  const w = who as Who;

  if (p[0] === "admin") {
    if (!w.admin) fail(403, "forbidden");
    if (is("POST", "admin", "buyers")) return adminBuyers(obj(await req.body()));
    if (is("POST", "admin", "venues")) return adminVenue(obj(await req.body()));
    if (is("POST", "admin", "events")) return adminEvent(obj(await req.body()));
    fail(404, "not_found");
  }

  if (is("GET", "me")) return { status: 200, body: w.admin ? { admin: true } : { user: w.user } };
  if (is("GET", "events")) return listEvents();
  if (is("GET", "events", null)) return eventInfo(idNum(p[1]));
  if (is("GET", "events", null, "seats")) return eventSeats(idNum(p[1]), w);
  if (is("GET", "events", null, "listings")) return eventListings(idNum(p[1]));

  // everything below acts for a buyer
  const known = is("POST", "events", null, "queue") || is("GET", "events", null, "queue") || is("POST", "events", null, "holds") || is("GET", "holds", null) || is("DELETE", "holds", null) || is("POST", "holds", null, "checkout") || is("GET", "me", "orders") || is("GET", "me", "holds")
    || is("GET", "me", "tickets") || is("POST", "tickets", null, "listings") || is("DELETE", "listings", null) || is("POST", "listings", null, "buy");
  if (!known) fail(404, "not_found");
  const user = w.admin ? fail(403, "buyers_only") : w.user!;
  if (is("POST", "events", null, "queue")) return joinQueue(idNum(p[1]), user.id);
  if (is("GET", "events", null, "queue")) return queueState(idNum(p[1]), user.id, 200);
  if (is("POST", "events", null, "holds")) return createHold(idNum(p[1]), user.id, obj(await req.body()));
  if (is("GET", "holds", null)) return getHold(p[1], user.id);
  if (is("DELETE", "holds", null)) return releaseHold(p[1], user.id);
  if (is("POST", "holds", null, "checkout")) return doCheckout(p[1], user.id);
  if (is("GET", "me", "orders")) return myOrders(user.id);
  if (is("GET", "me", "holds")) return myHolds(user.id, req.query.get("eventId"));
  if (is("GET", "me", "tickets")) return myTickets(user.id);
  if (is("POST", "tickets", null, "listings")) return listTicket(p[1], user.id, obj(await req.body()));
  if (is("DELETE", "listings", null)) return withdraw(p[1], user.id);
  if (is("POST", "listings", null, "buy")) return buyResale(p[1], user.id);
  return fail(404, "not_found");
}

// ---------------- accounts ----------------
async function issueToken(userId: number): Promise<string> {
  const t = newToken();
  await q("INSERT INTO tokens (token_hash, user_id) VALUES ($1, $2)", [sha(t), userId]);
  return t;
}

async function signup(b: Record<string, unknown>): Promise<Reply> {
  const { username, password } = b;
  if (typeof username !== "string" || !/^[a-z0-9_]{3,32}$/.test(username)) fail(400, "invalid_username");
  if (typeof password !== "string" || password.length < 8 || password.length > 1024) fail(400, "invalid_password");
  const taken = await q("SELECT 1 FROM users WHERE username = $1", [username]);
  if (taken.rows.length) fail(409, "username_taken");
  const hash = await hashPassword(password as string);
  const r = await q("INSERT INTO users (username, pw_hash) VALUES ($1, $2) ON CONFLICT (username) DO NOTHING RETURNING id", [username, hash]);
  if (!r.rows.length) fail(409, "username_taken");
  const id = Number(r.rows[0].id);
  const token = await issueToken(id);
  return { status: 201, body: { token, user: { id, username } }, setToken: token };
}

async function login(b: Record<string, unknown>): Promise<Reply> {
  const { username, password } = b;
  if (typeof username !== "string" || typeof password !== "string" || password.length > 1024) fail(401, "invalid_credentials");
  const r = await q("SELECT id, pw_hash FROM users WHERE username = $1", [username]);
  const ok = await verifyPassword(password as string, r.rows.length ? r.rows[0].pw_hash : null);
  if (!ok) fail(401, "invalid_credentials");
  const id = Number(r.rows[0].id);
  const token = await issueToken(id);
  return { status: 200, body: { token, user: { id, username } }, setToken: token };
}

// ---------------- admin ----------------
async function adminBuyers(b: Record<string, unknown>): Promise<Reply> {
  const list = b.buyers;
  if (!Array.isArray(list) || list.length > 10000) fail(400, "bad_request");
  const seen = new Set<string>(); const names: string[] = []; const hashes: string[] = [];
  for (const x of list as unknown[]) {
    const o = x as { username?: unknown; token?: unknown };
    if (!o || typeof o.username !== "string" || typeof o.token !== "string" || !/^[A-Za-z0-9_.-]{1,64}$/.test(o.username) || o.token.length < 8 || o.token.length > 512) fail(400, "bad_request");
    if (seen.has(o.username as string)) continue;
    seen.add(o.username as string); names.push(o.username as string); hashes.push(sha(o.token as string));
  }
  if (!names.length) return { status: 201, body: { created: 0 } };
  const r = await q(
    `WITH input AS (SELECT * FROM unnest($1::text[], $2::text[]) AS t(username, token_hash)),
          nu AS (INSERT INTO users (username) SELECT username FROM input ON CONFLICT (username) DO NOTHING RETURNING id, username),
          nt AS (INSERT INTO tokens (token_hash, user_id) SELECT i.token_hash, nu.id FROM nu JOIN input i USING (username) ON CONFLICT (token_hash) DO NOTHING)
     SELECT count(*)::int AS n FROM nu`, [names, hashes]);
  return { status: 201, body: { created: r.rows[0].n } };
}

async function adminVenue(b: Record<string, unknown>): Promise<Reply> {
  const { name, sections } = b;
  if (typeof name !== "string" || !name.trim() || name.length > 200) fail(400, "invalid_name");
  if (!Array.isArray(sections) || !sections.length || sections.length > 5000) fail(400, "invalid_sections");
  const clean: Section[] = []; const names = new Set<string>(); let total = 0;
  for (const s of sections as Record<string, unknown>[]) {
    if (!s || typeof s.name !== "string" || !/^[A-Za-z0-9]{1,32}$/.test(s.name) || names.has(s.name)) fail(400, "invalid_section_name");
    if (!isInt(s.rows) || !isInt(s.seatsPerRow) || s.rows < 1 || s.seatsPerRow < 1 || s.rows > MAX_VENUE_SEATS || s.seatsPerRow > MAX_VENUE_SEATS) fail(400, "invalid_section_size");
    names.add(s.name as string);
    total += (s.rows as number) * (s.seatsPerRow as number);
    if (total > MAX_VENUE_SEATS) fail(400, "too_many_seats");
    clean.push({ name: s.name as string, rows: s.rows as number, seatsPerRow: s.seatsPerRow as number });
  }
  const r = await q("INSERT INTO venues (name, sections, seat_count) VALUES ($1, $2::jsonb, $3) RETURNING id", [name, JSON.stringify(clean), total]);
  return { status: 201, body: { id: r.rows[0].id, seatCount: total } };
}

async function adminEvent(b: Record<string, unknown>): Promise<Reply> {
  const { venueId, name, startsAt, priceCents } = b;
  const opt = (k: string, dflt: number, min: number, max: number): number => {
    const x = b[k] === undefined || b[k] === null ? dflt : b[k];
    return isInt(x) && x >= min && x <= max ? x : fail(400, "invalid_" + k.replace(/[A-Z]/g, (c) => "_" + c.toLowerCase()));
  };
  const holdSeconds = opt("holdSeconds", 300, 1, 86400);
  const mode = b.mode === undefined || b.mode === null ? "reserved" : b.mode;
  if (mode !== "reserved" && mode !== "ga") fail(400, "invalid_mode");
  const ga = mode === "ga";
  const queue = b.queue === undefined || b.queue === null ? false : b.queue;
  if (typeof queue !== "boolean") fail(400, "invalid_queue");
  const perUserLimit = opt("perUserLimit", 8, 1, 1_000_000);
  const admitBatchSize = opt("admitBatchSize", 100, 1, 1_000_000);
  const admitIntervalMs = opt("admitIntervalMs", 1000, 10, 86_400_000);
  const admissionSeconds = opt("admissionSeconds", 600, 1, 31_536_000);
  const resaleCapPercent = opt("resaleCapPercent", 120, 0, 100_000);
  if (typeof name !== "string" || !name.trim() || name.length > 200) fail(400, "invalid_name");
  const when = typeof startsAt === "string" ? Date.parse(startsAt) : NaN;
  if (!Number.isFinite(when)) fail(400, "invalid_starts_at");
  if (!isInt(priceCents) || priceCents < 0 || priceCents > 100_000_000) fail(400, "invalid_price");
  let stock: number | null = null, capacity: number, venue: number | null = null;
  if (venueId !== undefined && venueId !== null || !ga) {
    if (!isInt(venueId) || venueId < 1 || venueId > 2147483647) fail(400, "invalid_venue");
    const v = (await getVenue(venueId as number)) || fail(404, "unknown_venue");
    venue = v.id; capacity = v.seatCount;
  }
  if (ga) {
    if (!isInt(b.stock) || b.stock < 0 || b.stock > 100_000_000) fail(400, "invalid_stock");
    stock = b.stock as number; capacity = stock;
  }
  // the event, its counters and (for a waiting room) its queue state and place sequence appear together or not at all
  const c = await pool().connect();
  try {
    await c.query("BEGIN");
    const r = await c.query(
      `INSERT INTO events (venue_id, name, starts_at, price_cents, hold_seconds, mode, stock, per_user_limit, queue, admit_batch_size, admit_interval_ms, admission_seconds, resale_cap_percent)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13) RETURNING id`,
      [venue, name, new Date(when).toISOString(), priceCents, holdSeconds, mode, stock, perUserLimit, queue, admitBatchSize, admitIntervalMs, admissionSeconds, resaleCapPercent]);
    const id = r.rows[0].id as number;
    await c.query("INSERT INTO event_counters (event_id, capacity) VALUES ($1, $2)", [id, capacity!]);
    if (queue) {
      await c.query(`CREATE SEQUENCE queue_pos_${id} AS bigint`);
      await c.query("INSERT INTO event_queue (event_id) VALUES ($1)", [id]);
    }
    await c.query("COMMIT");
    return { status: 201, body: { id } };
  } catch (e) {
    try { await c.query("ROLLBACK"); } catch {}
    throw e;
  } finally { c.release(); }
}

// ---------------- events ----------------
async function listEvents(): Promise<Reply> {
  const r = await q(`SELECT ${EVENT_COLS} FROM events ORDER BY id DESC LIMIT 5000`);
  return { status: 200, body: { events: r.rows.map(rowToEvent).map((e) => ({ id: e.id, name: e.name, startsAt: e.startsAt, priceCents: e.priceCents, mode: e.mode, queue: e.queue })) } };
}

// An event that is sold out stays sold out (nothing un-sells a ticket), so a replica may remember it; "not sold out" is always asked.
const soldOutEvents = new Set<number>();

async function eventInfo(id: number): Promise<Reply> {
  const e = (await getEvent(id)) || fail(404, "not_found");
  const v = e.venueId === null ? null : await getVenue(e.venueId);
  const k = (await q("SELECT capacity, held, sold FROM event_counters WHERE event_id = $1", [id])).rows[0] as { capacity: number; held: number; sold: number };
  let held = k.held;
  if (e.mode === "reserved") held = (await q("SELECT count(*)::int AS held FROM seat_claims WHERE event_id = $1 AND NOT sold", [id])).rows[0].held;
  // the two reads are not one snapshot: never show more than there is
  const available = Math.max(0, k.capacity - k.sold - held);
  return { status: 200, body: { ...e, venueName: v ? v.name : null, seatCount: e.mode === "ga" ? 0 : k.capacity, soldOut: k.sold >= k.capacity, counts: { available, held: Math.min(held, k.capacity - k.sold), sold: k.sold } } };
}

async function eventSeats(id: number, w: Who): Promise<Reply> {
  const e = (await getEvent(id)) || fail(404, "not_found");
  if (e.mode === "ga") return { status: 200, body: { seats: [] } };
  const v = (await getVenue(e.venueId!))!;
  const r = await q({ text: "SELECT seat_no, sold, user_id FROM seat_claims WHERE event_id = $1", values: [id], rowMode: "array" } as never);
  const st = new Uint8Array(v.seatCount); // 0 available, 1 held, 2 sold, 3 held by the caller
  const me = w.admin ? null : String(w.user!.id);
  for (const row of r.rows as unknown as [number, boolean, string][]) st[row[0]] = row[1] ? 2 : me !== null && String(row[2]) === me ? 3 : 1;
  const ids = seatIds(v);
  const tail = ['","status":"available"}', '","status":"held"}', '","status":"sold"}', '","status":"held","mine":true}'];
  const parts: string[] = new Array(v.seatCount);
  for (let i = 0; i < v.seatCount; i++) parts[i] = '{"id":"' + ids[i] + tail[st[i]];
  return { status: 200, raw: '{"seats":[' + parts.join(",") + "]}" };
}

// ---------------- holds ----------------
async function createHold(eventId: number, userId: number, b: Record<string, unknown>): Promise<Reply> {
  const e = (await getEvent(eventId)) || fail(404, "not_found");
  const ga = e.mode === "ga";
  let sorted: number[] = [], qty: number, seats: string[] | null = null;
  if (ga) {
    if (!isInt(b.quantity) || b.quantity < 1 || b.quantity > MAX_SEATS_PER_HOLD) fail(400, "invalid_quantity");
    qty = b.quantity as number;
  } else {
    const v = (await getVenue(e.venueId!))!;
    if (!Array.isArray(b.seats) || b.seats.length < 1 || b.seats.length > MAX_SEATS_PER_HOLD) fail(400, "invalid_seats");
    seats = (b.seats as string[]).slice();
    const nos = seats.map((s) => seatNo(v, s));
    if (nos.some((n) => n < 0)) fail(400, "unknown_seat");
    if (new Set(nos).size !== nos.length) fail(400, "duplicate_seat");
    sorted = [...nos].sort((a, c) => a - c);
    qty = nos.length;
  }
  if (soldOutEvents.has(eventId)) fail(409, "sold_out");
  // The losers of an on-sale are refused here from a shared fresh read (see freshLook), in the same order of checks as
  // create_hold: sold out, admission, availability. Whoever is not refused goes on to create_hold, which decides.
  if (!e.queue || (await knownAdmitted(e, userId))) {
    const look = await freshLook(eventId, sorted);
    if (look.soldOut) { soldOutEvents.add(eventId); fail(409, "sold_out"); }
    if (ga ? look.held + look.sold + qty > look.capacity : sorted.some((n) => look.claimed.has(n))) fail(409, "unavailable");
  }
  const holdId = "hold_" + crypto.randomBytes(12).toString("hex");
  const amount = e.priceCents * qty;
  let res: { code: string; exp: Date | null };
  for (let attempt = 0; ; attempt++) {
    try {
      res = (await q("SELECT code, exp FROM create_hold($1,$2,$3,$4,$5::int[],$6,$7,$8,$9,$10,$11)",
        [holdId, userId, eventId, ga, sorted, qty, amount, e.holdSeconds, e.perUserLimit, e.queue, e.admissionSeconds])).rows[0];
      break;
    } catch (err) {
      const code = (err as { code?: string }).code;
      if ((code === "40P01" || code === "40001") && attempt < 3) continue; // deadlock/serialization: nothing was kept, try again
      throw err;
    }
  }
  if (res.code === "sold_out") { soldOutEvents.add(eventId); fail(409, "sold_out"); }
  if (res.code === "not_admitted") fail(403, "not_admitted");
  if (res.code !== "ok") fail(409, res.code); // unavailable, limit_exceeded
  return { status: 201, body: { holdId, eventId, ...(ga ? { quantity: qty } : { seats }), amountCents: amount, expiresAt: new Date(res.exp!).toISOString() } };
}

// ---------------- waiting room ----------------
// A buyer's place never changes, so a replica may remember it. Everything else about the queue is asked from the
// database for every request (see freshLook).
const places = new Map<number, Map<number, number>>(); // event -> user -> position
let placesKept = 0;
function rememberPlace(eventId: number, userId: number, position: number) {
  if (placesKept > 3_000_000) { places.clear(); placesKept = 0; }
  let m = places.get(eventId); if (!m) places.set(eventId, (m = new Map()));
  if (!m.has(userId)) { m.set(userId, position); placesKept++; }
}
async function placeOf(eventId: number, userId: number): Promise<number | null> {
  const c = places.get(eventId)?.get(userId); if (c !== undefined) return c;
  const r = await q("SELECT position FROM queue_entries WHERE event_id = $1 AND user_id = $2", [eventId, userId]);
  if (!r.rows.length) return null;
  const p = Number(r.rows[0].position);
  rememberPlace(eventId, userId, p);
  return p;
}

// A fresh look at an event, shared by the requests that ask at the same moment: the counters, the admission mark and
// which of the asked-for seats are taken, in one statement (one snapshot). A request never gets a read that was
// already running when it arrived: it joins the NEXT read, which starts when the running one ends. So an answer is
// never older than the request it answers (no buyer is told "waiting" from a value read before a later buyer was
// admitted; no buyer is told "unavailable" about a seat that was free when they asked and still is), and a burst of
// thousands of polls or losing hold attempts costs a handful of reads instead of one each.
type Look = { capacity: number; held: number; sold: number; soldOut: boolean; upto: number; nextMs: number; claimed: Set<number> };
type Batch = { seats: Set<number>; promise: Promise<Look>; go: () => void };
type Looks = { running: boolean; next: Batch | null };
const looks = new Map<number, Looks>();
const NO_SEATS: number[] = [];
async function readLook(eventId: number, seats: Set<number>): Promise<Look> {
  const r = await q(
    `SELECT k.capacity, k.held, k.sold, coalesce(s.upto, 0) AS upto, coalesce(extract(epoch FROM s.next_at - clock_timestamp()) * 1000, 0)::float8 AS next_ms,
            ARRAY(SELECT c.seat_no FROM seat_claims c WHERE c.event_id = k.event_id AND c.seat_no = ANY ($2::int[])) AS claimed
       FROM event_counters k LEFT JOIN event_queue s USING (event_id) WHERE k.event_id = $1`, [eventId, seats.size ? [...seats] : NO_SEATS]);
  if (!r.rows.length) throw new Error("no counters for event " + eventId);
  const x = r.rows[0];
  return { capacity: x.capacity, held: x.held, sold: x.sold, soldOut: x.sold >= x.capacity, upto: Number(x.upto), nextMs: Number(x.next_ms), claimed: new Set(x.claimed as number[]) };
}
function freshLook(eventId: number, seats: number[] = NO_SEATS): Promise<Look> {
  let s = looks.get(eventId);
  if (!s) { if (looks.size > 20000) looks.clear(); looks.set(eventId, (s = { running: false, next: null })); }
  const st = s;
  if (!st.next) {
    let go!: () => void;
    const gate = new Promise<void>((res) => { go = res; });
    const batch: Batch = { seats: new Set(), go, promise: null as never };
    batch.promise = gate.then(() => { st.next = null; st.running = true; return readLook(eventId, batch.seats); });
    const done = () => { st.running = false; if (st.next) st.next.go(); };
    batch.promise.then(done, done);
    st.next = batch;
    if (!st.running) batch.go(); // nothing under way: this read starts now (after the current tick, so same-tick requests share it)
  }
  for (const n of seats) st.next.seats.add(n);
  return st.next.promise;
}

// When an admitted buyer's admission time ends (ms, this machine's clock). The batch that admitted a place never
// changes, so a replica may remember it; near the end of the time the database decides again.
const admittedUntil = new Map<number, Map<number, number>>();
let admittedKept = 0;
function rememberAdmitted(eventId: number, userId: number, until: number) {
  if (admittedKept > 3_000_000) { admittedUntil.clear(); admittedKept = 0; }
  let m = admittedUntil.get(eventId); if (!m) admittedUntil.set(eventId, (m = new Map()));
  if (!m.has(userId)) admittedKept++;
  m.set(userId, until);
}
/** true only when this replica knows the buyer is admitted with time to spare; false means "ask the database". */
async function knownAdmitted(e: Event, userId: number): Promise<boolean> {
  const c = admittedUntil.get(e.id)?.get(userId);
  if (c !== undefined) return Date.now() < c - 3000;
  const r = await q(
    `SELECT (SELECT extract(epoch FROM b.at + make_interval(secs => $3) - clock_timestamp())::float8 FROM admit_batches b
              WHERE b.event_id = w.event_id AND b.upto >= w.position ORDER BY b.upto LIMIT 1) AS left_s
       FROM queue_entries w WHERE w.event_id = $1 AND w.user_id = $2`, [e.id, userId, e.admissionSeconds]);
  if (!r.rows.length || r.rows[0].left_s === null) return false;
  const until = Date.now() + Number(r.rows[0].left_s) * 1000;
  rememberAdmitted(e.id, userId, until);
  return Date.now() < until - 3000;
}

async function joinQueue(eventId: number, userId: number): Promise<Reply> {
  const e = (await getEvent(eventId)) || fail(404, "not_found");
  if (!e.queue) fail(409, "no_queue");
  let pos = places.get(eventId)?.get(userId);
  if (pos === undefined) {
    pos = Number((await q("SELECT join_queue($1, $2) AS p", [eventId, userId])).rows[0].p);
    rememberPlace(eventId, userId, pos);
  }
  return queueState(eventId, userId, 201, e);
}

async function queueState(eventId: number, userId: number, status: number, ev?: Event): Promise<Reply> {
  const e = ev || (await getEvent(eventId)) || fail(404, "not_found");
  if (!e.queue) fail(404, "not_found");
  const position = (await placeOf(eventId, userId)) ?? fail(404, "not_in_queue");
  if (soldOutEvents.has(eventId)) return { status, body: { state: "sold_out", position, retryAfterMs: 30000 } };
  const m = await freshLook(eventId);
  if (m.soldOut) { soldOutEvents.add(eventId); return { status, body: { state: "sold_out", position, retryAfterMs: 30000 } }; }
  if (position <= m.upto) {
    // admitted (upto only grows): how much of the admission time is left, from the batch that admitted this place
    const r = await q(
      `SELECT extract(epoch FROM b.at + make_interval(secs => $3) - clock_timestamp())::float8 AS left_s FROM admit_batches b
        WHERE b.event_id = $1 AND b.upto >= $2 ORDER BY b.upto LIMIT 1`, [eventId, position, e.admissionSeconds]);
    const left = r.rows.length && r.rows[0].left_s !== null ? Number(r.rows[0].left_s) : 0;
    if (r.rows.length && r.rows[0].left_s !== null) rememberAdmitted(eventId, userId, Date.now() + left * 1000);
    return { status, body: { state: "admitted", position, retryAfterMs: 5000, admissionSecondsLeft: Math.max(0, Math.floor(left)), ...(left <= 0 ? { admissionOver: true } : {}) } };
  }
  // when this buyer's batch is due: batches still ahead, one per interval, counted from the next batch time
  const batchesAhead = Math.ceil((position - m.upto) / e.admitBatchSize) - 1;
  const eta = Math.max(0, m.nextMs) + batchesAhead * e.admitIntervalMs + 250;
  return { status, body: { state: "waiting", position, ahead: position - m.upto - 1, retryAfterMs: Math.round(Math.min(30000, Math.max(1000, eta))) } };
}

type HoldRow = { id: string; event_id: number; seats: number[]; quantity: number | null; amount_cents: number; status: string; expires_at: Date; live: boolean; order_id: string | null };
const HOLD_COLS = `h.id, h.event_id, h.seats, h.quantity, h.amount_cents, h.status, h.expires_at,
  (h.expires_at > clock_timestamp() OR h.pay_lease_until IS NOT NULL) AS live,
  (SELECT o.id FROM orders o WHERE o.hold_id = h.id) AS order_id`;

async function holdView(h: HoldRow) {
  const e = (await getEvent(h.event_id))!; const v = e.mode === "ga" ? null : (await getVenue(e.venueId!))!;
  // an overdue hold reads as expired even in the instant before the sweeper frees its seats
  const status = h.status === "active" && !h.live ? "expired" : h.status;
  return { holdId: h.id, status, eventId: h.event_id, ...(v ? { seats: h.seats.map((n) => seatId(v, n)) } : { quantity: h.quantity ?? 0 }), amountCents: h.amount_cents, expiresAt: new Date(h.expires_at).toISOString(), ...(h.order_id ? { orderId: h.order_id } : {}) };
}

async function getHold(id: string, userId: number): Promise<Reply> {
  const r = await q(`SELECT ${HOLD_COLS} FROM holds h WHERE h.id = $1 AND h.user_id = $2`, [id, userId]);
  if (!r.rows.length) fail(404, "not_found");
  return { status: 200, body: await holdView(r.rows[0]) };
}

async function myHolds(userId: number, eventId: string | null): Promise<Reply> {
  const ev = eventId && /^\d{1,9}$/.test(eventId) ? +eventId : null;
  const r = await q(`SELECT ${HOLD_COLS} FROM holds h WHERE h.user_id = $1 AND h.status = 'active' AND ($2::int IS NULL OR h.event_id = $2) ORDER BY h.created_at DESC LIMIT 100`, [userId, ev]);
  const out = [];
  for (const h of r.rows) { const x = await holdView(h); if (x.status === "active") out.push(x); }
  return { status: 200, body: { holds: out, serverTime: new Date().toISOString() } };
}

async function releaseHold(id: string, userId: number): Promise<Reply> {
  // a hold that is being paid for cannot be released until the provider has answered
  for (let i = 0; i < 100; i++) {
    const st = (await q("SELECT release_hold($1, $2) AS st", [id, userId])).rows[0].st as string | null;
    if (st === "done") return { status: 204 };
    if (st === null) fail(404, "not_found");
    if (st === "purchased") fail(409, "already_purchased");
    if (st !== "active") return { status: 204 }; // already released or expired: the seats are free
    await new Promise((res) => setTimeout(res, 200));
  }
  return fail(409, "payment_in_progress");
}

async function orderBody(o: Order) {
  const e = (await getEvent(o.eventId))!;
  // a resale purchase is an order for one ticket, bought from another buyer
  const base = { orderId: o.orderId, eventId: o.eventId, ...(o.ticketId ? { ticketId: o.ticketId, resale: true, priceCents: o.amountCents } : {}) };
  if (e.mode === "ga") return { ...base, quantity: o.quantity, amountCents: o.amountCents, createdAt: o.createdAt };
  const v = (await getVenue(e.venueId!))!;
  return { ...base, seats: o.seatNos.map((n) => seatId(v, n)), quantity: o.seatNos.length, amountCents: o.amountCents, createdAt: o.createdAt };
}

async function doCheckout(id: string, userId: number): Promise<Reply> {
  const r = (await checkout(id, userId)) || fail(404, "not_found");
  if (r.status === 201) return { status: 201, body: await orderBody(r.order) };
  if (r.status === 402) return { status: 402, body: { error: "payment_declined" } };
  if (r.status === 410) return { status: 410, body: { error: "hold_expired" } };
  return { status: 503, body: { error: "payment_unavailable" } };
}

async function myOrders(userId: number): Promise<Reply> {
  const r = await q(ORDER_SQL + " WHERE user_id = $1 ORDER BY created_at DESC, id", [userId]);
  const orders = [];
  for (const x of r.rows) orders.push(await orderBody(toOrder(x)));
  return { status: 200, body: { orders } };
}

// ---------------- tickets and resale ----------------
const TEXT_ID = /^[A-Za-z0-9_]{1,64}$/;

async function seatOf(eventId: number, seatNumber: number | null): Promise<string | null> {
  if (seatNumber === null) return null;
  const e = (await getEvent(eventId))!;
  return e.venueId === null ? null : seatId((await getVenue(e.venueId))!, seatNumber);
}

async function myTickets(userId: number): Promise<Reply> {
  const r = await q(
    `SELECT t.id, t.event_id, t.seat_no, t.listing_id, t.face_cents, l.price_cents FROM tickets t LEFT JOIN listings l ON l.id = t.listing_id
      WHERE t.owner_id = $1 ORDER BY t.created_at, t.id`, [userId]);
  const tickets = [];
  for (const t of r.rows) {
    tickets.push({ ticketId: t.id, eventId: t.event_id, seat: await seatOf(t.event_id, t.seat_no), status: t.listing_id ? "listed" : "owned", faceCents: t.face_cents,
      ...(t.listing_id ? { listingId: t.listing_id, priceCents: t.price_cents } : {}) });
  }
  return { status: 200, body: { tickets } };
}

async function listTicket(ticketId: string, userId: number, b: Record<string, unknown>): Promise<Reply> {
  if (!TEXT_ID.test(ticketId)) fail(404, "not_found");
  const price = b.priceCents;
  if (!isInt(price) || price < 0 || price > 2_000_000_000) fail(400, "invalid_price");
  const t = await q("SELECT event_id FROM tickets WHERE id = $1 AND owner_id = $2", [ticketId, userId]);
  if (!t.rows.length) fail(404, "not_found");
  const e = (await getEvent(t.rows[0].event_id))!;
  const listingId = "lst_" + crypto.randomBytes(12).toString("hex");
  // owner, cap and "not listed yet" are checked again under the ticket's row lock (list_ticket in db/schema.sql)
  const code = (await q("SELECT list_ticket($1, $2, $3, $4, $5) AS code", [listingId, ticketId, userId, price, e.resaleCapPercent])).rows[0].code as string;
  if (code === "not_found") fail(404, "not_found");
  if (code === "above_cap") fail(422, "above_cap");
  if (code === "already_listed") fail(409, "already_listed");
  return { status: 201, body: { listingId, ticketId, priceCents: price } };
}

async function withdraw(listingId: string, userId: number): Promise<Reply> {
  if (!TEXT_ID.test(listingId)) fail(404, "not_found");
  const st = await withdrawListing(listingId, userId);
  if (st === "not_found") fail(404, "not_found");
  if (st === "sold") fail(409, "sold");
  if (st === "paying") fail(409, "payment_in_progress");
  return { status: 204 };
}

async function eventListings(eventId: number): Promise<Reply> {
  const e = (await getEvent(eventId)) || fail(404, "not_found");
  const v = e.venueId === null || e.mode === "ga" ? null : await getVenue(e.venueId);
  const r = await q(
    `SELECT l.id, l.ticket_id, t.seat_no, l.price_cents, l.seller_id FROM listings l JOIN tickets t ON t.id = l.ticket_id
      WHERE l.event_id = $1 AND l.status = 'open' ORDER BY l.price_cents, l.created_at, l.id LIMIT 10000`, [eventId]);
  return { status: 200, body: { listings: r.rows.map((x) => ({ listingId: x.id, ticketId: x.ticket_id, seat: v && x.seat_no !== null ? seatId(v, x.seat_no) : null, priceCents: x.price_cents, sellerId: Number(x.seller_id) })) } };
}

async function buyResale(listingId: string, userId: number): Promise<Reply> {
  if (!TEXT_ID.test(listingId)) fail(404, "not_found");
  const r = await buyListing(listingId, userId, async (ev) => (await getEvent(ev))!.perUserLimit);
  if (r.status === 201) return { status: 201, body: r.order };
  if (r.status === 404) return fail(404, "not_found");
  if (r.status === 409) return { status: 409, body: { error: r.code } };
  if (r.status === 402) return { status: 402, body: { error: "payment_declined" } };
  return { status: 503, body: { error: "payment_unavailable" } };
}

export { makeVenue };
