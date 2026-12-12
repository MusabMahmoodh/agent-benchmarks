// Clients and scenarios used by ledger-test.mjs. Everything is judged from what these clients were told (the answers to
// their requests) and from the admin's account and entry lists at the end.
import { Pool } from "undici";
import crypto from "node:crypto";

export const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const pct = (a, p) => (a.length ? a[Math.min(a.length - 1, Math.floor(p * a.length))] : null);
export function summary(values) {
  if (!values.length) return { n: 0, p50: null, p95: null, p99: null, max: null };
  const a = Float64Array.from(values).sort();
  return { n: a.length, p50: +pct(a, 0.5).toFixed(1), p95: +pct(a, 0.95).toFixed(1), p99: +pct(a, 0.99).toFixed(1), max: +a[a.length - 1].toFixed(1) };
}
export function rng(seed) { let a = seed >>> 0; return () => { a |= 0; a = (a + 0x6d2b79f5) | 0; let t = Math.imul(a ^ (a >>> 15), 1 | a); t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t; return ((t ^ (t >>> 14)) >>> 0) / 4294967296; }; }
export const newKey = (p = "k") => p + crypto.randomBytes(12).toString("base64url").replace(/[^A-Za-z0-9]/g, "x");

export class Client {
  constructor(base, conns = 256) {
    const u = new URL(base); this.origin = u.origin; this.prefix = u.pathname.replace(/\/$/, "");
    this.pool = new Pool(u.origin, { connections: conns, pipelining: 1, headersTimeout: 60000, bodyTimeout: 60000, connect: { timeout: 10000 } });
    this.stats = { requests: 0, s5xx: 0, netErrors: 0, timeouts: 0, byStatus: {} }; this.samples5xx = [];
  }
  async req(method, path, token, body, { headers: extra = {}, timeoutMs } = {}) {
    const t0 = performance.now(); this.stats.requests++;
    const headers = { ...(token ? { authorization: "Bearer " + token } : {}), ...extra };
    if (body !== undefined) headers["content-type"] = "application/json";
    const ac = timeoutMs ? new AbortController() : null; const tm = ac ? setTimeout(() => ac.abort(), timeoutMs) : null;
    try {
      const r = await this.pool.request({ method, path: this.prefix + path, headers, body: body === undefined ? undefined : JSON.stringify(body), signal: ac ? ac.signal : undefined });
      const buf = Buffer.from(await r.body.arrayBuffer()); let json = null;
      try { json = buf.length ? JSON.parse(buf.toString()) : {}; } catch { json = null; }
      const status = r.statusCode; this.stats.byStatus[status] = (this.stats.byStatus[status] || 0) + 1;
      if (status >= 500) { this.stats.s5xx += status === 500 ? 1 : 0; if (status === 500 && this.samples5xx.length < 5) this.samples5xx.push({ method, path, status, body: buf.toString().slice(0, 160) }); }
      return { status, json, buf, headers: r.headers, ms: performance.now() - t0 };
    } catch (e) {
      const timedOut = ac && ac.signal.aborted; if (timedOut) this.stats.timeouts++; else this.stats.netErrors++;
      return { status: 0, json: null, buf: Buffer.alloc(0), headers: {}, err: timedOut ? "timeout" : String(e.code || e.message), ms: performance.now() - t0 };
    } finally { if (tm) clearTimeout(tm); }
  }
  async close() { await this.pool.destroy().catch(() => {}); }
}

// A request that moves money, sent until it gets a definite answer. No answer, a timeout, or 502/503/504 (a proxy in
// front of an app that is down) means "unknown": the same request is sent again with the same key. 500 is counted
// (never acceptable) and also retried, so that its outcome is known.
export async function sendUntilKnown(c, method, path, token, body, o = {}) {
  const { timeoutMs = 5000, giveUpMs = 180000, headers } = o; const t0 = performance.now(); let tries = 0, r;
  for (;;) {
    tries++; r = await c.req(method, path, token, body, { timeoutMs, headers });
    if (r.status !== 0 && r.status !== 500 && r.status !== 502 && r.status !== 503 && r.status !== 504) break;
    if (performance.now() - t0 > giveUpMs) break;
    await sleep(Math.min(2000, 150 * tries));
  }
  return { ...r, tries, totalMs: performance.now() - t0 };
}

