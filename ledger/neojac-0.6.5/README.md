# Ledger

A wallet app: people sign up, the admin deposits money into their wallets, and they send money to
each other by username. Wallets hold `USD`, `EUR`, `GBP` and `JPY`; people exchange between them at
quoted rates through the system account `fx`. Users get monthly statements, the app reconciles its
own books every 30 seconds, the admin can reverse a transfer, and two fraud rules (velocity, new
device) refuse or hold transfers for the admin to approve or reject (at `/admin` in the browser).
Every movement of money is written as double-entry entries.

It is written in Jac and built with [neojac](https://github.com/jaseci-labs/neojac) 0.6.5:

- `ledger.jac` and `impl/ledger.impl.jac`: the server (the `api` native space). It serves the JSON API
  under `/api/` and `GET /healthz`, using `@restspec` routes that take the raw request and give a whole
  reply, so status codes and bodies are exactly what the API needs. Data lives in SQLite.
- `web.jac`, `wallet.jac`, `pages/` (and their `impl/` annexes): the browser UI (the `site` browser
  space, with the `dom` UI plugin, so no npm packages and no bundler). It calls the same JSON API
  with a bearer token kept in `localStorage`, sends a per-browser `X-Device-Id` with transfers, and
  polls every 1.5 s for new entries and held transfers.
- `archwire.jac`: the spaces and the `ledger` app, which runs `api` and serves `site`.
- `deploy/haproxy.cfg` (and its JSON error pages): the front on port 8080.

## Build and run

```sh
curl -fsSL https://github.com/jaseci-labs/neojac/releases/download/v0.6.5/install.sh | bash -s -- --version 0.6.5
cd /work/app
neojac check            # type-check every space
neojac build ledger     # writes dist/ledger-linux-x86_64, one self-contained program
/work/start.sh          # starts it all in the background and waits until it answers on 0.0.0.0:8080
```

HAProxy (the system's `haproxy`, 2.8) is the only other program it needs.

### How it runs

One program, run as several processes on the same SQLite database (WAL mode):

| Process | Port | Role |
|---|---|---|
| haproxy | 8080 (public) | spreads requests over the six front copies (least connections, health-checked) and refuses `/internal` |
| 6 front copies (`LEDGER_ROLE=serve`) | 127.0.0.1:8101-8106 | answer every request: parse, authenticate, validate, read; hand each request that writes money (and each new quote) to the writer |
| the writer (`LEDGER_ROLE=writer`) | 127.0.0.1:8098 (and 8099 for its health check) | applies those requests, in batches, one SQLite transaction per batch |
| maintenance (`LEDGER_ROLE=maintenance`) | 127.0.0.1:8100 | checkpoints the WAL every half second and runs the scheduled reconciliation |

A Jac server runs one thread of Jac at a time, so one process can answer only so many requests a
second; several front copies answer in parallel. SQLite has one writer at a time, so all money
movements go to one writer process, which applies them back to back without waiting for locks and
commits many of them with one write. Each front collects the money requests that arrive while its
previous batch is with the writer and sends them as the next batch over one TCP connection (a
length-prefixed JSON frame, carrying a secret derived from the admin token). The writer's one thread
reads the batches ready from every front, applies them all in one transaction, commits, and only then
answers each front. Rarer writes (signup, rates, fraud rules, reversals, approvals) are done by the
front itself, taking SQLite's write lock in turn.

`/work/start.sh` builds the program first if `dist/` is missing, starts whichever of these processes
does not answer (so after a `kill -9` of everything it starts them all again), and waits until all
answer. Settings, all given by `start.sh`:

| Variable | Meaning | Default |
|---|---|---|
| `LEDGER_DB` | SQLite database file | `/work/app/data/ledger.db` |
| `LEDGER_ADMIN_TOKEN_FILE` | File holding the admin's bearer token | `/work/ADMIN_TOKEN` |
| `JAC_LEDGER_LISTEN` | Address a copy's HTTP server listens on | `127.0.0.1:8000` |
| `LEDGER_ROLE` | `serve`, `writer` or `maintenance` | none: one process does everything itself |
| `LEDGER_WRITER` | Where a front finds the writer | none: apply money requests in this process |
| `LEDGER_WRITER_LISTEN` | Where the writer listens for batches | `127.0.0.1:8098` |

Without `LEDGER_ROLE` and `LEDGER_WRITER` the program also runs alone, as one process, applying
money requests itself (the same code, one request per batch).

Each process writes its output to `data/server-<port>.log`. All data (accounts, password hashes,
sessions, transfers, entries, request keys, fraud rules, known devices) is in the SQLite file, so it
survives restarts and crashes.

## API summary

`POST /api/signup`, `POST /api/login`, `GET /api/me`, `GET /api/me/entries?limit&before`,
`GET /api/me/held` (the caller's held transfers),
`POST /api/transfers` (with an optional `quoteId` for an exchange, and an optional `X-Device-Id`
header), `GET /api/transfers/:id`, `POST /api/fx/quotes`, `GET /api/statements/<yyyy-mm>?currency=`,
and for the admin `POST /api/admin/users`, `POST /api/admin/deposits` (optional `at` to date it in
the past), `GET /api/admin/accounts?limit&after`, `GET /api/admin/entries?limit&after`,
`PUT /api/admin/rates`, `POST|GET /api/admin/reconciliation`,
`POST /api/admin/transfers/:id/reverse`, `PUT|GET /api/admin/fraud`, `GET /api/admin/held`,
`POST /api/admin/transfers/:id/approve`, `POST /api/admin/transfers/:id/reject`.
Amounts are integers in minor units (cents, or yen for `JPY`), every error is JSON `{"error": "..."}`.

Balances are kept per account and currency in the `balances` table. Quotes are computed exactly with
`decimal` (amount x rate, scaled to the target's minor units, rounded down), stored with the rate they
were made at, and expire 10 seconds after they were made. Statements sum the entries before the month
(by their `at`) for the opening balance. The reconciliation (a `@schedule` function in the
maintenance process, and on demand) compares each account's balance with the sum of its entries per
currency, checks that each transfer's entries add up to zero per currency, that every `done` or
`reversed` transfer has entries and no `held`, `failed` or `rejected` one has any, and sums all
balances per currency; the last result is kept in the database.

**Fraud rules** are kept in the database (`meta`), both off at first. *Velocity*: inside the
transaction that would apply a transfer, the sender's transfers (not deposits, not reversals) created
in the last 60 seconds are counted; at the limit the answer is 429 `{error: "fraud", rule:
"velocity"}`, nothing is written and the key stays unused. *New device*: a transfer sent with
`X-Device-Id` (1 to 64 characters) for more than the limit, from a device not in `known_devices` for
that user, is written with status `held`, moving no money and writing no entries; it answers 202, and
its key remembers that 202. A device becomes known when a transfer sent from it is done. Approving a
held transfer applies it then, in one transaction (its entries are dated then, the device becomes
known); if the sender's balance is too low the legs are rolled back to a savepoint and the status
becomes `failed`. Rejecting sets `rejected`. Only `done` transfers can be reversed.

Passwords are hashed with PBKDF2-SHA256 (random salt per user); session tokens are random and only
their SHA-256 digests are stored.

## Money safety

Every request that moves money (a transfer, an exchange, a deposit) is applied by the one writer
process, inside a SQLite transaction opened with `BEGIN IMMEDIATE`, which takes SQLite's write lock
up front: requests are applied one after another, never interleaved, and no other process can write
between a read and a write of ours. Reversals, approvals and rejections run in the same kind of
transaction in a front process, after waiting for the write lock.

The writer applies a batch in one transaction, and each request in it inside its own `SAVEPOINT`.
For each request, in order:

1. It looks up the request key in the `request_keys` table, keyed by (owner, key), where the owner is
   the sending user (or the admin for deposits). If the key is there with the same fields, the stored
   answer of the first request is the answer (200, or 202 for a held transfer) and nothing is
   written. If it is there with different fields, the answer is 409 `key_reused`. Because this check
   is made in the same transaction as the write, by the only writer, copies of one request sent at
   the same instant, even in the same batch, apply exactly once: the first writes the key, every later
   one finds it.
2. It checks the fraud rules and, for an exchange, the quote (the caller's, unused, not expired).
3. It writes each leg with a guarded update on the per-currency balance,
   `UPDATE balances SET balance = balance + ? WHERE account_id = ? AND currency = ? AND balance + ? >= 0`
   (a credit is an upsert). If no row is updated the account does not have the money: the request is
   rolled back to its savepoint and answered 422 `insufficient_funds`. The `balances` table also has
   `CHECK (system = 1 OR balance >= 0)`, so no write can ever leave a user's balance below zero; only
   the system accounts `external` and `fx` may go negative.
4. It inserts the transfer row and its entries, each with the balance it left behind: two of equal
   size and opposite sign for a deposit or a transfer, four for an exchange (so each currency's
   entries of a transfer add up to zero), and marks the quote used. Then it stores the answer under
   the request key.

A refused request (400, 404, 409, 410, 422, 429) is rolled back to its savepoint, so it writes
nothing and uses up no key, and the rest of the batch goes on. If anything unexpected fails, the whole
batch is rolled back and every request in it is answered 503, which clients retry with the same key.
Only after the batch's `COMMIT` does the writer answer the front, and only then does the front answer
the client. So a transfer is applied whole or not at all, and a key is only stored together with the
money movement it describes. Balances are kept next to the entries in the same transaction, so each
account's balance is always the sum of its entries and the balances of all accounts add up to zero in
each currency.

**Crashes, freezes and retries.** A request whose client got no answer (the process was killed, or
frozen and the client gave up) is sent again with the same key. If its transaction had committed, the
retry finds the key and gets the first answer. If not, nothing of it is in the database (SQLite rolls
back an uncommitted transaction when the database is next opened), so the retry applies it. A front
that loses its connection to the writer answers 503 (or haproxy answers 502/503/504 as JSON), never
500, so clients retry. A request that was frozen together with the app is applied once when the app
resumes, and its retry finds the key. The database runs in WAL mode with `synchronous=NORMAL` (and
`OFF` for the writer's commits): a commit is written to the WAL file before the answer is sent, so
it survives the process being killed at any moment. (A crash of the whole machine could lose the
last moments of commits that were not yet flushed to the disk, a cost taken for throughput; the
books stay consistent.) The maintenance process checkpoints the WAL with its own `synchronous=NORMAL`
connection, which syncs before and after copying pages into the database file.

The browser UI follows the same rule: the Send button is disabled while a transfer is in flight, each
transfer gets one key that is reused when the page retries after a failed connection, and the amount
field is cleared after success, so double clicks and retries cannot send twice.
