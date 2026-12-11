# Changes asked for after the first build

## Change 2: currencies and exchange, statements, reconciliation, reversals

Wallets now hold several currencies, and people exchange between them at quoted rates. Users get monthly
statements. The app checks its own books on a schedule, and the admin can reverse a transfer.

**Currencies.** A wallet holds `USD`, `EUR`, `GBP` and `JPY`, each as whole minor units (cents, or yen
for `JPY`). Deposits and transfers take any of them; a balance in one currency is never used for another.
`GET /api/me` answers `balances` with all four (0 where there is nothing). The admin's account list
answers all four as well.

**Exchange.** Exchange goes through a second system account, `fx`, which buys one currency and sells the
other. So each exchange is four entries: the amount leaves the user and arrives at `fx` in the first
currency, and the converted amount leaves `fx` and arrives at the receiver in the second. The balances of
all accounts still add up to zero in each currency on its own.

| Request | Answer |
|---|---|
| `PUT /api/admin/rates {rates: {"USD/EUR": "0.9214", ...}}` | 200 `{rates}`. Admin only. A rate is a decimal string with up to 8 digits after the point, greater than 0: how many units of the second currency one unit of the first buys. Pairs not given keep their rate. A rate applies to new quotes only. |
| `POST /api/fx/quotes {from, to, amount}` | 201 `{id, from, to, amount, rate, receive, expiresAt}`. `amount` is in minor units of `from`; `receive` is `amount` times the rate converted to minor units of `to`, rounded down, computed exactly (no floating point): `USD` to `JPY` with rate `"151.5"` and 1,001 cents gives 1,516 yen (10.01 x 151.5 = 1,516.515). A pair with no rate 404. The quote is the caller's, can be used once, and expires 10 seconds after it was made. |
| `POST /api/transfers {to, amount, currency, key, quoteId}` | With a `quoteId`: an exchange. `amount` and `currency` must equal the quote's `amount` and `from`, else 400. `to` may be the sender's own username (exchange within one wallet). The receiver gets the quote's `receive` in its `to`. Expired quote 410 `{error: "quote_expired"}`, already used 409 `{error: "quote_used"}`, unknown or someone else's 404. The answer adds `exchange: {quoteId, rate, receive, toCurrency}` to the transfer. A retry with the same key after the quote expired gets the first answer, as for any key. |

Without a `quoteId`, a transfer between two currencies does not exist: sender and receiver are in
`currency`, as before.

**Statements.**

| Request | Answer |
|---|---|
| `GET /api/statements/<yyyy-mm>?currency=<c>` | 200 `{month, currency, opening, closing, credits, debits, entries}`: the user's balance in that currency at the start and the end of the month (UTC), the sum of the month's positive and of its negative entries, and the month's entries oldest first. `closing = opening + credits + debits`. A month in the future 404. |
| `POST /api/admin/deposits {username, amount, currency, key, at?}` | `at` (ISO 8601, not in the future) dates the deposit and its entries at that moment, for importing past history; without it, now. |

