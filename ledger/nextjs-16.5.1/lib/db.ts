import { DatabaseSync } from "node:sqlite";
import fs from "node:fs";
import path from "node:path";

const DATA_DIR = process.env.LEDGER_DATA_DIR || path.join(process.cwd(), "data");

function open(): DatabaseSync {
  fs.mkdirSync(/*turbopackIgnore: true*/ DATA_DIR, { recursive: true });
  const db = new DatabaseSync(/*turbopackIgnore: true*/ path.join(DATA_DIR, "ledger.db"));
  db.exec(`
    PRAGMA journal_mode = WAL;
    PRAGMA synchronous = FULL;
    PRAGMA foreign_keys = ON;
    PRAGMA busy_timeout = 5000;
    PRAGMA cache_size = -262144;
    PRAGMA temp_store = MEMORY;
    PRAGMA journal_size_limit = 67108864;

    CREATE TABLE IF NOT EXISTS accounts (
      id            INTEGER PRIMARY KEY,
      username      TEXT NOT NULL UNIQUE,
      kind          TEXT NOT NULL CHECK (kind IN ('user','system')),
      password_hash TEXT,
      created_at    TEXT NOT NULL
    );
    CREATE TABLE IF NOT EXISTS balances (
      account_id INTEGER NOT NULL REFERENCES accounts(id),
      currency   TEXT NOT NULL,
      amount     INTEGER NOT NULL DEFAULT 0,
      is_system  INTEGER NOT NULL DEFAULT 0,
      PRIMARY KEY (account_id, currency),
      CHECK (is_system = 1 OR amount >= 0)
    );
    CREATE TABLE IF NOT EXISTS tokens (
      token_hash TEXT PRIMARY KEY,
      account_id INTEGER NOT NULL REFERENCES accounts(id),
      created_at TEXT NOT NULL
    );
    CREATE TABLE IF NOT EXISTS transfers (
      id         TEXT PRIMARY KEY,
      from_id    INTEGER NOT NULL REFERENCES accounts(id),
      to_id      INTEGER NOT NULL REFERENCES accounts(id),
      amount     INTEGER NOT NULL CHECK (amount > 0),
      currency   TEXT NOT NULL,
      status     TEXT NOT NULL,
      created_at TEXT NOT NULL
    );
    CREATE TABLE IF NOT EXISTS entries (
      id              INTEGER PRIMARY KEY AUTOINCREMENT,
      transfer_id     TEXT NOT NULL REFERENCES transfers(id),
      account_id      INTEGER NOT NULL REFERENCES accounts(id),
      counterparty_id INTEGER NOT NULL REFERENCES accounts(id),
      amount          INTEGER NOT NULL CHECK (amount <> 0),
      currency        TEXT NOT NULL,
      balance_after   INTEGER NOT NULL,
      at              TEXT NOT NULL
    );
    CREATE INDEX IF NOT EXISTS entries_by_account ON entries(account_id, id);
    CREATE INDEX IF NOT EXISTS entries_by_transfer ON entries(transfer_id);
    -- owner_id 0 is the admin; keys belong to whoever sent them
    CREATE TABLE IF NOT EXISTS idempotency (
      owner_id     INTEGER NOT NULL,
      key          TEXT NOT NULL,
      request_hash TEXT NOT NULL,
      status       INTEGER NOT NULL,
      response     TEXT NOT NULL,
      created_at   TEXT NOT NULL,
      PRIMARY KEY (owner_id, key)
    );
    CREATE TABLE IF NOT EXISTS rates (
      pair       TEXT PRIMARY KEY,
      rate       TEXT NOT NULL,
      updated_at TEXT NOT NULL
    );
    CREATE TABLE IF NOT EXISTS quotes (
      id            TEXT PRIMARY KEY,
      owner_id      INTEGER NOT NULL REFERENCES accounts(id),
      from_currency TEXT NOT NULL,
      to_currency   TEXT NOT NULL,
      amount        INTEGER NOT NULL,
      rate          TEXT NOT NULL,
      receive       INTEGER NOT NULL,
      created_at    TEXT NOT NULL,
      expires_at    INTEGER NOT NULL,
      used_by       TEXT
    );
    CREATE TABLE IF NOT EXISTS settings (
      name  TEXT PRIMARY KEY,
      value TEXT NOT NULL
    );
    CREATE TABLE IF NOT EXISTS known_devices (
      account_id INTEGER NOT NULL,
      device_id  TEXT NOT NULL,
      created_at TEXT NOT NULL,
      PRIMARY KEY (account_id, device_id)
    );
    CREATE TABLE IF NOT EXISTS reconciliations (
      id     INTEGER PRIMARY KEY AUTOINCREMENT,
      at     TEXT NOT NULL,
      result TEXT NOT NULL
    );
  `);
  const cols = (t: string) => new Set((db.prepare(`PRAGMA table_info(${t})`).all() as { name: string }[]).map((c) => c.name));
  const tcols = cols("transfers");
  for (const [c, def] of [
    ["kind", "TEXT NOT NULL DEFAULT 'transfer'"], // transfer | deposit | exchange | reversal
    ["reverses", "TEXT"],
    ["reversed_by", "TEXT"],
    ["quote_id", "TEXT"],
    ["rate", "TEXT"],
    ["to_amount", "INTEGER"],
    ["to_currency", "TEXT"],
    ["device_id", "TEXT"],
  ] as const) if (!tcols.has(c)) db.exec(`ALTER TABLE transfers ADD COLUMN ${c} ${def}`);
  db.exec(`CREATE INDEX IF NOT EXISTS entries_by_account_time ON entries(account_id, currency, at, id)`);
  db.exec(`CREATE INDEX IF NOT EXISTS transfers_by_sender_time ON transfers(from_id, created_at)`);
  db.exec(`CREATE INDEX IF NOT EXISTS transfers_held ON transfers(created_at) WHERE status = 'held'`);
  db.exec(`CREATE INDEX IF NOT EXISTS transfers_held_by_sender ON transfers(from_id, created_at) WHERE status = 'held'`);
  if (!db.prepare(`SELECT 1 FROM settings WHERE name = 'kind_migrated'`).get()) {
    db.exec(`UPDATE transfers SET kind = 'deposit' WHERE kind = 'transfer' AND from_id = (SELECT id FROM accounts WHERE username = 'external')`);
    db.exec(`INSERT OR IGNORE INTO settings (name, value) VALUES ('kind_migrated', '1')`);
  }
  const now = new Date().toISOString();
  db.prepare(`INSERT OR IGNORE INTO accounts (username, kind, created_at) VALUES ('external', 'system', ?)`).run(now);
  db.prepare(`INSERT OR IGNORE INTO accounts (username, kind, created_at) VALUES ('fx', 'system', ?)`).run(now);
  db.exec(`UPDATE balances SET is_system = 1 WHERE is_system = 0 AND account_id IN (SELECT id FROM accounts WHERE kind = 'system')`);
  // checkpoints run in a background thread (server/worker.ts, role "checkpoint"), so the server's thread never waits
  // on writing pages back into the database file; see startCheckpoints() below for the fallback
  db.exec("PRAGMA wal_autocheckpoint = 0");
  return db;
}