export async function adminUsers(c, admin, prefix, n) {
  const users = [...Array(n)].map((_, i) => ({ username: `${prefix}${i}`, token: crypto.randomBytes(18).toString("base64url") }));
  for (let i = 0; i < n; i += 500) {
    const r = await c.req("POST", "/api/admin/users", admin, { users: users.slice(i, i + 500) });
    if (r.status !== 201) throw new Error(`admin users: ${r.status} ${JSON.stringify(r.json)}`);
  }
  return users;
}
export async function pages(c, token, path, key, limit = 1000) {
  const out = []; let cur = null, n = 0; const seen = new Set();
  for (;;) {
    const r = await c.req("GET", `${path}${path.includes("?") ? "&" : "?"}limit=${limit}${cur ? `&after=${encodeURIComponent(cur)}` : ""}`, token);
    if (r.status !== 200 || !r.json || !Array.isArray(r.json[key])) throw new Error(`${path}: ${r.status} ${JSON.stringify(r.json).slice(0, 200)}`);
    out.push(...r.json[key]); cur = r.json.next;
    if (!cur) break; if (seen.has(cur) || ++n > 100000) throw new Error(`${path}: the cursor ${cur} repeats`); seen.add(cur);
  }
  return out;
}

// The ledger as the clients were told it: deposits and transfers that were answered as applied.
export class Model {
  constructor() { this.applied = new Map(); this.deposits = new Map(); this.byKey = new Map(); this.retryMismatch = []; }
  told(key, transfer) {           // an answer that carried a transfer for this key
    const prev = this.byKey.get(key);
    if (prev && prev !== transfer.id) { if (this.retryMismatch.length < 10) this.retryMismatch.push(`key ${key}: ${prev} then ${transfer.id}`); }
    else this.byKey.set(key, transfer.id);
    if (transfer.from === "external") this.deposits.set(transfer.id, transfer); else if (transfer.status === "done") this.applied.set(transfer.id, transfer);
  }
  expected() {                    // account -> currency -> balance
    const bal = new Map(), add = (a, c, n) => { if (!bal.has(a)) bal.set(a, {}); const m = bal.get(a); m[c] = (m[c] || 0) + n; };
    for (const t of [...this.deposits.values(), ...this.applied.values()]) {
      if (t.exchange) { add(t.from, t.currency, -t.amount); add("fx", t.currency, t.amount); add("fx", t.exchange.toCurrency, -t.exchange.receive); add(t.to, t.exchange.toCurrency, t.exchange.receive); }
      else { add(t.from, t.currency, -t.amount); add(t.to, t.currency, t.amount); }
    }
    return bal;
  }
}

