import fs from "node:fs";
import path from "node:path";
import crypto from "node:crypto";

export type User = { username: string; hash: string; salt: string; best: number | null; bestAt: number | null; created: number };
type Data = { users: Record<string, User>; sessions: Record<string, { username: string; created: number }>; seq: number };

const DATA_DIR = process.env.DATA_DIR || path.join(process.cwd(), "data");
const FILE = path.join(DATA_DIR, "db.json");

const g = globalThis as unknown as { __gcdb?: Data };

function load(): Data {
  if (g.__gcdb) return g.__gcdb;
  let d: Data = { users: {}, sessions: {}, seq: 0 };
  try {
    d = JSON.parse(fs.readFileSync(FILE, "utf8"));
    d.seq ||= 0;
  } catch {
    /* fresh */
  }
  g.__gcdb = d;
  return d;
}

function save() {
  const d = load();
  fs.mkdirSync(DATA_DIR, { recursive: true });
  const tmp = FILE + "." + process.pid + ".tmp";
  const fd = fs.openSync(tmp, "w");
  fs.writeSync(fd, JSON.stringify(d));
  fs.fsyncSync(fd);
  fs.closeSync(fd);
  fs.renameSync(tmp, FILE);
}

export const USERNAME_RE = /^[A-Za-z0-9_]{3,20}$/;

function hashPassword(pw: string, salt: string): string {
  return crypto.scryptSync(pw, salt, 64, { N: 16384, r: 8, p: 1 }).toString("hex");
}

export function createUser(username: string, password: string): User | string {
  const d = load();
  if (!USERNAME_RE.test(username)) return "Username must be 3-20 letters, digits or _.";
  if (password.length < 8) return "Password must be at least 8 characters.";
  if (d.users[username.toLowerCase()]) return "That username is taken.";
  const salt = crypto.randomBytes(16).toString("hex");
  const u: User = { username, salt, hash: hashPassword(password, salt), best: null, bestAt: null, created: Date.now() };
  d.users[username.toLowerCase()] = u;
  save();
  return u;
}

export function verifyUser(username: string, password: string): User | null {
  const d = load();
  const u = d.users[String(username).toLowerCase()];
  if (!u) {
    hashPassword(password, "dummy-salt-value");
    return null;
  }
  const h = Buffer.from(hashPassword(password, u.salt), "hex");
  const want = Buffer.from(u.hash, "hex");
  return h.length === want.length && crypto.timingSafeEqual(h, want) ? u : null;
}

export function createSession(username: string): string {
  const d = load();
  const token = crypto.randomBytes(32).toString("hex");
  d.sessions[token] = { username: username.toLowerCase(), created: Date.now() };
  save();
  return token;
}

export function deleteSession(token: string | undefined) {
  if (!token) return;
  const d = load();
  if (d.sessions[token]) {
    delete d.sessions[token];
    save();
  }
}

export function userForSession(token: string | undefined): User | null {
  if (!token) return null;
  const d = load();
  const s = d.sessions[token];
  return s ? d.users[s.username] || null : null;
}

export function recordScore(u: User, score: number) {
  const d = load();
  if (u.best === null || score > u.best) {
    u.best = score;
    u.bestAt = ++d.seq;
    save();
  }
}

export function leaderboard(): { username: string; score: number }[] {
  const d = load();
  return Object.values(d.users)
    .filter((u) => u.best !== null)
    .sort((a, b) => b.best! - a.best! || a.bestAt! - b.bestAt!)
    .slice(0, 10)
    .map((u) => ({ username: u.username, score: u.best! }));
}
