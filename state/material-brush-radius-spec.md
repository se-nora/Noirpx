# Spec: material-brush-radius — Adjustable pen radius for material painting

## Goal
Replace the single-cell paint (one cell per tick at the cursor) with an adjustable pen radius (default 1), shared by mouse and touch painting including erase. Deterministic footprint, clipped to world bounds, enqueued through the existing command path, no digest change.

## Architecture decision
The radius is host-owned input state. The simulation only receives `[SimulationCommand]` per tick — one per footprint cell. This keeps the simulation core independent of UI/input/wall-clock timing and adds no new simulation rule.

## Files changed

### 1. Sources/GamePresentation/HeldInput.swift
Add `brushRadius: Int` (default 1, clamped 1…10). `paintThisTick(material:)` returns `[(CellPosition, Material)]` with one entry per footprint cell, centered on `paintCell`, built via `BrushFootprint.cells(center:radius:)` (stable sorted order: y then x), clipped to `Simulation.coordinateBounds`, deduped.

New public type `BrushFootprint`:
- `static func cells(center: CellPosition, radius: Int) -> [CellPosition]` — centered square footprint using Chebyshev distance (`max(|dx|,|dy|) < radius`), sorted by (y, x), deduped.
  - Radius 1 → `[center]` (1 cell, identical to today)
  - Radius 2 → 3×3 = 9 cells
  - Radius 3 → 5×5 = 25 cells
  - Radius N → (2N−1)² cells
- Clipping: `Simulation.coordinateBounds` only. No active-chunks filtering in the footprint; the cursor (`paintCell`) is always within active chunks (viewport-mapped), so edge cells may extend outside viewport but stay within coordinate bounds.
- Deduplication: `Set<CellPosition>` eliminates any duplicates.

`HeldInput` gains `setBrushRadius(_:)` and `brushRadius` (getter). `paintThisTick(material:)` maps each footprint cell to `(cell, material)`.

### 2. Sources/GamePresentation/DisplayListState.swift
Add `public let brushRadius: Int` to `DisplayListState` (in the Brush/wand section next to `selectedMaterial`). Thread through `init(...)` with a default of 1.

### 3. Sources/GamePresentation/HUDLayout.swift
Append radius to the bottom material pill text: `"Erase R3"` / `"Sand R3"` when radius > 1; plain `"Erase"`/`"Sand"` when radius == 1. The pill's hit region stays `.selectErase`/`.selectMaterial(mat)` unchanged.

### 4. AppleHost/GameModel.swift
- `paint(_ position:)` stays single-cell (used by direct call sites like touch tap).
- In the tick loop (`advance`), `heldInput.paintThisTick(material: selectedMaterial)` already returns multiple cells when radius > 1; the loop body enqueues each via `run.paint(material, at: cell)` — unchanged.
- Add `brushRadius` to the `DisplayListState` construction (read from `heldInput.brushRadius`).
- `@Published var brushRadius: Int = 1` exposed for SwiftUI HostView text display.

### 5. AppleHost/InputMetalView_macOS.swift + InputMetalView_iOS.swift
- macOS: key down `-` (keyCode 27) decrements radius, `=` (keyCode 24) increments radius (clamp 1…10), reported via `onBrushRadiusChanged?(Int)`.
- iOS: no brush-radius controls in v1 (the scope mentioned "a compact touch affordance" but acceptance only requires keys + HUD; deferred to follow-up).
- Note: `[` (33) and `]` (30) were already bound to wand slot cycling; `-`/`=` chosen to avoid conflict.

### 6. Sources/SimulationCore/Session/CaveRun.swift / BeaconRun.swift
- `BeaconRun.paint` already had blocking-material body guard for character and warden.
- `CaveRun.paint` gains the same character-body guard: `guard !(material.blocksCharacter && character.contains(position))`. No warden in CaveRun.
- Both enqueue one command per cell via `simulation.enqueue`. No batch API needed; the host iterates the footprint.

### Determinism
Footprint sorted by (y, x); commands enqueued in that order; RNG consumption unchanged (painting doesn't consume RNG). `digestVersion` unchanged.

## Contract impact
- `HeldInput.paintThisTick` now returns multiple cells (backward compatible: radius 1 → single cell, identical).
- `CaveRun.paint` gains blocking-material/body guard (matches BeaconRun).
- `DisplayListState.brushRadius` added (additive, default 1).

## Tests added (all in `Tests/`)
- `BrushFootprintTests`: radius 1 → [center]; radius 2 → 9 cells (Chebyshev 3×3); sorting stable; clipping at coordinateBounds; dedupe; radius 0 treated as 1.
- `BrushRadiusTests` (SimulationCoreTests): deterministic replay (same input sequence incl. radius changes → same snapshot); radius 1 identical to single-cell paint; blocking-material not painted into character body.
- `HUDBrushRadiusTests`: pill text shows radius suffix when > 1; no suffix at 1; erase shows "Erase R3"; casting suffix combines.

## Rollback
Revert `HeldInput.brushRadius`/`paintThisTick` to single cell; `CaveRun.paint` guard optional revert; remove `DisplayListState.brushRadius` and HUD pill radius text; remove macOS key bindings.

## Risks
- Large radius (~10 → ~361 cells/tick) tick budget; `Simulation.maxSpellCommandsPerTick = 148` caps spell commands but paint commands have no per-tick limit (they share the same buffer; if paint exceeds budget, spells are truncated first then paints). Document typical radius ≤ 5.
- `CaveRun.paint` body guard is a slight behavior tightening (was unguarded).
- iOS touch affordance deferred; macOS keys only in v1.