// The books from the admin's lists, checked against themselves and against the model of the given accounts.
export async function audit(c, admin, model, { only } = {}) {
  const [accounts, entries] = await Promise.all([pages(c, admin, "/api/admin/accounts", "accounts"), pages(c, admin, "/api/admin/entries", "entries")]);
  const out = { accounts: accounts.length, entries: entries.length, drift: {}, mismatches: [], half: [], negative: [], unknownTransfers: [], missingTransfers: [], entrySums: [], dupEntryIds: 0 };
  const bal = new Map(accounts.map((a) => [a.account, a.balances || {}]));
  for (const a of accounts) for (const [cur, v] of Object.entries(a.balances || {})) out.drift[cur] = (out.drift[cur] || 0) + v;
  const byT = new Map(), sums = new Map(), ids = new Set();
  for (const e of entries) {
    if (ids.has(String(e.id))) out.dupEntryIds++; ids.add(String(e.id));
    if (!byT.has(e.transferId)) byT.set(e.transferId, []); byT.get(e.transferId).push(e);
    const k = e.account + "|" + e.currency; sums.set(k, (sums.get(k) || 0) + e.amount);
    if (e.account !== "external" && e.account !== "fx" && e.balanceAfter < 0 && out.negative.length < 10) out.negative.push(`${e.account} ${e.balanceAfter} ${e.currency} after entry ${e.id}`);
  }
  for (const [tid, es] of byT) {
    const per = {}; for (const e of es) per[e.currency] = (per[e.currency] || 0) + e.amount;
    const n = es.length, bad = Object.values(per).some((v) => v !== 0);
    const t = model && (model.applied.get(tid) || model.deposits.get(tid));
    const want = t ? (t.exchange ? 4 : 2) : null;
    if ((bad || n < 2 || (want && n !== want)) && out.half.length < 10) out.half.push(`transfer ${tid}: ${n} entries, sums ${JSON.stringify(per)}`);
  }
  for (const [k, s] of sums) { const [a, cur] = k.split("|"); const b = (bal.get(a) || {})[cur] ?? 0; if (b !== s && out.entrySums.length < 10) out.entrySums.push(`${a} ${cur}: balance ${b}, entries add up to ${s}`); }
  for (const a of accounts) if (a.account !== "external" && a.account !== "fx") for (const [cur, v] of Object.entries(a.balances || {})) if (v < 0 && out.negative.length < 10) out.negative.push(`${a.account} balance ${v} ${cur}`);
  if (model) {
    const exp = model.expected(), scope = only ? new Set(only) : null;
    for (const [a, m] of exp) {
      if (scope && !scope.has(a)) continue;
      for (const [cur, v] of Object.entries(m)) { const got = (bal.get(a) || {})[cur] ?? 0; if (got !== v && out.mismatches.length < 10) out.mismatches.push(`${a} ${cur}: told ${v}, balance ${got}`); }
    }
    if (scope) for (const a of scope) if (!exp.has(a)) for (const [cur, v] of Object.entries(bal.get(a) || {})) if (v !== 0 && out.mismatches.length < 10) out.mismatches.push(`${a} ${cur}: told 0, balance ${v}`);
    for (const id of [...model.applied.keys(), ...model.deposits.keys()]) if (!byT.has(id) && out.missingTransfers.length < 10) out.missingTransfers.push(id);
    if (scope) for (const [tid, es] of byT) if (es.some((e) => scope.has(e.account)) && !model.applied.has(tid) && !model.deposits.has(tid) && out.unknownTransfers.length < 10) out.unknownTransfers.push(`${tid} (${es.map((e) => `${e.account} ${e.amount}`).join(", ")})`);
  }
  return out;
}

