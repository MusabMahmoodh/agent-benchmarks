# How neojac patterns affect performance

What the way a neojac program is written does to its speed. The patterns come from the neojac apps in this repository (Ledger, Canvas, Drop). Each was put into one small transfer service, and one pattern was changed at a time.

Measured on 12 December 2026 in a Linux x86_64 container with 6 CPUs and 8 GB of memory. Numbers are the median of the runs, then the lowest and highest run. neojac 0.6.6 and at least 3 runs per cell, unless a table says otherwise. This is a measurement of these releases, not of neojac in general: later ones may differ.

## What we found

1. **The graph store's cost per call follows what the program holds in memory**, also for a call that only reads ([neojac#75](https://github.com/jaseci-labs/neojac/issues/75), [#248](https://github.com/jaseci-labs/neojac/issues/248)).
2. **Two SQLite connections in threads of one process can block each other until the busy timeout** ([#218](https://github.com/jaseci-labs/neojac/issues/218)).
3. **`s += t` gets slower with the length of the string** ([#249](https://github.com/jaseci-labs/neojac/issues/249)).
4. **Endpoint style and `--release` made no difference we could measure in a request.**

| Pattern | Cost, ms | Compared with | Cost, ms |
|---|---|---|---|
| A graph node per transfer, 30,000 stored: one balance read | 490 (487 to 515) | The same rows in sqlite3 | 0.81 (0.73 to 0.82) |
| The same graph, the last 20 transfers kept in a field (older ones are lost) | 8.42 (8.28 to 8.97) | A node per transfer | 490 (487 to 515) |
| A SQLite connection per thread, 4 processes, 64 clients: p99 of a transfer | 60,102 (60,100 to 120,193) | One connection and one lock in each process | 119 (117 to 126) |
| A string of 200,000 pieces with `+=` | 975 (943 to 1,002) | `"".join(parts)` | 5.83 (5.31 to 6.35) |
| One reply of 50,000 items | 220 (220 to 228) | 100 items | 1.32 (1.19 to 1.79) |
| SQLite `synchronous=FULL`: one transfer | 4.69 (4.55 to 4.72) | `NORMAL`, which can lose the last commits when the power fails | 0.80 (0.72 to 0.83) |

## The graph store against sqlite3, with two trial changes to the runtime

neojac 0.6.7, about 30,000 transfers, sqlite3 at `FULL`, 1 client, 5 runs, milliseconds. All four gave the same answers. Trial 1 compares objects more cheaply. Trial 2 also lets unused nodes leave memory.

| Accounts | Call | Graph store | Trial 1 | Trial 2 | sqlite3 |
|---|---|---|---|---|---|
| 100 | Read a balance | 597 (584 to 606) | 278 (277 to 286) | 0.89 (0.84 to 0.92) | 0.57 (0.54 to 0.64) |
| 100 | Save a transfer | 591 (588 to 604) | 287 (284 to 310) | 5.33 (5.27 to 5.54) | 4.19 (4.02 to 4.80) |
| 100 | Last 10 transfers | 590 (588 to 618) | 280 (278 to 285) | 32.8 (31.9 to 33.8) | 0.83 (0.79 to 0.89) |
| 100 | Accounts within 3 transfers | 630 (628 to 650) | 324 (322 to 334) | 2,597 (2,567 to 2,749) | 47.1 (46.2 to 47.3) |
| 10,000 | Read a balance | 771 (759 to 785) | 381 (376 to 389) | 34.1 (33.4 to 36.1) | 0.56 (0.54 to 0.57) |
| 10,000 | Save a transfer | 769 (760 to 793) | 388 (382 to 433) | 38.7 (38.4 to 39.1) | 4.17 (4.07 to 4.54) |
| 10,000 | Last 10 transfers | 774 (759 to 784) | 381 (381 to 385) | 35.4 (34.6 to 36.7) | 0.65 (0.65 to 0.66) |
| 10,000 | Accounts within 3 transfers | 780 (761 to 822) | 379 (378 to 384) | 50.5 (50.2 to 51.1) | 2.30 (2.14 to 2.70) |

**Do not use either trial.** Trial 1 can lose a write when two servers share a store; it was rewritten, and that version is [neojac#250](https://github.com/jaseci-labs/neojac/pull/250) (open on 12 December 2026). Trial 2 is a prototype that is safe only for this app: the node type to drop is named by hand.

The rewritten version halves the same calls: a balance read goes from 592 to 296 ms with 100 accounts, and from 780 to 392 ms with 10,000, for 17 to 19% more memory (5 runs a side, `results/pr/`).

## What is here

| Folder | Holds |
|---|---|
| `sample/` | The transfer service, one folder per variant (below) |
| `round2/` | `GR` (graph) and `SQ` (sqlite3) of the second table; `patch/` has the two trials as diffs against neojac's `stdjac` at c75e9a46 |
| `diag/` | Small programs that show one cause each: two writers blocking (`two.jac`, `one.jac`, `T2`, `T5`), batching (`batch.jac`, `D4`, `D4W`), strings (`concat.jac`), nodes that stay in memory (`held/`) |
| `micro/` | Single operations in neojac, and the same in CPython 3.12 |
| `probe/` | The small graph app that first showed the cost |
| `pr/` | The test of neojac#250: two servers on one store, against a plain model, with three builds that each miss one safeguard |
| `harness/` | The scripts that built, loaded and timed everything |
| `results/` | One JSON line per run, and the logs of the small programs |

| Variant | What it is |
|---|---|
| `G0` | Graph store: a node per account and per transfer, accounts found through a dict |
| `G1` | `G0`, accounts found with a filter on the graph |
| `G2` | `G0`, the last 20 transfers in a field in place of a node each |
| `S0` | sqlite3, one connection and one lock in each process, `synchronous=NORMAL` |
| `S1` | `S0`, a connection per thread and no lock |
| `S2` | `S0` at `synchronous=FULL` |
| `S3`, `S4` | One writer thread that commits waiting transfers together, at `NORMAL` and `FULL` |
| `R1`, `R2` | `S0` served through `@restspec`, and through a hand-written router |

## Reading the results

- **Do not use the `S3` and `S4` rows of `core.jsonl` and `extra.jsonl`.** Those two variants had a fault when they ran. They were fixed and measured again in `batch.jsonl`.
- In the results, `graph-glance` is trial 1 and `graph-letgo` is trial 2. In `results/pr/r2/pr.jsonl`, `graph-glance` is neojac#250.
- One broken build in `pr/`, the one that does not compare the grant, is caught by only 1 of its 2 runs.
- `apps.jsonl` times the benchmark apps of this repository. Drop's event list needs a sign-in the client did not send, so it was not measured.

## Running it

The scripts are as they ran, apart from the host's folder, which is written here as `/srv/patternperf`. They need Docker and the benchmark's image (`ledgerbench:1`: Ubuntu 24.04 with Node and Python), which is not in this repository, so they show the method and will need changes to run elsewhere. The programs in `sample/`, `diag/` and `round2/` build with `neojac build` alone.
