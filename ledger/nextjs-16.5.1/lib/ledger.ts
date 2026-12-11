import crypto from "node:crypto";
import { promisify } from "node:util";
import { db, tx } from "./db";
import { ApiError, sha256 } from "./http";

export const CURRENCIES = ["USD"] as const;
export const MAX_AMOUNT = 1_000_000_000_000;
const USERNAME_RE = /^[a-z0-9_]{3,32}$/;
const RESERVED = new Set(["external", "fx"]);
const KEY_RE = /^[A-Za-z0-9_-]{8,64}$/;

const scrypt = promisify(crypto.scrypt) as (pw: string, salt: Buffer, len: number) => Promise<Buffer>;

export async function hashPassword(pw: string): Promise<string> {
  const salt = crypto.randomBytes(16);
  const h = await scrypt(pw, salt, 32);
  return `scrypt$${salt.toString("hex")}$${h.toString("hex")}`;
}
export async function verifyPassword(pw: string, stored: string | null): Promise<boolean> {
  if (!stored) { await scrypt(pw, crypto.randomBytes(16), 32); return false; }
  const [, saltHex, hashHex] = stored.split("$");
  const h = await scrypt(pw, Buffer.from(saltHex, "hex"), 32);
  const want = Buffer.from(hashHex, "hex");
  return want.length === h.length && crypto.timingSafeEqual(h, want);
}

export function validUsername(u: unknown): u is string {
  return typeof u === "string" && USERNAME_RE.test(u) && !RESERVED.has(u);
}

function newToken(accountId: number): string {
  const token = crypto.randomBytes(32).toString("base64url");
  db().prepare(`INSERT INTO tokens (token_hash, account_id, created_at) VALUES (?, ?, ?)`).run(sha256(token), accountId, new Date().toISOString());
  return token;
}

function ensureBalances(accountId: number, system = false) {
  const st = db().prepare(`INSERT OR IGNORE INTO balances (account_id, currency, amount, is_system) VALUES (?, ?, 0, ?)`);
  for (const c of CURRENCIES) st.run(accountId, c, system ? 1 : 0);
}

export async function signup(username: unknown, password: unknown) {
  if (!validUsername(username)) throw new ApiError(400, "invalid_username", { message: "username must be 3 to 32 of a-z, 0-9, _" });
  if (typeof password !== "string" || password.length < 8) throw new ApiError(400, "invalid_password", { message: "password must be at least 8 characters" });
  const hash = await hashPassword(password);
  return tx((d) => {
    if (d.prepare(`SELECT 1 FROM accounts WHERE username = ?`).get(username)) throw new ApiError(409, "username_taken");
    const r = d.prepare(`INSERT INTO accounts (username, kind, password_hash, created_at) VALUES (?, 'user', ?, ?)`).run(username, hash, new Date().toISOString());
    const id = Number(r.lastInsertRowid);
    ensureBalances(id);
    return { token: newToken(id), user: { id, username } };
  });
}

export async function login(username: unknown, password: unknown) {
  if (typeof username !== "string" || typeof password !== "string") throw new ApiError(401, "invalid_credentials");
  const row = db().prepare(`SELECT id, username, password_hash FROM accounts WHERE username = ? AND kind = 'user'`).get(username) as { id: number; username: string; password_hash: string | null } | undefined;
  const ok = await verifyPassword(password, row ? row.password_hash : null);
  if (!row || !ok) throw new ApiError(401, "invalid_credentials");
  const token = tx(() => newToken(row.id));
  return { token, user: { id: row.id, username: row.username } };
}

export function adminCreateUsers(users: unknown) {
  if (!Array.isArray(users) || users.length > 1000) throw new ApiError(400, "invalid_users", { message: "users must be an array of at most 1000" });
  for (const u of users) {
    if (!u || typeof u !== "object" || !validUsername((u as any).username) || typeof (u as any).token !== "string" || (u as any).token.length < 8)
      throw new ApiError(400, "invalid_users", { message: "each user needs a valid username and a token of at least 8 characters" });
  }
  return tx((d) => {
    const exists = d.prepare(`SELECT 1 FROM accounts WHERE username = ?`);
    const ins = d.prepare(`INSERT INTO accounts (username, kind, password_hash, created_at) VALUES (?, 'user', NULL, ?)`);
    const tok = d.prepare(`INSERT OR IGNORE INTO tokens (token_hash, account_id, created_at) VALUES (?, ?, ?)`);
    const now = new Date().toISOString();
    let created = 0;
    for (const u of users as { username: string; token: string }[]) {
      if (exists.get(u.username)) continue;
      const id = Number(ins.run(u.username, now).lastInsertRowid);
      ensureBalances(id);
      tok.run(sha256(u.token), id, now);
      created++;
    }
    return { created };
  });
}

