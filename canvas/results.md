# Canvas: results through milestone 3

Canvas is a shared whiteboard under colliding edits (realtime fan-out to every open client). A headless coding agent built it from scratch in each stack and then extended it, one session per change request, each continuing the app the previous one left. Every number is measured by the harness from outside the agent. Cost is Claude Code's own API-equivalent estimate in USD; nothing was billed (the sessions ran on a subscription). A milestone's minutes and cost are the sum of its sessions; its checks and size are the app as the last session left it.

## Milestone 1: build

Model `claude-fable-5-2`.

| | `nextjs-16.5.1` | `neojac-0.6.2` |
|---|---|---|
| Sessions | 1 finished | 1 finished |
| Wall minutes | 13.9 | 26.5 |
| Minutes to the first whole-suite pass | 9.0 | 25.5 |
| Cost (USD) | 4.55 | 10.42 |
| Output tokens | 56,013 | 91,451 |
| Checks, local | 23/23 | 23/23 |
| Checks, through the public URL | 4/4 | 4/4 |
| Restart proof | 3/3 | 3/3 |
| Lines of code | 1,161 | 2,964 |

## Milestone 2: change request A: comments, history, late joiners, images

Model `claude-fable-5-2`.

| | `nextjs-16.5.1` | `neojac-0.6.2` |
|---|---|---|
| Sessions | 1 finished | 1 finished |
| Wall minutes | 14.1 | 14.2 |
| Minutes to the first whole-suite pass | 6.8 | 7.3 |
| Cost (USD) | 3.07 | 3.36 |
| Output tokens | 31,576 | 35,253 |
| Checks, local | 35/35 | 35/35 |
| Checks, through the public URL | 4/4 | 4/4 |
| Restart proof | 4/4 | 4/4 |
| Lines of code | 1,516 | 3,904 |

## Milestone 3: change request B: offline edits, PNG export, the full load shape

Model `claude-fable-5-2`.

| | `nextjs-16.5.1` | `neojac-0.6.2` |
|---|---|---|
| Sessions | 1 finished | 1 timeout |
| Wall minutes | 49.0 | 150.1 |
| Minutes to the first whole-suite pass | 11.4 | 13.6 |
| Cost (USD) | 5.08 | about 14.88 (estimated: a stopped session wrote no totals) |
| Output tokens | 42,393 | 59,400 (estimated) |
| Checks, local | 57/57 | 57/57 |
| Checks, through the public URL | 4/4 | 4/4 |
| Restart proof | 4/4 | 4/4 |
| Lines of code | 1,837 | 4,782 |

`neojac-0.6.2`: timed out at the 150-minute limit while its app passed 57 of 57 checks; the harness's memory check counted the agent's own process, which sent the agent after a false alarm, so this milestone's time is not comparable.
