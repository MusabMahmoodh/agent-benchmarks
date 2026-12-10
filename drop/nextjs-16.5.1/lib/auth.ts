import crypto from "node:crypto";
import { Client } from "pg";
import { q, adminToken, pgConfig } from "./db";

export type Who = { admin: true; user?: undefined } | { admin: false; user: { id: number; username: string } };

type Entry = { id: number; username: string; at: number };
type G = typeof globalThis & { __dropTok?: Map<string, Entry>; __dropTokListener?: { up: boolean } };
const g = globalThis as G;
// token hash -> user. A token stops working only by logout (revokeToken), which every replica hears through
// LISTEN/NOTIFY and drops at once. While a replica's listener is connected its entries live for ten minutes; while
// it is not (or was not, since the entry was made) they live for one minute, as a fallback.
const cache = (g.__dropTok ||= new Map());
const listener = (g.__dropTokListener ||= { up: false });
const TTL_HEARD_MS = 600000, TTL_DEAF_MS = 60000;
const CHANNEL = "drop_token_revoked";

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
  const c = cache.get(h);
  if (c && Date.now() - c.at < (listener.up ? TTL_HEARD_MS : TTL_DEAF_MS)) return { admin: false, user: { id: c.id, username: c.username } };
  const r = await q("SELECT u.id, u.username FROM tokens t JOIN users u ON u.id = t.user_id WHERE t.token_hash = $1", [h]);
  if (!r.rows.length) return null;
  const user = { id: Number(r.rows[0].id), username: r.rows[0].username as string };
  if (cache.size > 1_500_000) cache.clear();
  cache.set(h, { ...user, at: Date.now() });
  return { admin: false, user };
}

export async function revokeToken(token: string): Promise<void> {
  const h = sha(token);
  cache.delete(h);
  await q("DELETE FROM tokens WHERE token_hash = $1", [h]);
  await q("SELECT pg_notify($1, $2)", [CHANNEL, h]);
}

/** One dedicated connection per replica that hears token revocations. Whatever was cached while deaf is dropped. */
export function startRevocationListener() {
  const connect = () => {
    const c = new Client(pgConfig());
    let dead = false;
    const lost = () => {
      if (dead) return;
      dead = true; listener.up = false;
      c.end().catch(() => {});
      setTimeout(connect, 1000);
    };
    c.on("error", lost); c.on("end", lost);
    c.on("notification", (m) => { if (m.channel === CHANNEL && m.payload) cache.delete(m.payload); });
    c.connect().then(() => c.query(`LISTEN ${CHANNEL}`)).then(() => { if (!dead) { cache.clear(); listener.up = true; } }, lost);
  };
  connect();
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
