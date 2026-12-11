# Ledger

A wallet app: users sign up, the admin deposits money, users send money to each other by username, and every
movement is written as double-entry bookkeeping. Next.js (App Router, TypeScript) serves both the browser UI
(`app/page.tsx`) and the JSON API (`app/api/**/route.ts`). Data lives in SQLite (Node's built-in `node:sqlite`)
at `data/ledger.db`.

## Build and run

Requirements: Node.js 22.13 or newer (for `node:sqlite`).

```sh
cd /work/app
npm install
npm run build          # next build
/work/start.sh         # starts `next start` on 0.0.0.0:8080 in the background (builds first if needed)
```

`start.sh` does nothing if the app already answers `/healthz`. Logs go to `server.log`. The admin bearer token
is read from `/work/ADMIN_TOKEN` (override with `ADMIN_TOKEN_FILE`); the data directory can be moved with
`LEDGER_DATA_DIR`. For development: `npm run dev`.

## Layout

- `lib/db.ts` – opens SQLite (WAL, `synchronous=FULL`), creates the schema, and `tx()` for write transactions.
- `lib/ledger.ts` – accounts, passwords (scrypt), deposits, transfers, idempotency, history and admin lists.
- `lib/http.ts` – JSON answers, bearer-token auth, error mapping (no 500s: unexpected faults answer 503).
- `app/page.tsx` – the browser UI (login/signup, balance, send form, live history polling every 2 s).

Tables: `accounts` (users plus the system account `external`), `balances` (one row per account and currency),
`transfers`, `entries` (two per transfer, with `balance_after`), `tokens` (sha256 of bearer tokens) and
`idempotency` (owner, key, hash of the request fields, stored answer).

## Money safety

Every request that moves money (a deposit or a transfer) runs as a single SQLite write transaction
(`BEGIN IMMEDIATE … COMMIT`) that does all of the following, or none of it: look up the client's key,
debit the sender, credit the receiver, insert the transfer row, insert its two entries (equal size, opposite
sign, each carrying the balance it left behind), and store the answer under the key. If anything fails the
transaction is rolled back, so a transfer can never be half applied. Commits are durable (`synchronous=FULL`
in WAL mode), so an answer is only sent after the data is on disk, and a crash right after it loses nothing.

Concurrency: the whole server is one Node.js process and `node:sqlite` is synchronous, so each money
transaction runs from `BEGIN` to `COMMIT` without yielding to the event loop. No other request can run in
between; transactions on the same accounts are strictly serialized and there are no lost updates or
read-then-write races. `BEGIN IMMEDIATE` also takes SQLite's write lock up front, so even a second process
writing the same file would be serialized by SQLite rather than interleaved.

No negative balances: the debit is a guarded update,
`UPDATE balances SET amount = amount - ? WHERE … AND amount >= ?`; if it changes no row the transfer is
refused with 422 `insufficient_funds` and nothing is written. A `CHECK (is_system = 1 OR amount >= 0)`
constraint on the balances table backs this up at the storage level. Only the system account `external`
may go below zero, by exactly what has been deposited, so all balances always sum to zero and each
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
