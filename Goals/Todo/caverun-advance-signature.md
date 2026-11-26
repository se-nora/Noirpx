---
id: caverun-advance-signature
title: Change CaveRun.advance signature to use moveX/jumpPressed/jumpHeld
status: todo
priority: 44
track: core
depends: [simulation-worker-input]
blocked-by: []
areas: [simulation-core]
group: input-controls-core
---

## Why

`CaveRun.advance` currently takes `(horizontal: Int, jump: Bool, heldJump: Bool, activeChunks:)`. It must be changed to `(moveX: Int8, jumpPressed: Bool, jumpHeld: Bool, activeChunks:)` to match the `InputSnapshot` contract. This is a breaking change for the simulation API and requires a minor version bump.

## Scope

Modify `Sources/SimulationCore/Session/CaveRun.swift`:

1. **Change `advance` signature**:
   ```swift
   public mutating func advance(
       moveX: Int8,
       jumpPressed: Bool,
       jumpHeld: Bool,
       activeChunks: ChunkRegion? = nil
   ) throws
   ```

2. **Update internal call to `FixtureCharacter.advance`**:
   ```swift
   let horizontal = Int(moveX)  // −1, 0, 1
   try character.advance(
       horizontal: horizontal,
       jump: jumpPressed,
       heldJump: jumpHeld,
       ...
   )
   ```

3. **Update all call sites** (only `SimulationWorker.advanceRun` after previous slice):
   - Already handled by `simulation-worker-input` slice

4. **Document replay compatibility break**:
   - Add comment: "Replays recorded under v0.69.x are incompatible. See INTERFACES.md."
   - No automatic migration; documented in CHANGELOG.md

## Acceptance

- `CaveRun.advance` compiles with new signature
- `FixtureCharacter.advance` still called with `horizontal: Int, jump: Bool, heldJump: Bool`
- `moveX: Int8` correctly maps to `horizontal: Int` (−1, 0, 1)
- `jumpPressed` used for jump edge, `jumpHeld` for held jump (levitation)
- All existing `CaveRunTests` pass with updated calls
- Unit test: `testCharacterAdvance` with various `moveX` values
- Replay compatibility note documented in `INTERFACES.md`