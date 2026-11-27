# SPEC: RenderFrame Publish Contract

**Goal:** `render-frame-contract`  
**Status:** Architecture phase (revised after review)  
**Date:** 2026-11-26

---

## 1. Contract Definition

### 1.1 RenderFrame (new file: `Sources/GamePresentation/RenderFrame.swift`)

```swift
import Foundation
import SimulationCore

/// Immutable, renderer-facing frame produced once per completed simulation tick.
/// Contains only what the renderer needs — no world mutation capability.
public struct RenderFrame: Equatable, Sendable {
    /// Changed material/thermal regions since the previous frame (for incremental GPU upload).
    /// In world cell coordinates (chunk-aligned, expanded to cover changed cells + thermal).
    /// Renderer projects through viewport to pixel space at draw time.
    public let materialDirtyRects: [CellRect]

    /// Creatures to render this frame.
    public let creatures: [RenderCreature]

    /// Active particle emitters (explosions, blood, magic, environmental).
    public let particleEmitters: [RenderParticleEmitter]

    /// Light sources for the light map pass.
    public let lightSources: [RenderLightSource]

    /// Camera target for this frame (character.cameraCenter at tick boundary).
    public let cameraTarget: CellPosition

    /// Simulation tick this frame corresponds to.
    public let tick: UInt64

    public init(
        materialDirtyRects: [CellRect],
        creatures: [RenderCreature],
        particleEmitters: [RenderParticleEmitter],
        lightSources: [RenderLightSource],
        cameraTarget: CellPosition,
        tick: UInt64
    ) {
        self.materialDirtyRects = materialDirtyRects
        self.creatures = creatures
        self.particleEmitters = particleEmitters
        self.lightSources = lightSources
        self.cameraTarget = cameraTarget
        self.tick = tick
    }
}
```

### 1.2 RenderCreature (in same file)

```swift
/// Renderer-facing creature state. Minimal subset of simulation Creature.
public struct RenderCreature: Equatable, Sendable {
    /// Stable ID (from Creature.id).
    public let id: UInt64
    /// World position (lower-left cell of body).
    public let position: CellPosition
    /// Creature kind (maps to species catalog for size, palette).
    public let kind: Creature.Kind
    /// Current AI state (idle/wander/chase/attack/dead).
    public let state: Creature.State
    /// Facing direction: -1 left, +1 right.
    public let facing: Int
    /// Remaining ticks of hit-flash overlay (0 = none).
    public let hitFlashTicksRemaining: Int
    /// Movement phase for animation (from creature.movementPhase).
    public let animationPhase: Int

    public init(
        id: UInt64,
        position: CellPosition,
        kind: Creature.Kind,
        state: Creature.State,
        facing: Int,
        hitFlashTicksRemaining: Int,
        animationPhase: Int
    ) {
        self.id = id
        self.position = position
        self.kind = kind
        self.state = state
        self.facing = facing
        self.hitFlashTicksRemaining = hitFlashTicksRemaining
        self.animationPhase = animationPhase
    }
}
```

### 1.3 RenderParticleEmitter (in same file)

```swift
/// Particle emitter description for the renderer.
public struct RenderParticleEmitter: Equatable, Sendable {
    public enum EmitterType: String, Equatable, Sendable {
        case explosion, blood, magic, environmental
    }

    public let id: UInt64
    public let type: EmitterType
    /// Emitter origin in world cell coordinates.
    public let position: CellPosition
    /// Type-specific parameters.
    public let params: EmitterParams
    /// Remaining lifetime in ticks.
    public let lifetime: Int
    /// Simulation tick when created (for age-based effects).
    public let spawnTick: UInt64

    public struct EmitterParams: Equatable, Sendable {
        // explosion: radius, intensity, color
        // blood: particleCount, spread
        // magic: spellId, color
        // environmental: biome-specific
        public let radius: Float
        public let intensity: Float
        public let color: SIMD3<Float>           // RGB 0..1
        public let particleCount: Int
        public let spread: Float
        public let spellId: String?

        public init(
            radius: Float = 0,
            intensity: Float = 0,
            color: SIMD3<Float> = .zero,
            particleCount: Int = 0,
            spread: Float = 0,
            spellId: String? = nil
        ) {
            self.radius = radius
            self.intensity = intensity
            self.color = color
            self.particleCount = particleCount
            self.spread = spread
            self.spellId = spellId
        }
    }

    public init(
        id: UInt64,
        type: EmitterType,
        position: CellPosition,
        params: EmitterParams,
        lifetime: Int,
        spawnTick: UInt64
    ) {
        self.id = id
        self.type = type
        self.position = position
        self.params = params
        self.lifetime = lifetime
        self.spawnTick = spawnTick
    }
}
```

