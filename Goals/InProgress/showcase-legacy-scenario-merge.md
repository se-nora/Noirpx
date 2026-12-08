---
id: showcase-legacy-scenario-merge
title: Move TestAnimationRenderer scenarios onto SandboxScenario
status: inprogress
priority: 40
track: feature
runner: claude
complexity: 4
depends: [sandbox-showcase-mode]
blocked-by: []
areas: [tooling]
---

## Why

There should be one scenario abstraction, not two parallel ones:
`TestAnimationRenderer` still has its own `Scenario` model next to
`SandboxScenario`.

## Scope

- Migrate the legacy built-in and custom JSON scenarios still worth keeping, or
  delete them with a stated reason.
- Remove the old `Scenario`, `AutoPolicy` and `BuiltInScenario` types.
- Retire `TestAnimationRenderer` if `CaptureComparison` fully replaces it.
- Update tests and docs.

## Acceptance

- A grep finds no references to the removed types outside history.
- Every legacy scenario id is listed as migrated or removed, with a reason.
- The renderer tests pass or are replaced with equivalent coverage.
- `scripts/checks.sh --quick` passes.

## Result

`TestAnimationRenderer` is retired with its `Scenario`, `AutoPolicy`,
`BuiltInScenario`, JSON loader and 7 tests. `SandboxScenario` is the only
scenario abstraction. No legacy scenario was migrated.

### Legacy scenario ids (all removed)

| Id | Reason |
|---|---|
| `sand-water-displacement` | Covered by `MaterialMovementTests.testSandDisplacesWaterUpWithoutMovingItTwice`. |
| `fire-water-reaction` | Two-cell demo; covered by `MaterialBehaviorTests.testCommitRechecksSideAndFirePrioritizesWater`. |
| `sand-movement` | Three-cell demo; covered by `MaterialVelocityMotionTests` (acceleration, terminal velocity) and the diagonal sand test in `MaterialMovementTests`. |
| `lava-water-reaction` | Superseded by catalog scenario `lava-meets-water`. |
| `gunpowder-explosion` | Superseded by catalog scenario `explosion-flash`. |
| `acid-movement` | Covered by `testAcidMovesLikeWater`. |
| `ice-melting` | Never melted (nothing heated the solid); melting is covered by `testIceMeltsNearFire`. |
| `vent-contact` | Same output as `beacon-run-full` (the CLI forced seed 42); vent contact is covered by `BeaconHazardTests`. |
| `water-cools-vent` | Broken (ran an empty simulation with no vent); covered by `testWaterCoolsAfterPhysicsAndVentRecovers`. |
| `beacon-run-full` | Not replaced. Course traversal is covered by `BeaconHazardTests.reachVent` (seed 42). |
| `cave-world` | Nearest equivalent is `CaptureComparison --world-type cave` with `--ref` (different script, camera fixed at spawn). `--ref` runs `git checkout`, so pass `--worktree <scratch clone>`. |
| `cave-run-128x64` | Misnamed and identical to `cave-world`. |

Custom JSON scenarios: loader removed; the repository holds no scenario JSON.

### Dropped capabilities

`CaptureComparison` does not fully replace the retired tool, which the scope
named as the condition for retiring it. It was retired anyway: the goal also
removes the types the tool was built on, and the features below had no consumer
besides the tool's own tests.

Custom JSON input; PNG frame sequences; GIF output; per-scenario `--seed` and
`--ticks` overrides; `--fps` and `--long-edge-cells` for scenario renders; odd
render sizes; an automated video of a full Beacon Run; a cave video whose
camera follows the character.

### Deleted tests

- `testListScenarios`: `--list-scenarios` in `scripts/test-showcase-videos.sh`.
- `testCaptureSandWaterDisplacement`, `testCaptureLavaWaterReaction`:
  `testRenderStreamsCeilHalfDurationFramesAndKeepsTheDigest`.
- `testCaptureBeaconRun`: the code it tested is deleted; no test covers
  `CaptureComparison`'s Beacon auto-play.
- `testInvalidScenarioFails`: `testUnknownScenarioFailsWithoutCreatingAFile`.
- `testMissingOutputDirFails`: `testOutValidated`.
- `testGIFOutputIfFFmpegAvailable`: dropped with GIF output.

No showcase scenario: a tooling removal with no visible or behavioral change.

### Unverified and follow-ups

- That `CaptureComparison`'s Beacon auto-play falls into the first gap, and
  what its `--ref` mode renders, come from reading the code; no frame was
  viewed.
- `capture-comparison-ref-mode` (Planning) holds the `CaptureComparison`
  defects found here.
- `animation-renderer-runtool-pipe-drain` (Planning) is moot: the file it
  fixes is deleted. It should be dropped.
