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
    public internal(set) var creatures: [RenderCreature]

    /// Active particle emitters (explosions, blood, magic, environmental).
    public let particleEmitters: [RenderParticleEmitter]

    /// Light sources for the light map pass.
    public internal(set) var lightSources: [RenderLightSource]

    /// Camera data published by the simulation for renderer interpolation.
    /// Contains target center (sub-cell precision), zoom, and trauma events for shake.
    public let camera: CameraData

    /// Simulation tick this frame corresponds to.
    public let tick: UInt64

    /// Projectiles for this frame (from snapshot.projectiles).
    public internal(set) var projectiles: [ProjectileSnapshot]

    /// Debris particles for this frame (from snapshot.debris).
    public let debris: [DebrisParticleSnapshot]

    /// Blast flash overlay (from snapshot.blastFlash).
    public let blastFlash: BlastFlash

    /// Loot pickups lying in the world (from CaveRun.pickups or
    /// StreamedRun.pickups), ascending id.
    public let pickups: [RenderPickup]

    /// The boss of a boss level (from CaveRun.boss); nil without one and once
    /// it is defeated.
    public let boss: RenderBoss?

    /// World row of the cave's exit boundary (CaveRun.exitBoundaryRow), drawn
    /// as `ExitBandMarker`; nil when the run has no exit row.
    public let exitBoundaryRow: Int?

    /// Which biome background empty cells show (`BackgroundPattern.fill`);
    /// `.none` keeps the legacy colour.
    public let background: BackgroundBiomeSource

    /// The witch's body (from the run's `witchBody`); nil for a frame built
    /// without a run, which shows an idle witch at `playerPosition`
    /// (`drawnWitch`).
    public internal(set) var witch: RenderWitch?

    /// The player's lower-left cell at this tick (from the run's character),
    /// never interpolated.
    public let playerPosition: CellPosition

    /// A nil `playerPosition` places the player where the camera target says.
    public init(
        materialDirtyRects: [CellRect],
        creatures: [RenderCreature],
        particleEmitters: [RenderParticleEmitter],
        lightSources: [RenderLightSource],
        camera: CameraData,
        tick: UInt64,
        projectiles: [ProjectileSnapshot] = [],
        debris: [DebrisParticleSnapshot] = [],
        blastFlash: BlastFlash = BlastFlash(cells: [], tick: 0),
        pickups: [RenderPickup] = [],
        boss: RenderBoss? = nil,
        exitBoundaryRow: Int? = nil,
        background: BackgroundBiomeSource = .none,
        witch: RenderWitch? = nil,
        playerPosition: CellPosition? = nil
    ) {
        self.materialDirtyRects = materialDirtyRects
        self.creatures = creatures
        self.particleEmitters = particleEmitters
        self.lightSources = lightSources
        self.camera = camera
        self.tick = tick
        self.projectiles = projectiles
        self.debris = debris
        self.blastFlash = blastFlash
        self.pickups = pickups
        self.boss = boss
        self.exitBoundaryRow = exitBoundaryRow
        self.background = background
        self.witch = witch
        self.playerPosition = playerPosition ?? PlayerOverlay.origin(cameraTarget: camera.targetCenter)
    }
}

/// Animation state for creature sprite rendering (presentation-only).
/// Derived from simulation state each frame by the animation state machine.
public enum CreatureAnimationState: Equatable, Sendable, CaseIterable {
    case idle
    case walk
    case attack
    case hurt
    case death
}

/// Renderer-facing creature state. Minimal subset of simulation Creature.
public struct RenderCreature: Equatable, Sendable {
    /// Stable ID (from Creature.id).
    public let id: UInt64
    /// World position (lower-left cell of body).
    public internal(set) var position: CellPosition
    /// Creature kind (maps to species catalog for size, palette).
    public let kind: Creature.Kind
    /// Velocity in cells per tick (x = horizontal movement, y = vertical).
    /// Used by the animation state machine for idle/walk selection and facing.
    public let velocity: SIMD2<Int32>
    /// Derived animation state (idle, walk, attack, hurt, death).
    public let animationState: CreatureAnimationState
    /// Tick at which `animationState` began. The attack and death animations
    /// play from it.
    public let animationEntryTick: UInt64
    /// Facing direction: -1 left, +1 right.
    public let facing: Int
    /// Remaining hit-flash ticks (0 = none).
    public let hitFlashTicks: UInt8

