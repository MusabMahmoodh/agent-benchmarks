// Fire transfers at the probe app. usage: node drive.mjs <url> <n> <conc> <accounts> <hot> <locked 0|1> <pause s> <ackfile>
import { Pool } from "undici";
import fs from "node:fs";
const [url, n, conc, accounts, hot, locked, pause, ackf] = process.argv.slice(2);
const u = new URL(url); const pool = new Pool(u.origin, { connections: +conc, headersTimeout: 30000, bodyTimeout: 30000 });
const acked = []; let i = 0, fail = 0, err = 0; const lat = []; const t0 = performance.now();
const pick = (k) => "a" + Math.floor(Math.random() * k);
async function worker() {
  while (i < +n) {
    const k = i++; const hotOne = Math.random() < 0.2; let a = hotOne ? pick(+hot) : pick(+accounts), b = hotOne ? pick(+hot) : pick(+accounts);
    if (a === b) continue;
    const key = "k" + k + "-" + process.pid; const t = performance.now();
    try {
      const r = await pool.request({ method: "POST", path: "/__jac/call/api/bank/transfer", headers: { "content-type": "application/json" },
        body: JSON.stringify({ args: { src: a, dst: b, amt: 1 + (k % 7), key, locked: locked === "1", pause: +pause } }) });
      const body = await r.body.text();
      if (r.statusCode === 200 && body.includes("true")) { acked.push(key + " " + (1 + (k % 7))); lat.push(performance.now() - t); } else fail++;
    } catch { err++; }
  }
}
const stop = () => { fs.writeFileSync(ackf, acked.join("\n") + "\n"); lat.sort((x, y) => x - y);
  const s = (performance.now() - t0) / 1000;
  console.log(JSON.stringify({ acked: acked.length, fail, err, seconds: +s.toFixed(1), tps: +(acked.length / s).toFixed(0), p50: +(lat[lat.length >> 1] || 0).toFixed(1), p99: +(lat[Math.floor(lat.length * 0.99)] || 0).toFixed(1) })); };
process.on("SIGTERM", () => { stop(); process.exit(0); });
await Promise.all([...Array(+conc)].map(worker)); stop(); await pool.close();
