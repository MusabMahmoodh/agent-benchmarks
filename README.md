# Agent benchmarks

The same application built from scratch by a headless coding agent in two stacks, Next.js and neojac, then extended through two change requests. Each project's applications come from the project list of jaseci-labs/jac#10959.

- Each project folder holds one folder per stack and version and a `results.md`.
- Each milestone is a branch: `milestone-1` is the first build, `milestone-2` and `milestone-3` the change requests, each built on the one before, so a branch's diff is that milestone's change. `main` is the last milestone.

| Project | Stacks | Results |
|---|---|---|
| Drop: a ticket drop: many buyers racing for a limited stock of tickets at once (write contention) | `nextjs-16.5.1`, `neojac-0.6.2` | [drop/results.md](drop/results.md) |
| Canvas: a shared whiteboard under colliding edits (realtime fan-out to every open client) | `nextjs-16.5.1`, `neojac-0.6.2` | [canvas/results.md](canvas/results.md) |
