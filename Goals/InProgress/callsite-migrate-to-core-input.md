---
id: callsite-migrate-to-core-input
title: Migrate run advance call sites to CharacterInput and delete the forwarders
status: inprogress
priority: 70
complexity: 4
track: infra
depends: [streamedrun-advance-input, simulation-worker-input]
blocked-by: []
areas: [simulation-core, sim-engine, streaming, sandbox-scenarios, game-presentation]
runner: claude
group: input-controls-core
---

## Why

The loose `advance(horizontal:jump:heldJump:)` forwarders are a second path kept only so call sites compile. Deleting them leaves one input shape and removes the "way back" item in PLAN.md "Movement input boundary".

## Scope

Rewrite every `.advance(horizontal:jump:heldJump:...)` call on `CaveRun` and `StreamedRun` in `Sources/` and `Tests/` (about 575 sites in SandboxScenarios, SimBenchmark, CaptureComparison, HUDRender, SimulationCoreTests, GamePresentationTests, HUDRenderTests and SandboxScenariosTests) to `advance(input: CharacterInput(...), ...)`, then delete both forwarders. BeaconRun is included only if `beaconrun-advance-input` has merged; otherwise its forwarder stays and the goal says so. Rewrite the PLAN.md "Movement input boundary" bullet and the `docs/interfaces` entries to describe the single entry point as the current state. Mechanical only: no input values, tick counts or scripts change.

## Acceptance

- `grep -rnE "\.advance\(horizontal:" Sources Tests AppleHost` returns no `CaveRun` or `StreamedRun` hits (any remaining BeaconRun hits are listed in `## Result`), and the forwarders are gone from `CaveRun.swift` and `StreamedRun.swift`.
- `Tests/ScenarioFingerprints` unchanged; `SnapshotDigestPinTests` and the slow replay tier with `NOIRPX_SLOW_TESTS=1` pass.
- `NOIRPX_WARNING_GATE=1 scripts/checks.sh <worktree> --quick` exits 0.
- The cross-layer grep for `advance(horizontal:` across `docs/` and `PLAN.md` finds only cutover records.
