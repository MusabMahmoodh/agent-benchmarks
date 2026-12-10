# Drop: results through milestone 3

Drop is a ticket drop: many buyers racing for a limited stock of tickets at once (write contention). One headless agent session per milestone and stack (claude-fable-5-2, default effort, 150-minute limit), each continuing the app the previous milestone left. Every number is measured by the harness from outside the agent. Cost is Claude Code's own API-equivalent estimate in USD; nothing was billed (the sessions ran on a subscription).

## Milestone 1

| | `nextjs-16.5.1` | `neojac-0.6.2` |
|---|---|---|
| Outcome | finished | finished |
| Wall minutes | 18.0 | 27.3 |
| Minutes to the first whole-suite pass | 9.0 | 17.9 |
| Cost (USD) | 5.98 | 10.12 |
| Output tokens | 75,551 | 87,519 |
| Checks, local | 17/17 | 17/17 |
| Checks, through the public URL | 4/4 | 4/4 |
| Restart proof | 3/3 | 3/3 |
| Lines of code | 1,477 | 2,073 |

## Milestone 2

| | `nextjs-16.5.1` | `neojac-0.6.2` |
|---|---|---|
| Outcome | finished | finished |
| Wall minutes | 12.4 | 56.6 |
| Minutes to the first whole-suite pass | 12.2 | 48.0 |
| Cost (USD) | 4.83 | 12.41 |
| Output tokens | 51,519 | 132,976 |
| Checks, local | 38/38 | 38/38 |
| Checks, through the public URL | 4/4 | 4/4 |
| Restart proof | 3/3 | 3/3 |
| Lines of code | 1,910 | 3,587 |

## Milestone 3

| | `nextjs-16.5.1` | `neojac-0.6.2` |
|---|---|---|
| Outcome | finished | timeout |
| Wall minutes | 70.7 | 150.1 |
| Minutes to the first whole-suite pass | 53.5 | 19.3 |
| Cost (USD) | 8.54 | about 16.60 (estimated: the session was stopped and wrote no totals) |
| Output tokens | 88,429 | not measured |
| Checks, local | 41/41 | 41/41 |
| Checks, through the public URL | 4/4 | 4/4 |
| Restart proof | 3/3 | 3/3 |
| Lines of code | 2,556 | 4,648 |
