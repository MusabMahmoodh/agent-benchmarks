import { Pool } from "/opt/drop/node_modules/undici/index.js";
import fs from "node:fs";
const [base, path, n, conc, method = "GET", body] = process.argv.slice(2);
const tok = process.env.TOK || fs.readFileSync("/work/ADMIN_TOKEN", "utf8").trim();
const pool = new Pool(base, { connections: +conc });
let i = 0; const st = {}; const t0 = Date.now(); const lat = [];
await Promise.all([...Array(+conc)].map(async () => {
  while (i++ < +n) {
    const t = performance.now();
    const r = await pool.request({ method, path, headers: { authorization: "Bearer " + tok, "content-type": "application/json" }, body });
    await r.body.text(); st[r.statusCode] = (st[r.statusCode] || 0) + 1; lat.push(performance.now() - t);
  }
}));
lat.sort((a, b) => a - b);
const s = (Date.now() - t0) / 1000;
console.log(JSON.stringify(st), `${(n / s).toFixed(0)} req/s`, `p50 ${lat[lat.length >> 1].toFixed(1)} p99 ${lat[Math.floor(lat.length * 0.99)].toFixed(1)} max ${lat[lat.length - 1].toFixed(1)}`);
await pool.close();