const g = globalThis as unknown as { __ledgerDb?: DatabaseSync };
export function db(): DatabaseSync {
  if (!g.__ledgerDb) g.__ledgerDb = open();
  return g.__ledgerDb;
}

/** Runs fn inside one SQLite write transaction on its own (one commit, one fsync). For rare administrative writes. */
export function tx<T>(fn: (d: DatabaseSync) => T): T {
  const d = db();
  d.exec("BEGIN IMMEDIATE");
  try {
    const out = fn(d);
    d.exec("COMMIT");
    return out;
  } catch (e) {
    try { d.exec("ROLLBACK"); } catch {}
    throw e;
  }
}

/**
 * Group commit. Each job runs synchronously inside its own SAVEPOINT of one shared write transaction: a job that
 * throws is rolled back to its savepoint (it leaves no trace), the others stay. The transaction is committed once
 * (one fsync, synchronous=FULL) and only then is any job's promise settled, so no answer leaves the server before
 * what it reports is on disk. Jobs run one after the other on the single JS thread, so they never interleave.
 */
type Job = { fn: (d: DatabaseSync) => unknown; resolve: (v: any) => void; reject: (e: unknown) => void };
const q = globalThis as unknown as { __ledgerQueue?: Job[]; __ledgerFlushScheduled?: boolean };
const MAX_BATCH = 2000;
// At most one commit per COMMIT_GAP_MS: each commit costs an fsync (a few disk operations), and the disk's
// operations per second are the scarce resource under load. Requests that arrive in between share the next commit.
const COMMIT_GAP_MS = 8;
let lastCommitStart = 0;
const commitHooks: (() => void)[] = [];
/** Called after a batch could not be committed (so caches built during it can be dropped). */
export function onCommitFailure(fn: () => void) { commitHooks.push(fn); }

