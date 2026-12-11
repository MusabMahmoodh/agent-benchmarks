# Helpdesk: results through milestone 3

Helpdesk is a support desk whose AI assistant drafts answers through a slow, failing model (1,000 calls in flight while the app stays fast). A headless coding agent built it from scratch in each stack and then extended it, one session per change request, each continuing the app the previous one left. Every number is measured by the harness from outside the agent. Cost is Claude Code's own API-equivalent estimate in USD; nothing was billed (the sessions ran on a subscription). A milestone's minutes and cost are the sum of its sessions; its checks and size are the app as the last session left it.

## Milestone 1: build

Model `claude-fable-5-2`.

| | `neojac-0.6.5` |
|---|---|
| Sessions | 1 finished |
| Wall minutes | 21.7 |
| Cost (USD) | 9.27 |
| Output tokens | 80,372 |
| Checks, local | 20/20 |
| Checks, through the public URL | 5/5 |
| Restart proof | 2/2 |
| Lines of code | 3,377 |

The Next.js app (chain h-j1) is not here yet: its first session was stopped by the subscription's usage limit (the 5-hour limit, then the weekly one) after 16.6 minutes over two attempts, and resumes on the same model after the weekly reset on 15 December 2026.

## Milestone 2: change request A: auto-resolve, routing, SLA deadlines

Model `claude-fable-5-2`.

| | `neojac-0.6.5` |
|---|---|
| Sessions | 1 finished |
| Wall minutes | 8.9 |
| Cost (USD) | 3.49 |
| Output tokens | 31,669 |
| Checks, local | 25/25 |
| Checks, through the public URL | 5/5 |
| Restart proof | 3/3 |
| Lines of code | 4,035 |

The Next.js app (chain h-j1) is not here yet: its first session was stopped by the subscription's usage limit (the 5-hour limit, then the weekly one) after 16.6 minutes over two attempts, and resumes on the same model after the weekly reset on 15 December 2026.

## Milestone 3: change request B: retries and timeouts, ratings, reports, the full volume

Model `claude-fable-5-2`.

| | `neojac-0.6.5` |
|---|---|
| Sessions | 1 finished |
| Wall minutes | 12.0 |
| Cost (USD) | 2.66 |
| Output tokens | 16,919 |
| Checks, local | 36/36 |
| Checks, through the public URL | 5/5 |
| Restart proof | 3/3 |
| Lines of code | 4,428 |

The Next.js app (chain h-j1) is not here yet: its first session was stopped by the subscription's usage limit (the 5-hour limit, then the weekly one) after 16.6 minutes over two attempts, and resumes on the same model after the weekly reset on 15 December 2026.