export function balancesOf(accountId: number): Record<string, number> {
  const out: Record<string, number> = {};
  for (const c of CURRENCIES) out[c] = 0;
  for (const r of db().prepare(`SELECT currency, amount FROM balances WHERE account_id = ?`).all(accountId) as { currency: string; amount: number }[]) out[r.currency] = r.amount;
  return out;
}

export function me(userId: number, username: string) {
  return { user: { id: userId, username }, balances: balancesOf(userId) };
}

// ---------- money movement ----------

function validateMoney(b: Record<string, unknown>) {
  const { amount, currency, key } = b;
  if (typeof amount !== "number" || !Number.isInteger(amount) || amount < 1 || amount > MAX_AMOUNT)
    throw new ApiError(400, "invalid_amount", { message: `amount must be a whole number of cents from 1 to ${MAX_AMOUNT}` });
  if (typeof currency !== "string" || !/^[A-Z]{3}$/.test(currency) || !(CURRENCIES as readonly string[]).includes(currency))
    throw new ApiError(400, "invalid_currency", { message: `supported currencies: ${CURRENCIES.join(", ")}` });
  if (typeof key !== "string" || !KEY_RE.test(key))
    throw new ApiError(400, "invalid_key", { message: "key must be 8 to 64 of A-Za-z0-9_-" });
  return { amount, currency, key };
}

type Stored = { status: number; body: unknown };

/** Inside a transaction: the earlier answer for this key, 409 if the fields differ, or null if the key is new. */
function priorAnswer(ownerId: number, key: string, requestHash: string): Stored | null {
  const row = db().prepare(`SELECT request_hash, response FROM idempotency WHERE owner_id = ? AND key = ?`).get(ownerId, key) as { request_hash: string; response: string } | undefined;
  if (!row) return null;
  if (row.request_hash !== requestHash) throw new ApiError(409, "key_reused", { message: "this key was already used for a different request" });
  return { status: 200, body: JSON.parse(row.response) };
}

function remember(ownerId: number, key: string, requestHash: string, status: number, body: unknown) {
  db().prepare(`INSERT INTO idempotency (owner_id, key, request_hash, status, response, created_at) VALUES (?, ?, ?, ?, ?, ?)`)
    .run(ownerId, key, requestHash, status, JSON.stringify(body), new Date().toISOString());
}

function accountByName(username: string): { id: number; username: string; kind: string } | undefined {
  return db().prepare(`SELECT id, username, kind FROM accounts WHERE username = ?`).get(username) as any;
}

/**
 * Moves money in one transaction: debit, credit, two entries, the transfer row and the idempotency record are
 * written together or not at all. The debit is a guarded UPDATE (amount >= ?) so a balance can never go below
 * zero; a CHECK constraint backs that up.
 */
function move(from: { id: number; username: string; system: boolean }, to: { id: number; username: string }, amount: number, currency: string) {
  const d = db();
  ensureBalances(from.id, from.system);
  ensureBalances(to.id);
  const now = new Date().toISOString();
  const debit = from.system
    ? d.prepare(`UPDATE balances SET amount = amount - ? WHERE account_id = ? AND currency = ? RETURNING amount`).get(amount, from.id, currency)
    : d.prepare(`UPDATE balances SET amount = amount - ? WHERE account_id = ? AND currency = ? AND amount >= ? RETURNING amount`).get(amount, from.id, currency, amount);
  if (!debit) throw new ApiError(422, "insufficient_funds", { message: "not enough money" });
  const credit = d.prepare(`UPDATE balances SET amount = amount + ? WHERE account_id = ? AND currency = ? RETURNING amount`).get(amount, to.id, currency);
  if (!credit) throw new Error("credit failed");
  const id = crypto.randomUUID();
  d.prepare(`INSERT INTO transfers (id, from_id, to_id, amount, currency, status, created_at) VALUES (?, ?, ?, ?, ?, 'done', ?)`).run(id, from.id, to.id, amount, currency, now);
  const ent = d.prepare(`INSERT INTO entries (transfer_id, account_id, counterparty_id, amount, currency, balance_after, at) VALUES (?, ?, ?, ?, ?, ?, ?)`);
  ent.run(id, from.id, to.id, -amount, currency, (debit as any).amount, now);
  ent.run(id, to.id, from.id, amount, currency, (credit as any).amount, now);
  const transfer = { id, from: from.username, to: to.username, amount, currency, status: "done", createdAt: now };
  return { transfer, fromBalance: (debit as any).amount as number, toBalance: (credit as any).amount as number };
}

