# Agent benchmarks

The same application built from scratch by a headless coding agent in two stacks, Next.js and neojac, then extended through change requests. The applications come from the project list of jaseci-labs/jac#10959.

- Each project folder holds one folder per stack and version and a `results.md`. Where a milestone had several apps per stack, each is a subfolder `app-1`, `app-2`, `app-3`.
- Each milestone is a branch, `milestone-1` to `milestone-4`, each built on the one before, so a branch's diff is that milestone's change. `main` is the last milestone. A project with fewer milestones stays as its last one left it on the later branches.

| Project | Milestones | Stacks | Results |
|---|---|---|---|
| Gridlock Courier: an original top-down city courier game in the browser, with accounts and a leaderboard | 4 | `nextjs-16.5.0`, `neojac-0.5.8` | [gridlock-courier/results.md](gridlock-courier/results.md) |
| Drop: a ticket drop: many buyers racing for a limited stock of tickets at once (write contention) | 3 | `nextjs-16.5.1`, `neojac-0.6.2` | [drop/results.md](drop/results.md) |
| Canvas: a shared whiteboard under colliding edits (realtime fan-out to every open client) | 3 | `nextjs-16.5.1`, `neojac-0.6.2` | [canvas/results.md](canvas/results.md) |
| Ledger: a double-entry wallet: transfers, currencies with expiring quotes, fraud rules, exact books under 2,000 transfers a second with kill -9 and a freeze | 3 | `nextjs-16.5.1`, `neojac-0.6.5` | [ledger/results.md](ledger/results.md) |

## Other measurements

| Study | What it measures |
|---|---|
| [neojac-patterns](neojac-patterns/README.md) | What the patterns used in the neojac apps above cost at run time: one small service, one pattern changed at a time (neojac 0.6.6 and 0.6.7) |
