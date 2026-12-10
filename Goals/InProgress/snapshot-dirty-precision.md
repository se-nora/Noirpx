---
id: snapshot-dirty-precision
title: Publish only chunks whose cells changed and retire the sand_avalanche spurious ratchet
status: inprogress
priority: 20
track: perf
depends: [snapshot-incremental-6-perf-tests]
blocked-by: []
areas: [sim-engine]
runner: claude
complexity: 4
---

## Why

PLAN.md M3 (performance foundation) and the "Scale and performance" gap need
incremental publication whose cost follows what changed, so that a big living
world stays affordable. In the full 1000-tick `sand_avalanche` benchmark,
14.0–15.8% of comparable dirty chunks are spurious (seeds 1001, 42, 123, 999):
they are published dirty but equal the previous tick's chunk. A baseline ratchet
of 20% holds that in the slow tier. `cave_run` seed 123 measures 9.0% against
its 10% limit.

## Scope

Cause, from reading the code (refinement did **not** measure the split by path):

- `markDirty` and `markDirtyEdgeNeighbor` (`Simulation.swift`) grow the wake
  rect (`dirtyRect`) and insert into the publication set (`dirtyChunks`) in one
  body. A chunk that is only woken is published unchanged. The edge test uses
  the accumulated rect, so a grown rect republishes its neighbours on every
  write, and the end-of-tick sweep keeps neighbours that hold acting cells.
  This is the suspected main source in `sand_avalanche`.
- `set()` publishes when every stored value is unchanged.
- `setThermalState` has no equality check and does not stamp `lastTouchedTick`.

Work:

- First attribute the spurious chunks by path with measurements, and confirm or
  correct the cause above. Temporary instrumentation is not committed.
- Separate waking from publishing: a chunk is published only when its stored
  per-cell data changed. `advance()` does not read `dirtyChunks`, so wake
  rects, `lastTouchedTick` stamps, RNG draws and the world digest stay as they
  are.
- The "did it change" comparison covers every per-cell field the write path
  stores, including any added since this goal was written (for example by
  `material-horizontal-velocity`). Keep it in one place.
- Every direct write to chunk storage must still publish its chunk. Check that
  the end-of-tick removal from `dirtyChunks` cannot drop a real change.
- Update the comments and docs that describe the marking, including the
  `sand_avalanche` text in README.md and the Baselines, M3 and Open-decisions
  text in PLAN.md.

Non-goals:

- Changing the spurious definition, the denominators, the seeds or the scene
  scripts.
- Changing which chunks are woken, including the accumulated-rect edge test. It
  can change the digest and needs its own goal.
- Replacing `dirtyChunks` with per-chunk version tracking.
- Changes under `AppleHost/`. The renderer atlas is covered by
  `renderer-atlas-effective-incremental`.
- Reaching the 5% dirty/active target. In `sand_avalanche` marking alone cannot
  do it: the recorded seed 1001 totals leave 13604 really changed comparable
  chunk-ticks over 1000 ticks, with at most 27 live chunks and 250 active slots,
  which puts P95 at about 0.052 or higher (derived, not measured after a fix).
  The target stays on record as unmet.

## Acceptance

- `NOIRPX_SLOW_TESTS=1 swift test -c release --scratch-path .build --filter
  IncrementalSnapshotTests` passes with:
  - full `sand_avalanche` spurious fraction ≤ 10% on seeds 1001, 42, 123 and
    999; `sandAvalancheDirtyPrecisionBaselineRatchetPercent` is removed and the
    scene gates at `dirtyPrecisionMaxSpuriousPercent`;
  - `cave_run` seeds 42 and 123 still ≤ 10%;
  - reconstruction check (c) and digest match at 100% on every scene and seed.
- The `sand_avalanche` active-ratio ratchet is set from the highest P95 across
  the four seeds, rounded up to the next 0.05, or removed if that P95 is
  ≤ 0.05. If the highest P95 is above 0.10, keeping 0.15 passes.
- New default-tier tests show that:
  - a neighbour chunk that is only woken is in neither `takeDirtyChunks()` nor
    `incrementalSnapshot.dirty`;
  - a same-value write publishes nothing, both through `set()` (cell and heat
    state) and through `setThermalState`;
  - a real change on both sides of a chunk border publishes both chunks.
- `swift run -c release --scratch-path .build SimBenchmark --digest` prints the
  same `DIGEST=` line for every scene as `main` does at the branch point.
- `scripts/checks.sh <worktree> --quick` passes and the macOS app builds and
  launches.
- PLAN.md records the measured spurious fraction and dirty/active P95 as local
  results, and says that marking alone cannot reach 5% in `sand_avalanche`.

If spurious stays above 10% after the split, attribute the remainder by path and
fix it within marking or publication (a payload comparison before publication is
allowed, for example for a cell changed and changed back within one tick). If it
still fails, report BLOCKED with the per-seed numbers and the attribution. Do
not raise the ratchet or redefine spurious.

## Notes

- `snapshot-incremental-unblock` asks for a dirty-chunk ratio ≤ 5% in
  `cave_run` and `sand_avalanche`. That cannot pass for `sand_avalanche`, and
  the PO rulings in `snapshot-incremental-6-perf-tests` replaced that
  criterion. Its text needs amending (spurious ≤ 10%, digest invariance 100%,
  active ratio reported and ratcheted); its 2 ms publish and draw criteria are
  also unverified. Repeat this note in this goal's `## Result`.
- `snapshot-incremental-large-world-gate`
  should choose thresholds from numbers measured after this goal.

## Result

A chunk is now published only when its stored cell data changed; waking a
neighbour no longer publishes it. The scan and phased schedules share one
comparison. In `sand_avalanche` the spurious fraction is 2.09%, 0.26%, 1.07% and
0.94% on seeds 1001, 42, 123 and 999 (gate 10%, ratchet removed), with
dirty/active P95 0.108 on all four (ratchet stays 0.15). `cave_run` seeds 42 and
123 have no spurious chunks. These are local Release results. No visual check or
showcase scenario: a performance change with no visible or behavioral effect.

`snapshot-incremental-unblock` asks for a dirty-chunk ratio of at most 5% in
`cave_run` and `sand_avalanche`. That cannot pass for `sand_avalanche`, and the
rulings in `snapshot-incremental-6-perf-tests` replaced it. Its text needs
amending (spurious at most 10%, digest invariance 100%, active ratio reported and
ratcheted); its 2 ms publish and draw criteria are also unverified.

Unverified:

- iPhone and other device performance; publish and draw timings are local
  proxies.
- A real-window launch and any input. The Release macOS app built, started
  headless, reached `cave-run`, captured one frame and quit.
- The cause by publish path. The goal asked for the spurious chunks to be
  attributed per path before the fix; no such measurement was recorded. The
  cause rests on the effect: separating waking from publishing took
  `sand_avalanche` from 14-15.8% spurious to at most 2.09%.
- The `SimBenchmark --digest` scene `cave_run_1024x512`: it stops at tick 261 on
  the base commit too (`bench-cave-run-1024-outcome`). The other eight digests
  match the base.
- Repainting a held brush onto a moving cell probably still publishes an
  unchanged chunk (read from the code, not measured). No test rewrites non-zero
  heat through `set()`.
