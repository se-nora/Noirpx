---
id: simulation-worker-input
title: Update SimulationWorker to use InputSnapshot
status: inprogress
priority: 44
complexity: 5
track: core
depends: [input-slot-migration, caverun-advance-signature]
blocked-by: []
areas: [simulation-worker]
runner: claude
group: input-controls-core
---

## Why

`SimulationWorker` currently reads `InputPayload` from `InputSlot` and extracts individual fields to pass to `CaveRun.advance`. It must be updated to read `InputSnapshot` and extract the new fields (`horizontal`, `jump`, `heldJump`).

## Scope

Modify `AppleHost/SimulationWorker.swift` (add `import InputAdapters`):

1. **Update `writeInput`**:
   - Change signature from `writeInput(_ payload: InputPayload)` to `writeInput(_ snapshot: InputSnapshot)`
   - Store snapshot in `InputSlot` (via `inputSlot.write(snapshot)`)

2. **Update `advanceRun`**:
   - Read snapshot: `let snapshot = inputSlot.read()`
   - Consume transient: `let payload = inputSlot.consumeTransient()` (returns snapshot with one-shots cleared)
   - Take the movement fields through the bridge, which clamps `horizontal`:
     ```swift
     let movement = snapshot.characterInput  // CharacterInput
     ```
   - Cave run: call `run.advance(input: movement, activeChunks: activeChunks)`
   - Streamed run: call `StreamedRun.advance(horizontal: movement.horizontal, jump: movement.jump, heldJump: movement.heldJump, residency:)`
   - Process non-movement commands from `payload`:
     - `paintClicks` → send to world as paint commands
     - `fluidActions` → send to world as fluid actions
     - `wandSlotDelta` → update wand controller
     - `craftingActions` → process crafting
     - `runControl` → handle restart/new run/level exit (before tick)

3. **Process held paint/cast**:
   - `payload.paintHeld` + `payload.paintCell` + `payload.brushRadius` + `payload.selectedMaterial` → continuous paint
   - `payload.castHeld` + `payload.castAim` → wand cast sequence

## Acceptance

- `SimulationWorker` compiles with new `InputSnapshot` types
- `writeInput(_: InputSnapshot)` stores snapshot in `InputSlot`
- `advanceRun()` forwards `snapshot.characterInput` (to `CaveRun.advance(input:activeChunks:)`, and its fields to `StreamedRun.advance`) and never converts or clamps `horizontal` itself
- Non-movement commands still processed (paint, fluid, wand, crafting, run control)
- Unit test: Mock `InputAdapter` → verify `writeInput` → `advanceRun` extracts correct fields
- No regression in tick time (p95 < 8ms)

## Result

SimulationWorker now takes InputSnapshot. `writeInput(_ snapshot: InputSnapshot)` stores it in InputSlot; `advanceRun` and `advanceStreamedRun` consume the slot once per tick, forward `snapshot.characterInput` to `CaveRun.advance(input:activeChunks:)` and its fields to `StreamedRun.advance`, and build held input (`HeldInput(snapshot:)`), cast aim and brush selection from the same snapshot. The worker never converts or clamps `horizontal` itself (CharacterInput's init does; verified by diff and grep). No InputPayload remains in SimulationWorker; the bridge (`InputPayload(snapshot:)`, `payload.snapshot`, `HeldInput(snapshot:)`) stays in AppleHost/InputSlot.swift marked `// Legacy bridge: remove in remove-inputpayload-shim.` The branch was merged with main (replay-recorder 0.365.0) before delivery; `recordReplayTick(input)` takes the consumed snapshot. New tests: AppleHostTests/SimulationWorkerInputTests.swift (7 tests); 128 hosted tests on 9 suites, 0 failures; `NOIRPX_WARNING_GATE=1 scripts/checks.sh --quick` EXIT 0 at HEAD 560ca768c; ScenarioFingerprints unchanged. Code review: APPROVE (twice, including after the merge). PO: ACCEPT WITH FOLLOW-UP.

Scope narrowing: the goal's text asked the worker to process paint, fluid, wand, crafting and run-control from the snapshot. The previous slice kept the SimulationCommand queue authoritative for these because no caller fills the snapshot arrays (`paintClicks`, `paintStrokes`, `fluidActions`, `craftingActions`, `wandSlotDelta`, `runControl`); reading them would double-apply. The worker therefore deliberately ignores those arrays (documented on `writeInput` and in docs/interfaces/host-and-input.md, pinned by the negative test `testWorkerDoesNotApplySnapshotArrays`), and those actions keep working through the queue. The remaining work is the follow-up goal worker-snapshot-one-shots (Goals/Planning).

Showcase: exempt, host-internal refactor with no visible change.

Unverified dimensions:

- p95 tick time (< 8 ms) not measured. Diff argument only: the timed region (`tickStartUs` to the end of `run.advance`) is unchanged apart from the signature landed by caverun-advance-signature, and per-tick work outside it got smaller (InputPayload wrapper gone). Not a measurement; no iPhone evidence.
- Visual check recorded UNVERIFIED (code 08a64d58e868, merged HEAD 560ca768c). A headless cave run showed walking right and left, jumping, and a held right-mouse cast (jet and cooldown); PNGs in build/launch/simulation-worker-input-run2/. Held paint was not driven live; only PaintStrokeWorkerTests and SandboxWorkerTests cover it. The mana drop is not visible in the capture.
- No mock InputAdapter was used; tests feed raw InputSnapshots (the worker boundary). The adapter-to-worker path belongs to gamemodel-adapter.
- Raw out-of-range horizontal tests are characterization tests of CharacterInput's clamp; the "worker never clamps" rule is proven by diff and grep only.
- Fluid, wand-slot and crafting command paths are covered only by existing suites, no new tests.
- No iOS Simulator runtime check (built only in the quick gate); the --full checks are run by merge-goal.sh at delivery.
- Snapshot one-shot arrays grow in InputSlot while the worker is paused and nothing drains them; lock-hold time with filled arrays is unmeasured (carried into worker-snapshot-one-shots).
- One stale comment on `bridged(_:)` at AppleHostTests/InputSlotTests.swift:54 is left in place; it sits in bridge tests that remove-inputpayload-shim deletes.
