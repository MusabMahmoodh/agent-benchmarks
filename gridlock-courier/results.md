# Gridlock Courier: results through milestone 1

Gridlock Courier is an original top-down city courier game in the browser, with accounts and a leaderboard. A headless coding agent built it from scratch in each stack and then extended it, one session per change request, each continuing the app the previous one left. Every number is measured by the harness from outside the agent. Cost is Claude Code's own API-equivalent estimate in USD; nothing was billed (the sessions ran on a subscription). A milestone's minutes and cost are the sum of its sessions; its checks and size are the app as the last session left it.

## Milestone 1: build the game and deploy it

Model `claude-opus-5-5`.

| | `nextjs-16.5.0/app-1` | `nextjs-16.5.0/app-2` | `nextjs-16.5.0/app-3` | `neojac-0.5.8/app-1` | `neojac-0.5.8/app-2` | `neojac-0.5.8/app-3` |
|---|---|---|---|---|---|---|
| Sessions | 1 finished | 1 finished | 1 finished | 1 finished | 1 finished | 1 finished |
| Wall minutes | 8.4 | 7.0 | 9.9 | 32.5 | 18.7 | 20.7 |
| Cost (USD) | 1.34 | 1.06 | 1.58 | 5.20 | 3.44 | 4.18 |
| Output tokens | 32,472 | 25,999 | 41,237 | 64,412 | 49,053 | 58,546 |
| Checks, local | 23/23 | 23/23 | 23/23 | 23/23 | 23/23 | 23/23 |
| Checks, through the public URL | 23/23 | 23/23 | 23/23 | 23/23 | 23/23 | 23/23 |
| Restart proof | 2/2 | 2/2 | 2/2 | 2/2 | 2/2 | 2/2 |
| Lines of code | 1,247 | 892 | 1,361 | 2,678 | 1,522 | 1,581 |
