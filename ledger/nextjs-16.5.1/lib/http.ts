import crypto from "node:crypto";
import fs from "node:fs";
import { db, onCommitFailure } from "./db";

export class ApiError extends Error {
  constructor(public status: number, public code: string, public extra: Record<string, unknown> = {}) { super(code); }
}

/** A request as the API handlers see it (built by server/server.ts from Node's http request). */
export type Req = {
  method: string;
  url: URL;
  headers: Record<string, string | string[] | undefined>;
  text: string;
  params: Record<string, string>;
};
export type Res = { status: number; body: unknown };

export const header = (req: Req, name: string): string | undefined => {
  const v = req.headers[name.toLowerCase()];
  return Array.isArray(v) ? v[0] : v;
};

export function body(req: Req): Record<string, unknown> {
  let v: unknown;
  try { v = JSON.parse(req.text); } catch { throw new ApiError(400, "invalid_json"); }
  if (!v || typeof v !== "object" || Array.isArray(v)) throw new ApiError(400, "invalid_body");
  return v as Record<string, unknown>;
}

let adminToken: string | null = null;
function admin(): string {
  if (adminToken === null) {
    try { adminToken = fs.readFileSync(process.env.ADMIN_TOKEN_FILE || "/work/ADMIN_TOKEN", "utf8").trim(); } catch { adminToken = ""; }
  }
  return adminToken;
}

export const sha256 = (s: string) => crypto.createHash("sha256").update(s).digest("hex");

export type Principal = { kind: "admin"; id: 0 } | { kind: "user"; id: number; username: string };

// Tokens are never revoked, so a token that was found once stays valid: cache it (bounded).
const tokenCache = new Map<string, { id: number; username: string }>();
onCommitFailure(() => tokenCache.clear());

export function auth(req: Req): Principal {
  const h = header(req, "authorization") || "";
  const m = /^Bearer\s+(.+)$/i.exec(h);
  if (!m) throw new ApiError(401, "unauthorized");
  const token = m[1].trim();
  const a = admin();
  const tb = Buffer.from(token), ab = Buffer.from(a);
  if (ab.length > 0 && tb.length === ab.length && crypto.timingSafeEqual(tb, ab)) return { kind: "admin", id: 0 };
  const th = sha256(token);
  let row = tokenCache.get(th);
  if (!row) {
    row = db().prepare(`SELECT a.id, a.username FROM tokens t JOIN accounts a ON a.id = t.account_id WHERE t.token_hash = ?`).get(th) as { id: number; username: string } | undefined;
    if (!row) throw new ApiError(401, "unauthorized");
    if (tokenCache.size > 200_000) tokenCache.clear();
    tokenCache.set(th, { id: row.id, username: row.username });
  }
  return { kind: "user", id: row.id, username: row.username };
}

export function requireUser(req: Req): { kind: "user"; id: number; username: string } {
  const p = auth(req);
  if (p.kind !== "user") throw new ApiError(403, "forbidden", { message: "this endpoint is for users" });
  return p;
}

export function requireAdmin(req: Req): void {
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
