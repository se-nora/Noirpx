---
id: render-frame-contract
title: RenderFrame publish contract
status: inprogress
priority: 1
track: noita
depends: []
blocked-by: [failing-unit-test-triage]
areas: [rendering, sim-engine]
group: rendering-pipeline-foundation
---

## Why

The current rendering pipeline receives a `SimulationSnapshot` (full world state) each tick and rasterizes everything on CPU. To enable a structured render graph with interpolation, dirty rects, and GPU-driven passes, we need a dedicated `RenderFrame` contract that publishes only what the renderer needs: material dirty rects, creature states, particle emitters, light sources, and camera transform. This decouples simulation from rendering and enables headless validation.

## Scope

- Define `RenderFrame` struct in `GamePresentation` (or a new `Rendering` module) with:
  - `materialDirtyRects: [DisplayRect]` — changed regions since last frame for incremental upload
  - `creatures: [RenderCreature]` — position, kind, animationState, facing, hitFlashTicksRemaining
  - `particleEmitters: [RenderParticleEmitter]` — type (explosion, blood, magic, environmental), position, params, lifetime
  - `lightSources: [RenderLightSource]` — position, color (RGB), radius, type (point, ambient), castsOcclusion
  - `camera: RenderCamera` — targetPosition, currentPosition, velocity, zoom, shakeOffset, shakeAmplitude, shakeDecay, shakeDurationRemaining
  - `tick: UInt64` — simulation tick this frame corresponds to
  - `interpolationAlpha: Float` — 0..1 for renderer to interpolate between this and previous frame
- Add `SimulationSnapshot.renderFrame(previous: RenderFrame?) -> RenderFrame` or equivalent publisher in `SimulationWorker`
- Update `AppleHost/MetalRenderer` to consume `RenderFrame` instead of raw `SimulationSnapshot` + `FixtureCharacter` + `[Creature]`
- Headless test: validate `RenderFrame` structure determinism (same seed → same RenderFrame sequence)

Out of scope: Actual render graph, GPU uploads, interpolation logic, visual changes.

## Acceptance

- `SimulationWorker` publishes a `RenderFrame` each completed tick via the double buffer (alongside or replacing current bundle fields)
- `MetalRenderer` reads `RenderFrame` and produces identical pixels to current implementation for a fixed seed (headless parity test)
- Headless test `RenderFrameContractTests` validates:
  - Deterministic `RenderFrame` sequence for same seed
  - All fields populated correctly (creatures match simulation, lights match emissive materials, camera follows character)
  - No mutation of simulation state from renderer side
- Existing `GamePresentationTests` and `SimulationCoreTests` pass unchanged
- `swift test --parallel -c release` passes