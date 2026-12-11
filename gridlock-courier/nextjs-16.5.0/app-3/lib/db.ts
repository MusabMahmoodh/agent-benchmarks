import fs from "node:fs";
import path from "node:path";

export interface User {
  id: number;
  username: string;
  passwordHash: string; // scrypt$N$r$p$salt$hash
  createdAt: number;
  best: number | null;
  bestAt: number | null; // when the best score was first reached
}

export interface Session {
  tokenHash: string;
  userId: number;
  expiresAt: number;
}

export interface Data {
  nextUserId: number;
  users: User[];
  sessions: Session[];
}

const DATA_DIR = process.env.DATA_DIR || path.join(process.cwd(), "data");
const DB_FILE = path.join(DATA_DIR, "db.json");

function empty(): Data {
  return { nextUserId: 1, users: [], sessions: [] };
}

// The file is read and written synchronously, so each read-modify-write
// runs without interleaving in the single Node.js process.
export function readDb(): Data {
  try {
    const raw = fs.readFileSync(DB_FILE, "utf8");
    const d = JSON.parse(raw) as Data;
    if (!d || !Array.isArray(d.users) || !Array.isArray(d.sessions)) return empty();
    return d;
  } catch {
    return empty();
  }
}

export function writeDb(d: Data): void {
  fs.mkdirSync(DATA_DIR, { recursive: true });
  const tmp = `${DB_FILE}.${process.pid}.tmp`;
  const fd = fs.openSync(tmp, "w");
  try {
    fs.writeSync(fd, JSON.stringify(d));
    fs.fsyncSync(fd);
  } finally {
    fs.closeSync(fd);
  }
  fs.renameSync(tmp, DB_FILE);
}

export function mutate<T>(fn: (d: Data) => T): T {
  const d = readDb();
  const r = fn(d);
  writeDb(d);
  return r;
}

export interface BoardRow {
  username: string;
  score: number;
}

export function leaderboard(d: Data = readDb()): BoardRow[] {
  return d.users
    .filter((u) => typeof u.best === "number")
    .sort((a, b) => (b.best! - a.best!) || (a.bestAt! - b.bestAt!) || (a.id - b.id))
    .slice(0, 10)
    .map((u) => ({ username: u.username, score: u.best! }));
}