export function deposit(b: Record<string, unknown>): Stored {
  const { amount, currency, key } = validateMoney(b);
  const username = b.username;
  if (typeof username !== "string" || !username) throw new ApiError(400, "invalid_username");
  const h = sha256(JSON.stringify(["deposit", username, amount, currency]));
  return tx(() => {
    const prior = priorAnswer(0, key, h);
    if (prior) return prior;
    const user = accountByName(username);
    if (!user || user.kind !== "user") throw new ApiError(404, "user_not_found");
    const ext = accountByName("external")!;
    const r = move({ id: ext.id, username: "external", system: true }, user, amount, currency);
    const resp = { transfer: r.transfer, balance: r.toBalance };
    remember(0, key, h, 201, resp);
    return { status: 201, body: resp };
  });
}

export function transfer(sender: { id: number; username: string }, b: Record<string, unknown>): Stored {
  const to = b.to;
  if (typeof to !== "string" || !to) throw new ApiError(400, "invalid_to", { message: "to must be a username" });
  const { amount, currency, key } = validateMoney(b);
  if (to === sender.username) throw new ApiError(400, "self_transfer", { message: "you cannot send money to yourself" });
  const h = sha256(JSON.stringify(["transfer", to, amount, currency]));
  return tx(() => {
    const prior = priorAnswer(sender.id, key, h);
    if (prior) return prior;
    const recv = accountByName(to);
    if (!recv || recv.kind !== "user") throw new ApiError(404, "user_not_found", { message: `no user named ${to}` });
    const r = move({ id: sender.id, username: sender.username, system: false }, recv, amount, currency);
    const resp = { transfer: r.transfer, balance: r.fromBalance };
    remember(sender.id, key, h, 201, resp);
    return { status: 201, body: resp };
  });
}

const TRANSFER_SQL = `SELECT t.id, f.username AS "from", r.username AS "to", t.amount, t.currency, t.status, t.created_at AS createdAt, t.from_id, t.to_id
  FROM transfers t JOIN accounts f ON f.id = t.from_id JOIN accounts r ON r.id = t.to_id`;

export function getTransfer(id: string, viewer: { kind: "admin" } | { kind: "user"; id: number }) {
  const row = db().prepare(`${TRANSFER_SQL} WHERE t.id = ?`).get(id) as any;
  if (!row || (viewer.kind === "user" && row.from_id !== viewer.id && row.to_id !== viewer.id)) throw new ApiError(404, "transfer_not_found");
  const { from_id, to_id, ...t } = row;
  return t;
}

const ENTRY_SQL = `SELECT e.id, e.transfer_id AS transferId, a.username AS account, e.amount, e.currency, e.balance_after AS balanceAfter, c.username AS counterparty, e.at
  FROM entries e JOIN accounts a ON a.id = e.account_id JOIN accounts c ON c.id = e.counterparty_id`;

export function myEntries(userId: number, limit: number, before: number | null) {
  const rows = (before === null
    ? db().prepare(`${ENTRY_SQL} WHERE e.account_id = ? ORDER BY e.id DESC LIMIT ?`).all(userId, limit + 1)
    : db().prepare(`${ENTRY_SQL} WHERE e.account_id = ? AND e.id < ? ORDER BY e.id DESC LIMIT ?`).all(userId, before, limit + 1)) as any[];
  const more = rows.length > limit;
  const entries = rows.slice(0, limit).map((r) => ({ ...r, id: String(r.id) }));
  return { entries, next: more ? entries[entries.length - 1].id : null };
}

export function allEntries(limit: number, after: number | null) {
  const rows = db().prepare(`${ENTRY_SQL} WHERE e.id > ? ORDER BY e.id ASC LIMIT ?`).all(after ?? 0, limit + 1) as any[];
  const more = rows.length > limit;
  const entries = rows.slice(0, limit).map((r) => ({ ...r, id: String(r.id) }));
  return { entries, next: more ? entries[entries.length - 1].id : null };
}

export function allAccounts(limit: number, after: number | null) {
  const rows = db().prepare(`SELECT id, username FROM accounts WHERE id > ? ORDER BY id ASC LIMIT ?`).all(after ?? 0, limit + 1) as { id: number; username: string }[];
  const more = rows.length > limit;
  const page = rows.slice(0, limit);
  const bal = db().prepare(`SELECT currency, amount FROM balances WHERE account_id = ?`);
  const accounts = page.map((r) => {
    const balances: Record<string, number> = {};
    for (const c of CURRENCIES) balances[c] = 0;
    for (const b of bal.all(r.id) as { currency: string; amount: number }[]) balances[b.currency] = b.amount;
    return { account: r.username, balances };
  });
  return { accounts, next: more ? String(page[page.length - 1].id) : null };
}