export function txAsync<T>(fn: (d: DatabaseSync) => T): Promise<T> {
  return new Promise<T>((resolve, reject) => {
    (q.__ledgerQueue ??= []).push({ fn, resolve, reject });
    schedule();
  });
}

function schedule() {
  if (q.__ledgerFlushScheduled) return;
  q.__ledgerFlushScheduled = true;
  const wait = lastCommitStart + COMMIT_GAP_MS - performance.now();
  if (wait <= 0) setImmediate(flush); else setTimeout(flush, Math.ceil(wait));
}

function flush() {
  q.__ledgerFlushScheduled = false;
  const queue = q.__ledgerQueue ?? [];
  const jobs = queue.splice(0, MAX_BATCH);
  if (!jobs.length) return;
  lastCommitStart = performance.now();
  try { runBatch(jobs); } finally { if (queue.length) schedule(); }
}

function runBatch(jobs: Job[]) {
  const d = db();
  try { d.exec("BEGIN IMMEDIATE"); } catch (e) { for (const j of jobs) j.reject(e); return; }
  const out: [boolean, unknown][] = [];
  let broken: unknown = null;
  for (const j of jobs) {
    if (broken) { out.push([false, broken]); continue; }
    d.exec("SAVEPOINT job");
    try {
      const v = j.fn(d);
      d.exec("RELEASE job");
      out.push([true, v]);
    } catch (e) {
      try { d.exec("ROLLBACK TO job"); d.exec("RELEASE job"); out.push([false, e]); }
      catch (e2) { broken = e2; out.push([false, e]); }
    }
  }
  if (broken) {
    try { d.exec("ROLLBACK"); } catch {}
    for (const h of commitHooks) try { h(); } catch {}
    for (const j of jobs) j.reject(broken);
    return;
  }
  try { d.exec("COMMIT"); } catch (e) {
    try { d.exec("ROLLBACK"); } catch {}
    for (const h of commitHooks) try { h(); } catch {}
    for (const j of jobs) j.reject(e);
    return;
  }
  jobs.forEach((j, i) => (out[i][0] ? j.resolve(out[i][1]) : j.reject(out[i][1])));
}

export const DATA_FILE = () => path.join(DATA_DIR, "ledger.db");

/** Fallback when the checkpoint worker cannot run: checkpoint from this thread now and then. */
export function startCheckpointFallback() {
  const t = setInterval(() => { try { db().exec("PRAGMA wal_checkpoint(PASSIVE)"); } catch (e) { console.error("checkpoint failed", e); } }, 1000);
  t.unref?.();
}
