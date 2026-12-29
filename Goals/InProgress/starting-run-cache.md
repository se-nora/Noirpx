---
id: starting-run-cache
title: Generate caves faster by computing per-row values once
status: inprogress
priority: 5
track: tooling
depends: []
blocked-by: []
areas: [worldgen]
runner: claude
complexity: 3
---

## Why

The cave generator recomputes per-row values for every cell. Computing them
once per row saves CPU on every generated world without changing any world.
This is the first slice of the original goal; the world cache for the hosted
tests is `starting-run-cache-hosted`.

## Scope

File: `Sources/SimulationCore/World/CaveWorldGenerator.swift` only, in one
commit. In nine passes, `let info = bandInfo(for: gy, height: height)` moves
from the inner `gx` loop to the start of the `gy` row body, after any existing
row guard:

- water pools (`outerPool`), pitch/oil pockets (`outerPocket`), `placeGold`,
  `placeGunpowder`, `placeIce`, `placeSlime`, `placeAcid`, the lava pass
  (`outerLava`), `placeBlood`;
- in gunpowder, ice, slime, acid, lava and blood,
  `let mult = effectiveMultiplier(...)` moves too;
- the lava pass's dead `debugLavaReject` / `debugReject` are removed.

`placeMagicLiquid` already does this per row. The values are pure functions of
the row and the config, so output must not change by one cell. If `main` has
made one depend on the column, it stays in the inner loop and `## Result` says
so.

Out of scope: any cache code, the flat-array creature-spawning change from the
exploration (no clear gain), and any other change to sources, tests, scripts or
docs.

## Acceptance

- [ ] The hoist is its own commit and contains only `CaveWorldGenerator.swift`
      (`git show --stat`). Apart from `Goals/` and the delivery version bump,
      the branch changes no other file, and `StartingRunCache` appears nowhere
      under `Sources/` or `Tests/`.
- [ ] `grep` for `debugLavaReject|debugReject` in `Sources/` finds nothing.
- [ ] Identity check, old against new generator: 128x64 with 15 seeds, 256x128
      with 5, 512x256 with 2, 1024x512 with 1, each at levels 1 to 16 with the
      roster config, plus the default and collapsed-mine configs at level 1.
      Compare cells, spawn, goal, extents, vaults, structures, arena and
      pre-pass grid (Set and Dictionary contents sorted first). 0 of 414
      differ. Controls: old against old differs in 0, and an altered multiplier
      differs in more than 0. If `main` changes the generator before merge, the
      check is run again.
- [ ] `CaveRunTests`, `BiomeRegistryTests` and the scenario fingerprint test
      pass, and `Tests/ScenarioFingerprints/` is unchanged.
- [ ] `NOIRPX_WARNING_GATE=1 scripts/checks.sh <worktree> --quick` exits 0:
      macOS and iOS build with no new warning.
- [ ] The macOS app launches muted and starts a run as before; the instance is
      closed afterwards.
- [ ] CPU time per 1024x512 world before and after is in `## Result`, with the
      number of rounds, what was averaged and the machine load.
- [ ] `agent/starting-run-cache-wip` exists and holds the unfinished cache
      files.
- [ ] `Goals/Todo/starting-run-cache-hosted.md` is on the branch and
      `goalq.py validate --ref agent/starting-run-cache` passes.
- [ ] The merge gate's full checks pass.

No showcase scenario: a pure performance change with identical output.

## Result

The cave generator now looks up each row's band, and in six passes its material
multiplier, once per row instead of once per cell. Generated worlds are
unchanged and a 1024x512 world takes 73% less CPU time (about 3.7 times
faster). The world cache for the hosted tests is split off as
`starting-run-cache-hosted`; its unfinished code is on
`agent/starting-run-cache-wip`.

- CPU per 1024x512 world (process CPU, seed 99, mean of levels 1 to 8 after one
  warm-up, 3 rounds alternating old and new): 1357.5 ms before (1397.4, 1370.2,
  1304.8), 370.7 ms after (398.1, 355.0, 359.0). The machine was busy: 1-minute
  load 19 to 25, 15-minute load 112 to 118.
- Identity: 414 worlds, 0 differ. Old against old differs in 0, old against an
  altered multiplier in 390.
- Focused suites: XCTest 64 passed, 2 slow-tier tests skipped; Swift Testing 33
  passed. Fingerprints unchanged.
- `checks.sh --quick` with the warning gate: exit 0, XCTest 5180 passed and 61
  skipped, Swift Testing 67; macOS and iOS builds add no warning.
- Release app, headless, muted through `NOIRPX_MUTED=1` (the headless launcher
  takes no `--muted`): a new cave run started; the instance was stopped.

Not verified: iPhone performance; a windowed launch; boss arenas, because only
2 of 46 boss-arena cases produced an arena and both have identical cells. Still
computed per cell, outside this scope: the pool and pocket limits, the divisor
calls, and the pitch and gold-nugget multipliers.
