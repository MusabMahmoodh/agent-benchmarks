import crypto from "node:crypto";
import { promisify } from "node:util";
import { Worker } from "node:worker_threads";
import { db, txAsync, onCommitFailure, DATA_FILE } from "./db";
import { checkBooks, type Reconciliation } from "./recon";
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

// accounts whose balance rows are known to exist (dropped if a batch fails to commit)
const ensured = new Set<number>();
onCommitFailure(() => ensured.clear());
function ensureBalances(accountId: number, system?: boolean) {
  if (ensured.has(accountId)) return;
  if (system === undefined) system = (db().prepare(`SELECT kind FROM accounts WHERE id = ?`).get(accountId) as any)?.kind === "system";
  const st = db().prepare(`INSERT OR IGNORE INTO balances (account_id, currency, amount, is_system) VALUES (?, ?, 0, ?)`);
  for (const c of CURRENCIES) st.run(accountId, c, system ? 1 : 0);
  if (ensured.size > 1_000_000) ensured.clear();
  ensured.add(accountId);
}

/** A UUID (version 7 layout): time-ordered, so new transfers append to the end of their indexes instead of
 * landing on random pages (far fewer pages to write per commit and per checkpoint). */
let lastMs = 0, seqN = 0;
function newId(): string {
  let ms = Date.now();
  if (ms <= lastMs) { ms = lastMs; seqN++; if (seqN > 0xfff) { ms = ++lastMs; seqN = 0; } } else { lastMs = ms; seqN = 0; }
  const b = crypto.randomBytes(16);
  b.writeUIntBE(ms, 0, 6);
  b[6] = 0x70 | (seqN >> 8); b[7] = seqN & 0xff;
  b[8] = 0x80 | (b[8] & 0x3f);
  const h = b.toString("hex");
  return `${h.slice(0, 8)}-${h.slice(8, 12)}-${h.slice(12, 16)}-${h.slice(16, 20)}-${h.slice(20)}`;
}

