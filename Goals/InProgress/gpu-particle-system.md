---
id: gpu-particle-system
title: GPU-driven particle system
status: inprogress
priority: 12
track: noita
depends: [render-graph-infrastructure]
blocked-by: []
areas: [rendering, sim-engine]
group: rendering-pipeline-foundation
---

## Why

Current particles (debris, projectiles) are CPU single-pixel draws in `FixturePixels`. For Noita-scale effects (explosions, blood sprays, magic trails, environmental dust), we need thousands of particles simulated and rendered on GPU. Simulation spawns emitters; GPU updates positions/velocities/lifetimes and renders as quads.

## Scope

- **Simulation publishes** in `RenderFrame.particleEmitters`:
  - `type: ParticleEmitterType` (enum: explosion, blood, magic, environmental, debris)
  - `position: CellPosition` (world cell, sub-cell precision via Float2)
  - `params: ParticleEmitterParams` (count, initialVelocity, spread, lifetime, color, size, gravity, drag)
  - `spawnTick: UInt64` (for deterministic sync)
- **GPU particle buffer**: `MTLBuffer` with `Particle` struct:
  ```swift
  struct Particle {
      var position: SIMD2<Float>  // world cells
      var velocity: SIMD2<Float>
      var color: SIMD4<UInt8>     // RGBA
      var size: Float             // in cells
      var lifetime: Float         // remaining ticks
      var age: Float              // elapsed ticks
      var emitterType: UInt32     // for shader branching
  }
  ```
- **ParticlePass** (compute + render):
  - Compute shader: `particleUpdate` — integrates velocity, applies gravity/drag, decrements lifetime, culls dead (compact via atomic counter)
  - Vertex shader: instanced quad per alive particle, UV from `emitterType` + `age` for animation
  - Fragment shader: samples particle atlas (procedural at startup), applies color multiplier, fade by `age/lifetime`
- **Emitter params by type**:
  - `explosion`: 60 particles, radial velocity 15 cells/tick, lifetime 30, orange/red, size 0.5, gravity 0
  - `blood`: 30 particles, directional spray, lifetime 40, red, size 0.3, gravity 0.5
  - `magic`: 20 particles, spiral/vortex, lifetime 60, purple/pink, size 0.4, gravity -0.2
  - `environmental`: continuous (dust, drips), low count, long lifetime, subtle
  - `debris`: matches current `DebrisParticle` (rock fragments), gravity 1.0
- **Determinism**: fixed seed per emitter → deterministic GPU RNG (hash of `spawnTick + particleIndex`)
- **Headless fallback**: CPU particle update matching GPU logic exactly (for test parity)

Out of scope: Particle collision with world, fluid dynamics, particle lighting, post-process.

## Acceptance

- `ParticlePass` renders 10,000+ particles at 60 FPS on M1+ (1920×1080)
- Each emitter type visually distinct (explosion = radial burst, blood = spray, magic = vortex)
- Deterministic: same seed → identical particle positions/colors at each tick
- Headless test `ParticleSystemTests` validates:
  - Emitter → particle count matches params
  - Velocity integration matches CPU reference (position after N ticks)
  - Lifetime culling removes dead particles
  - Color/size fade by age/lifetime
  - No Metal device required for headless validation
- `swift test --parallel -c release` passes
- No visual regression for existing debris/projectiles (CaptureComparison)