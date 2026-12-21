---
id: streamedrun-advance-input
title: StreamedRun.advance takes the core CharacterInput
status: inprogress
priority: 45
complexity: 3
track: core
depends: [caverun-advance-signature]
blocked-by: []
areas: [simulation-core, streaming]
runner: claude
group: input-controls-core
---

## Why

The streamed run is the app's other movement entry point and still takes loose `horizontal`/`jump`/`heldJump` values, so the core has two input shapes for one character.

## Scope

In `Sources/SimulationCore/Session/StreamedRun.swift`, add `@discardableResult public mutating func advance(input: CharacterInput, residency: (CellPosition) -> Residency) throws -> StreamedWorld.StepReport` as the one implementation, passing `input.horizontal`, `input.jump` and `input.heldJump` to `FixtureCharacter.advance`. Keep `advance(horizontal:jump:heldJump:residency:)` as a one-line forwarder that builds `CharacterInput`, so existing call sites compile unchanged. Update `docs/interfaces/world-streaming.md` to show both entry points and the clamp. If `simulation-worker-input` is still in Todo when this lands, change its streamed-run Scope line to `run.advance(input: movement, residency:)`. AppleHost, call-site migration and BeaconRun are out of scope.

## Acceptance

- A tick-for-tick test advances two `StreamedRun`s from the same seed and start, one through `advance(input:residency:)` and one through the forwarder. The script includes horizontal values outside -1...1, a jump press and held jump, and the test asserts equal per-tick snapshot digest, character, vitals and returned `StepReport`. It also asserts the script actually moved the character, made it airborne and drained levitation energy.
- `StreamedRunTests`, `StreamedRunReplayTests` and `ScenarioFingerprintTests` pass with `Tests/ScenarioFingerprints` unchanged.
- `NOIRPX_WARNING_GATE=1 scripts/checks.sh <worktree> --quick` exits 0.
