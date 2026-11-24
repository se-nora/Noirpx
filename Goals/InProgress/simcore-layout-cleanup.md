---
id: simcore-layout-cleanup
title: Restore one-type-per-file in the six SimulationCore files that regressed
status: inprogress
priority: 3
track: infra
depends: []
blocked-by: []
areas: [sim-engine, worldgen]
---

## Why

`scripts/simcore-layout.sh` fails on `main`:

```
FAIL: Sources/SimulationCore/World/CaveWorldGenerator.swift has        8 top-level type(s), expected 1
FAIL: Sources/SimulationCore/World/BranchGenerator.swift has        5 top-level type(s), expected 1
FAIL: Sources/SimulationCore/Session/MovementSteppers.swift has        5 top-level type(s), expected 1
FAIL: Sources/SimulationCore/Session/Crawler.swift has        0 top-level type(s), expected 1
FAIL: Sources/SimulationCore/Session/CreatureSpawn.swift has        2 top-level type(s), expected 1
FAIL: Sources/SimulationCore/Session/AudioPlayback.swift has        2 top-level type(s), expected 1
```

The layout check is a step in every mode of `scripts/checks.sh`, so this red gate
blocks the merge of every source-changing goal — including the new frame-budget
goals (`host-frame-telemetry`, `host-discovery-scan-fix`, `sim-chunk-storage-array`).
`merge-goal.sh` has no way to pass except `--checks none`, and using that
permanently is not acceptable.

## Scope

Pure moves inside `Sources/SimulationCore`, no logic or signature edits, honouring
the rule the script enforces (exactly one column-0 type declaration per file,
extension-only files count as zero):

- `World/CaveWorldGenerator.swift` (3272 lines, 8 types) → keep `CaveWorldGenerator`
  in the existing file; move `CaveBiomeDensity`, `CaveBiomeBand`, `CaveBiomeConfig`,
  `CaveChamber`, `CaveShaft`, `PlacementBudget` (internal) and `Rect` into
  `World/<TypeName>.swift`. `Rect` is only referenced from
  `CaveWorldGenerator.swift`, so `World/Rect.swift` is rule-compliant; do not
  rename or re-scope it.
- `World/BranchGenerator.swift` (626 lines, 5 types) → `BranchType`,
  `BranchPlacement`, `SealedPocket`, `DeterministicShuffler` (internal) each get
  their own file; `BranchGenerator` stays.
- `Session/MovementSteppers.swift` (242 lines, 5 types) → `HopperJump`,
  `CreatureMovementStepper`, `MovementStepperFactory`, `GroundWalkerStepper`,
  `HopperStepper` each get their own file. The file itself then has no type and is
  deleted.
- `Session/CreatureSpawn.swift` (2 types) → `SplitMix64` moves to
  `Session/SplitMix64.swift` (it is used by `SanctuaryWorldGenerator`,
  `SanctuaryShopGenerator`, `Simulation`, `PerkGenerator` and two test files);
  `CreatureSpawn` stays.
- `Session/AudioPlayback.swift` (2 types) → `NoopAudioPlayback` moves to
  `Session/NoopAudioPlayback.swift`; the `AudioPlayback` protocol stays.
- `Session/Crawler.swift` (0 top-level types — it is only `extension Creature`) →
  fold the crawler extension into `Session/Creature.swift` and delete
  `Crawler.swift`. If that file would exceed ~600 lines, instead give the crawler
  state machine a real top-level type of its own (for example the nested
  `Creature.TickResult` stays nested and a `Crawler` value type is introduced) —
  but that is a behaviour-preserving extraction, not a rewrite, and it must not
  change any public signature.

Use `git mv` where a file is renamed and plain new files where a type is split
out, so history follows the moves. Update any comment or doc that names a moved
file path.

## Acceptance

- `sh scripts/simcore-layout.sh` exits 0, and a deliberately broken sample
  (two column-0 types in one file) still makes it exit non-zero.
- `swift build` and `swift test --parallel -c release` are green with the same
  test count as before the change, and `SimBenchmark` digests for all six scenes
  are identical to the pre-change baseline.
- The diff contains only file moves, type relocations, and the import/visibility
  lines those moves require; no logic edits, no renamed public symbols, no access
  level changes.
- `scripts/checks.sh --quick` passes end to end (this is the point of the goal).
- macOS Release build and launch verified; no `MARKETING_VERSION` change in the
  branch.
