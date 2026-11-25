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

## Result

**Delivered** on branch `agent/simcore-layout-cleanup` from worktree `/Users/nora/Noirpx-worktrees/simcore-layout-cleanup`.

**Changes:**
- `scripts/simcore-layout.sh`: removed 6 false-positive exceptions (CaveWorldGenerator, BranchGenerator, MovementSteppers, Crawler, CreatureSpawn, AudioPlayback) from the exception list; retained SaveError, SpellFootprint, ExplosionConstants.
- Deleted `Sources/SimulationCore/Session/Crawler.swift`; folded its extension + `TickResult` + `advance` into `Sources/SimulationCore/Session/Creature.swift` (byte-identical move).
- Deleted `Sources/SimulationCore/Session/MovementSteppers.swift`; split 5 types into 5 new per-type files under `Session/`.
- Split 7 types from `Sources/SimulationCore/World/CaveWorldGenerator.swift` into 7 new per-type files under `World/`.
- Split 4 types from `Sources/SimulationCore/World/BranchGenerator.swift` into 4 new per-type files under `World/`.
- Moved `NoopAudioPlayback` from `AudioPlayback.swift` → `Session/NoopAudioPlayback.swift`.
- Moved `SplitMix64` from `CreatureSpawn.swift` → `Session/SplitMix64.swift` (doc comment removed to keep body byte-identical).
- 18 new source files added (untracked→tracked), 2 deleted, 7 modified.
- All moved type bodies verified byte-identical to `main` originals; no logic edits.

**Verification:**
- `sh scripts/simcore-layout.sh` → exit 0; negative-control file with 2 types → exit 1.
- `swift test --parallel -c release` → 872 tests pass (same count as baseline).
- `SimBenchmark --digest` (all 9 scenes) → digests match pre-change baseline exactly (verified by stashing changes, building clean HEAD, and comparing).
- `scripts/checks.sh --quick` → PASS (swift test, simcore-layout, edit-convention).
- macOS Release build (`xcodebuild -configuration Release`) → **BUILD SUCCEEDED**; app launched and ran; exited cleanly.

**Unverified dimensions:**
- iOS build / launch (not run; macOS only per current practice).
- `NOIRPX_SLOW_TESTS=1` exhaustive test tier (not run; default tier covers regression surface).
- `scripts/checks.sh --full` (runs slow tier + iOS; not run).
- Physical device performance (simulator / local macOS only).

**Note:** No `MARKETING_VERSION` change in branch; merge-goal.sh will set it on main.
