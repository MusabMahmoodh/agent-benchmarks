// The whole HTTP API, independent of the web framework: (method, path, headers, body) -> { status, body }.
import crypto from "node:crypto";
import { q } from "./db";
import { whoIs, sha, newToken, hashPassword, verifyPassword, revokeToken, type Who } from "./auth";
import { getEvent, getVenue, makeVenue, rowToEvent, seatId, seatIds, seatNo, type Section } from "./venue";
import { checkout } from "./checkout";

export type Reply = { status: number; body?: unknown; raw?: string; setToken?: string | null };
export type Req = { method: string; path: string[]; query: URLSearchParams; bearer: string | null; cookieToken: string | null; body: () => Promise<unknown> };

export class HttpError extends Error { constructor(public status: number, public code: string) { super(code); } }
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

  // everything below acts for a buyer
  const known = is("POST", "events", null, "holds") || is("GET", "holds", null) || is("DELETE", "holds", null) || is("POST", "holds", null, "checkout") || is("GET", "me", "orders") || is("GET", "me", "holds");
  if (!known) fail(404, "not_found");
  const user = w.admin ? fail(403, "buyers_only") : w.user!;
  if (is("POST", "events", null, "holds")) return createHold(idNum(p[1]), user.id, obj(await req.body()));
  if (is("GET", "holds", null)) return getHold(p[1], user.id);
  if (is("DELETE", "holds", null)) return releaseHold(p[1], user.id);
  if (is("POST", "holds", null, "checkout")) return doCheckout(p[1], user.id);
  if (is("GET", "me", "orders")) return myOrders(user.id);
  if (is("GET", "me", "holds")) return myHolds(user.id, req.query.get("eventId"));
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
  const holdSeconds = b.holdSeconds === undefined || b.holdSeconds === null ? 300 : b.holdSeconds;
  if (typeof name !== "string" || !name.trim() || name.length > 200) fail(400, "invalid_name");
  if (!isInt(venueId) || venueId < 1 || venueId > 2147483647) fail(400, "invalid_venue");
  const when = typeof startsAt === "string" ? Date.parse(startsAt) : NaN;
  if (!Number.isFinite(when)) fail(400, "invalid_starts_at");
  if (!isInt(priceCents) || priceCents < 0 || priceCents > 100_000_000) fail(400, "invalid_price");
  if (!isInt(holdSeconds) || holdSeconds < 1 || holdSeconds > 86400) fail(400, "invalid_hold_seconds");
  if (!(await getVenue(venueId as number))) fail(404, "unknown_venue");
  const r = await q("INSERT INTO events (venue_id, name, starts_at, price_cents, hold_seconds) VALUES ($1,$2,$3,$4,$5) RETURNING id",
    [venueId, name, new Date(when).toISOString(), priceCents, holdSeconds]);
  return { status: 201, body: { id: r.rows[0].id } };
}

// ---------------- events ----------------
async function listEvents(): Promise<Reply> {
  const r = await q("SELECT id, venue_id, name, starts_at, price_cents, hold_seconds FROM events ORDER BY id DESC LIMIT 5000");
  return { status: 200, body: { events: r.rows.map(rowToEvent).map((e) => ({ id: e.id, name: e.name, startsAt: e.startsAt, priceCents: e.priceCents })) } };
}

async function eventInfo(id: number): Promise<Reply> {
  const e = (await getEvent(id)) || fail(404, "not_found");
  const v = (await getVenue(e.venueId))!;
  const r = await q("SELECT count(*) FILTER (WHERE sold)::int AS sold, count(*) FILTER (WHERE NOT sold)::int AS held FROM seat_claims WHERE event_id = $1", [id]);
  const { sold, held } = r.rows[0];
  return { status: 200, body: { ...e, venueName: v.name, seatCount: v.seatCount, counts: { available: v.seatCount - sold - held, held, sold } } };
}

