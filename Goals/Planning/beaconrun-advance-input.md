---
id: beaconrun-advance-input
title: BeaconRun.advance takes the core CharacterInput plus pulse
status: planning
priority: 80
complexity: 2
track: core
depends: [caverun-advance-signature]
blocked-by: []
areas: [simulation-core, beacon-run]
runner: claude
---

## Why

BeaconRun is the last core run that takes loose movement values; moving it to `CharacterInput` leaves one movement input shape in the core before the legacy forwarders are deleted. It has no app consumer (only CaptureComparison, SaveCodec and BeaconRunSession use it), so this is consistency only.

## Scope

In `Sources/SimulationCore/Session/BeaconRun.swift`, add `public mutating func advance(input: CharacterInput, pulse: Bool = false, activeChunks: ChunkRegion? = nil) throws` as the one implementation and keep `advance(horizontal:jump:pulse:activeChunks:)` as a forwarder. `pulse` stays a separate parameter: it is a run action, not character movement, and `InputSnapshot` has no pulse field. BeaconRun does not pass `heldJump` to the character today; keep that, and state it in `docs/interfaces/beacon-run.md`. The app does not run BeaconRun, so there is no host change.

## Acceptance

- A tick-for-tick test shows `advance(input:pulse:)` and the forwarder give equal snapshot digest, character and outcome for one seed, over a script with out-of-range horizontal values, a jump and a pulse.
- A test named `testAdvance_input_doesNotForwardHeldJump` shows that `heldJump: true` and `heldJump: false` give identical records.
- `BeaconRunTests`, `BeaconPulseTests` and `BeaconHazardTests` pass; `Tests/ScenarioFingerprints` unchanged; `NOIRPX_WARNING_GATE=1 scripts/checks.sh <worktree> --quick` exits 0.
