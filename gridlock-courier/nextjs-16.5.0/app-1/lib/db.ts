import fs from "node:fs";
import path from "node:path";
import crypto from "node:crypto";

export const MAX_SCORE = 4500;

type User = {
  username: string;
  salt: string;
  hash: string;
  createdAt: number;
  best: number | null;
  bestAt: number | null;
  bestSeq: number | null;
};
type Data = { users: Record<string, User>; sessions: Record<string, { username: string; createdAt: number }>; seq: number };

const DATA_DIR = process.env.DATA_DIR || path.join(process.cwd(), "data");
const FILE = path.join(DATA_DIR, "db.json");

// Always read from disk: every route bundle gets its own module instance, so an in-memory
// cache could go stale. All read-modify-write sequences below are synchronous.
function load(): Data {
  let d: Data;
  try {
    d = JSON.parse(fs.readFileSync(FILE, "utf8")) as Data;
    d.users ||= {};
    d.sessions ||= {};
    d.seq ||= 0;
  } catch {
    d = { users: {}, sessions: {}, seq: 0 };
  }
  return d;
}

function save(cache: Data) {
  fs.mkdirSync(DATA_DIR, { recursive: true });
  const tmp = FILE + "." + process.pid + ".tmp";
  const fd = fs.openSync(tmp, "w");
  fs.writeSync(fd, JSON.stringify(cache));
  fs.fsyncSync(fd);
  fs.closeSync(fd);
  fs.renameSync(tmp, FILE);
}

const key = (u: string) => u.toLowerCase();

function hashPassword(password: string, salt: string): string {
  return crypto.scryptSync(password, salt, 64, { N: 16384, r: 8, p: 1 }).toString("hex");
}

export function validUsername(u: unknown): u is string {
  return typeof u === "string" && /^[A-Za-z0-9_]{3,20}$/.test(u);
}
export function validPassword(p: unknown): p is string {
  return typeof p === "string" && p.length >= 8;
}

export function createUser(username: string, password: string): boolean {
  const d = load();
  if (d.users[key(username)]) return false;
  const salt = crypto.randomBytes(16).toString("hex");
  d.users[key(username)] = {
    username,
    salt,
    hash: hashPassword(password, salt),
    createdAt: Date.now(),
    best: null,
    bestAt: null,
    bestSeq: null,
  };
  save(d);
  return true;
}

export function checkUser(username: string, password: string): string | null {
  const u = load().users[key(username)];
  if (!u) {
    hashPassword(password, "dummy-salt-for-timing");
    return null;
  }
  const h = Buffer.from(hashPassword(password, u.salt), "hex");
  const ok = crypto.timingSafeEqual(h, Buffer.from(u.hash, "hex"));
  return ok ? u.username : null;
}

export function createSession(username: string): string {
  const d = load();
  const token = crypto.randomBytes(32).toString("hex");
  d.sessions[token] = { username: key(username), createdAt: Date.now() };
  save(d);
  return token;
}

export function deleteSession(token: string | undefined) {
  if (!token) return;
  const d = load();
  if (d.sessions[token]) {
    delete d.sessions[token];
    save(d);
  }
}

export function sessionUser(token: string | undefined): { username: string; best: number | null } | null {
  if (!token) return null;
  const d = load();
  const s = d.sessions[token];
  if (!s) return null;
  const u = d.users[s.username];
  if (!u) return null;
  return { username: u.username, best: u.best };
}

export function recordScore(token: string | undefined, score: number): { best: number } | null {
  const d = load();
  const s = token ? d.sessions[token] : undefined;
  const u = s ? d.users[s.username] : undefined;
  if (!u) return null;
  if (u.best === null || score > u.best) {
    u.best = score;
    u.bestAt = Date.now();
    u.bestSeq = ++d.seq;
    save(d);
  }
  return { best: u.best };
}

export function leaderboard(): { username: string; score: number }[] {
  const d = load();
  return Object.values(d.users)
    .filter((u) => u.best !== null)
    .sort((a, b) => (b.best as number) - (a.best as number) || (a.bestSeq as number) - (b.bestSeq as number))
    .slice(0, 10)
    .map((u) => ({ username: u.username, score: u.best as number }));
}
