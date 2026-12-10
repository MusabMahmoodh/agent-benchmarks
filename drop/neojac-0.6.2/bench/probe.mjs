import fs from "node:fs";
import { execSync } from "node:child_process";
const admin = fs.readFileSync("/work/ADMIN_TOKEN", "utf8").trim();
const t0 = Date.now();
async function one(port, path) { const s = performance.now(); try { const r = await fetch(`http://127.0.0.1:${port}${path}`, { headers: { authorization: "Bearer " + admin }, signal: AbortSignal.timeout(20000) }); await r.arrayBuffer(); return (performance.now() - s).toFixed(0); } catch { return "x"; } }
let maxId = 0;
setInterval(async () => {
  if (!maxId) { try { const r = await (await fetch("http://127.0.0.1:8081/api/events", { headers: { authorization: "Bearer " + admin } })).json(); maxId = r.events[r.events.length - 1].id - 1; } catch {} }
  const sec = ((Date.now() - t0) / 1000).toFixed(0);
  const a = await Promise.all([one(8081, "/api/events/" + maxId), one(8083, "/api/events/" + maxId), one(8090, "/api/events/" + maxId), one(8081, `/api/events/${maxId}/seats`)]);
  let cpu = ""; try { cpu = execSync("top -bn1 | grep -E ' (drop|node|haproxy)' | awk '{printf \"%s:%s \", $12, $9}'").toString(); } catch {}
  let wal = 0; try { wal = (fs.statSync("/work/app/data/drop.db-wal").size / 1e6).toFixed(0); } catch {}
  console.log(`  probe t=${sec} wal=${wal}MB ev8081=${a[0]}ms ev8083=${a[1]}ms evLB=${a[2]}ms seats8081=${a[3]}ms cpu ${cpu}`);
}, 10000);
