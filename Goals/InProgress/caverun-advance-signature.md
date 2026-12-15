---
id: caverun-advance-signature
title: Change CaveRun.advance signature to take InputSnapshot
status: inprogress
priority: 44
complexity: 4
track: core
depends: [input-snapshot-contract]
blocked-by: []
areas: [simulation-core, sim-engine]
runner: claude
group: input-controls-core
---

## Why

`CaveRun.advance` currently takes `(horizontal: Int, jump: Bool, heldJump: Bool, activeChunks:)`. It must be changed to take `InputSnapshot` to match the unified input contract. This is a breaking change for the simulation API.

## Scope

Modify `Sources/SimulationCore/Session/CaveRun.swift`:

1. **Change `advance` signature**:
   ```swift
   public mutating func advance(
       input: InputSnapshot,
       activeChunks: ChunkRegion? = nil
   ) throws
   ```

2. **Unpack snapshot inside**:
   ```swift
   let horizontal = Int(input.horizontal)  // −1, 0, 1
   let jump = input.jump
   let heldJump = input.heldJump
   // Pass to FixtureCharacter.advance unchanged
   try character.advance(
       snapshot: simulation.snapshot,
       horizontal: horizontal,
       jump: jump,
       heldJump: heldJump
   )
   ```

3. **Update all call sites** (only `SimulationWorker.advanceRun` after previous slice):
   - Already handled by `simulation-worker-input` slice

4. **Document replay compatibility**:
   - Add comment: "InputSnapshot-based advance; replays from prior format incompatible."
   - No automatic migration; documented in CHANGELOG.md

## Acceptance

- `CaveRun.advance` compiles with new signature taking `InputSnapshot`
- `FixtureCharacter.advance` still called with `horizontal: Int, jump: Bool, heldJump: Bool`
- `input.horizontal: Int8` correctly maps to `horizontal: Int` (−1, 0, 1)
- `input.jump` used for jump edge, `input.heldJump` for held jump (levitation)
- All existing `CaveRunTests` pass with updated calls
- Unit test: `testCharacterAdvance` with various `horizontal` values from snapshot
- Replay compatibility note documented in `INTERFACES.md`