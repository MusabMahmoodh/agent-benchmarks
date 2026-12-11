# Ledger: results through milestone 3

Ledger is a double-entry wallet: transfers, currencies with expiring quotes, fraud rules, exact books under 2,000 transfers a second with kill -9 and a freeze. A headless coding agent built it from scratch in each stack and then extended it, one session per change request, each continuing the app the previous one left. Every number is measured by the harness from outside the agent. Cost is Claude Code's own API-equivalent estimate in USD; nothing was billed (the sessions ran on a subscription). A milestone's minutes and cost are the sum of its sessions; its checks and size are the app as the last session left it.

## Milestone 1: build: accounts, transfers, double entry, request keys

Model `claude-opus-5-5`.

| | `nextjs-16.5.1` | `neojac-0.6.5` |
|---|---|---|
| Sessions | 1 finished | 1 finished |
| Wall minutes | 5.5 | 10.3 |
| Minutes to the first whole-suite pass | 4.4 | 9.6 |
| Cost (USD) | 1.32 | 3.60 |
| Output tokens | 26,903 | 46,599 |
| Checks, local | 19/19 | 19/19 |
| Checks, through the public URL | 4/4 | 4/4 |
| Restart proof | 3/3 | 3/3 |
| Lines of code | 774 | 1,362 |

## Milestone 2: change request A: currencies, FX quotes, statements, reconciliation, reversals

Model `claude-opus-5-5`.

| | `nextjs-16.5.1` | `neojac-0.6.5` |
|---|---|---|
| Sessions | 1 finished | 1 finished |
| Wall minutes | 10.5 | 11.1 |
| Minutes to the first whole-suite pass | 8.1 | 10.6 |
| Cost (USD) | 1.89 | 2.74 |
| Output tokens | 39,381 | 48,083 |
| Checks, local | 30/30 | 30/30 |
| Checks, through the public URL | 4/4 | 4/4 |
| Restart proof | 4/4 | 4/4 |
| Lines of code | 1,456 | 2,761 |

## Milestone 3: change request B: fraud rules, held transfers, the full load with kill -9 and a freeze

Model `claude-opus-5-5`.

| | `nextjs-16.5.1` | `neojac-0.6.5` |
|---|---|---|
| Sessions | 1 invalid (rig disk full) | 1 finished |
| Wall minutes | 19.3 | 63.5 |
| Minutes to the first whole-suite pass | 11.3 | 51.4 |
| Cost (USD) | about 2.27 (estimated: a stopped session wrote no totals) | 10.03 |
| Output tokens | 16,728 (estimated) | 134,357 |
| Checks, local | not scored | 40/40 |
| Checks, through the public URL | not scored | 4/4 |
| Restart proof | not scored | 5/5 |
| Lines of code | 1,936 | 3,868 |

`nextjs-16.5.1`: invalid, not scored: the session was cut off at 19.3 minutes when the test machine's disk filled during the agent's own full-scale load test (its SQLite write-ahead log grew while it was adding a checkpoint thread); the harness's checks afterwards met a stopped app. The code is as the session left it; its agent had all 40 checks passing at small scale at 11.3 minutes.

`neojac-0.6.5`: the harness's full-scale run, unscaled from the issue (2,000 transfers a second for 360 s, every process killed with kill -9 twice, frozen for 10 s once): 7 of 7 checks, 1,998 answered a second, 684,936 transfers with exact books. The agent built it on SQLite as 8 neojac processes behind haproxy.
