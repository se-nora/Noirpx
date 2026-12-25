---
id: streamed-pocket-tick-cost
title: Stop resting slime and ice from allocating every tick
status: inprogress
priority: 25
complexity: 6
track: perf
depends: []
blocked-by: []
areas: [sim-engine]
runner: claude
---

## Why

`streamed-band-pocket-density` raises streamed pocket density so each band's
pockets show at its gallery start. Its delivery fails the snapshot churn guard:
streamed `retention=app` allocates 366,017 bytes per tick against a budget of
86,684 (`main`: 79,597). The pass that hit it reports that resting slime and ice
cells build temporary arrays every tick; the allocation sites are not yet
confirmed.

## Scope

- Confirm where the per-tick allocations come from, using the terrain of branch
  `agent/streamed-band-pocket-density` as the reproduction. If slime and ice are
  not the cause, record the real one and fix that.
- Remove the per-tick allocation for cells that do not change, without changing
  simulation results.
- Out of scope: the pocket density itself, and the instruction-count rise
  (`streaming-window-instruction-attribution`).

## Acceptance

- A test on this goal's branch shows that resting slime and resting ice add no
  per-tick allocations.
- With this change applied to the pocket-density terrain, `SimBenchmark
  --snapshot-churn` streamed `retention=app` is at or below 86,684 bytes per
  tick, budget unchanged; record the before and after figures.
- `SimBenchmark --digest` is unchanged and no replay golden is re-recorded.

## Result

Resting slime and ice no longer allocate memory every tick. A tick over a cup
filled with resting slime or ice now allocates exactly as much as a tick over
the same cup filled with stone. Simulation results are unchanged.

The cause was confirmed by recording every allocation site. Most of the memory
was temporary lists of possible move targets, built for every moving material
and not only for slime and ice. The rest came from one-element result lists for
cells that stay in place, temporary collections used when a move is applied, and
buffers rebuilt on every material pass. The first two no longer use the heap for
a cell that cannot move; the other two are kept and reused between ticks.

Snapshot churn, `retention=app`, bytes per tick. "Before" is `main` at
443c809bf; "after" is this branch on `main` at c33d95b28. Budgets are unchanged.

| Scene | Before | After | Budget |
| --- | --- | --- | --- |
| streamed, denser pocket terrain | 333,229-333,357 (fail) | 43,770 (pass) | 50,463 |
| streamed | 46,701-46,771 | 38,525 | 50,463 |
| cave | 136,735-136,813 | 59,337 | 142,452 |

The 86,684 budget and the 366,017 figure in this file are older. The current
streamed budget is 50,463, and this goal was judged against that.

The denser pocket terrain was applied only locally for the measurement and is
not part of this delivery. `streamed-band-pocket-density` delivers it.

With that terrain, 10,069 of the remaining bytes per tick are in the simulation
engine, mostly target lists for cells that can move. The other 33,688 are
elsewhere; the largest sites are `ViewportTracker.update` (8,832), the
character's body-cell set (7,200) and `StreamedCreatures.removeCreatures`
(4,480).

Checks: all `SimBenchmark --digest` values match `main`, and no replay golden or
scenario fingerprint was re-recorded. New tests pin every tick of a slime and
ice scene and of a powder and steam scene on 1, 2 and 4 workers, using values
recorded from unmodified `main`. In `SimBenchmark --phased` the median
instruction count is at most 0.94 times that of `main` in every scene.

Not verified:

- The replay gate, the ThreadSanitizer gate, the full unit suite, the digest
  comparison, the instruction counts and the warning gate ran before the last
  update from `main`. After it, the new tests, the streamed run golden tests and
  the churn budgets were run again and passed.
- No claim about tick time: the times were recorded on a loaded machine.
  Nothing was measured on an iPhone. The denser terrain's effect on tick time
  should be measured on an idle machine when it is delivered.
- The peak memory held by the reused buffers was not measured.
- A resting cell next to a chunk that does not exist yet may still allocate. The
  tests do not cover that case.

No showcase scenario: this is a performance change with nothing new to see.
