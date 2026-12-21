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

## Result

`StreamedRun.advance(input:residency:)` now holds the one streamed-run tick. The old `advance(horizontal:jump:heldJump:residency:)` only builds a `CharacterInput` and calls it, so existing callers (including `StreamedSandboxRunner`) are unchanged by design. Behaviour is unchanged: `CharacterInput` clamps `horizontal` to -1...1 and the character reads only its sign. `docs/interfaces/world-streaming.md` and `PLAN.md` say so.

`StreamedRunInputTests` runs both entry points for 60 ticks and compares them every tick (1.253 s in Release).

Checks before delivery: focused suites 27/27 passed; `NOIRPX_WARNING_GATE=1 scripts/checks.sh <worktree> --quick` exit 0 (4310 XCTest passed, 49 skipped; 65 Swift Testing passed; warning baseline unchanged). QA skipped: no visual, host, audio, input, platform or asset area or path, and review plus test give command evidence for every criterion.

No showcase scenario: a pure refactor with no visible or behavioural change. The conditional edit to `simulation-worker-input` was not needed, because that goal is already merged.

Unverified: the app was not launched; the forwarder was not mutated to prove the test fails when a field is dropped; the script has `jump` only together with `heldJump`; performance and physical devices were not measured.
