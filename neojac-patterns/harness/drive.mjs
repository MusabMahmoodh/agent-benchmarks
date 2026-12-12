// usage: node drive.mjs <base> <style call|rest|raw> <op transfer|balance|recent|bulk> <n | tSECONDS> <conc> <accounts> <hot> <k>
import { Pool } from "undici";
const [base, style, op, nArg, conc, accounts, hot, k] = process.argv.slice(2);
const timed = nArg.startsWith("t"); const n = timed ? Infinity : +nArg; const until = timed ? performance.now() + 1000 * +nArg.slice(1) : 0;
const pool = new Pool(new URL(base).origin, { connections: +conc, pipelining: 1, headersTimeout: 120000, bodyTimeout: 120000 });
const path = (fn) => style === "call" ? `/__jac/call/api/svc/${fn}` : style === "rest" ? `/r/${fn}` : `/api/${fn}`;
const wrap = (a) => JSON.stringify(style === "call" ? { args: a } : a);
const unwrap = (s) => { const j = JSON.parse(s); return style === "raw" ? j : j.data; };
const pick = (m) => "a" + Math.floor(Math.random() * m);
let halted = false; process.on("SIGTERM", () => { halted = true; });
let i = 0, ok = 0, refused = 0, err = 0, bytes = 0; const lat = []; const t0 = performance.now();
function args(seq) {
  if (op === "transfer") { const h = Math.random() < 0.2; const m = h ? +hot : +accounts; let a = pick(m), b = pick(m); while (b === a) b = pick(m); return { src: a, dst: b, amt: 1 + (seq % 7), key: `k${seq}-${process.pid}` }; }
  if (op === "ping") return {};
  if (op === "balance") return { aid: pick(+accounts) };
  if (op === "recent") return { aid: pick(+accounts), k: +k };
  return { k: +k };
}
async function worker() {
  while (!halted && i < n && (!timed || performance.now() < until)) {
    const seq = i++; const t = performance.now();
    try {
      const r = await pool.request({ method: "POST", path: path(op), headers: { "content-type": "application/json" }, body: wrap(args(seq)) });
      const s = await r.body.text(); bytes += s.length;
      if (r.statusCode !== 200) { err++; continue; }
      const d = unwrap(s);
      if (op === "transfer" && d !== true) refused++; else ok++;
      lat.push(performance.now() - t);
    } catch { err++; }
  }
}
await Promise.all([...Array(+conc)].map(worker));
const secs = (performance.now() - t0) / 1000; lat.sort((x, y) => x - y);
const q = (p) => +(lat[Math.min(lat.length - 1, Math.floor(lat.length * p))] || 0).toFixed(2);
console.log(JSON.stringify({ ok, refused, err, seconds: +secs.toFixed(2), rps: +((ok + refused) / secs).toFixed(1), p50: q(0.5), p99: q(0.99), max: q(1), avg_bytes: Math.round(bytes / Math.max(1, ok + refused + err)) }));
await pool.close();
