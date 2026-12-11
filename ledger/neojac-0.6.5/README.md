# Ledger

A wallet app: people sign up, the admin deposits money into their wallets, and they send money to
each other by username. Wallets hold `USD`, `EUR`, `GBP` and `JPY`; people exchange between them at
quoted rates through the system account `fx`. Users get monthly statements, the app reconciles its
own books every 20 seconds, and the admin can reverse a transfer (at `/admin` in the browser). Every
movement of money is written as double-entry entries.

It is written in Jac and built with [neojac](https://github.com/jaseci-labs/neojac) 0.6.5:

- `ledger.jac` and `impl/ledger.impl.jac`: the server (the `api` native space). It serves the JSON API
  under `/api/` and `GET /healthz`, using `@restspec` routes that take the raw request and give a whole
  reply, so status codes and bodies are exactly what the API needs. Data lives in SQLite.
- `web.jac`, `wallet.jac`, `pages/` (and their `impl/` annexes): the browser UI (the `site` browser
  space, with the `dom` UI plugin, so no npm packages and no bundler). It calls the same JSON API
  with a bearer token kept in `localStorage`, and polls every 1.5 s for new entries.
- `archwire.jac`: the spaces and the `ledger` app, which runs `api` and serves `site`.

## Build and run

```sh
curl -fsSL https://github.com/jaseci-labs/neojac/releases/download/v0.6.5/install.sh | bash -s -- --version 0.6.5
cd /work/app
neojac check            # type-check every space
neojac build ledger     # writes dist/ledger-linux-x86_64, one self-contained program
/work/start.sh          # starts it in the background on 0.0.0.0:8080 and waits until it answers
```

`/work/start.sh` builds the program first if `dist/` is missing, and does nothing if the app already
answers on port 8080. Settings, all given by `start.sh`:

| Variable | Meaning | Default |
|---|---|---|
| `LEDGER_DB` | SQLite database file | `/work/app/data/ledger.db` |
| `LEDGER_ADMIN_TOKEN_FILE` | File holding the admin's bearer token | `/work/ADMIN_TOKEN` |
| `JAC_LEDGER_LISTEN` | Address to listen on | `127.0.0.1:8000` (start.sh: `0.0.0.0:8080`) |

The server's output goes to `data/server.log`. All data (accounts, password hashes, sessions,
transfers, entries, request keys) is in the SQLite file, so it survives restarts and crashes.

## API summary

`POST /api/signup`, `POST /api/login`, `GET /api/me`, `GET /api/me/entries?limit&before`,
`POST /api/transfers` (with an optional `quoteId` for an exchange), `GET /api/transfers/:id`,
`POST /api/fx/quotes`, `GET /api/statements/<yyyy-mm>?currency=`, and for the admin
`POST /api/admin/users`, `POST /api/admin/deposits` (optional `at` to date it in the past),
`GET /api/admin/accounts?limit&after`, `GET /api/admin/entries?limit&after`, `PUT /api/admin/rates`,
`POST|GET /api/admin/reconciliation`, `POST /api/admin/transfers/:id/reverse`.
Amounts are integers in minor units (cents, or yen for `JPY`), every error is JSON `{"error": "..."}`.

Balances are kept per account and currency in the `balances` table (a database from the first
version is migrated on start: its USD balances move there). Quotes are computed exactly with
`decimal` (amount x rate, scaled to the target's minor units, rounded down), stored with the rate they
were made at, and expire 10 seconds after they were made. Statements sum the entries before the month
(by their `at`) for the opening balance. The reconciliation (a `@schedule` function, and on demand)
compares each account's balance with the sum of its entries per currency, checks that each transfer's
entries add up to zero per currency, and sums all balances per currency; the last result is kept in
the database.
Passwords are hashed with PBKDF2-SHA256 (random salt per user); session tokens are random and only
their SHA-256 digests are stored.

## Money safety

Every request that moves money (a transfer or a deposit) runs as one SQLite transaction, inside one
process-wide lock, so requests that arrive at the same moment are applied one after another and never
interleave. The transaction is opened with `BEGIN IMMEDIATE`, which takes SQLite's write lock up
front, so even a second process could not slip a write in between our read and our write.

Inside that transaction the server, in order:

1. Looks up the request key in the `request_keys` table, keyed by (owner, key), where the owner is
   the sending user (or the admin for deposits). If the key is there with the same fields, the stored
   answer of the first request is returned with status 200 and nothing is written. If it is there with
   different fields, the answer is 409 `key_reused` and nothing is written. Because this check happens
   inside the lock and the same transaction as the write, twelve copies of one request sent at the same
   instant still apply exactly once: the first one writes the key, every later one finds it.
2. Writes each leg of the movement with a guarded update on the per-currency balance,
   `UPDATE balances SET balance = balance + ? WHERE account_id = ? AND currency = ? AND
   (system = 1 OR balance + ? >= 0)`. If no row is updated the account does not have the money in
   that currency: the transaction is rolled back and the answer is 422 `insufficient_funds`. The
   `balances` table also has `CHECK (system = 1 OR balance >= 0)`, so no write can ever leave a
   user's balance below zero; only the system accounts `external` and `fx` may go negative. A balance
   in one currency is never touched by a movement in another.
3. Inserts the transfer row and its entries, each with the balance it left behind: two of equal size
   and opposite sign for a deposit or a transfer; four for an exchange (user to `fx` in the first
   currency, `fx` to the receiver in the second), so each currency's entries of a transfer add up to
   zero; and for a reversal the opposite of each of the original's entries, with the original marked
   `reversed` in the same transaction. For an exchange, the quote is checked (the caller's, unused,
   not expired) and marked used in the same transaction, so a quote moves money at most once. Then
   the answer is stored under the request key.
4. Commits. Only after the commit is the answer sent.

If anything fails part way, the transaction is rolled back, so a transfer is applied whole or not at
all, and the request key is only stored together with the money movement it describes. Refused
requests (400, 404, 422) store no key, so the key can be used again. Balances are kept next to the
entries in the same transaction, so each account's balance is always the sum of its entries and the
balances of all accounts, `external` included, add up to zero.

The database runs in WAL mode with `synchronous=FULL`, so a transfer that was answered as done is on
disk: if the process is killed right after answering, the transfer is still there after a restart, and
a retry with the same key gets the same answer instead of moving the money again. Any unexpected error
is answered with 503 (never 500), which clients may safely retry with the same key.

The browser UI follows the same rule: the Send button is disabled while a transfer is in flight, each
transfer gets one key that is reused when the page retries after a failed connection, and the amount
field is cleared after success, so double clicks and retries cannot send twice.
