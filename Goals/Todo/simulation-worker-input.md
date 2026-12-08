---
id: simulation-worker-input
title: Update SimulationWorker to use InputSnapshot
status: todo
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

Modify `AppleHost/SimulationWorker.swift`:

1. **Update `writeInput`**:
   - Change signature from `writeInput(_ payload: InputPayload)` to `writeInput(_ snapshot: InputSnapshot)`
   - Store snapshot in `InputSlot` (via `inputSlot.write(snapshot)`)

2. **Update `advanceRun`**:
   - Read snapshot: `let snapshot = inputSlot.read()`
   - Consume transient: `let payload = inputSlot.consumeTransient()` (returns snapshot with one-shots cleared)
   - Extract fields for `CaveRun.advance`:
     ```swift
     let horizontal = Int(snapshot.horizontal)  // −1, 0, 1
     let jump = snapshot.jump
     let heldJump = snapshot.heldJump
     ```
   - Call `run.advance(input: snapshot, activeChunks: activeChunks)` (new signature)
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
- `advanceRun()` extracts `horizontal`, `jump`, `heldJump` correctly
- `horizontal = Int(snapshot.horizontal)` maps −1→−1, 0→0, 1→1
- Non-movement commands still processed (paint, fluid, wand, crafting, run control)
- Unit test: Mock `InputAdapter` → verify `writeInput` → `advanceRun` extracts correct fields
- No regression in tick time (p95 < 8ms)