### 1.4 RenderLightSource (in same file)

```swift
/// Light source for the light map pass.
public struct RenderLightSource: Equatable, Sendable {
    public enum LightType: String, Equatable, Sendable {
        case point, ambient
    }

    public let id: UInt64
    public let type: LightType
    /// World position (cell center for point lights).
    public let position: CellPosition
    /// RGB color in linear 0..1 range.
    public let color: SIMD3<Float>
    /// Radius in cells (point lights only).
    public let radius: Float
    /// Whether this light casts occlusion (future use).
    public let castsOcclusion: Bool
    /// Intensity multiplier (0..1).
    public let intensity: Float

    public init(
        id: UInt64,
        type: LightType,
        position: CellPosition,
        color: SIMD3<Float>,
        radius: Float,
        castsOcclusion: Bool,
        intensity: Float
    ) {
        self.id = id
        self.type = type
        self.position = position
        self.color = color
        self.radius = radius
        self.castsOcclusion = castsOcclusion
        self.intensity = intensity
    }
}
```

### 1.5 CellRect (moved from DisplayList.swift)

```swift
/// Axis-aligned rectangle in world cell coordinates.
public struct CellRect: Equatable, Sendable {
    public var minX: Int
    public var minY: Int
    public var maxX: Int
    public var maxY: Int

    public init(minX: Int, minY: Int, maxX: Int, maxY: Int) {
        self.minX = minX
        self.minY = minY
        self.maxX = maxX
        self.maxY = maxY
    }

    /// Width in cells.
    public var width: Int { maxX - minX + 1 }
    /// Height in cells.
    public var height: Int { maxY - minY + 1 }
    /// Check if rect contains a cell position.
    public func contains(_ pos: CellPosition) -> Bool {
        pos.x >= minX && pos.x <= maxX && pos.y >= minY && pos.y <= maxY
    }
}
```

---

## 2. Module Placement

- **Module:** `GamePresentation` (existing)
- **File:** `Sources/GamePresentation/RenderFrame.swift`
- **Dependencies:** `SimulationCore`, `Foundation`
- **Rationale:** RenderFrame is a presentation-layer contract. It depends on `SimulationCore` types (`CellPosition`, `Creature.Kind`, `Creature.State`, `Material`, `FixedPoint`, `CellRect`) but not on `AppleHost`. Keeping it in `GamePresentation` maintains the architecture boundary: simulation core knows nothing about rendering; rendering consumes `RenderFrame` via `GamePresentation`.

---

## 3. Computation from Simulation State

### 3.1 Where computation happens

Computation happens in `GamePresentation` (not `SimulationCore`) to avoid cross-module dependency inversion:

```swift
// In Sources/GamePresentation/RenderFrameBuilder.swift (new file)
import SimulationCore
import GamePresentation

/// Builds a RenderFrame from simulation state.
public struct RenderFrameBuilder {
    /// Produces a RenderFrame from current snapshot and previous snapshot.
    /// Pure function — no side effects, deterministic.
    public static func make(
        snapshot: SimulationSnapshot,
        previousSnapshot: SimulationSnapshot?,
        character: FixtureCharacter,
        creatures: [Creature],
        blastFlash: BlastFlash?,
        projectileSnapshots: [ProjectileSnapshot],
        debrisSnapshots: [DebrisParticleSnapshot],
        rigidBodySnapshots: [RigidBodySnapshot]
    ) -> RenderFrame { ... }
}
```

