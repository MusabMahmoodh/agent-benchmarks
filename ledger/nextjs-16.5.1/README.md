# Ledger

A wallet app: users sign up, the admin deposits money, users send money to each other by username, and every
movement is written as double-entry bookkeeping. One Node.js process (`server/server.ts`, TypeScript, bundled with
esbuild to `dist/server.js`) answers the JSON API (`/api/*`) and `/healthz` itself and hands every other request
(the browser UI: `app/page.tsx`, `app/admin/page.tsx`) to Next.js (App Router) in the same process. Data lives in
SQLite (Node's built-in `node:sqlite`) at `data/ledger.db`.

## Build and run

Requirements: Node.js 22.13 or newer (for `node:sqlite`).

```sh
cd /work/app
npm install
npm run build          # next build (pages) + esbuild (server/server.ts, server/worker.ts -> dist/)
/work/start.sh         # starts `node dist/server.js` on 0.0.0.0:8080 in the background (builds first if needed)
```

`start.sh` does nothing if the app already answers `/healthz`. Logs go to `server.log`. The admin bearer token
is read from `/work/ADMIN_TOKEN` (override with `ADMIN_TOKEN_FILE`); the data directory can be moved with
`LEDGER_DATA_DIR`. `npm start` runs the server in the foreground. (`npm run dev` runs only the Next.js pages, without the API.)

## Layout

- `server/server.ts` – the HTTP server: API routes, error mapping (no 500s: unexpected faults answer 503), Next.js for pages.
- `server/worker.ts` – worker threads, each on its own SQLite connection: reconciliation checks, and WAL checkpoints.
- `lib/db.ts` – opens SQLite (WAL, `synchronous=FULL`), creates the schema, and `txAsync()`: group commit of write transactions.
- `lib/ledger.ts` – accounts, passwords (scrypt), deposits, transfers, idempotency, history and admin lists.
- `lib/http.ts` – request type, bearer-token auth, query parameters.
- `lib/recon.ts` – the reconciliation checks.
- `lib/ledger.ts` also holds currencies, FX rates and quotes, exchanges, reversals, statements and reconciliation.
- `app/page.tsx` – the browser UI (login/signup, balances in USD/EUR/GBP/JPY, send form with currency, exchange
  with live quote countdown, monthly statements, live history polling every 2 s).
- `app/admin/page.tsx` – the admin UI at `/admin` (sign in with the admin token, find and reverse a transfer,
  approve or reject held transfers, run a reconciliation).

Tables: `accounts` (users plus the system accounts `external` and `fx`), `balances` (one row per account and currency),
`transfers`, `entries` (two per transfer, with `balance_after`), `tokens` (sha256 of bearer tokens) and
`idempotency` (owner, key, hash of the request fields, stored answer), `rates` (pair to decimal string),
`quotes` (owner, amounts, rate, expiry, the transfer that used it), `reconciliations` (results of past checks),
`settings` (the fraud rules) and `known_devices` (account, device id).

## Fraud rules

`PUT /api/admin/fraud {velocityPerMinute, newDeviceLimit}` sets the rules (stored in `settings`, kept across
restarts). Velocity: inside the transfer's transaction, after the key lookup, the sender's transfers and exchanges of
the last 60 s are counted (index `transfers(from_id, created_at)`); at the limit the answer is 429 and the
transaction rolls back, so the key is not used. New device: a plain transfer above `newDeviceLimit` with an
`X-Device-Id` the sender has no done transfer from is stored with status `held` and no entries, and its 202 answer
is stored under the key like any other. Approve and reject are transactions that first check the status is still
`held` (else 409); approve runs the same guarded debit as a transfer and sets `done` (and records the device), or
`failed` if the balance is too low. The page sends a per-browser device id (kept in `localStorage`) on every
request, lists the user's held transfers (`GET /api/me/held`), and the admin page lists held transfers with
approve and reject buttons.

## Currencies, exchange, reversals, reconciliation

Balances are kept per account and currency (`USD`, `EUR`, `GBP`, `JPY`, in minor units). An exchange is one
transfer with four entries: the sender pays the system account `fx` in the quote's `from` currency, and `fx`
pays the receiver the quote's `receive` in its `to` currency, so every currency still sums to zero on its own.
`receive` is computed with BigInt (rate scaled by 10^8, then integer division, which rounds down); no floating
point is involved. A quote belongs to its caller, expires 10 s after creation and is marked used in the same
transaction as the exchange. A reversal is a new transfer (`reverses` = original id) with the opposite entries;
an exchange is undone at its original amounts in both currencies. The original is marked `reversed` in the same
transaction, so it can be reversed at most once. Reconciliation compares every balance with the sum of its
entries, checks that each transfer's entries sum to zero per currency and that all balances sum to zero per
currency (and that held, failed and rejected transfers have no entries); it runs every 30 s and on
`POST /api/admin/reconciliation`, in a worker thread on its own connection inside one read transaction, so it sees
a consistent snapshot and never blocks requests.

## Money safety

Every request that moves money (a deposit or a transfer) runs as one atomic unit inside a SQLite write
transaction that does all of the following, or none of it: look up the client's key,
debit the sender, credit the receiver, insert the transfer row, insert its two entries (equal size, opposite
sign, each carrying the balance it left behind), and store the answer under the key. If anything fails the
unit is rolled back, so a transfer can never be half applied.

Group commit: an fsync costs a few milliseconds, too slow to give every request its own. So requests that
arrive together are written in one transaction (`lib/db.ts`, `txAsync`): `BEGIN IMMEDIATE`, then each request's
work inside its own `SAVEPOINT` (a request that is refused or fails is rolled back to its savepoint and leaves no
trace; the others are unaffected), then one `COMMIT` with `synchronous=FULL` in WAL mode. No answer is sent
before that commit has returned, so everything an answer reports is on disk. If the commit fails, every request
in the batch gets 503 and nothing of it is written; the client retries with the same key.

Crashes and freezes: if the process is killed (`kill -9`) at any moment, SQLite's write-ahead log discards the
uncommitted batch on the next open; a request either committed whole (with its stored answer) or left no trace,
and a client that got no answer retries with the same key and gets the stored answer or applies it then. A
process that is frozen and resumed simply carries on; a client that gave up and retried meanwhile is answered
from the key. `start.sh` brings the server back in well under a second.

Concurrency: the whole server is one Node.js process and `node:sqlite` is synchronous, so each batch runs
from `BEGIN` to `COMMIT` without yielding to the event loop, and the requests inside it run one after another. No other request can run in
between; transactions on the same accounts are strictly serialized and there are no lost updates or
read-then-write races. `BEGIN IMMEDIATE` also takes SQLite's write lock up front, so even a second process
writing the same file would be serialized by SQLite rather than interleaved.

Exchanges and reversals follow the same rule: all their legs (four entries for an exchange), the quote being
marked used or the original being marked `reversed`, and the stored answer are one transaction. If any leg
would overdraw a user account the whole thing rolls back.

No negative balances: the debit is a guarded update,
`UPDATE balances SET amount = amount - ? WHERE … AND amount >= ?`; if it changes no row the transfer is
refused with 422 `insufficient_funds` and nothing is written. A `CHECK (is_system = 1 OR amount >= 0)`
constraint on the balances table backs this up at the storage level. Only the system accounts `external` and `fx`
may go below zero (`external` by what has been deposited, `fx` by what it has paid out in a currency), so all
balances always sum to zero per currency and each
balance equals the sum of its entries.

Exactly once: the `idempotency` table has the primary key `(owner_id, key)`, where the owner is the user
(or the admin) who sent the key. Inside the same transaction as the money movement, the server first looks
the key up. If it exists with the same request fields (compared as a hash of the fields), the stored answer
is returned with status 200 and nothing moves; if the fields differ the answer is 409 `key_reused`. Because
the lookup, the movement and the insert of the key happen in one serialized transaction, two identical
requests arriving at the same instant cannot both apply: the second sees the first one's key and returns
the same transfer. Refused requests (400/404/422) roll back and so use up no key. The browser UI keeps one
key per intended transfer, blocks repeated presses while a request is in flight and retries with the same
key after a lost connection, so a double click or a retry never sends money twice.
