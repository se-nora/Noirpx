---
id: simulation-worker-input
title: Update SimulationWorker to use InputSnapshot
status: todo
priority: 44
track: core
depends: [input-slot-migration]
blocked-by: []
areas: [simulation-worker]
group: input-controls-core
---

## Why

`SimulationWorker` currently reads `InputPayload` from `InputSlot` and extracts individual fields to pass to `CaveRun.advance`. It must be updated to read `InputSnapshot` and extract the new fields (`moveX`, `jumpPressed`, `jumpHeld`).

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
     let horizontal = Int(snapshot.moveX)  // −1, 0, 1
     let jumpPressed = snapshot.jumpPressed
     let jumpHeld = snapshot.jumpHeld
     ```
   - Call `run.advance(horizontal: horizontal, jump: jumpPressed, heldJump: jumpHeld, activeChunks: activeChunks)`
   - Process `payload.runControl`, `payload.paintCommands`, `payload.fluidActions`, etc. as before (worker-side command handling)

3. **Process non-movement commands**:
   - `paintCommands` → send to world as paint commands
   - `fluidActions` → send to world as fluid actions
   - `wandSlotDelta` / `wandMaterialDelta` → update wand controller
   - `craftingActions` → process crafting
   - `runControl` → handle restart/new run/level exit

## Acceptance

- `SimulationWorker` compiles with new `InputSnapshot` types
- `writeInput(_: InputSnapshot)` stores snapshot in `InputSlot`
- `advanceRun()` extracts `moveX`, `jumpPressed`, `jumpHeld` correctly
- `horizontal = Int(snapshot.moveX)` maps −1→−1, 0→0, 1→1
- Non-movement commands still processed (paint, fluid, wand, crafting, run control)
- Unit test: Mock `InputAdapter` → verify `writeInput` → `advanceRun` extracts correct fields
- No regression in tick time (p95 < 8ms)