### 3.2 Field mapping

| RenderFrame field | Source |
|-------------------|--------|
| `materialDirtyRects` | Diff `snapshot.chunks` vs `previousSnapshot?.chunks` comparing **cells + thermalStates**. For each changed chunk, emit a `CellRect` covering the chunk's bounds (16×16 cells). If no previous snapshot, emit all visible chunks. Sorted chunk-order (y then x). |
| `creatures` | Map each alive `Creature` → `RenderCreature`: `id`, `position`, `kind`, `state`, `direction` (as `facing`), `hitFlashTicksRemaining`, `movementPhase` (as `animationPhase`). Sorted by `id`. |
| `particleEmitters` | • `BlastFlash` → `EmitterType.explosion` at center of `cells`, params `{radius: 8, intensity: 1.0, color: (1,0.5,0), particleCount: 0, spread: 0}`, lifetime = `BlastFlash.maxLifetimeTicks - (snapshot.tick - blastFlash.tick)`, spawnTick = `blastFlash.tick`<br>• `ProjectileSnapshot` with `hasImpacted == true` → `EmitterType.explosion` at `position.cell()`, params derived from `blueprintId` (magic vs explosion), lifetime 6 ticks<br>• `DebrisParticleSnapshot` → `EmitterType.environmental` at `position.cell()`, params `{particleCount: 1, spread: 2, color: materialColor}`, lifetime = `lifetimeTicks - age`<br>• Creature death blood: creatures where `diedThisTick == true` (new field on Creature, see §3.4) → `EmitterType.blood` at `position`, params `{particleCount: 8, spread: 4, color: (0.8,0,0)}`, lifetime 12 ticks. Sorted by `spawnTick` then `id`. |
| `lightSources` | • Emissive cells in **active chunks only** (intersection of `snapshot.chunks` and viewport `visibleChunks`): fire, lava, burning pitch/oil (`thermalStates.isBurning`), magicLiquid → `LightType.point` at cell center, color/radius/intensity from `FixturePixels.emissiveLight(cell, material, thermal)` (exposed as public static helper). Player light → single `LightType.point` at `character.cameraCenter`, color (1,1,1), radius 110, intensity 0.6 (matching `playerLightOffsets`). Ambient → single `LightType.ambient` with color (0.15,0.15,0.15), intensity 1.0. Sorted by `id` (cell hash for emissive, fixed ID 0 for player, 1 for ambient). |
| `cameraTarget` | `character.cameraCenter` (world cell coordinates) |
| `tick` | `snapshot.tick` |

**`interpolationAlpha` is NOT in RenderFrame.** It is computed by the renderer from display-link timing. This preserves seeded reproducibility and keeps interpolation logic out of scope.

### 3.3 Camera (main thread only)

The worker publishes only `cameraTarget` (character.cameraCenter). The main thread (`GameModel`) maintains a `CameraState` for interpolation, shake, zoom:

```swift
// In AppleHost/GameModel.swift (or new CameraState.swift in GamePresentation)
public struct CameraState: Equatable, Sendable {
    public var targetPosition: SIMD2<Float>    // interpolated toward cameraTarget
    public var currentPosition: SIMD2<Float>   // exact render position
    public var velocity: SIMD2<Float>
    public var zoom: Float
    public var shakeOffset: SIMD2<Float>
    public var shakeAmplitude: Float
    public var shakeDecay: Float
    public var shakeDurationRemaining: Int
    public var trauma: Float
}
```

`MetalRenderer` reads `CameraState` from `GameModel` and `RenderFrame.tick` + `RenderFrame.cameraTarget` from the bundle, computes `interpolationAlpha` from display time, lerps `currentPosition` toward `cameraTarget`, applies shake/trauma decay.

### 3.4 New field on Creature: `hitFlashTicksRemaining` and `diedThisTick`

Add to `Creature` (`Sources/SimulationCore/Session/Creature.swift`):

