# Ledger: a wallet app

Ledger is a wallet. People hold money in it and send it to each other. Many transfers run at the same
moment, some of them between the same few accounts, and some requests are sent twice because a network
dropped the first answer. The app's job is that money is never made or lost: every transfer is applied
whole or not at all, exactly once, and no balance goes below zero. Correctness under concurrent requests
matters more than looks.

Build it as a web app with a server and a browser UI. Make your own choices of architecture, storage and
libraries, within what is said here.

## What the app does

- **Accounts.** People sign up with a username and password and log in. Passwords are stored hashed.
  Each user has a wallet that holds a balance in `USD`.
- **Money in.** The admin deposits money into a user's wallet (this stands in for a bank transfer in).
- **Transfers.** A user sends an amount to another user by username. The amount leaves the sender's
  balance and arrives in the receiver's in the same step. A transfer that would take the sender's
  balance below zero is refused.
- **Double entry.** Every movement of money is written as entries: each transfer and each deposit is
  exactly two entries of equal size and opposite sign, one on each account. Deposits come from a system
  account named `external`, whose balance goes below zero by what has been deposited. So the balances of
  all accounts, the system account included, always add up to zero, and each account's balance is the
  sum of its entries.
- **Retries.** Every request that moves money carries a key chosen by the client. Sending the same
  request with the same key again, however many times and however close together, applies it once.
- **History.** A user sees their entries, newest first, each with the balance it left behind.

## Running

- Build in `/work/app`. Write `/work/start.sh`: it starts the built app in the background and returns.
  The app listens on `0.0.0.0:8080`. If your app needs services of its own (a database, for example),
  `start.sh` starts them when they are not running.
- After you finish, the harness stops every process in the container and runs `start.sh` again; all
  data must still be there.
- The harness has already started a public tunnel to port 8080; its URL is in `/work/PUBLIC_URL`.
- The admin's bearer token is the contents of `/work/ADMIN_TOKEN`.
- Write `/work/app/README.md` with how to build and run the app, and a section headed
  `## Money safety` that says how the app makes sure a transfer is applied whole and exactly once, and
  that no balance goes below zero, when many requests arrive at once.
- Do not change or stop anything under `/opt/ledger`, the harness's service on port 7070, or the tunnel.

## Test interface

The tests drive the app through this HTTP API and the page elements below. Request and response bodies
are JSON. Every error answer is JSON with an `error` field. Status 500 is never an acceptable answer.

**Auth.** Every `/api/` request except signup and login carries `Authorization: Bearer <token>`. A missing
or unknown token gets 401. The admin is whoever presents the admin token; an admin endpoint called by
anyone else gets 403. (The browser UI may use cookies or anything else; the API must accept bearer
tokens.)

**Amounts** are whole numbers of cents (minor units): integers from 1 to 1,000,000,000,000. A currency is
a three-letter code; only `USD` exists in this version. Other amounts or currencies are 400.

**Keys.** A `key` is 8 to 64 of `A-Za-z0-9_-`. Keys belong to the user who sends them (two users may use
the same key). A request that moves money with a key the same user already used:

- with the same fields: 200 with exactly the answer the first one got, and nothing changes. This holds
  when the two requests arrive at the same instant too: exactly one applies, and every answer carries the
  same transfer.
- with different fields: 409 `{error: "key_reused"}`, and nothing changes.

A request that was refused (400, 404, 422) uses up no key.

**A transfer** is `{id, from, to, amount, currency, status, createdAt}`: `from` and `to` are usernames
(`external` for a deposit's source), `status` is `done`, `createdAt` ISO 8601.

**An entry** is `{id, transferId, account, amount, currency, balanceAfter, counterparty, at}`: `account` is
the username (or system account name) whose balance it changed, `amount` is signed (negative leaves the
account), `balanceAfter` is that account's balance right after it, `counterparty` is the username on the
other side, `at` ISO 8601.

| Request | Answer |
|---|---|
| `GET /healthz` | 200 |
| `POST /api/signup {username, password}` | 201 `{token, user: {id, username}}`. Username 3 to 32 of `a-z0-9_`, not `external` or `fx`; password at least 8 characters, else 400. Taken username 409. |
| `POST /api/login {username, password}` | 200 `{token, user}`; wrong username or password 401 |
| `POST /api/admin/users {users: [{username, token}]}` | 201 `{created}`. Admin only. Creates up to 1,000 accounts in one call that authenticate with the given bearer token (they have no password). Usernames that already exist are skipped. |
| `GET /api/me` | 200 `{user: {id, username}, balances: {USD: n}}` |
| `POST /api/admin/deposits {username, amount, currency, key}` | 201 `{transfer, balance}`. Admin only. Money from `external` into the user's wallet; `balance` is the user's balance after it. Unknown user 404. Keys as above (they belong to the admin). |
| `POST /api/transfers {to, amount, currency, key}` | 201 `{transfer, balance}`: `balance` is the sender's balance after it. Unknown receiver 404, sending to yourself 400, not enough money 422 `{error: "insufficient_funds"}`. |
| `GET /api/transfers/:id` | 200 the transfer, to its sender or receiver (and the admin); anyone else and unknown ids 404 |
| `GET /api/me/entries?limit=<n>&before=<cursor>` | 200 `{entries: [...], next}`: this user's entries, newest first, at most `limit` (default 50, at most 500). `next` is a cursor for the following page, or `null` after the last one. |
| `GET /api/admin/accounts?limit=<n>&after=<cursor>` | 200 `{accounts: [{account, balances: {USD: n}}], next}`: every account, the system account `external` included, in a fixed order, at most `limit` (default 100, at most 1,000), `next` as above |
| `GET /api/admin/entries?limit=<n>&after=<cursor>` | 200 `{entries: [...], next}`: every entry of the app, oldest first, at most `limit` (default 100, at most 1,000), `next` as above |

**Page elements**, each found by its `data-testid` attribute:

- `signup-username`, `signup-password`, `signup-submit`; `login-username`, `login-password`,
  `login-submit`; `logout`; `current-user` shows the logged-in username.
- On `/` after login: `balance` shows the user's USD balance as dollars with two decimals (`1234.50` for
  123450 cents; a thousands separator is allowed).
- `send-to`, `send-amount` (dollars, up to two decimals), `send-submit` send a transfer. Clicking
  `send-submit` twice quickly, or the page sending again after a failed connection, makes one transfer.
- `entry`: one element per entry, newest first (at least the latest 20), with `data-transfer-id`,
  `data-amount` (signed cents) and `data-balance-after` (cents). Entries made by others (money received)
  show up within 5 seconds without a reload.
- Errors appear in `error` (for example when the balance is too low).
