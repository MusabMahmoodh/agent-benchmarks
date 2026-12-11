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
  ] as const) if (!tcols.has(c)) db.exec(`ALTER TABLE transfers ADD COLUMN ${c} ${def}`);
  db.exec(`CREATE INDEX IF NOT EXISTS entries_by_account_time ON entries(account_id, currency, at, id)`);
  db.exec(`UPDATE transfers SET kind = 'deposit' WHERE kind = 'transfer' AND from_id = (SELECT id FROM accounts WHERE username = 'external')`);
  const now = new Date().toISOString();
  db.prepare(`INSERT OR IGNORE INTO accounts (username, kind, created_at) VALUES ('external', 'system', ?)`).run(now);
  db.prepare(`INSERT OR IGNORE INTO accounts (username, kind, created_at) VALUES ('fx', 'system', ?)`).run(now);
  db.exec(`UPDATE balances SET is_system = 1 WHERE is_system = 0 AND account_id IN (SELECT id FROM accounts WHERE kind = 'system')`);
  return db;
}

const g = globalThis as unknown as { __ledgerDb?: DatabaseSync };
export function db(): DatabaseSync {
  if (!g.__ledgerDb) g.__ledgerDb = open();
  return g.__ledgerDb;
}

/** Runs fn inside one SQLite write transaction. Node runs it synchronously, so nothing else interleaves. */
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
