// Closed-loop GETs of one path. usage: node get-drive.mjs <base> <path> <seconds> <conc>
import { Client, summary } from "./ledger-lib.mjs";
const [base, path, secs, conc] = process.argv.slice(2); const c = new Client(base, +conc); const lat = []; let bad = 0, bytes = 0; const t0 = performance.now();
await Promise.all([...Array(+conc)].map(async () => { while (performance.now() - t0 < 1000 * +secs) { const r = await c.req("GET", path); if (r.status === 200) { lat.push(r.ms); bytes = r.buf.length; } else bad++; } }));
const s = summary(lat), t = (performance.now() - t0) / 1000;
console.log(JSON.stringify({ ok: lat.length, err: bad, rps: +(lat.length / t).toFixed(1), p50: s.p50, p99: s.p99, max: s.max, last_bytes: bytes, by_status: c.stats.byStatus })); await c.close();