async function eventSeats(id: number, w: Who): Promise<Reply> {
  const e = (await getEvent(id)) || fail(404, "not_found");
  const v = (await getVenue(e.venueId))!;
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
  const v = (await getVenue(e.venueId))!;
  const seats = b.seats;
  if (!Array.isArray(seats) || seats.length < 1 || seats.length > MAX_SEATS_PER_HOLD) fail(400, "invalid_seats");
  const nos = (seats as unknown[]).map((s) => seatNo(v, s));
  if (nos.some((n) => n < 0)) fail(400, "unknown_seat");
  if (new Set(nos).size !== nos.length) fail(400, "duplicate_seat");
  const sorted = [...nos].sort((a, c) => a - c);
  const holdId = "hold_" + crypto.randomBytes(12).toString("hex");
  const amount = e.priceCents * nos.length;
  let exp: Date | null = null;
  for (let attempt = 0; ; attempt++) {
    try {
      exp = (await q("SELECT create_hold($1,$2,$3,$4::int[],$5,$6) AS exp", [holdId, userId, eventId, sorted, amount, e.holdSeconds])).rows[0].exp;
      break;
    } catch (err) {
      const code = (err as { code?: string }).code;
      if (code === "DR409") break; // lost the race for a seat: the statement was rolled back
      if ((code === "40P01" || code === "40001") && attempt < 3) continue; // deadlock/serialization: nothing was kept, try again
      throw err;
    }
  }
  if (!exp) fail(409, "unavailable");
  return { status: 201, body: { holdId, eventId, seats: (seats as string[]).slice(), amountCents: amount, expiresAt: new Date(exp!).toISOString() } };
}

type HoldRow = { id: string; event_id: number; seats: number[]; amount_cents: number; status: string; expires_at: Date; live: boolean; order_id: string | null };
const HOLD_COLS = `h.id, h.event_id, h.seats, h.amount_cents, h.status, h.expires_at,
  (h.expires_at > clock_timestamp() OR h.pay_lease_until IS NOT NULL) AS live,
  (SELECT o.id FROM orders o WHERE o.hold_id = h.id) AS order_id`;

async function holdView(h: HoldRow) {
  const e = (await getEvent(h.event_id))!; const v = (await getVenue(e.venueId))!;
  // an overdue hold reads as expired even in the instant before the sweeper frees its seats
  const status = h.status === "active" && !h.live ? "expired" : h.status;
  return { holdId: h.id, status, eventId: h.event_id, seats: h.seats.map((n) => seatId(v, n)), amountCents: h.amount_cents, expiresAt: new Date(h.expires_at).toISOString(), ...(h.order_id ? { orderId: h.order_id } : {}) };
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
    const r = await q(
      `WITH rel AS (UPDATE holds SET status = 'released' WHERE id = $1 AND user_id = $2 AND status = 'active' AND pay_lease_until IS NULL RETURNING id),
            del AS (DELETE FROM seat_claims c USING rel WHERE c.hold_id = rel.id AND NOT c.sold)
       SELECT (SELECT count(*) FROM rel)::int AS released,
              (SELECT status FROM holds WHERE id = $1 AND user_id = $2) AS status`, [id, userId]);
    const { released, status } = r.rows[0];
    if (released) return { status: 204 };
    if (status === null) fail(404, "not_found");
    if (status === "purchased") fail(409, "already_purchased");
    if (status !== "active") return { status: 204 }; // already released or expired: the seats are free
    await new Promise((res) => setTimeout(res, 200));
  }
  return fail(409, "payment_in_progress");
}

async function orderBody(o: { orderId: string; eventId: number; seatNos: number[]; amountCents: number; createdAt: string }) {
  const e = (await getEvent(o.eventId))!; const v = (await getVenue(e.venueId))!;
  return { orderId: o.orderId, eventId: o.eventId, seats: o.seatNos.map((n) => seatId(v, n)), quantity: o.seatNos.length, amountCents: o.amountCents, createdAt: o.createdAt };
}

async function doCheckout(id: string, userId: number): Promise<Reply> {
  const r = (await checkout(id, userId)) || fail(404, "not_found");
  if (r.status === 201) return { status: 201, body: await orderBody(r.order) };
  if (r.status === 402) return { status: 402, body: { error: "payment_declined" } };
  if (r.status === 410) return { status: 410, body: { error: "hold_expired" } };
  return { status: 503, body: { error: "payment_unavailable" } };
}

async function myOrders(userId: number): Promise<Reply> {
  const r = await q("SELECT id, event_id, seats, amount_cents, created_at FROM orders WHERE user_id = $1 ORDER BY created_at DESC, id", [userId]);
  const orders = [];
  for (const x of r.rows) orders.push(await orderBody({ orderId: x.id, eventId: x.event_id, seatNos: x.seats, amountCents: x.amount_cents, createdAt: new Date(x.created_at).toISOString() }));
  return { status: 200, body: { orders } };
}

export { makeVenue };