    public init(
        id: UInt64,
        position: CellPosition,
        kind: Creature.Kind,
        velocity: SIMD2<Int32>,
        animationState: CreatureAnimationState,
        animationEntryTick: UInt64,
        facing: Int,
        hitFlashTicks: UInt8
    ) {
        self.id = id
        self.position = position
        self.kind = kind
        self.velocity = velocity
        self.animationState = animationState
        self.animationEntryTick = animationEntryTick
        self.facing = facing
        self.hitFlashTicks = hitFlashTicks
    }
}

/// Particle emitter description for the renderer.
public struct RenderParticleEmitter: Equatable, Sendable {
    public enum EmitterType: String, Equatable, Sendable {
        case explosion, blood, magic, environmental, debris
    }

    public let id: UInt64
    public let type: EmitterType
    /// Emitter origin in world cell coordinates.
    public let position: CellPosition
    /// Sub-cell offset within the emitter cell (for smooth spawn positioning).
    public let subCell: SIMD2<Float>
    /// Type-specific parameters.
    public let params: EmitterParams
    /// Remaining lifetime in ticks.
    public let lifetime: Int
    /// Simulation tick when created (for age-based effects).
    public let spawnTick: UInt64

    public struct EmitterParams: Equatable, Sendable {
        // explosion: particleCount, initialVelocity, spread, lifetime, color, size, gravity=0
        // blood: particleCount, initialVelocity, spread, lifetime, color, size, gravity=0.5
        // magic: particleCount, initialVelocity, spread, lifetime, color, size, gravity=-0.2
        // environmental: low count, long lifetime, subtle
        // debris: matches DebrisParticle (rock fragments), gravity=1.0
        public let radius: Float
        public let intensity: Float
        public let color: SIMD3<Float>           // RGB 0..1
        public let particleCount: Int
        public let spread: Float
        public let spellId: String?
        /// Initial velocity in cells/tick (directional for spray/radial for explosion).
        public let initialVelocity: SIMD2<Float>
        /// Gravity in cells/tick² (positive = downward).
        public let gravity: Float
        /// Per-tick velocity multiplier (0..1, 1 = no drag).
        public let drag: Float
        /// Particle size in cells.
        public let size: Float
        /// Shader branching / atlas row index (0..4).
        public let emitterType: UInt32

        public init(
            radius: Float = 0,
            intensity: Float = 0,
            color: SIMD3<Float> = .zero,
            particleCount: Int = 0,
            spread: Float = 0,
            spellId: String? = nil,
            initialVelocity: SIMD2<Float> = .zero,
            gravity: Float = 0,
            drag: Float = 1,
            size: Float = 0.5,
            emitterType: UInt32 = 0
        ) {
            self.radius = radius
            self.intensity = intensity
            self.color = color
            self.particleCount = particleCount
            self.spread = spread
            self.spellId = spellId
            self.initialVelocity = initialVelocity
            self.gravity = gravity
            self.drag = drag
            self.size = size
            self.emitterType = emitterType
        }
    }

    public init(
        id: UInt64,
        type: EmitterType,
        position: CellPosition,
        subCell: SIMD2<Float> = .zero,
        params: EmitterParams,
        lifetime: Int,
        spawnTick: UInt64
    ) {
        self.id = id
        self.type = type
        self.position = position
        self.subCell = subCell
        self.params = params
        self.lifetime = lifetime
        self.spawnTick = spawnTick
    }
}

/// Light source for the light map pass.
public struct RenderLightSource: Equatable, Sendable {
    public enum LightType: String, Equatable, Sendable {
        case point, fire, lava, spell, player, creature, ambient

        private static let emissiveMaterialTypes: [Self?] = MaterialPresentation.table { $0.lightType }

        public static func emissiveMaterialType(_ material: Material) -> Self? {
            emissiveMaterialTypes[Int(material.rawValue)]
        }

