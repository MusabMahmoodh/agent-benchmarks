import crypto from "node:crypto";
import fs from "node:fs";
import { db } from "./db";

export class ApiError extends Error {
  constructor(public status: number, public code: string, public extra: Record<string, unknown> = {}) { super(code); }
}

export function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), { status, headers: { "content-type": "application/json", "cache-control": "no-store" } });
}

export function handle(fn: (req: Request, ctx: any) => Promise<Response> | Response) {
  return async (req: Request, ctx: any): Promise<Response> => {
    try {
      return await fn(req, ctx);
    } catch (e) {
      if (e instanceof ApiError) return json({ error: e.code, ...e.extra }, e.status);
      console.error("unhandled error", e);
      return json({ error: "unavailable" }, 503);
    }
  };
}

export async function body(req: Request): Promise<Record<string, unknown>> {
  let v: unknown;
  try { v = JSON.parse(await req.text()); } catch { throw new ApiError(400, "invalid_json"); }
  if (!v || typeof v !== "object" || Array.isArray(v)) throw new ApiError(400, "invalid_body");
  return v as Record<string, unknown>;
}

let adminToken: string | null = null;
function admin(): string {
  if (adminToken === null) {
    try { adminToken = fs.readFileSync(/*turbopackIgnore: true*/ process.env.ADMIN_TOKEN_FILE || "/work/ADMIN_TOKEN", "utf8").trim(); } catch { adminToken = ""; }
  }
  return adminToken;
}

export const sha256 = (s: string) => crypto.createHash("sha256").update(s).digest("hex");

export type Principal = { kind: "admin"; id: 0 } | { kind: "user"; id: number; username: string };

export function auth(req: Request): Principal {
  const h = req.headers.get("authorization") || "";
  const m = /^Bearer\s+(.+)$/i.exec(h);
  if (!m) throw new ApiError(401, "unauthorized");
  const token = m[1].trim();
  const a = admin();
  const tb = Buffer.from(token), ab = Buffer.from(a);
  if (ab.length > 0 && tb.length === ab.length && crypto.timingSafeEqual(tb, ab)) return { kind: "admin", id: 0 };
  const row = db().prepare(`SELECT a.id, a.username FROM tokens t JOIN accounts a ON a.id = t.account_id WHERE t.token_hash = ?`).get(sha256(token)) as { id: number; username: string } | undefined;
  if (!row) throw new ApiError(401, "unauthorized");
  return { kind: "user", id: row.id, username: row.username };
}

export function requireUser(req: Request): { kind: "user"; id: number; username: string } {
  const p = auth(req);
  if (p.kind !== "user") throw new ApiError(403, "forbidden", { message: "this endpoint is for users" });
  return p;
}

export function requireAdmin(req: Request): void {
  const p = auth(req);
  if (p.kind !== "admin") throw new ApiError(403, "forbidden");
}

export function intParam(url: URL, name: string, def: number, max: number): number {
  const v = url.searchParams.get(name);
  if (v === null || v === "") return def;
  if (!/^\d+$/.test(v)) throw new ApiError(400, "invalid_" + name);
  const n = parseInt(v, 10);
  if (n < 1) throw new ApiError(400, "invalid_" + name);
  return Math.min(n, max);
}

export function cursorParam(url: URL, name: string): number | null {
  const v = url.searchParams.get(name);
  if (v === null || v === "") return null;
  if (!/^\d{1,15}$/.test(v)) throw new ApiError(400, "invalid_cursor");
  return parseInt(v, 10);
}
