# Gridlock Courier: results through milestone 4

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

## Milestone 2: three change requests: 3D, sound, smooth driving

Model `claude-opus-5-5`.

| | `nextjs-16.5.0/app-1` | `nextjs-16.5.0/app-2` | `nextjs-16.5.0/app-3` | `neojac-0.5.8/app-1` | `neojac-0.5.8/app-2` | `neojac-0.5.8/app-3` |
|---|---|---|---|---|---|---|
| Sessions | 3 finished | 3 finished | 3 finished | 3 finished | 3 finished | 3 finished |
| Wall minutes | 40.4 | 32.7 | 54.4 | 40.2 | 41.2 | 42.6 |
| Cost (USD) | 2.68 | 3.29 | 4.16 | 4.70 | 4.42 | 5.22 |
| Output tokens | 48,047 | 60,307 | 72,056 | 80,942 | 73,302 | 90,441 |
| Checks, local | 35/35 | 35/35 | 35/35 | 35/35 | 35/35 | 35/35 |
| Checks, through the public URL | 35/35 | 35/35 | 35/35 | 35/35 | 35/35 | 34/35 |
| Restart proof | 2/2 | 2/2 | 2/2 | 2/2 | 2/2 | 2/2 |
| Lines of code | 1,993 | 1,498 | 2,233 | 3,847 | 2,384 | 2,644 |

## Milestone 3: three change requests: a big city with rivers and a minimap; on foot and car stealing; people, arrests, helicopters, weapons

Model `claude-opus-5-5`.

| | `nextjs-16.5.0/app-1` | `nextjs-16.5.0/app-2` | `nextjs-16.5.0/app-3` | `neojac-0.5.8/app-1` | `neojac-0.5.8/app-2` | `neojac-0.5.8/app-3` |
|---|---|---|---|---|---|---|
| Sessions | 3 finished | 3 finished | 3 finished | 3 finished | 3 finished | 3 finished |
| Wall minutes | 46.9 | 25.1 | 52.9 | 54.8 | 86.9 | 74.9 |
| Cost (USD) | 5.10 | 4.67 | 7.66 | 6.56 | 6.66 | 6.57 |
| Output tokens | 84,203 | 80,988 | 130,664 | 106,298 | 113,260 | 108,599 |
| Checks, local | 50/50 | 50/50 | 50/50 | 50/50 | 50/50 | 50/50 |
| Checks, through the public URL | 50/50 | 50/50 | 50/50 | 50/50 | 50/50 | 50/50 |
| Restart proof | 2/2 | 2/2 | 2/2 | 2/2 | 2/2 | 2/2 |
| Lines of code | 3,245 | 2,515 | 3,665 | 5,716 | 4,092 | 4,299 |

## Milestone 4: six change requests: full screen and UI; realistic people and cars; a realistic city; driving physics; pursuits and arrests; weapons. One app per stack: app-1 only, app-2 and app-3 stay as milestone 3 left them

Model `claude-fable-5-2`.

| | `nextjs-16.5.0/app-1` | `neojac-0.5.8/app-1` |
|---|---|---|
| Sessions | 6 finished | 2 crashed, 4 finished |
| Wall minutes | 182.8 | 199.1 |
| Cost (USD) | 29.77 | 29.07 |
| Output tokens | 317,456 | 305,034 |
| Checks, local | 69/69 | 69/69 |
| Checks, through the public URL | 69/69 | 69/69 |
| Restart proof | 2/2 | 2/2 |
| Lines of code | 6,193 | 10,147 |

`neojac-0.5.8/app-1`: the subscription's 5-hour usage limit ended its first two sessions (changes 7 and 8, recorded as crashed); the chain resumed after the reset.
