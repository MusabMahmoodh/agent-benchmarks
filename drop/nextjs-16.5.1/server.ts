// Drop's server: a Next.js custom server. Next renders the pages; /api and /healthz are answered here directly
// from lib/ (no framework overhead on the hot path). One process per instance; instances share PostgreSQL.
import http from "node:http";
import path from "node:path";
import next from "next";
import { serveApi } from "./lib/adapter";
import { startSweeper } from "./lib/sweeper";

const port = +(process.env.PORT || 8080);
const hostname = "0.0.0.0";
const MAX_BODY = 8 * 1024 * 1024;

class TooLarge extends Error {}
function readBody(req: http.IncomingMessage): Promise<string> {
  return new Promise((resolve, reject) => {
    const chunks: Buffer[] = []; let size = 0;
    req.on("data", (c: Buffer) => { size += c.length; if (size > MAX_BODY) { reject(new TooLarge()); req.destroy(); } else chunks.push(c); });
    req.on("end", () => resolve(Buffer.concat(chunks).toString("utf8")));
    req.on("error", reject);
  });
}

const sendJson = (res: http.ServerResponse, status: number, body: string) => {
  if (res.headersSent) return;
  res.writeHead(status, { "content-type": "application/json; charset=utf-8", "cache-control": "no-store", "content-length": Buffer.byteLength(body) });
  res.end(body);
};

async function api(req: http.IncomingMessage, res: http.ServerResponse) {
  try {
    const r = await serveApi({
      method: req.method || "GET", url: req.url || "/",
      header: (n) => { const v = req.headers[n]; return v === undefined ? null : Array.isArray(v) ? v.join(", ") : v; },
      readBody: () => readBody(req),
    });
    if (r.body === null) { res.writeHead(r.status); res.end(); return; }
    const out: Record<string, string | string[]> = { "content-length": String(Buffer.byteLength(r.body)) };
    for (const [k, v] of r.headers) out[k] = k in out ? ([] as string[]).concat(out[k], v) : v;
    res.writeHead(r.status, out);
    res.end(r.body);
  } catch (e) {
    sendJson(res, e instanceof TooLarge ? 413 : 503, JSON.stringify({ error: e instanceof TooLarge ? "too_large" : "busy" }));
  }
}

async function main() {
  process.on("unhandledRejection", (e) => console.error("unhandledRejection", e));
  process.on("uncaughtException", (e) => console.error("uncaughtException", e));
  const app = next({ dev: false, dir: path.resolve(__dirname, ".."), hostname, port });
  const pages = app.getRequestHandler();
  await app.prepare();
  startSweeper();
  const server = http.createServer((req, res) => {
    const url = req.url || "/";
    if (url.startsWith("/api/") || url === "/api") return void api(req, res);
    if (url === "/healthz" || url.startsWith("/healthz?")) return sendJson(res, 200, '{"ok":true}');
    pages(req, res).catch((e) => { console.error("page", url, e); sendJson(res, 503, '{"error":"busy"}'); });
  });
  server.keepAliveTimeout = 75000; // longer than the proxies in front, so they never reuse a connection we just closed
  server.headersTimeout = 80000;
  server.requestTimeout = 0;
  server.listen(port, hostname, () => console.log(`drop listening on ${hostname}:${port} pid ${process.pid}`));
  server.on("error", (e) => { console.error("listen", e); process.exit(1); });
  const stop = () => { server.close(() => process.exit(0)); server.closeIdleConnections(); setTimeout(() => process.exit(0), 3000).unref(); };
  process.on("SIGTERM", stop); process.on("SIGINT", stop);
}
main().catch((e) => { console.error(e); process.exit(1); });