```swift
/// Ticks remaining for hit-flash visual (set when damaged, decremented each tick in Creature.advance).
public var hitFlashTicksRemaining: Int = 0

/// True for exactly one tick when creature dies (used to spawn blood emitter).
public var diedThisTick: Bool = false
```

- `hitFlashTicksRemaining`: set to 6 when creature takes damage (in damage application code), decremented by 1 each tick in `Creature.advance()` (clamped at 0). Added to `Creature.==` implementation.
- `diedThisTick`: set to `true` when `health <= 0` and was previously > 0; cleared at start of next tick. Added to `Creature.==`.

---

## 4. Double Buffer Integration

### 4.1 Extend SnapshotBundle (Option A)

Add `renderFrame: RenderFrame?` to `SnapshotBundle`. Worker computes it each tick via `RenderFrameBuilder.make(...)` and writes to the bundle.

```swift
// In AppleHost/SnapshotBundle.swift
public struct SnapshotBundle: Sendable {
    // ... existing fields ...
    public let renderFrame: RenderFrame?  // new field

    public static func from(
        _ run: CaveRun,
        wandController: WandController,
        tickTimeUs: UInt64,
        publishTimeUs: UInt64,
        totalSteps: UInt64,
        simulatedToWallRatio: Double,
        worldBounds: FixtureViewport.CellRange?,
        previousSnapshot: SimulationSnapshot?  // for dirty rect diff
    ) -> SnapshotBundle {
        let snapshot = run.simulation.snapshot
        let renderFrame = RenderFrameBuilder.make(
            snapshot: snapshot,
            previousSnapshot: previousSnapshot,
            character: run.character,
            creatures: run.creatures,
            blastFlash: run.simulation.lastBlastFlash,
            projectileSnapshots: snapshot.projectiles,
            debrisSnapshots: snapshot.debris,
            rigidBodySnapshots: snapshot.rigidBodies
        )
        // ... existing init with renderFrame added
    }
}
```

**Worker side (`SimulationWorker.advanceRun`):** Retain `previousSnapshot` as worker-local state (reset on level load/restart). Pass it to `SnapshotBundle.from(...)`.

**Main thread side:** `GameModel.update()` reads `renderFrame` from bundle, passes to `MetalRenderer` alongside `CameraState`.

---

## 5. MetalRenderer Changes

### 5.1 Draw uses RenderFrame + CameraState

```swift
// AppleHost/MetalRenderer.swift
func draw(in view: MTKView) {
    let bundle = self.bundle  // from GameModel
    let renderFrame = bundle.renderFrame
    let viewport = FixtureViewport(...)
    let cameraState = self.cameraState  // from GameModel

    if let frame = renderFrame {
        // Compute interpolationAlpha from displayLinkTimestamp vs frame.tick
        let alpha = computeInterpolationAlpha(frame.tick, cameraState)
        let renderCamera = interpolateCamera(frame.cameraTarget, cameraState, alpha)

        let (pixels, _) = FixturePixels.rasterizeFromRenderFrame(
            renderFrame: frame,
            viewport: viewport,
            camera: renderCamera,
            interpolationAlpha: alpha
        )
        // upload pixels to texture, draw quad
    } else {
        // Legacy fallback (unchanged)
    }
}
```

### 5.2 New FixturePixels API

Add `rasterizeFromRenderFrame` to `FixturePixels` (GamePresentation):

```swift
public static func rasterizeFromRenderFrame(
    renderFrame: RenderFrame,
    viewport: FixtureViewport,
    camera: RenderCamera,
    interpolationAlpha: Float
) -> (pixels: [UInt8], renderedChunks: Int) {
    // 1. Material: rasterize visible chunks (full scan for parity; dirty rects for upload optimization later)
    // 2. Light map: from renderFrame.lightSources (matches existing lightMap logic)
    // 3. Creatures: from renderFrame.creatures
    // 4. Particle emitters: from renderFrame.particleEmitters
}
```

