---
id: creature-sprite-rendering
title: Creature sprite sheets + animation state machine + facing + hit flash
status: inprogress
priority: 11
track: noita
depends: [render-graph-infrastructure]
blocked-by: []
areas: [rendering, sim-engine]
group: rendering-pipeline-foundation
---

## Why

Creatures currently render as solid-color rectangles (`FixturePixels` lines 308–319). To achieve Noita-like readability and visual identity, creatures need sprite sheets with animation states (idle, walk, attack, hurt, death), facing direction, and hit flash feedback. The animation state machine belongs in presentation (derived from simulation state), but simulation must publish enough data (velocity, attack state, damage events) to drive it.

## Scope

- **Sprite atlas**: Procedural generation at startup (no external assets). One 128×128 atlas per creature kind (8 kinds × 16×16 frames). Layout: rows = animation states, columns = frames:
  - Row 0: idle (4 frames, looping)
  - Row 1: walk (8 frames, speed-synced)
  - Row 2: attack (4 frames, once)
  - Row 3: hurt (2 frames, once)
  - Row 4: death (6 frames, once)
- **Simulation publishes** in `RenderFrame.creatures`:
  - `position: CellPosition`
  - `kind: Creature.Kind`
  - `velocity: SIMD2<Int32>` (for walk/idle/attack direction)
  - `animationState: CreatureAnimationState` (enum: idle, walk, attack, hurt, death)
  - `facing: Int` (-1 left, +1 right)
  - `hitFlashTicks: UInt8` (0 = none, >0 = frames remaining)
- **Animation state machine** (presentation-only, in `CreaturePass`):
  - `idle` when `velocity ≈ 0`
  - `walk` when `velocity ≠ 0` (frame rate ∝ speed)
  - `attack` triggered by `Creature.state == .attack` from simulation
  - `hurt` triggered by `hitFlashTicks > 0` (decrements each tick)
  - `death` triggered by `!creature.alive` (plays once, then removes)
- **Facing**: derived from `velocity.x` sign; attack facing toward target
- **Hit flash**: when `hitFlashTicks > 0`, render sprite with white overlay (additive blend, alpha = hitFlashTicks / maxFlash)
- **Headless test**: validates animation state transitions, facing, hit flash timing deterministically

Out of scope: Actual sprite art (procedural placeholders), particle effects on hit/death, sound sync.

## Acceptance

- `CreaturePass` renders creatures from sprite atlas with correct animation state, facing, and hit flash
- Animation transitions: idle ↔ walk seamless; attack plays once per trigger; hurt flashes on damage; death plays once
- Hit flash: white overlay for 4 ticks after damage, additive blend
- Deterministic: same seed → identical creature frames at each tick
- Headless test `CreatureRenderingTests` validates:
  - State machine transitions match simulation velocity/state
  - Facing flips correctly
  - Hit flash duration = 4 ticks
  - Death animation plays once then creature removed
- `swift test --parallel -c release` passes
- No visual regression for creatures (CaptureComparison)