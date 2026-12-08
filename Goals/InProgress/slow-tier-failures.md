---
id: slow-tier-failures
title: The slow-tier tests that fail on main pass again
status: inprogress
priority: 1
complexity: 7
track: infra
depends: []
blocked-by: []
areas: [worldgen, sim-engine, test]
runner: claude
---

## Why

`main` is not stable: with `NOIRPX_SLOW_TESTS=1` four tests fail at d810eeb3.
Merge checks never ran the slow tier, so the breakage landed unnoticed. The
`merge-checks-run-all` goal cannot merge until they pass.

## Scope

Failures measured 2026-12-07 (`scripts/run-unit-tests.py -c release`):

- `CaveWorldGenTests/testSpawnContractMatrix`: spawn body cells are solid
  (for example x -111..-108, y 48).
- `CaveSpawnReplayTests/testLiveReplayAllSeedsAndSizes`: body overlap at tick 1
  (256x128 seeds 24, 29, 60; 128x64 seeds 9, 55), no descent (256x128 seed 41,
  128x64 seed 25), harmful body at tick 107 (256x128 seed 64).
- `CaveSpawnReplayTests/testLiveReplayRep_64_256x128`: the same seed 64 harm.
- `IncrementalSnapshotTests/testDirtyChunkPrecisionSlowTier`: `cave_run`
  seed 123 leaves `.playing` at tick 171.

Find each root cause and fix it. Do not swap seeds, loosen assertions, skip
tests or move them to a tier that does not run. If a test's contract is truly
obsolete, name the commit that changed the intended behaviour.

## Acceptance

- `NOIRPX_SLOW_TESTS=1 python3 scripts/run-unit-tests.py -c release` exits 0.
- `scripts/checks.sh <worktree> --full` passes and the macOS app launches.
- `## Result` names each root cause.

## Result

Three root causes; no test was loosened, skipped, re-seeded or moved.

1. **Rock written into the spawn room** (contract matrix, body overlap at tick 1,
   no descent). `sealHazards` walled around lava cells the spawn template had
   already removed. It now seals only cells that are still lava.
2. **Unbounded drop below the spawn shaft** (seed 64 fell into lava; `cave_run`
   seed 123 died at tick 171 once fall damage `25b9ff07` made the drop lethal).
   A shaft opening into a cavern now lands on a rock floor one body height below
   it; hazards between the two turn to rock; vaults keep their cells.
3. **Unchanged chunks published as dirty** (precision gate: 11.9% spurious for
   `cave_run` seed 123, exposed once the run survived 1000 ticks). The edge wake
   tested a chunk's accumulated dirty rect, so a neighbour with acting cells was
   republished by every later write in that chunk. A neighbour is now published
   only when the write is next to the shared boundary; spurious fraction 0.18%.
   Simulation behaviour and digests do not depend on this.

Behaviour change: stepping off the spawn pad into a cavern costs health instead
of possibly killing. Three golden digests moved with the generated worlds (they
pass with the previous generator). The digest version stays: saves carry cells.

No showcase scenario: scenarios build authored worlds, and the visible change is
in cave generation.

Verification (2026-12-08): `scripts/checks.sh <worktree> --full` exits 0, the
replay cross-check passes and the macOS app builds, launches and closes. The
slow tier does **not** exit 0 from the delivering session: 2096 passed, 3
skipped, and 3 wall-clock budgets failed. The two streamed-descent budgets pass
when run serially. `testTenThousandTicksFireOverOilCompletes` (< 45 s) does
not: that session is confined to background priority, and the test takes 67-69 s
there with the previous engine and 68-69 s with this one (alternating runs). It
has not been observed at normal priority.