**Parity strategy:** For the acceptance test, `rasterizeFromRenderFrame` must produce **identical pixels** to the current `rasterize(snapshot: ...)` when given equivalent data. Implementation initially reconstructs full material buffer from snapshot (passed alongside during transition) and only uses dirty rects for upload optimization later.

---

## 6. Headless Test Design

### 6.1 Test file: `Tests/GamePresentationTests/RenderFrameContractTests.swift`

```swift
final class RenderFrameContractTests: XCTestCase {
    /// Same seed → identical RenderFrame sequence for N ticks.
    func testDeterministicRenderFrameSequence() {
        let seed: UInt64 = 0x1234_5678_9ABC_DEF0
        var frames: [RenderFrame] = []
        var previousSnapshot: SimulationSnapshot? = nil

        let config = CaveBiomeRoster.config(forLevel: 1, height: 512)
        var run = try CaveRun(seed: seed, width: 1024, height: 512, level: 1, biomeConfig: config)
        let character = FixtureCharacter(position: run.world.spawn)

        for tick in 0..<100 {
            try run.advance(horizontal: 0, jump: false, heldJump: false, activeChunks: run.world.extents.chunkRegion)
            let snapshot = run.simulation.snapshot
            let frame = RenderFrameBuilder.make(
                snapshot: snapshot,
                previousSnapshot: previousSnapshot,
                character: run.character,
                creatures: run.creatures,
                blastFlash: run.simulation.lastBlastFlash,
                projectileSnapshots: snapshot.projectiles,
                debrisSnapshots: snapshot.debris,
                rigidBodySnapshots: snapshot.rigidBodies
            )
            frames.append(frame)
            previousSnapshot = snapshot
        }

        // Re-run with same seed, verify frame-by-frame equality
        var run2 = try CaveRun(seed: seed, width: 1024, height: 512, level: 1, biomeConfig: config)
        previousSnapshot = nil
        for tick in 0..<100 {
            try run2.advance(horizontal: 0, jump: false, heldJump: false, activeChunks: run2.world.extents.chunkRegion)
            let snapshot = run2.simulation.snapshot
            let frame = RenderFrameBuilder.make(
                snapshot: snapshot,
                previousSnapshot: previousSnapshot,
                character: run2.character,
                creatures: run2.creatures,
                blastFlash: run2.simulation.lastBlastFlash,
                projectileSnapshots: snapshot.projectiles,
                debrisSnapshots: snapshot.debris,
                rigidBodySnapshots: snapshot.rigidBodies
            )
            XCTAssertEqual(frame, frames[tick], "Frame \(tick) differs for same seed")
            previousSnapshot = snapshot
        }
    }

    /// materialDirtyRects covers exactly cells + thermal that changed.
    func testMaterialDirtyRectsMatchChanges() { ... }

    /// Creatures match simulation state (count, positions, kinds, states, facing, hitFlash, animationPhase).
    func testCreaturesMatchSimulation() { ... }

    /// Lights match emissive materials in active chunks + player light + ambient.
    func testLightsMatchEmissiveMaterials() { ... }

    /// Camera target follows character.
    func testCameraTargetFollowsCharacter() { ... }

    /// No simulation mutation from renderer side (digest unchanged after rasterizeFromRenderFrame).
    func testNoSimulationMutation() { ... }

    /// Thermal-only changes (burning pitch/oil) produce dirty rects.
    func testThermalChangesProduceDirtyRects() { ... }
}
```

### 6.2 Parity test (not in package tests)

Metal parity is verified via `CaptureComparison` executable (existing) or an app-side test target with fixed seed, byte-for-byte PNG/pixel comparison. `GamePresentationTests` does NOT test MetalRenderer.

---

## 7. Migration Path

1. **Phase 1 (this goal):** Add `RenderFrame` struct, `RenderFrameBuilder`, extend `SnapshotBundle`, update `SimulationWorker` to publish it, update `MetalRenderer` to consume it. Keep both code paths working; headless tests validate determinism; `CaptureComparison` validates parity.
2. **Phase 2 (follow-up):** Remove `snapshot`, `character`, `creatures` from `MetalRenderer` once parity is proven. Remove `FixturePixels.rasterize(snapshot:...)` in favor of `rasterizeFromRenderFrame`.
3. **Phase 3 (follow-up):** Implement dirty rect incremental upload, interpolation, GPU-driven passes.

