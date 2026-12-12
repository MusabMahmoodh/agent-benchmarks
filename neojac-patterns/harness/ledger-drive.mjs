// Closed-loop load on a Ledger benchmark app (round 1 or round 3). usage:
// node ledger-drive.mjs <base> <admin-token-file> <op transfer|me> <n> <conc> <users> <hot>
import fs from "node:fs";
import { Client, adminUsers, sendUntilKnown, newKey, summary } from "./ledger-lib.mjs";
const [base, adminFile, op, n, conc, users, hot] = process.argv.slice(2);
const admin = fs.readFileSync(adminFile, "utf8").trim();
const c = new Client(base, +conc + 4);
const P = "p" + Math.random().toString(36).slice(2, 7) + "_";
const us = await adminUsers(c, admin, P, +users);
for (let i = 0; i < us.length; i += 64) {
  await Promise.all(us.slice(i, i + 64).map(async (u) => {
    const r = await sendUntilKnown(c, "POST", "/api/admin/deposits", admin, { username: u.username, amount: 100000000, currency: "USD", key: newKey("d") });
    if (r.status !== 201 && r.status !== 200) throw new Error(`deposit ${r.status} ${JSON.stringify(r.json)}`);
  }));
}
const secsMax = n.startsWith("t") ? +n.slice(1) : 0;
let i = 0, ok = 0, other = 0, s5 = 0; const lat = []; const t0 = performance.now();
const pick = (m) => us[Math.floor(Math.random() * m)];
async function worker() {
  while (secsMax ? performance.now() - t0 < 1000 * secsMax : i < +n) {
    const seq = i++;
    let r;
    if (op === "transfer") {
      const h = Math.random() < 0.2; const m = h ? +hot : us.length; let a = pick(m), b = pick(m); while (b === a) b = pick(m);
      r = await c.req("POST", "/api/transfers", a.token, { to: b.username, amount: 1 + (seq % 7), currency: "USD", key: newKey("t") });
    } else {
      r = await c.req("GET", "/api/me", pick(us.length).token);
    }
    if (r.status === 200 || r.status === 201) { ok++; lat.push(r.ms); } else if (r.status >= 500 || r.status === 0) s5++; else other++;
  }
}
await Promise.all([...Array(+conc)].map(worker));
const secs = (performance.now() - t0) / 1000; const s = summary(lat);
console.log(JSON.stringify({ ok, other, err: s5, seconds: +secs.toFixed(2), rps: +(ok / secs).toFixed(1), p50: s.p50, p99: s.p99, max: s.max, by_status: c.stats.byStatus }));
await c.close();
