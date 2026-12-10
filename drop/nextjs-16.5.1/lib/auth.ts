import crypto from "node:crypto";
import { q, adminToken } from "./db";

export type Who = { admin: true; user?: undefined } | { admin: false; user: { id: number; username: string } };

type Entry = { id: number; username: string; until: number };
type G = typeof globalThis & { __dropTok?: Map<string, Entry> };
const g = globalThis as G;
const cache = (g.__dropTok ||= new Map()); // token hash -> user, for a minute (a logged-out token dies within that time everywhere)
const CACHE_MS = 60000;

export const sha = (s: string) => crypto.createHash("sha256").update(s).digest("hex");
export const newToken = () => crypto.randomBytes(24).toString("base64url");

function safeEq(a: string, b: string): boolean {
  const x = Buffer.from(a), y = Buffer.from(b);
  return x.length === y.length && crypto.timingSafeEqual(x, y);
}

export async function whoIs(token: string | null): Promise<Who | null> {
  if (!token) return null;
  const adm = adminToken();
  if (adm && safeEq(token, adm)) return { admin: true };
  if (token.length > 512) return null;
  const h = sha(token);
  const c = cache.get(h); if (c && c.until > Date.now()) return { admin: false, user: { id: c.id, username: c.username } };
  const r = await q("SELECT u.id, u.username FROM tokens t JOIN users u ON u.id = t.user_id WHERE t.token_hash = $1", [h]);
  if (!r.rows.length) return null;
  const user = { id: Number(r.rows[0].id), username: r.rows[0].username as string };
  if (cache.size > 300000) cache.clear();
  cache.set(h, { ...user, until: Date.now() + CACHE_MS });
  return { admin: false, user };
}

export async function revokeToken(token: string): Promise<void> {
  const h = sha(token);
  cache.delete(h);
  await q("DELETE FROM tokens WHERE token_hash = $1", [h]);
}

const N = 16384;
const scrypt = (pw: string, salt: Buffer) => new Promise<Buffer>((res, rej) => crypto.scrypt(pw, salt, 32, { N, r: 8, p: 1 }, (e, k) => (e ? rej(e) : res(k))));

export async function hashPassword(pw: string): Promise<string> {
  const salt = crypto.randomBytes(16);
  return `scrypt$${N}$${salt.toString("base64")}$${(await scrypt(pw, salt)).toString("base64")}`;
}

const DUMMY = `scrypt$${N}$${Buffer.alloc(16).toString("base64")}$${Buffer.alloc(32).toString("base64")}`;
export async function verifyPassword(pw: string, stored: string | null): Promise<boolean> {
  const p = (stored || DUMMY).split("$"); // unknown users cost the same time as known ones
  const key = await scrypt(pw, Buffer.from(p[2], "base64"));
  const want = Buffer.from(p[3], "base64");
  return !!stored && key.length === want.length && crypto.timingSafeEqual(key, want);
}
