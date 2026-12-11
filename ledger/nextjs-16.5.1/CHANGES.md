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

