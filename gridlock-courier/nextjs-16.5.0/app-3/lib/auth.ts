import crypto from "node:crypto";
import { cookies } from "next/headers";
import { Data, readDb, mutate, User } from "./db";

export const SESSION_COOKIE = "gc_session";
const SESSION_DAYS = 30;

const N = 16384, R = 8, P = 1, KEYLEN = 64;

export function hashPassword(pw: string): string {
  const salt = crypto.randomBytes(16);
  const hash = crypto.scryptSync(pw, salt, KEYLEN, { N, r: R, p: P });
  return `scrypt$${N}$${R}$${P}$${salt.toString("base64")}$${hash.toString("base64")}`;
}

export function verifyPassword(pw: string, stored: string): boolean {
  const parts = stored.split("$");
  if (parts.length !== 6 || parts[0] !== "scrypt") return false;
  const [, n, r, p, saltB64, hashB64] = parts;
  const expected = Buffer.from(hashB64, "base64");
  const got = crypto.scryptSync(pw, Buffer.from(saltB64, "base64"), expected.length, {
    N: Number(n), r: Number(r), p: Number(p),
  });
  return got.length === expected.length && crypto.timingSafeEqual(got, expected);
}

// Keeps login timing similar for unknown usernames.
let dummyHash: string | null = null;
export function dummyVerify(pw: string) {
  if (!dummyHash) dummyHash = hashPassword("dummy-password-for-timing");
  verifyPassword(pw, dummyHash);
}

export const USERNAME_RE = /^[A-Za-z0-9_]{3,20}$/;

export function validateCredentials(username: unknown, password: unknown): string | null {
  if (typeof username !== "string" || !USERNAME_RE.test(username))
    return "Username must be 3 to 20 characters: letters, digits and _.";
  if (typeof password !== "string" || password.length < 8)
    return "Password must be at least 8 characters.";
  if (password.length > 200) return "Password is too long (200 characters at most).";
  return null;
}

const sha256 = (s: string) => crypto.createHash("sha256").update(s).digest("hex");

export async function createSession(userId: number) {
  const token = crypto.randomBytes(32).toString("base64url");
  const expiresAt = Date.now() + SESSION_DAYS * 864e5;
  mutate((d) => {
    const now = Date.now();
    d.sessions = d.sessions.filter((s) => s.expiresAt > now);
    d.sessions.push({ tokenHash: sha256(token), userId, expiresAt });
  });
  const jar = await cookies();
  jar.set(SESSION_COOKIE, token, {
    httpOnly: true,
    sameSite: "lax",
    path: "/",
    maxAge: SESSION_DAYS * 86400,
  });
}

export async function destroySession() {
  const jar = await cookies();
  const token = jar.get(SESSION_COOKIE)?.value;
  if (token) {
    const h = sha256(token);
    mutate((d) => {
      d.sessions = d.sessions.filter((s) => s.tokenHash !== h);
    });
  }
  jar.delete(SESSION_COOKIE);
}

export function userForToken(d: Data, token: string | undefined): User | null {
  if (!token) return null;
  const h = sha256(token);
  const s = d.sessions.find((s) => s.tokenHash === h && s.expiresAt > Date.now());
  if (!s) return null;
  return d.users.find((u) => u.id === s.userId) || null;
}

export async function sessionToken(): Promise<string | undefined> {
  return (await cookies()).get(SESSION_COOKIE)?.value;
}

export async function currentUser(d: Data = readDb()): Promise<User | null> {
  return userForToken(d, await sessionToken());
}

export const publicUser = (u: User) => ({ username: u.username, best: u.best });
