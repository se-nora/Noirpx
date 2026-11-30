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

## Result

Merge summary: render-frame-contract delivered. `RenderFrame` contract defined in `Sources/GamePresentation/RenderFrame.swift` with `materialDirtyRects`, `creatures`, `particleEmitters`, `lightSources`, `cameraTarget`, `tick`, `projectiles`, `debris`, `blastFlash`; pure `RenderFrameBuilder.make` builds each frame; `SimulationWorker`/`SnapshotBundle.from` publishes `renderFrame` per completed tick via the double buffer; `MetalRenderer` consumes `bundle.renderFrame` through `FixturePixels.rasterizeFromRenderFrame`/`lightMapFromRenderFrame`; headless `RenderFrameContractTests` (determinism, field correctness, no mutation) and `ParityTest` (identical pixels vs old pipeline) pass. `MARKETING_VERSION` untouched (bumped by merge-goal.sh on main).

Unverified dimensions:
- `interpolationAlpha: Float` not carried on `RenderFrame`; per-frame interpolation alpha is computed by `GameModel.updateCameraState` from display time vs tick boundaries (host-side concern, not the simulation contract).
- `camera` published as `cameraTarget: CellPosition` rather than a full `RenderCamera` struct; `RenderCamera` exists only as a local renderer struct for interpolation.
- `materialDirtyRects` typed as `[CellRect]` (world-cell coords, chunk-aligned) rather than `[DisplayRect]` (pixel coords); `DisplayRect` retained for HUD compatibility.
- Pre-existing `SimulationCoreTests.CrawlerTests.testSpawnGenerationDeterministicAndValid` / `testSpawnGenerationAtSmallWorldSize` fail on main (expected 5–7 creatures, got 2) — unrelated to this goal, predates this pass; `swift test --parallel -c release` has this pre-existing failure only.
- Pre-existing `simcore-layout.sh` check fails on `Sources/SimulationCore/World/COWArray.swift` due to an awk parsing bug: `public struct COWArray<Element: Equatable>: Equatable {` is misread as type `COWArrayElement` instead of `COWArray`. Unrelated to this goal; blocks `scripts/checks.sh --full/--quick`.