**Backward compatibility:** During Phase 1, `MetalRenderer` accepts both `SnapshotBundle` (legacy) and `RenderFrame` (new). `GameModel` passes `RenderFrame` when available, falls back to legacy.

---

## 8. Risks and Unverified Dimensions

| Risk | Mitigation |
|------|------------|
| Dirty rect computation misses thermal-only changes | Compare `cells + thermalStates` in chunk diff; test `testThermalChangesProduceDirtyRects` |
| Particle emitter mapping incomplete (creature death blood) | Add `diedThisTick` to Creature; emit blood from it |
| Camera interpolation belongs on main thread | Worker publishes only `cameraTarget`; main thread owns `CameraState` and interpolation |
| `interpolationAlpha` derived from wall clock | Not in `RenderFrame`; renderer computes from display link |
| Light source count (full world scan) | Scope to active chunks (viewport intersection); matches `FixturePixels.lightMap` |
| Parity test cannot live in package tests | Use `CaptureComparison` executable / app-side test target |
| `FixturePixels.rasterizeFromRenderFrame` parity with CPU rasterizer | Byte-for-byte test with fixed seed; any difference is a blocker |

**Unverified dimensions (to report in Result):**
- GPU upload performance with dirty rects (not implemented in this goal)
- Interpolation visual quality (not implemented in this goal)
- Real-device Metal performance (headless only)
- Camera shake/interpolation feel (requires manual playtest)

---

## 9. File Impact Summary

| File | Change |
|------|--------|
| `Sources/GamePresentation/RenderFrame.swift` | **New** — all RenderFrame structs, `CellRect` (moved from DisplayList) |
| `Sources/GamePresentation/RenderFrameBuilder.swift` | **New** — `RenderFrameBuilder.make(...)` |
| `Sources/GamePresentation/DisplayList.swift` | Remove `DisplayRect` (moved); keep `DisplayColor`, `DisplayItem`, `DisplayList`, `DisplayActionTag`, `DisplayTextRun` |
| `Sources/SimulationCore/Session/Creature.swift` | Add `hitFlashTicksRemaining`, `diedThisTick` fields; update `==` |
| `AppleHost/SnapshotBundle.swift` | Add `renderFrame` field, update `from(...)` with `previousSnapshot` param |
| `AppleHost/SimulationWorker.swift` | Retain `previousSnapshot`; pass to `SnapshotBundle.from(...)` |
| `AppleHost/GameModel.swift` | Maintain `CameraState`; pass `renderFrame` + `CameraState` to `MetalRenderer` |
| `AppleHost/MetalRenderer.swift` | Read `renderFrame` + `CameraState`; compute interpolation; call `rasterizeFromRenderFrame` |
| `Sources/GamePresentation/FixturePixels.swift` | Expose `emissiveLight` as public static; add `rasterizeFromRenderFrame` |
| `Tests/GamePresentationTests/RenderFrameContractTests.swift` | **New** — headless determinism tests |

---

## 10. Acceptance Checklist

- [ ] `RenderFrame` struct defined in `GamePresentation` with all required fields (no `interpolationAlpha`, no `RenderCamera`)
- [ ] `RenderFrameBuilder.make(...)` computes all fields correctly from simulation state
- [ ] `SimulationWorker` publishes `RenderFrame` each tick via `SnapshotBundle` using `previousSnapshot`
- [ ] `MetalRenderer` reads `RenderFrame` + `CameraState`, computes interpolation, produces identical pixels to current implementation (verified via `CaptureComparison`)
- [ ] `RenderFrameContractTests` validates determinism, field population, creature/light/cameraTarget correctness, no mutation, thermal dirty rects
- [ ] All existing tests pass (`swift test --parallel -c release`)