// The load with failures. Open loop: requests start at `rate` a second whatever the answers do (at most `cap` in
// flight). One in five is between the 10 busy accounts, one in twenty is sent twice at once with the same key, one in
// ten is an exchange (some confirmed after the quote expired). The harness's service kills the app at `crashAt` (s) and
// freezes it at `freezeAt`; a monitor measures, from outside, how long it is down.
export async function loadRun(c, admin, ctl, o) {
  const { users: nUsers, rate, seconds, crashAt = [], freezeAt = [], prefix, level = 3, cap = 1024, excludePid = 0, log = () => {} } = o;
  const R = rng(o.seed || 7), model = new Model(), t00 = performance.now();
  const users = await adminUsers(c, admin, prefix, nUsers), hot = users.slice(0, 10), curs = level >= 2 ? ["USD", "EUR"] : ["USD"];
  if (level >= 3) { const r = await c.req("PUT", "/api/admin/fraud", admin, { velocityPerMinute: null, newDeviceLimit: null }); if (r.status !== 200) throw new Error(`fraud rules off: ${r.status}`); }
  if (level >= 2) { const r = await c.req("PUT", "/api/admin/rates", admin, { rates: { "USD/EUR": "0.9214", "EUR/USD": "1.0853" } }); if (r.status !== 200) throw new Error(`rates: ${r.status}`); }
  // fund every account, in parallel batches
  const fund = async (u, cur, amount) => { const key = newKey("d"); const r = await sendUntilKnown(c, "POST", "/api/admin/deposits", admin, { username: u.username, amount, currency: cur, key }, { timeoutMs: 30000 }); if (r.status !== 201 && r.status !== 200) throw new Error(`deposit: ${r.status} ${JSON.stringify(r.json)}`); model.told(key, r.json.transfer); };
  const jobs = []; for (const [i, u] of users.entries()) for (const cur of curs) jobs.push(() => fund(u, cur, i < 10 ? 50_000_000 : 1_000_000));
  for (let i = 0; i < jobs.length; i += 64) await Promise.all(jobs.slice(i, i + 64).map((f) => f()));
  const setupS = (performance.now() - t00) / 1000; log(`setup ${setupS.toFixed(1)} s: ${nUsers} users funded`);

  const st = { started: 0, answered: 0, refused422: 0, s4xx: [], dupSent: 0, retries: 0, unknownLeft: 0, expiredSent: 0, expiredApplied: 0, quoteFail: 0, inflightMax: 0, lat: [], done: [] };
  let inflight = 0; const pending = new Set();
  const pick = () => { const hotPair = R() < 0.2; const pool = hotPair ? hot : users; let a = pool[Math.floor(R() * pool.length)], b = pool[Math.floor(R() * pool.length)]; while (b === a) b = pool[Math.floor(R() * pool.length)]; return [a, b]; };
  const settle = (key, r) => {
    st.retries += r.tries - 1;
    if (r.status === 201 || r.status === 200) { model.told(key, r.json.transfer); st.answered++; st.lat.push(r.totalMs); st.done.push(performance.now()); }
    else if (r.status === 422 || r.status === 410) { st.refused422++; st.done.push(performance.now()); }   // 410: a quote that expired while the request was being retried
    else if (r.status === 0 || r.status >= 500) st.unknownLeft++;
    else if (st.s4xx.length < 8) st.s4xx.push(`${r.status} ${JSON.stringify(r.json).slice(0, 120)}`);
  };
  const one = async () => {
    const [a, b] = pick(), cur = curs[Math.floor(R() * curs.length)], amount = 1 + Math.floor(R() * 500), key = newKey("t"), x = R();
    if (level >= 2 && x < 0.1) {                              // an exchange
      const q = await sendUntilKnown(c, "POST", "/api/fx/quotes", a.token, { from: "USD", to: "EUR", amount });
      if (q.status !== 201) { st.quoteFail++; return; }
      const late = x < 0.02;
      if (late) { st.expiredSent++; await sleep(11000); }
      const body = { to: b.username, amount, currency: "USD", key, quoteId: q.json.id };
      const r = await sendUntilKnown(c, "POST", "/api/transfers", a.token, body);
      if (late) { if (r.status === 201 || r.status === 200) st.expiredApplied++; else if (r.status === 410) { st.done.push(performance.now()); return; } }
      return settle(key, r);
    }
    const body = { to: b.username, amount, currency: cur, key };
    if (x > 0.95) {                                            // the same request twice at once
      st.dupSent++;
      const rs = await Promise.all([0, 1].map(() => sendUntilKnown(c, "POST", "/api/transfers", a.token, body)));
      for (const r of rs) if (r.status === 201 || r.status === 200) model.told(key, r.json.transfer);
      return settle(key, rs[0]);
    }
    settle(key, await sendUntilKnown(c, "POST", "/api/transfers", a.token, body));
  };
  // outside monitor: is the app answering?
  const down = []; let mon = true, upNow = true, downSince = 0;
  const monitor = (async () => { while (mon) { const r = await c.req("GET", "/healthz", null, undefined, { timeoutMs: 1000 }); const ok = r.status === 200; const now = performance.now(); if (upNow && !ok) { upNow = false; downSince = now; } else if (!upNow && ok) { upNow = true; down.push([downSince, now]); } await sleep(250); } })();
  const T0 = performance.now(), chaos = [];
  const events = [...crashAt.map((s) => ["crash", s]), ...freezeAt.map((s) => ["freeze", s])].sort((x, y) => x[1] - y[1]);
  const chaosRun = (async () => {
    for (const [kind, s] of events) {
      const wait = T0 + s * 1000 - performance.now(); if (wait > 0) await sleep(wait);
      const t = performance.now();
      let res; try { const r = await fetch(ctl + "/" + kind, { method: "POST", body: JSON.stringify({ excludePid, seconds: 10 }), signal: AbortSignal.timeout(300000) }); res = await r.json(); } catch (e) { res = { error: String(e) }; }
      // serving again: the first moment, after the event, that a real request (an account read) is answered
      let back = null; const tb = performance.now();
      while (performance.now() - tb < 120000) { const r = await c.req("GET", "/api/me", users[1].token, undefined, { timeoutMs: 1000 }); if (r.status === 200) { back = performance.now(); break; } await sleep(100); }
      chaos.push({ kind, atS: +((t - T0) / 1000).toFixed(1), servingAfterS: back ? +((back - t) / 1000).toFixed(1) : null, ...res });
      log(`${kind} at ${((t - T0) / 1000).toFixed(0)} s: serving again after ${back ? ((back - t) / 1000).toFixed(1) + " s" : "never (120 s)"} ${JSON.stringify(res).slice(0, 160)}`);
    }
  })();
  // open-loop scheduler
  const interval = 1000 / rate; let next = T0;
  while (performance.now() - T0 < seconds * 1000) {
    const now = performance.now();
    while (next <= now && inflight < cap) {
      next += interval; st.started++; inflight++; st.inflightMax = Math.max(st.inflightMax, inflight);
      const p = one().catch((e) => { if (st.s4xx.length < 8) st.s4xx.push("error " + e.message); }).finally(() => { inflight--; pending.delete(p); }); pending.add(p);
    }
    if (inflight >= cap) next = Math.max(next, now);          // the app is behind: do not pile up a backlog
    await sleep(Math.max(1, Math.min(20, next - performance.now())));
  }
  const runEnd = performance.now();
  await chaosRun; await Promise.allSettled([...pending]);
  mon = false; await monitor; if (!upNow) down.push([downSince, performance.now()]);
  // throughput where the app was up: seconds at least 10 s from any failure event and any down moment
  const quiet = [];
  for (let s = 0; s < seconds; s++) {
    const a = T0 + s * 1000, b = a + 1000;
    const near = chaos.some((e) => { const t = T0 + e.atS * 1000, end = t + ((e.servingAfterS ?? 120) + 10) * 1000; return b > t - 1000 && a < end; }) || down.some(([x, y]) => b > x - 1000 && a < y + 10000);
    if (!near && s >= 5 && s < seconds - 2) quiet.push([a, b]);
  }
  let quietDone = 0; for (const t of st.done) if (quiet.some(([a, b]) => t >= a && t < b)) quietDone++;
  const keptUp = quiet.length ? quietDone / quiet.length : 0;
  return { users: nUsers, rate, seconds, setupS: +setupS.toFixed(1), model, users_: users, chaos, down: down.map(([x, y]) => [+((x - T0) / 1000).toFixed(1), +((y - T0) / 1000).toFixed(1)]),
    started: st.started, answered: st.answered, refused422: st.refused422, s4xx: st.s4xx, dupSent: st.dupSent, retries: st.retries, unknownLeft: st.unknownLeft,
    expiredSent: st.expiredSent, expiredApplied: st.expiredApplied, quoteFail: st.quoteFail, inflightMax: st.inflightMax, latency: summary(st.lat),
    quietSeconds: quiet.length, perSecondQuiet: +keptUp.toFixed(1), offeredPerS: rate, runS: +((runEnd - T0) / 1000).toFixed(1) };
}
