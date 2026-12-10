import net from "node:net";
const t0 = Date.now();
function stat() { return new Promise((res) => { const s = net.connect("/tmp/drop-haproxy.sock"); let d = ""; s.on("data", (c) => (d += c)); s.on("end", () => res(d)); s.on("error", () => res("")); s.write("show stat\n"); setTimeout(() => { s.destroy(); res(d); }, 2000); }); }
async function hz(p) { const t = Date.now(); try { const r = await fetch(`http://127.0.0.1:${p}/healthz`, { signal: AbortSignal.timeout(8000) }); await r.text(); return Date.now() - t; } catch { return -1; } }
setInterval(async () => {
  const t = ((Date.now() - t0) / 1000).toFixed(0);
  const [s, ...h] = await Promise.all([stat(), hz(8081), hz(8082), hz(8083)]);
  const rows = s.split("\n").filter((l) => /^b,r\d/.test(l)).map((l) => { const f = l.split(","); return `${f[1]}:${f[17]}:cur${f[4]}:q${f[2]}`; });
  console.log(`t=${t} ${rows.join(" ")} | hz ${h.join(" ")}`);
}, 1000);