export async function signup(username: unknown, password: unknown) {
  if (!validUsername(username)) throw new ApiError(400, "invalid_username", { message: "username must be 3 to 32 of a-z, 0-9, _" });
  if (typeof password !== "string" || password.length < 8) throw new ApiError(400, "invalid_password", { message: "password must be at least 8 characters" });
  const hash = await hashPassword(password);
  return txAsync((d) => {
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
  const token = await txAsync(() => newToken(row.id));
  return { token, user: { id: row.id, username: row.username } };
}

export function adminCreateUsers(users: unknown) {
  if (!Array.isArray(users) || users.length > 1000) throw new ApiError(400, "invalid_users", { message: "users must be an array of at most 1000" });
  for (const u of users) {
    if (!u || typeof u !== "object" || !validUsername((u as any).username) || typeof (u as any).token !== "string" || (u as any).token.length < 8)
      throw new ApiError(400, "invalid_users", { message: "each user needs a valid username and a token of at least 8 characters" });
  }
  return txAsync((d) => {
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
  const row = db().prepare(`SELECT request_hash, status, response FROM idempotency WHERE owner_id = ? AND key = ?`).get(ownerId, key) as { request_hash: string; status: number; response: string } | undefined;
  if (!row) return null;
  if (row.request_hash !== requestHash) throw new ApiError(409, "key_reused", { message: "this key was already used for a different request" });
  // the same answer as the first time: 200, except a held transfer, which answers 202 again
  return { status: row.status === 202 ? 202 : 200, body: JSON.parse(row.response) };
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
  to_amount: number | null; to_currency: string | null; device_id: string | null;
};

function insertTransfer(t: Omit<TransferRow, "status" | "reversed_by" | "device_id">, status = "done", deviceId: string | null = null) {
  db().prepare(`INSERT INTO transfers (id, from_id, to_id, amount, currency, status, created_at, kind, reverses, quote_id, rate, to_amount, to_currency, device_id)
    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`)
    .run(t.id, t.from_id, t.to_id, t.amount, t.currency, status, t.created_at, t.kind, t.reverses, t.quote_id, t.rate, t.to_amount, t.to_currency, deviceId);
}

function transferRow(id: string): TransferRow | undefined {
  return db().prepare(`SELECT * FROM transfers WHERE id = ?`).get(id) as TransferRow | undefined;
}

// usernames never change: cache id -> username (dropped if a batch that may have created accounts fails to commit)
const names = new Map<number, string>();
onCommitFailure(() => names.clear());
function name(id: number): string {
  let n = names.get(id);
  if (n === undefined) {
    n = (db().prepare(`SELECT username FROM accounts WHERE id = ?`).get(id) as { username: string }).username;
    if (names.size > 500_000) names.clear();
    names.set(id, n);
  }
  return n;
}

function formatTransfer(r: TransferRow) {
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

export function deposit(b: Record<string, unknown>): Promise<Stored> {
  const { amount, currency, key } = validateMoney(b);
  const username = b.username;
  if (typeof username !== "string" || !username) throw new ApiError(400, "invalid_username");
  const at = parseAt(b.at);
  const h = sha256(JSON.stringify(at === null ? ["deposit", username, amount, currency] : ["deposit", username, amount, currency, at]));
  return txAsync(() => {
    const prior = priorAnswer(0, key, h);
    if (prior) return prior;
    const user = accountByName(username);
    if (!user || user.kind !== "user") throw new ApiError(404, "user_not_found");
    const ext = systemAccount("external");
    const id = newId();
    const when = at ?? new Date().toISOString();
    insertTransfer({ id, from_id: ext.id, to_id: user.id, amount, currency, created_at: when, kind: "deposit", reverses: null, quote_id: null, rate: null, to_amount: null, to_currency: null });
    const r = leg(id, ext, asAcct(user), amount, currency, when);
    const resp = { transfer: formatTransfer(transferRow(id)!), balance: r.toBalance };
    remember(0, key, h, 201, resp);
    return { status: 201, body: resp };
  });
}

// ---------- fraud rules ----------

export type FraudRules = { velocityPerMinute: number | null; newDeviceLimit: number | null };
const fraudState = globalThis as unknown as { __ledgerFraud?: FraudRules };
function fraudRules(): FraudRules {
  if (!fraudState.__ledgerFraud) {
    const row = db().prepare(`SELECT value FROM settings WHERE name = 'fraud'`).get() as { value: string } | undefined;
    fraudState.__ledgerFraud = row ? JSON.parse(row.value) : { velocityPerMinute: null, newDeviceLimit: null };
  }
  return fraudState.__ledgerFraud!;
}
export function getFraud(): FraudRules { return { ...fraudRules() }; }
export async function setFraud(b: Record<string, unknown>): Promise<FraudRules> {
  const next = { ...fraudRules() };
  for (const k of ["velocityPerMinute", "newDeviceLimit"] as const) {
    if (!(k in b)) continue;
    const v = b[k];
    if (v !== null && (typeof v !== "number" || !Number.isSafeInteger(v) || v < 0))
      throw new ApiError(400, "invalid_" + k, { message: `${k} must be a whole number (0 or more) or null` });
    next[k] = v as number | null;
  }
  await txAsync((d) => {
    d.prepare(`INSERT INTO settings (name, value) VALUES ('fraud', ?) ON CONFLICT(name) DO UPDATE SET value = excluded.value`).run(JSON.stringify(next));
  });
  fraudState.__ledgerFraud = next;
  return { ...next };
}

/** X-Device-Id: absent (null), or 1 to 64 characters */
export function deviceIdOf(v: string | undefined): string | null {
  if (v === undefined) return null;
  if (v.length < 1 || v.length > 64) throw new ApiError(400, "invalid_device_id", { message: "X-Device-Id must be 1 to 64 characters" });
  return v;
}

/** Inside a transaction: 429 if the sender already had velocityPerMinute transfers accepted in the last 60 seconds. */
function checkVelocity(senderId: number) {
  const v = fraudRules().velocityPerMinute;
  if (v === null) return;
  const since = new Date(Date.now() - 60_000).toISOString();
  const n = Number((db().prepare(`SELECT COUNT(*) AS n FROM transfers WHERE from_id = ? AND created_at > ? AND kind IN ('transfer', 'exchange')`).get(senderId, since) as { n: number }).n);
  if (n >= v) throw new ApiError(429, "fraud", { rule: "velocity", message: "too many transfers in the last minute; try again later" });
}

const knowDevice = (accountId: number, deviceId: string | null) => {
  if (deviceId !== null) db().prepare(`INSERT OR IGNORE INTO known_devices (account_id, device_id, created_at) VALUES (?, ?, ?)`).run(accountId, deviceId, new Date().toISOString());
};
const deviceKnown = (accountId: number, deviceId: string) => !!db().prepare(`SELECT 1 FROM known_devices WHERE account_id = ? AND device_id = ?`).get(accountId, deviceId);

function balanceIn(accountId: number, currency: string): number {
  const r = db().prepare(`SELECT amount FROM balances WHERE account_id = ? AND currency = ?`).get(accountId, currency) as { amount: number } | undefined;
  return r ? r.amount : 0;
}

export function transfer(sender: { id: number; username: string }, b: Record<string, unknown>, deviceHeader?: string): Promise<Stored> {
  const to = b.to;
  if (typeof to !== "string" || !to) throw new ApiError(400, "invalid_to", { message: "to must be a username" });
  const { amount, currency, key } = validateMoney(b);
  const deviceId = deviceIdOf(deviceHeader);
  if (b.quoteId !== undefined && b.quoteId !== null) return exchange(sender, to, amount, currency, key, b.quoteId, deviceId);
  if (to === sender.username) throw new ApiError(400, "self_transfer", { message: "you cannot send money to yourself" });
  const h = sha256(JSON.stringify(["transfer", to, amount, currency]));
  return txAsync(() => {
    const prior = priorAnswer(sender.id, key, h);
    if (prior) return prior;
    const recv = accountByName(to);
    if (!recv || recv.kind !== "user") throw new ApiError(404, "user_not_found", { message: `no user named ${to}` });
    checkVelocity(sender.id);
    const id = newId();
    const now = new Date().toISOString();
    const base = { id, from_id: sender.id, to_id: recv.id, amount, currency, created_at: now, kind: "transfer", reverses: null, quote_id: null, rate: null, to_amount: null, to_currency: null };
    const limit = fraudRules().newDeviceLimit;
    if (limit !== null && deviceId !== null && amount > limit && !deviceKnown(sender.id, deviceId)) {
      const bal = balanceIn(sender.id, currency);
      if (bal < amount) throw new ApiError(422, "insufficient_funds", { message: "not enough money" });
      // held: no money moves and no entries are written until the admin approves it
      insertTransfer(base, "held", deviceId);
      const resp = { transfer: formatTransfer(transferRow(id)!), balance: bal };
      remember(sender.id, key, h, 202, resp);
      return { status: 202, body: resp };
    }
    insertTransfer(base, "done", deviceId);
    const r = leg(id, { id: sender.id, username: sender.username, system: false }, asAcct(recv), amount, currency, now);
    knowDevice(sender.id, deviceId);
    const resp = { transfer: formatTransfer(transferRow(id)!), balance: r.fromBalance };
    remember(sender.id, key, h, 201, resp);
    return { status: 201, body: resp };
  });
}

/** Held transfers, oldest first: all of them (admin), or one sender's. */
export function heldTransfers(senderId?: number) {
  const rows = (senderId === undefined
    ? db().prepare(`SELECT * FROM transfers WHERE status = 'held' ORDER BY created_at, rowid`).all()
    : db().prepare(`SELECT * FROM transfers WHERE status = 'held' AND from_id = ? ORDER BY created_at, rowid`).all(senderId)) as TransferRow[];
  return { transfers: rows.map(formatTransfer) };
}

/** Applies a held transfer now, as if just sent; if the sender's balance is too low it fails and nothing moves. */
export function approve(id: string) {
  return txAsync(() => {
    const t = transferRow(id);
    if (!t) throw new ApiError(404, "transfer_not_found");
    if (t.status !== "held") throw new ApiError(409, "not_held", { message: "this transfer is not held" });
    const now = new Date().toISOString();
    try {
      leg(id, accountById(t.from_id), accountById(t.to_id), t.amount, t.currency, now);
    } catch (e) {
      if (!(e instanceof ApiError) || e.code !== "insufficient_funds") throw e;
      db().prepare(`UPDATE transfers SET status = 'failed' WHERE id = ?`).run(id);
      return formatTransfer(transferRow(id)!);
    }
    db().prepare(`UPDATE transfers SET status = 'done' WHERE id = ?`).run(id);
    knowDevice(t.from_id, t.device_id);
    return formatTransfer(transferRow(id)!);
  });
}

export function reject(id: string) {
  return txAsync(() => {
    const t = transferRow(id);
    if (!t) throw new ApiError(404, "transfer_not_found");
    if (t.status !== "held") throw new ApiError(409, "not_held", { message: "this transfer is not held" });
    db().prepare(`UPDATE transfers SET status = 'rejected' WHERE id = ?`).run(id);
    return formatTransfer(transferRow(id)!);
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

export function setRates(b: Record<string, unknown>): Promise<{ rates: Record<string, string> }> {
  const rates = b.rates;
  if (!rates || typeof rates !== "object" || Array.isArray(rates)) throw new ApiError(400, "invalid_rates", { message: "rates must be an object like {\"USD/EUR\": \"0.9214\"}" });
  const items: [string, string][] = [];
  for (const [pair, rate] of Object.entries(rates as Record<string, unknown>)) {
    const m = /^([A-Z]{3})\/([A-Z]{3})$/.exec(pair);
    if (!m || !isCurrency(m[1]) || !isCurrency(m[2]) || m[1] === m[2]) throw new ApiError(400, "invalid_pair", { message: `unknown currency pair ${pair}` });
    if (parseRate(rate) === null) throw new ApiError(400, "invalid_rate", { message: `rate for ${pair} must be a decimal string greater than 0 with up to 8 decimals` });
    items.push([pair, rate as string]);
  }
  return txAsync((d) => {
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

export async function createQuote(user: { id: number }, b: Record<string, unknown>) {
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
  const q = { id: newId(), owner_id: user.id, from_currency: from, to_currency: to, amount, rate: row.rate, receive: Number(receive), created_at: new Date(now).toISOString(), expires_at: now + QUOTE_TTL_MS };
  await txAsync((d) => {
    d.prepare(`INSERT INTO quotes (id, owner_id, from_currency, to_currency, amount, rate, receive, created_at, expires_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)`)
      .run(q.id, q.owner_id, q.from_currency, q.to_currency, q.amount, q.rate, q.receive, q.created_at, q.expires_at);
    // quotes are only useful for 10 seconds; drop old unused ones now and then
    if (Math.random() < 0.01) d.prepare(`DELETE FROM quotes WHERE used_by IS NULL AND expires_at < ?`).run(now - 86_400_000);
  });
  return formatQuote(q);
}

function exchange(sender: { id: number; username: string }, to: string, amount: number, currency: string, key: string, quoteId: unknown, deviceId: string | null): Promise<Stored> {
  if (typeof quoteId !== "string" || !quoteId || quoteId.length > 100) throw new ApiError(400, "invalid_quote_id");
  const h = sha256(JSON.stringify(["exchange", to, amount, currency, quoteId]));
  return txAsync((d) => {
    const prior = priorAnswer(sender.id, key, h);
    if (prior) return prior;
    const q = d.prepare(`SELECT * FROM quotes WHERE id = ?`).get(quoteId) as any;
    if (!q || q.owner_id !== sender.id) throw new ApiError(404, "quote_not_found", { message: "no such quote" });
    if (q.amount !== amount || q.from_currency !== currency) throw new ApiError(400, "quote_mismatch", { message: "amount and currency must match the quote" });
    if (q.used_by) throw new ApiError(409, "quote_used", { message: "this quote was already used" });
    if (Date.now() > q.expires_at) throw new ApiError(410, "quote_expired", { message: "this quote has expired; ask for a new one" });
    const recv = accountByName(to);
    if (!recv || recv.kind !== "user") throw new ApiError(404, "user_not_found", { message: `no user named ${to}` });
    checkVelocity(sender.id);
    const id = newId();
    const now = new Date().toISOString();
    const fx = systemAccount("fx");
    const me: Acct = { id: sender.id, username: sender.username, system: false };
    insertTransfer({ id, from_id: sender.id, to_id: recv.id, amount, currency, created_at: now, kind: "exchange", reverses: null, quote_id: quoteId, rate: q.rate, to_amount: q.receive, to_currency: q.to_currency }, "done", deviceId);
    const r = leg(id, me, fx, amount, currency, now);
    leg(id, fx, asAcct(recv), q.receive, q.to_currency, now);
    d.prepare(`UPDATE quotes SET used_by = ? WHERE id = ?`).run(id, quoteId);
    knowDevice(sender.id, deviceId);
    const resp = { transfer: formatTransfer(transferRow(id)!), balance: r.fromBalance };
    remember(sender.id, key, h, 201, resp);
    return { status: 201, body: resp };
  });
}

// ---------- reversals ----------

export function reverse(id: string, b: Record<string, unknown>): Promise<Stored> {
  const key = validKey(b.key);
  const h = sha256(JSON.stringify(["reverse", id]));
  return txAsync((d) => {
    const prior = priorAnswer(0, key, h);
    if (prior) return prior;
    const orig = transferRow(id);
    if (!orig) throw new ApiError(404, "transfer_not_found");
    if (orig.kind === "reversal" || orig.reverses) throw new ApiError(400, "cannot_reverse_reversal", { message: "a reversal cannot be reversed" });
    if (orig.reversed_by || orig.status === "reversed") throw new ApiError(409, "already_reversed", { message: "this transfer was already reversed" });
    if (orig.status !== "done") throw new ApiError(409, "not_done", { message: `only a done transfer can be reversed; this one is ${orig.status}` });
    const sender = accountById(orig.from_id), recv = accountById(orig.to_id);
    const rid = newId();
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
  const byId = new Map<number, Record<string, number>>();
  for (const r of page) { const b: Record<string, number> = {}; for (const c of CURRENCIES) b[c] = 0; byId.set(r.id, b); }
  if (page.length) {
    const bals = db().prepare(`SELECT account_id, currency, amount FROM balances WHERE account_id >= ? AND account_id <= ?`).all(page[0].id, page[page.length - 1].id) as { account_id: number; currency: string; amount: number }[];
    for (const b of bals) { const m = byId.get(b.account_id); if (m) m[b.currency] = b.amount; }
  }
  const accounts = page.map((r) => ({ account: r.username, balances: byId.get(r.id)! }));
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

export type { Reconciliation };

// Checks run in a worker thread (server/recon-worker.ts) on a second connection, so a check over millions of
// entries never stalls requests. Without the worker (if it cannot start) they run here.
type Pending = { resolve: (r: Reconciliation) => void; reject: (e: unknown) => void };
const rs = globalThis as unknown as { __ledgerRecon?: { worker: Worker | null; file: string | null; seq: number; pending: Map<number, Pending>; last: Reconciliation | null } };
const R = (rs.__ledgerRecon ??= { worker: null, file: null, seq: 0, pending: new Map(), last: null });

export function setReconWorkerFile(file: string) { R.file = file; }

function worker(): Worker | null {
  if (R.worker || !R.file) return R.worker;
  try {
    const w = new Worker(R.file, { workerData: { file: DATA_FILE(), role: "recon" } });
    w.unref();
    w.on("message", (m: { id: number; result?: Reconciliation; error?: string }) => {
      const p = R.pending.get(m.id); if (!p) return; R.pending.delete(m.id);
      if (m.result) p.resolve(m.result); else p.reject(new Error(m.error || "reconciliation failed"));
    });
    const fail = (e: unknown) => { R.worker = null; for (const p of R.pending.values()) p.reject(e); R.pending.clear(); };
    w.on("error", fail);
    w.on("exit", (code) => fail(new Error("reconciliation worker exited " + code)));
    R.worker = w;
  } catch (e) { console.error("could not start the reconciliation worker", e); R.file = null; }
  return R.worker;
}

function runCheck(): Promise<Reconciliation> {
  const w = worker();
  if (!w) return Promise.resolve(checkBooks(db()));
  const id = ++R.seq;
  return new Promise((resolve, reject) => { R.pending.set(id, { resolve, reject }); w.postMessage({ id }); });
}

/** Runs a check now, stores and returns its result. */
export async function reconcile(): Promise<Reconciliation> {
  const result = await runCheck();
  try {
    await txAsync((w) => {
      w.prepare(`INSERT INTO reconciliations (at, result) VALUES (?, ?)`).run(result.at, JSON.stringify(result));
      w.prepare(`DELETE FROM reconciliations WHERE id <= (SELECT MAX(id) FROM reconciliations) - 1000`).run();
    });
  } catch (e) { console.error("could not store reconciliation", e); }
  if (!R.last || R.last.at <= result.at) R.last = result;
  if (result.problems.length || Object.values(result.drift).some((v) => v !== 0)) console.error("reconciliation found problems", JSON.stringify({ drift: result.drift, problems: result.problems.slice(0, 20) }));
  return result;
}

export async function lastReconciliation(): Promise<Reconciliation> {
  let r: Reconciliation | null = R.last;
  if (!r) {
    const row = db().prepare(`SELECT result FROM reconciliations ORDER BY id DESC LIMIT 1`).get() as { result: string } | undefined;
    if (row) r = JSON.parse(row.result);
  }
  // the scheduler runs every 30 s; if it has not (for example right after a restart), check now
  if (!r || Date.now() - Date.parse(r.at) > 60_000) r = await reconcile();
  return r;
}

/** Starts the scheduled check (every 30 seconds) once per process. */
export function startReconciler() {
  const g = globalThis as any;
  if (g.__ledgerReconTimer) return;
  const run = () => { reconcile().catch((e) => console.error("scheduled reconciliation failed", e)); };
  g.__ledgerReconTimer = setInterval(run, 30_000);
  g.__ledgerReconTimer.unref?.();
  setTimeout(run, 2000).unref?.();
}
