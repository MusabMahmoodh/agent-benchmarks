import crypto from "node:crypto";
import { promisify } from "node:util";
import { db, tx } from "./db";
import { ApiError, sha256 } from "./http";

export const CURRENCIES = ["USD", "EUR", "GBP", "JPY"] as const;
export const DECIMALS: Record<string, number> = { USD: 2, EUR: 2, GBP: 2, JPY: 0 };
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

function ensureBalances(accountId: number, system?: boolean) {
  if (system === undefined) system = (db().prepare(`SELECT kind FROM accounts WHERE id = ?`).get(accountId) as any)?.kind === "system";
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
    ensureBalances(id, false);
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
      ensureBalances(id, false);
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

const isCurrency = (c: unknown): c is string => typeof c === "string" && (CURRENCIES as readonly string[]).includes(c);

function validAmount(amount: unknown): number {
  if (typeof amount !== "number" || !Number.isInteger(amount) || amount < 1 || amount > MAX_AMOUNT)
    throw new ApiError(400, "invalid_amount", { message: `amount must be a whole number of minor units from 1 to ${MAX_AMOUNT}` });
  return amount;
}
function validCurrency(currency: unknown, field = "currency"): string {
  if (!isCurrency(currency)) throw new ApiError(400, "invalid_" + field, { message: `supported currencies: ${CURRENCIES.join(", ")}` });
  return currency;
}
function validKey(key: unknown): string {
  if (typeof key !== "string" || !KEY_RE.test(key)) throw new ApiError(400, "invalid_key", { message: "key must be 8 to 64 of A-Za-z0-9_-" });
  return key;
}

function validateMoney(b: Record<string, unknown>) {
  const amount = validAmount(b.amount);
  const currency = validCurrency(b.currency);
  const key = validKey(b.key);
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

type Acct = { id: number; username: string; system: boolean };

function accountByName(username: string): { id: number; username: string; kind: string } | undefined {
  return db().prepare(`SELECT id, username, kind FROM accounts WHERE username = ?`).get(username) as any;
}
function accountById(id: number): Acct {
  const r = db().prepare(`SELECT id, username, kind FROM accounts WHERE id = ?`).get(id) as any;
  return { id: r.id, username: r.username, system: r.kind === "system" };
}
function systemAccount(name: "external" | "fx"): Acct {
  const r = accountByName(name)!;
  return { id: r.id, username: r.username, system: true };
}
const asAcct = (r: { id: number; username: string; kind: string }): Acct => ({ id: r.id, username: r.username, system: r.kind === "system" });

/**
 * One leg of a transfer: debit `from`, credit `to`, and write the two entries (equal size, opposite sign).
 * The debit of a user account is a guarded UPDATE (amount >= ?) so a balance can never go below zero; a CHECK
 * constraint backs that up. Only system accounts (external, fx) may go below zero.
 */
function leg(transferId: string, from: Acct, to: Acct, amount: number, currency: string, at: string) {
  const d = db();
  ensureBalances(from.id, from.system);
  ensureBalances(to.id, to.system);
  const debit = (from.system
    ? d.prepare(`UPDATE balances SET amount = amount - ? WHERE account_id = ? AND currency = ? RETURNING amount`).get(amount, from.id, currency)
    : d.prepare(`UPDATE balances SET amount = amount - ? WHERE account_id = ? AND currency = ? AND amount >= ? RETURNING amount`).get(amount, from.id, currency, amount)) as { amount: number } | undefined;
  if (!debit) throw new ApiError(422, "insufficient_funds", { message: "not enough money" });
  const credit = d.prepare(`UPDATE balances SET amount = amount + ? WHERE account_id = ? AND currency = ? RETURNING amount`).get(amount, to.id, currency) as { amount: number } | undefined;
  if (!credit) throw new Error("credit failed");
  const ent = d.prepare(`INSERT INTO entries (transfer_id, account_id, counterparty_id, amount, currency, balance_after, at) VALUES (?, ?, ?, ?, ?, ?, ?)`);
  ent.run(transferId, from.id, to.id, -amount, currency, debit.amount, at);
  ent.run(transferId, to.id, from.id, amount, currency, credit.amount, at);
  return { fromBalance: debit.amount, toBalance: credit.amount };
}

type TransferRow = {
  id: string; from_id: number; to_id: number; amount: number; currency: string; status: string; created_at: string;
  kind: string; reverses: string | null; reversed_by: string | null; quote_id: string | null; rate: string | null;
  to_amount: number | null; to_currency: string | null;
};

function insertTransfer(t: Omit<TransferRow, "status" | "reversed_by">) {
  db().prepare(`INSERT INTO transfers (id, from_id, to_id, amount, currency, status, created_at, kind, reverses, quote_id, rate, to_amount, to_currency)
    VALUES (?, ?, ?, ?, ?, 'done', ?, ?, ?, ?, ?, ?, ?)`)
    .run(t.id, t.from_id, t.to_id, t.amount, t.currency, t.created_at, t.kind, t.reverses, t.quote_id, t.rate, t.to_amount, t.to_currency);
}

function transferRow(id: string): TransferRow | undefined {
  return db().prepare(`SELECT * FROM transfers WHERE id = ?`).get(id) as TransferRow | undefined;
}

function formatTransfer(r: TransferRow) {
  const name = (id: number) => (db().prepare(`SELECT username FROM accounts WHERE id = ?`).get(id) as { username: string }).username;
  const t: Record<string, unknown> = { id: r.id, from: name(r.from_id), to: name(r.to_id), amount: r.amount, currency: r.currency, status: r.status, createdAt: r.created_at };
  if (r.to_currency) t.exchange = { quoteId: r.quote_id, rate: r.rate, receive: r.to_amount, toCurrency: r.to_currency };
  if (r.reverses) t.reverses = r.reverses;
  return t;
}

function parseAt(v: unknown): string | null {
  if (v === undefined || v === null) return null;
  if (typeof v !== "string" || !/^\d{4}-\d{2}-\d{2}([T ]\d{2}:\d{2}(:\d{2}(\.\d+)?)?)?(Z|[+-]\d{2}:?\d{2})?$/.test(v.trim()))
    throw new ApiError(400, "invalid_at", { message: "at must be an ISO 8601 date and time" });
  const t = Date.parse(v.trim());
  if (!Number.isFinite(t) || t < Date.UTC(1970, 0, 1)) throw new ApiError(400, "invalid_at", { message: "at must be an ISO 8601 date and time" });
  if (t > Date.now()) throw new ApiError(400, "invalid_at", { message: "at must not be in the future" });
  return new Date(t).toISOString();
}

export function deposit(b: Record<string, unknown>): Stored {
  const { amount, currency, key } = validateMoney(b);
  const username = b.username;
  if (typeof username !== "string" || !username) throw new ApiError(400, "invalid_username");
  const at = parseAt(b.at);
  const h = sha256(JSON.stringify(at === null ? ["deposit", username, amount, currency] : ["deposit", username, amount, currency, at]));
  return tx(() => {
    const prior = priorAnswer(0, key, h);
    if (prior) return prior;
    const user = accountByName(username);
    if (!user || user.kind !== "user") throw new ApiError(404, "user_not_found");
    const ext = systemAccount("external");
    const id = crypto.randomUUID();
    const when = at ?? new Date().toISOString();
    insertTransfer({ id, from_id: ext.id, to_id: user.id, amount, currency, created_at: when, kind: "deposit", reverses: null, quote_id: null, rate: null, to_amount: null, to_currency: null });
    const r = leg(id, ext, asAcct(user), amount, currency, when);
    const resp = { transfer: formatTransfer(transferRow(id)!), balance: r.toBalance };
    remember(0, key, h, 201, resp);
    return { status: 201, body: resp };
  });
}

export function transfer(sender: { id: number; username: string }, b: Record<string, unknown>): Stored {
  const to = b.to;
  if (typeof to !== "string" || !to) throw new ApiError(400, "invalid_to", { message: "to must be a username" });
  const { amount, currency, key } = validateMoney(b);
  if (b.quoteId !== undefined && b.quoteId !== null) return exchange(sender, to, amount, currency, key, b.quoteId);
  if (to === sender.username) throw new ApiError(400, "self_transfer", { message: "you cannot send money to yourself" });
  const h = sha256(JSON.stringify(["transfer", to, amount, currency]));
  return tx(() => {
    const prior = priorAnswer(sender.id, key, h);
    if (prior) return prior;
    const recv = accountByName(to);
    if (!recv || recv.kind !== "user") throw new ApiError(404, "user_not_found", { message: `no user named ${to}` });
    const id = crypto.randomUUID();
    const now = new Date().toISOString();
    insertTransfer({ id, from_id: sender.id, to_id: recv.id, amount, currency, created_at: now, kind: "transfer", reverses: null, quote_id: null, rate: null, to_amount: null, to_currency: null });
    const r = leg(id, { id: sender.id, username: sender.username, system: false }, asAcct(recv), amount, currency, now);
    const resp = { transfer: formatTransfer(transferRow(id)!), balance: r.fromBalance };
    remember(sender.id, key, h, 201, resp);
    return { status: 201, body: resp };
  });
}

// ---------- exchange ----------

const RATE_SCALE = 100_000_000n; // rates carry up to 8 decimals
const RATE_RE = /^(\d{1,12})(?:\.(\d{1,8}))?$/;

/** "151.5" -> 15150000000n (rate times 10^8), or null when not a valid rate greater than zero */
function parseRate(v: unknown): bigint | null {
  if (typeof v !== "string") return null;
  const m = RATE_RE.exec(v);
  if (!m) return null;
  const n = BigInt(m[1]) * RATE_SCALE + BigInt((m[2] || "").padEnd(8, "0") || "0");
  return n > 0n ? n : null;
}

/** amount (minor units of `from`) times rate, in minor units of `to`, rounded down, in exact integer arithmetic */
export function convert(amount: number, rate: string, from: string, to: string): bigint {
  const r = parseRate(rate);
  if (r === null) throw new Error("bad stored rate");
  const num = BigInt(amount) * r * 10n ** BigInt(DECIMALS[to]);
  const den = RATE_SCALE * 10n ** BigInt(DECIMALS[from]);
  return num / den; // BigInt division truncates; both are positive, so this rounds down
}

function allRates(): Record<string, string> {
  const out: Record<string, string> = {};
  for (const r of db().prepare(`SELECT pair, rate FROM rates ORDER BY pair`).all() as { pair: string; rate: string }[]) out[r.pair] = r.rate;
  return out;
}

export function setRates(b: Record<string, unknown>) {
  const rates = b.rates;
  if (!rates || typeof rates !== "object" || Array.isArray(rates)) throw new ApiError(400, "invalid_rates", { message: "rates must be an object like {\"USD/EUR\": \"0.9214\"}" });
  const items: [string, string][] = [];
  for (const [pair, rate] of Object.entries(rates as Record<string, unknown>)) {
    const m = /^([A-Z]{3})\/([A-Z]{3})$/.exec(pair);
    if (!m || !isCurrency(m[1]) || !isCurrency(m[2]) || m[1] === m[2]) throw new ApiError(400, "invalid_pair", { message: `unknown currency pair ${pair}` });
    if (parseRate(rate) === null) throw new ApiError(400, "invalid_rate", { message: `rate for ${pair} must be a decimal string greater than 0 with up to 8 decimals` });
    items.push([pair, rate as string]);
  }
  return tx((d) => {
    const st = d.prepare(`INSERT INTO rates (pair, rate, updated_at) VALUES (?, ?, ?) ON CONFLICT(pair) DO UPDATE SET rate = excluded.rate, updated_at = excluded.updated_at`);
    const now = new Date().toISOString();
    for (const [pair, rate] of items) st.run(pair, rate, now);
    return { rates: allRates() };
  });
}

export function getRates() { return { rates: allRates() }; }

const QUOTE_TTL_MS = 10_000;

function formatQuote(q: any) {
  return { id: q.id, from: q.from_currency, to: q.to_currency, amount: q.amount, rate: q.rate, receive: q.receive, expiresAt: new Date(q.expires_at).toISOString() };
}

export function createQuote(user: { id: number }, b: Record<string, unknown>) {
  const from = validCurrency(b.from, "from");
  const to = validCurrency(b.to, "to");
  if (from === to) throw new ApiError(400, "same_currency", { message: "from and to must differ" });
  const amount = validAmount(b.amount);
  const row = db().prepare(`SELECT rate FROM rates WHERE pair = ?`).get(`${from}/${to}`) as { rate: string } | undefined;
  if (!row) throw new ApiError(404, "rate_not_found", { message: `no rate for ${from}/${to}` });
  const receive = convert(amount, row.rate, from, to);
  if (receive < 1n) throw new ApiError(400, "amount_too_small", { message: "the converted amount is less than one minor unit" });
  if (receive > BigInt(MAX_AMOUNT)) throw new ApiError(400, "amount_too_large", { message: `the converted amount is more than ${MAX_AMOUNT}` });
  const now = Date.now();
  const q = { id: crypto.randomUUID(), owner_id: user.id, from_currency: from, to_currency: to, amount, rate: row.rate, receive: Number(receive), created_at: new Date(now).toISOString(), expires_at: now + QUOTE_TTL_MS };
  tx((d) => {
    d.prepare(`INSERT INTO quotes (id, owner_id, from_currency, to_currency, amount, rate, receive, created_at, expires_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)`)
      .run(q.id, q.owner_id, q.from_currency, q.to_currency, q.amount, q.rate, q.receive, q.created_at, q.expires_at);
    // quotes are only useful for 10 seconds; drop old unused ones now and then
    if (Math.random() < 0.01) d.prepare(`DELETE FROM quotes WHERE used_by IS NULL AND expires_at < ?`).run(now - 86_400_000);
  });
  return formatQuote(q);
}

function exchange(sender: { id: number; username: string }, to: string, amount: number, currency: string, key: string, quoteId: unknown): Stored {
  if (typeof quoteId !== "string" || !quoteId || quoteId.length > 100) throw new ApiError(400, "invalid_quote_id");
  const h = sha256(JSON.stringify(["exchange", to, amount, currency, quoteId]));
  return tx((d) => {
    const prior = priorAnswer(sender.id, key, h);
    if (prior) return prior;
    const q = d.prepare(`SELECT * FROM quotes WHERE id = ?`).get(quoteId) as any;
    if (!q || q.owner_id !== sender.id) throw new ApiError(404, "quote_not_found", { message: "no such quote" });
    if (q.amount !== amount || q.from_currency !== currency) throw new ApiError(400, "quote_mismatch", { message: "amount and currency must match the quote" });
    if (q.used_by) throw new ApiError(409, "quote_used", { message: "this quote was already used" });
    if (Date.now() > q.expires_at) throw new ApiError(410, "quote_expired", { message: "this quote has expired; ask for a new one" });
    const recv = accountByName(to);
    if (!recv || recv.kind !== "user") throw new ApiError(404, "user_not_found", { message: `no user named ${to}` });
    const id = crypto.randomUUID();
    const now = new Date().toISOString();
    const fx = systemAccount("fx");
    const me: Acct = { id: sender.id, username: sender.username, system: false };
    insertTransfer({ id, from_id: sender.id, to_id: recv.id, amount, currency, created_at: now, kind: "exchange", reverses: null, quote_id: quoteId, rate: q.rate, to_amount: q.receive, to_currency: q.to_currency });
    const r = leg(id, me, fx, amount, currency, now);
    leg(id, fx, asAcct(recv), q.receive, q.to_currency, now);
    d.prepare(`UPDATE quotes SET used_by = ? WHERE id = ?`).run(id, quoteId);
    const resp = { transfer: formatTransfer(transferRow(id)!), balance: r.fromBalance };
    remember(sender.id, key, h, 201, resp);
    return { status: 201, body: resp };
  });
}

// ---------- reversals ----------

export function reverse(id: string, b: Record<string, unknown>): Stored {
  const key = validKey(b.key);
  const h = sha256(JSON.stringify(["reverse", id]));
  return tx((d) => {
    const prior = priorAnswer(0, key, h);
    if (prior) return prior;
    const orig = transferRow(id);
    if (!orig) throw new ApiError(404, "transfer_not_found");
    if (orig.kind === "reversal" || orig.reverses) throw new ApiError(400, "cannot_reverse_reversal", { message: "a reversal cannot be reversed" });
    if (orig.reversed_by || orig.status === "reversed") throw new ApiError(409, "already_reversed", { message: "this transfer was already reversed" });
    const sender = accountById(orig.from_id), recv = accountById(orig.to_id);
    const rid = crypto.randomUUID();
    const now = new Date().toISOString();
    if (orig.to_currency && orig.to_amount) {
      // an exchange: undo both legs at their original amounts
      const fx = systemAccount("fx");
      insertTransfer({ id: rid, from_id: recv.id, to_id: sender.id, amount: orig.to_amount, currency: orig.to_currency, created_at: now, kind: "reversal", reverses: id, quote_id: null, rate: null, to_amount: orig.amount, to_currency: orig.currency });
      leg(rid, recv, fx, orig.to_amount, orig.to_currency, now);
      leg(rid, fx, sender, orig.amount, orig.currency, now);
    } else {
      insertTransfer({ id: rid, from_id: recv.id, to_id: sender.id, amount: orig.amount, currency: orig.currency, created_at: now, kind: "reversal", reverses: id, quote_id: null, rate: null, to_amount: null, to_currency: null });
      leg(rid, recv, sender, orig.amount, orig.currency, now);
    }
    d.prepare(`UPDATE transfers SET status = 'reversed', reversed_by = ? WHERE id = ?`).run(rid, id);
    const resp = { transfer: formatTransfer(transferRow(id)!), reversal: formatTransfer(transferRow(rid)!) };
    remember(0, key, h, 201, resp);
    return { status: 201, body: resp };
  });
}

export function getTransfer(id: string, viewer: { kind: "admin" } | { kind: "user"; id: number }) {
  const row = transferRow(id);
  if (!row || (viewer.kind === "user" && row.from_id !== viewer.id && row.to_id !== viewer.id)) throw new ApiError(404, "transfer_not_found");
  return formatTransfer(row);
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

// ---------- statements ----------

export function statement(userId: number, month: string, currencyParam: string | null) {
  const m = /^(\d{4})-(\d{2})$/.exec(month);
  if (!m) throw new ApiError(400, "invalid_month", { message: "month must be yyyy-mm" });
  const y = parseInt(m[1], 10), mo = parseInt(m[2], 10);
  if (mo < 1 || mo > 12 || y < 1970) throw new ApiError(400, "invalid_month", { message: "month must be yyyy-mm" });
  const currency = currencyParam === null || currencyParam === "" ? "USD" : validCurrency(currencyParam);
  const start = Date.UTC(y, mo - 1, 1), end = Date.UTC(y, mo, 1);
  if (start > Date.now()) throw new ApiError(404, "month_in_future", { message: "that month has not started yet" });
  const s = new Date(start).toISOString(), e = new Date(end).toISOString();
  const d = db();
  // one read snapshot: node:sqlite is synchronous, so nothing writes between these statements
  const opening = Number((d.prepare(`SELECT COALESCE(SUM(amount), 0) AS v FROM entries WHERE account_id = ? AND currency = ? AND at < ?`).get(userId, currency, s) as any).v);
  const rows = d.prepare(`${ENTRY_SQL} WHERE e.account_id = ? AND e.currency = ? AND e.at >= ? AND e.at < ? ORDER BY e.at ASC, e.id ASC`).all(userId, currency, s, e) as any[];
  let credits = 0, debits = 0;
  const entries = rows.map((r) => { if (r.amount > 0) credits += r.amount; else debits += r.amount; return { ...r, id: String(r.id) }; });
  return { month, currency, opening, closing: opening + credits + debits, credits, debits, entries };
}

// ---------- reconciliation ----------

export type Reconciliation = {
  at: string; accounts: number; transfers: number; entries: number; drift: Record<string, number>;
  problems: Record<string, unknown>[];
};

/** Checks the books: balances against entries, each transfer's entries against each other, and all balances against zero. */
export function reconcile(): Reconciliation {
  const d = db();
  const at = new Date().toISOString();
  const problems: Record<string, unknown>[] = [];
  d.exec("BEGIN");
  try {
    const accounts = Number((d.prepare(`SELECT COUNT(*) AS n FROM accounts`).get() as any).n);
    const transfers = Number((d.prepare(`SELECT COUNT(*) AS n FROM transfers`).get() as any).n);
    const entries = Number((d.prepare(`SELECT COUNT(*) AS n FROM entries`).get() as any).n);
    const sums = `SELECT account_id, currency, SUM(amount) AS total FROM entries GROUP BY account_id, currency`;
    const badAccounts = d.prepare(`
      SELECT a.username AS account, b.currency, b.amount AS balance, COALESCE(s.total, 0) AS entries
        FROM balances b JOIN accounts a ON a.id = b.account_id
        LEFT JOIN (${sums}) s ON s.account_id = b.account_id AND s.currency = b.currency
       WHERE b.amount <> COALESCE(s.total, 0)
      UNION ALL
      SELECT a.username, s.currency, 0, s.total
        FROM (${sums}) s JOIN accounts a ON a.id = s.account_id
        LEFT JOIN balances b ON b.account_id = s.account_id AND b.currency = s.currency
       WHERE b.account_id IS NULL AND s.total <> 0`).all() as any[];
    for (const r of badAccounts) problems.push({ type: "account", account: r.account, currency: r.currency, balance: Number(r.balance), entries: Number(r.entries), difference: Number(r.balance) - Number(r.entries) });
    const badTransfers = d.prepare(`SELECT transfer_id, currency, SUM(amount) AS total, COUNT(*) AS n FROM entries GROUP BY transfer_id, currency HAVING SUM(amount) <> 0`).all() as any[];
    for (const r of badTransfers) problems.push({ type: "transfer", transferId: r.transfer_id, currency: r.currency, sum: Number(r.total), entries: Number(r.n) });
    const missing = d.prepare(`SELECT t.id FROM transfers t WHERE NOT EXISTS (SELECT 1 FROM entries e WHERE e.transfer_id = t.id)`).all() as any[];
    for (const r of missing) problems.push({ type: "transfer", transferId: r.id, sum: 0, entries: 0, message: "transfer has no entries" });
    const drift: Record<string, number> = {};
    for (const c of CURRENCIES) drift[c] = 0;
    for (const r of d.prepare(`SELECT currency, SUM(amount) AS total FROM balances GROUP BY currency`).all() as any[]) drift[r.currency] = Number(r.total);
    d.exec("COMMIT");
    const result: Reconciliation = { at, accounts, transfers, entries, drift, problems };
    try {
      tx((w) => {
        w.prepare(`INSERT INTO reconciliations (at, result) VALUES (?, ?)`).run(at, JSON.stringify(result));
        w.prepare(`DELETE FROM reconciliations WHERE id <= (SELECT MAX(id) FROM reconciliations) - 1000`).run();
      });
    } catch (e) { console.error("could not store reconciliation", e); }
    lastRecon.value = result;
    if (problems.length || Object.values(drift).some((v) => v !== 0)) console.error("reconciliation found problems", JSON.stringify({ drift, problems: problems.slice(0, 20) }));
    return result;
  } catch (e) {
    try { d.exec("ROLLBACK"); } catch {}
    throw e;
  }
}

const lastRecon = (globalThis as any).__ledgerLastRecon ?? ((globalThis as any).__ledgerLastRecon = { value: null as Reconciliation | null });

export function lastReconciliation(): Reconciliation {
  let r: Reconciliation | null = lastRecon.value;
  if (!r) {
    const row = db().prepare(`SELECT result FROM reconciliations ORDER BY id DESC LIMIT 1`).get() as { result: string } | undefined;
    if (row) r = JSON.parse(row.result);
  }
  // the scheduler runs every 30 s; if it has not (for example right after a restart), check now
  if (!r || Date.now() - Date.parse(r.at) > 60_000) r = reconcile();
  return r;
}

/** Starts the scheduled check (every 30 seconds) once per process. */
export function startReconciler() {
  const g = globalThis as any;
  if (g.__ledgerReconTimer) return;
  const run = () => { try { reconcile(); } catch (e) { console.error("scheduled reconciliation failed", e); } };
  g.__ledgerReconTimer = setInterval(run, 30_000);
  setTimeout(run, 1000);
}