**Reconciliation.** The app checks its own books by itself at least once a minute, and when the admin
asks: every account's balance against the sum of its entries, every transfer's entries against each
other (each currency's entries of one transfer add up to zero), and the sum of all balances per currency
against zero.

| Request | Answer |
|---|---|
| `POST /api/admin/reconciliation` | 200 the result of a check run now |
| `GET /api/admin/reconciliation` | 200 the result of the last check: `{at, accounts, transfers, drift: {USD: 0, EUR: 0, GBP: 0, JPY: 0}, problems: []}`. `drift` is the sum of all balances per currency, `problems` lists each account or transfer that did not match (empty when the books are right). `at` is when it ran. |

**Reversals.** The admin settles disputes by reversing a transfer.

| Request | Answer |
|---|---|
| `POST /api/admin/transfers/:id/reverse {key}` | 201 `{transfer, reversal}`: a new transfer with the opposite entries of the original (an exchange is reversed at its original amounts in both currencies), and the original's `status` becomes `reversed`. The original's entries stay. A transfer already reversed 409 `{error: "already_reversed"}`; a receiver whose balance is now too low 422 `{error: "insufficient_funds"}`; a reversal cannot be reversed (400). Keys as for any request that moves money. |

A transfer's `status` is now `done` or `reversed`, and a reversal transfer has `reverses: <the original's id>`.

**Page elements:**

- On `/`: `balance-<CUR>` for each currency (`balance-USD`, `balance-EUR`, ...), as the currency's
  units with its decimals (two, none for `JPY`). `balance` is still the USD balance.
- `send-currency` chooses the currency of a transfer.
- Exchange: `fx-from`, `fx-to`, `fx-amount` (in units of `fx-from`), `fx-quote` asks for a quote and
  shows `fx-receive` (in units of `fx-to`) and `fx-expires` (seconds left, counting down); `fx-to-user`
  is the receiver (empty means the user's own wallet); `fx-confirm` makes the exchange. Confirming an
  expired quote shows the problem in `error`.
- Statements: `statement-month` (a `yyyy-mm` input), `statement-currency`, `statement-open`, then
  `statement-opening`, `statement-closing` (in units of the currency) and one `statement-entry` per entry.
- At `/admin`: `admin-token` and `admin-login` sign in with the admin token. `admin-transfer-id` and
  `admin-find` show a transfer in `admin-transfer` with `data-status`; `admin-reverse` reverses it.
  `admin-reconcile` runs a reconciliation and shows `admin-drift` (the text `0` in every currency when
  the books are right) and `admin-problems` (one child per problem).

## Change 3: fraud rules, and exact books under load and failure

Two fraud rules now check transfers. And the app goes live: it must keep its books exact at a steady
load while its processes are killed, frozen and sent the same requests twice.

**Fraud rules.**

| Request | Answer |
|---|---|
| `PUT /api/admin/fraud {velocityPerMinute, newDeviceLimit}` | 200 the rules now. Admin only. Each is a whole number, or `null` for off. Both start off. |
| `GET /api/admin/fraud` | 200 the rules now |

- **Velocity.** A transfer by a user who already had `velocityPerMinute` transfers accepted (done or held)
  in the last 60 seconds is refused: 429 `{error: "fraud", rule: "velocity"}`. Nothing changes and the
  key is not used. Deposits and reversals do not count.
- **New device.** A transfer request may carry the header `X-Device-Id` (1 to 64 characters). A device
  becomes known to a user when a transfer sent from it is done. A transfer of more than `newDeviceLimit`
  minor units, sent from a device not known to that user, is held: 202 `{transfer, balance}` with the
  transfer's `status` `held`. A held transfer moves no money and writes no entries. A retry with the same
  key gets the same 202. A transfer without the header is not checked by this rule.

| Request | Answer |
|---|---|
| `GET /api/admin/held` | 200 `{transfers: [...]}`: every held transfer, oldest first |
| `POST /api/admin/transfers/:id/approve` | 200 the transfer: it is applied now, as if just sent (status `done`, its entries written, the device becomes known); if the sender's balance is now too low, its status becomes `failed` and nothing moves. A transfer that is not held 409 `{error: "not_held"}`. |
| `POST /api/admin/transfers/:id/reject` | 200 the transfer, status `rejected`, nothing moves. Not held 409. |

A transfer's `status` is now one of `done`, `held`, `failed`, `rejected`, `reversed`. The sender's
`GET /api/transfers/:id` shows it.

**Under load and failure.** The test suite now runs the app the way it will run in production
(`ledger-test http://127.0.0.1:8080 --level 3`; the harness runs the same scenario at full scale on the
finished app):

- Thousands of users send transfers and exchanges at a steady rate for minutes; one transfer in five is
  between the same 10 busy accounts, and one request in twenty is sent a second time with the same key.
  Some exchanges are confirmed after their quote expired.
- Every 2 minutes (once a minute in the suite), every process of the app is killed at once with
  `kill -9`, by the harness's service on port 7070, which then runs `/work/start.sh`. Requests meanwhile
  fail to connect, and their clients send them again with the same key until they get an answer.
- Once in each run, every process of the app is frozen for 10 seconds (`SIGSTOP`, then `SIGCONT`). The
  clients give up on requests after 5 seconds and send them again with the same key.

After each run the suite checks, from the answers its clients got and the admin's account and entry
lists: the balances of all accounts add up to zero in each currency; every account's balance is exactly
what the transfers its clients were told were applied give; no transfer is applied twice; no transfer is
half applied (every transfer has all its entries, and they add up to zero per currency); no balance went
below zero; a reconciliation run after the last kill finds no problem; the app was serving again within
30 seconds of each kill; no answer was a 500; and the app kept up with the rate the run asked for, outside
the moments it was down.

**Page elements:**

- On `/`: `held-transfer`, one element per held transfer of the user, with `data-transfer-id`.
- At `/admin`: `admin-held-item` for each held transfer, with `data-transfer-id`, and inside it
  `admin-approve` and `admin-reject`.