        public var isAmbient: Bool { self == .ambient }
    }

    public let id: UInt64
    public let type: LightType
    /// World position (cell center for point lights).
    public let position: CellPosition
    /// RGB color in linear 0..1 range.
    public let color: SIMD3<Float>
    /// Full-intensity radius in cells; light fades smoothly to zero at twice this distance.
    public let radius: Float
    /// Whether materials along the ray dim and tint this light (see
    /// `MaterialOptics`).
    public let castsOcclusion: Bool
    /// Intensity multiplier (0..1).
    public let intensity: Float
    /// Radius in cells of the light disc that casts soft shadows; 0 casts a
    /// single hard ray from the light centre.
    public let shadowSoftness: Float

    /// Softness given to every non-ambient light the game builds.
    public static let defaultShadowSoftness: Float = 1.5

    /// Ambient level of the frame's ambient light source the game builds: the
    /// floor brightness of `clamp(ambient + light, 0, maxBrightness)`.
    public static let defaultAmbientLevel: Float = 0.15

    public init(
        id: UInt64,
        type: LightType,
        position: CellPosition,
        color: SIMD3<Float>,
        radius: Float,
        castsOcclusion: Bool,
        intensity: Float,
        shadowSoftness: Float
    ) {
        self.id = id
        self.type = type
        self.position = position
        self.color = color
        self.radius = radius
        self.castsOcclusion = castsOcclusion
        self.intensity = intensity
        self.shadowSoftness = shadowSoftness
    }
}

extension RenderFrame {
    /// Scalar ambient the composite applies (Metal fragment `ambient`,
    /// `CompositeLighting.lit(ambient:)`): the sum over `.ambient` sources, in
    /// `lightSources` order, of `intensity * color.max()`. 0 when the frame has
    /// no ambient source: no ambient light, unlit cells composite black.
    public var ambientLevel: Float {
        lightSources.reduce(0) { $1.type.isAmbient ? $0 + $1.intensity * $1.color.max() : $0 }
    }

    /// This frame with creatures, projectiles and the witch replaced. Copies self,
    /// so every other field, including ones added later, is kept.
    func replacingEntities(creatures: [RenderCreature], projectiles: [ProjectileSnapshot],
                           witch: RenderWitch?) -> RenderFrame {
        var copy = self
        copy.creatures = creatures
        copy.projectiles = projectiles
        copy.witch = witch
        return copy
    }
}

extension RenderCreature {
    /// This creature drawn at `position`; every other field is kept.
    func moved(to position: CellPosition) -> RenderCreature {
        var copy = self
        copy.position = position
        return copy
    }
}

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

/// Pixel rectangle (top-left origin) — kept for HUD/DisplayList compatibility.
/// Renderer-facing dirty rects use `CellRect` (world coords).
public struct DisplayRect: Equatable, Sendable {
    public var x: Int
    public var y: Int
    public var width: Int
    public var height: Int

    public init(x: Int, y: Int, width: Int, height: Int) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public func contains(x: Int, y: Int) -> Bool {
        x >= self.x && x < self.x + width && y >= self.y && y < self.y + height
    }
}

/// Camera trauma event published by the simulation.
/// The renderer accumulates and decays trauma per display frame.
public struct CameraEvent: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case explosion(radius: Float, center: SIMD2<Float>)  // trauma = 0.3 * radius/20, falloff
        case creatureImpact                                  // trauma = 0.15
        case playerHit                                       // trauma = 0.25
    }
    public let kind: Kind
    public let tick: UInt64

    public init(kind: Kind, tick: UInt64) {
        self.kind = kind
        self.tick = tick
    }
}

/// Camera data published by the simulation for renderer interpolation.
/// Contains target center (sub-cell precision), zoom, and trauma events.
public struct CameraData: Equatable, Sendable {
    public let targetCenter: SIMD2<Float>
    public let zoom: Float
    public let events: [CameraEvent]

    public init(targetCenter: SIMD2<Float>, zoom: Float = 1.0, events: [CameraEvent] = []) {
        self.targetCenter = targetCenter
        self.zoom = zoom
        self.events = events
    }
}