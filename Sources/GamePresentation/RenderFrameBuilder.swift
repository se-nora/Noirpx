import Foundation
import SimulationCore

/// Builds a RenderFrame from simulation state.
/// Pure function — no side effects, deterministic.
public struct RenderFrameBuilder {

    /// Tracks death animation state: creature ID -> tick when death animation started.
    /// Maintained by caller across ticks to play death animation for 6 ticks after death.
    public typealias DeadCreatureTracking = [UInt64: UInt64]

    /// Produces a RenderFrame from current snapshot and previous snapshot.
    /// - Parameters:
    ///   - snapshot: Current simulation snapshot.
    ///   - previousSnapshot: Previous simulation snapshot for dirty rect diff (nil on first frame).
    ///   - character: Current character state (for camera target and player light).
    ///   - witch: The run's `witchBody`, copied into the frame; nil without a run.
    ///   - creatures: All creatures in the run.
    ///   - blastFlash: Active blast flash from simulation.
    ///   - projectileSnapshots: Projectiles from snapshot.
    ///   - debrisSnapshots: Debris particles from snapshot.
    ///   - rigidBodySnapshots: Rigid bodies from snapshot.
    ///   - deadCreatureTracking: Tracking of dead creatures (ID -> death tick).
    ///     Updated in-place: new deaths added, old deaths removed after 6 ticks.
    ///   - pickups: Loot pickups lying in the world (CaveRun.pickups or
    ///     StreamedRun.pickups).
    ///   - boss: The boss of a boss level (CaveRun.boss).
    ///   - exitBoundaryRow: World row of the exit boundary (CaveRun.exitBoundaryRow).
    ///   - background: Biome background behind empty cells (`.cave(run.biomeName)`
    ///     or `.streamed(generator:residentChunks:)`); `.none` keeps the legacy colour.
    /// - Returns: A RenderFrame containing all renderer-visible state for this tick.
    public static func make(
        snapshot: SimulationSnapshot,
        previousSnapshot: SimulationSnapshot?,
        character: FixtureCharacter,
        witch: WitchBody?,
        creatures: [Creature],
        blastFlash: BlastFlash?,
        projectileSnapshots: [ProjectileSnapshot],
        debrisSnapshots: [DebrisParticleSnapshot],
        rigidBodySnapshots: [RigidBodySnapshot],
        deadCreatureTracking: inout DeadCreatureTracking,
        pickups: [PickupEntity] = [],
        boss: BossEncounter? = nil,
        exitBoundaryRow: Int? = nil,
        background: BackgroundBiomeSource = .none
    ) -> RenderFrame {
        // 1. Material dirty rects: diff chunks (cells + thermalStates)
        let materialDirtyRects = computeMaterialDirtyRects(
            current: snapshot,
            previous: previousSnapshot
        )

        // 2. Update dead creature tracking
        updateDeadCreatureTracking(creatures: creatures, currentTick: snapshot.tick, tracking: &deadCreatureTracking)

        // 3. Creatures: map alive + recently dead creatures to RenderCreature
        let renderCreatures = computeRenderCreatures(creatures: creatures, currentTick: snapshot.tick, deadTracking: deadCreatureTracking)

        // 4. Particle emitters
        let particleEmitters = computeParticleEmitters(
            snapshot: snapshot,
            blastFlash: blastFlash,
            projectileSnapshots: projectileSnapshots,
            debrisSnapshots: debrisSnapshots,
            creatures: creatures
        )

        // 4. Light sources
        let viewport = FixtureViewport(
            drawableWidth: Double(FixtureViewport.longEdgeCells),
            drawableHeight: Double(FixtureViewport.longEdgeCells),
            center: character.cameraCenter,
            longEdgeCells: FixtureViewport.longEdgeCells,
            worldBounds: nil
        )!
        let renderBoss = boss.flatMap(RenderBoss.init)
        let lightSources = computeLightSources(
            snapshot: snapshot,
            character: character,
            viewport: viewport,
            particleEmitters: particleEmitters,
            creatures: creatures,
            boss: renderBoss
        )

        // 5. Camera target and events
        let cameraTarget = character.cameraCenter
        let cameraEvents = computeExplosionCameraEvent(blastFlash: blastFlash, currentTick: snapshot.tick)
        let cameraData = CameraData(
            targetCenter: SIMD2<Float>(Float(cameraTarget.x), Float(cameraTarget.y)),
            zoom: 1.0,
            events: cameraEvents.map { [$0] } ?? []
        )

        let frame = RenderFrame(
            materialDirtyRects: materialDirtyRects,
            creatures: renderCreatures,
            particleEmitters: particleEmitters,
            lightSources: lightSources,
            camera: cameraData,
            tick: snapshot.tick,
            projectiles: projectileSnapshots,
            debris: debrisSnapshots,
            blastFlash: blastFlash ?? BlastFlash(cells: [], tick: 0),
            pickups: RenderPickup.make(pickups),
            boss: renderBoss,
            exitBoundaryRow: exitBoundaryRow,
            background: background,
            witch: witch.map(RenderWitch.init),
            playerPosition: character.position
        )
        return frame
    }

    // MARK: - Private computation helpers

    /// Computes dirty rects by comparing current and previous snapshots.
    /// Compares both cells and thermalStates. Emits chunk-aligned CellRects (16x16).
    private static func computeMaterialDirtyRects(
        current: SimulationSnapshot,
        previous: SimulationSnapshot?
    ) -> [CellRect] {
        guard let previous = previous else {
            // First frame: emit all visible chunks as dirty
            return current.fullChunks.map { chunk in
                let minX = chunk.position.x * Simulation.chunkWidth
                let minY = chunk.position.y * Simulation.chunkWidth
                let maxX = minX + Simulation.chunkWidth - 1
                let maxY = minY + Simulation.chunkWidth - 1
                return CellRect(minX: minX, minY: minY, maxX: maxX, maxY: maxY)
            }
            .sorted { ($0.minY, $0.minX) < ($1.minY, $1.minX) }
        }

        var dirtyRects: [CellRect] = []

        // Build a lookup of previous chunks by position
        var previousChunks: [ChunkPosition: ChunkSnapshot] = [:]
        for chunk in previous.fullChunks {
            previousChunks[chunk.position] = chunk
        }

        for currentChunk in current.fullChunks {
            guard let previousChunk = previousChunks[currentChunk.position] else {
                // New chunk: entire chunk is dirty
                let minX = currentChunk.position.x * Simulation.chunkWidth
                let minY = currentChunk.position.y * Simulation.chunkWidth
                let maxX = minX + Simulation.chunkWidth - 1
                let maxY = minY + Simulation.chunkWidth - 1
                dirtyRects.append(CellRect(minX: minX, minY: minY, maxX: maxX, maxY: maxY))
                continue
            }

            // Compare cells and thermalStates
            var hasChanges = false
            for i in 0..<currentChunk.cells.count {
                if currentChunk.cells[i] != previousChunk.cells[i] {
                    hasChanges = true
                    break
                }
                if currentChunk.thermalStates[i] != previousChunk.thermalStates[i] {
                    hasChanges = true
                    break
                }
            }

            if hasChanges {
                let minX = currentChunk.position.x * Simulation.chunkWidth
                let minY = currentChunk.position.y * Simulation.chunkWidth
                let maxX = minX + Simulation.chunkWidth - 1
                let maxY = minY + Simulation.chunkWidth - 1
                dirtyRects.append(CellRect(minX: minX, minY: minY, maxX: maxX, maxY: maxY))
            }
        }

        // Sort chunk-order (y then x)
        return dirtyRects.sorted { ($0.minY, $0.minX) < ($1.minY, $1.minX) }
    }

    /// Updates dead creature tracking: adds new deaths, removes expired (6 ticks).
    private static func updateDeadCreatureTracking(
        creatures: [Creature],
        currentTick: UInt64,
        tracking: inout DeadCreatureTracking
    ) {
        // Add newly dead creatures (diedThisTick is true for exactly one tick after death)
        for creature in creatures {
            if creature.diedThisTick {
                tracking[creature.id] = currentTick
            }
        }
        // Remove expired deaths (death animation = 6 ticks)
        let deathAnimationTicks: UInt64 = 6
        tracking = tracking.filter { _, deathTick in
            currentTick - deathTick < deathAnimationTicks
        }
    }

    /// Maps alive + recently dead simulation creatures to RenderCreature.
    private static func computeRenderCreatures(
        creatures: [Creature],
        currentTick: UInt64,
        deadTracking: DeadCreatureTracking
    ) -> [RenderCreature] {
        var result: [RenderCreature] = []

        // Alive creatures
        for creature in creatures where creature.alive {
            result.append(makeRenderCreature(creature: creature, isDead: false, currentTick: currentTick))
        }

        // Recently dead creatures (within death animation window)
        for creature in creatures where !creature.alive && deadTracking[creature.id] != nil {
            result.append(makeRenderCreature(creature: creature, isDead: true, currentTick: currentTick))
        }

        // Sort by ID for deterministic order
        result.sort { $0.id < $1.id }
        return result
    }

    /// Creates a RenderCreature from a simulation Creature.
    private static func makeRenderCreature(creature: Creature, isDead: Bool, currentTick: UInt64) -> RenderCreature {
        // Derive animation state from simulation state + velocity + hit flash + death
        let animationState: CreatureAnimationState
        if isDead {
            animationState = .death
        } else if creature.hitFlashTicksRemaining > 0 {
            animationState = .hurt
        } else if creature.state == .attack || creature.state == .windingUp {
            animationState = .attack
        } else if creature.velocity.x != 0 || creature.velocity.y != 0 {
            animationState = .walk
        } else {
            animationState = .idle
        }

        // Facing: derived from velocity.x sign, or direction for attack
        let facing: Int
        if creature.velocity.x != 0 {
            facing = creature.velocity.x > 0 ? 1 : -1
        } else if creature.state == .attack || creature.state == .windingUp {
            facing = creature.direction
        } else {
            facing = creature.direction
        }

        return RenderCreature(
            id: creature.id,
            position: creature.position,
            kind: creature.kind,
            velocity: creature.velocity,
            animationState: animationState,
            facing: facing,
            hitFlashTicks: UInt8(clamping: creature.hitFlashTicksRemaining)
        )
    }

    /// Computes particle emitters from simulation state.
    private static func computeParticleEmitters(
        snapshot: SimulationSnapshot,
        blastFlash: BlastFlash?,
        projectileSnapshots: [ProjectileSnapshot],
        debrisSnapshots: [DebrisParticleSnapshot],
        creatures: [Creature]
    ) -> [RenderParticleEmitter] {
        var emitters: [RenderParticleEmitter] = []
        var emitterIdCounter: UInt64 = 0

        // Blast flash → explosion emitter
        if let blastFlash = blastFlash, !blastFlash.cells.isEmpty,
           let fade = FixturePixels.blastFlashFade(frameTick: snapshot.tick, flashTick: blastFlash.tick) {
            let flashAge = fade.age
            let flashTtl = Int(BlastFlash.maxLifetimeTicks)
            // Compute centroid of flash cells
            var sumX = 0, sumY = 0
            for cell in blastFlash.cells {
                sumX += cell.x
                sumY += cell.y
            }
            let center = CellPosition(x: sumX / blastFlash.cells.count, y: sumY / blastFlash.cells.count)
            let fireColor = FixturePixels.decodeMaterialColor(FixturePixels.blastFlashColor)
            emitters.append(RenderParticleEmitter(
                id: emitterIdCounter,
                type: .explosion,
                position: center,
                params: RenderParticleEmitter.EmitterParams(
                    radius: Float(flashAge) * 8.0, // shockwaveRadius
                    intensity: Float(flashTtl - flashAge) / Float(flashTtl), // alpha fade
                    color: fireColor,
                    particleCount: blastFlash.cells.count,
                    spread: 0.0,
                    spellId: nil,
                    initialVelocity: .zero, // radial from CPU
                    gravity: 0.0,
                    drag: 0.98,
                    size: 0.5,
                    emitterType: 0 // explosion
                ),
                lifetime: Int(max(0, flashTtl - flashAge)),
                spawnTick: blastFlash.tick
            ))
            emitterIdCounter += 1
        }

        // Impacted projectiles → explosion/magic emitters
        for projectile in projectileSnapshots where projectile.hasImpacted {
            let cell = projectile.position.cell()
            let blueprint = RecipeRegistry.blueprintById[projectile.blueprintId]
            let isMagic = blueprint?.flags.contains(.leavesTrail) ?? false
            let color: SIMD3<Float> = isMagic ? SIMD3<Float>(0.7, 0.2, 1.0) : SIMD3<Float>(1.0, 0.5, 0.0)
            let type: RenderParticleEmitter.EmitterType = isMagic ? .magic : .explosion
            let particleCount = isMagic ? 30 : 20
            let gravity: Float = isMagic ? -0.2 : 0.0
            let drag: Float = isMagic ? 0.97 : 0.98
            let size: Float = isMagic ? 0.4 : 0.5
            let emitterType: UInt32 = isMagic ? 2 : 0 // magic : explosion
            emitters.append(RenderParticleEmitter(
                id: emitterIdCounter,
                type: type,
                position: cell,
                params: RenderParticleEmitter.EmitterParams(
                    radius: isMagic ? 4.0 : 6.0,
                    intensity: 1.0,
                    color: color,
                    particleCount: particleCount,
                    spread: isMagic ? 2.0 : 0.0,
                    spellId: isMagic ? projectile.blueprintId : nil,
                    initialVelocity: .zero, // CPU generates radial/spiral
                    gravity: gravity,
                    drag: drag,
                    size: size,
                    emitterType: emitterType
                ),
                lifetime: isMagic ? 60 : 20,
                spawnTick: snapshot.tick
            ))
            emitterIdCounter += 1
        }

        // Debris particles → debris emitters
        for debris in debrisSnapshots {
            let materialColor = FixturePixels.decodeMaterialColor(FixturePixels.materialColor(debris.material))
            let r = materialColor.x
            let g = materialColor.y
            let b = materialColor.z
            let age = Int(debris.age)
            let remainingLifetime = max(0, Int(debris.lifetimeTicks) - age)
            if remainingLifetime > 0 {
                // Fix: prevent spawnTick underflow by clamping age to snapshot.tick
                let clampedAge = min(age, Int(snapshot.tick))
                // Convert Q8 velocity (256 = 1 cell/tick) to Float
                let initialVelocity = SIMD2<Float>(
                    Float(debris.velocity.x) / 256.0,
                    Float(debris.velocity.y) / 256.0
                )
                // Convert Q8 gravityFactor (256 = 1 cell/tick²) to Float
                let gravity = Float(debris.gravityFactor) / 256.0
                emitters.append(RenderParticleEmitter(
                    id: debris.id,
                    type: .debris,
                    position: debris.cell,
                    params: RenderParticleEmitter.EmitterParams(
                        radius: 0,
                        intensity: 1.0,
                        color: SIMD3<Float>(r, g, b),
                        particleCount: 1,
                        spread: 2.0,
                        spellId: nil,
                        initialVelocity: initialVelocity,
                        gravity: gravity,
                        drag: 0.99,
                        size: 0.4,
                        emitterType: 4 // debris
                    ),
                    lifetime: remainingLifetime,
                    spawnTick: snapshot.tick - UInt64(clampedAge)
                ))
            }
        }

        // Creature death blood emitters, tinted by the species' death fluid
        for creature in creatures where creature.diedThisTick {
            let creatureSpecies = species(for: creature.kind)
            let fluidColor = FixturePixels.decodeMaterialColor(FixturePixels.materialColor(creatureSpecies.deathFluid))
            emitters.append(RenderParticleEmitter(
                id: emitterIdCounter,
                type: .blood,
                position: creature.position,
                params: RenderParticleEmitter.EmitterParams(
                    radius: 2.0,
                    intensity: 1.0,
                    color: fluidColor,
                    particleCount: creatureSpecies.bloodCellCount,
                    spread: 4.0,
                    spellId: nil,
                    initialVelocity: .zero, // CPU generates directional spray
                    gravity: 0.5,
                    drag: 0.99,
                    size: 0.3,
                    emitterType: 1 // blood
                ),
                lifetime: 12,
                spawnTick: snapshot.tick
            ))
            emitterIdCounter += 1
        }

        // Sort by spawnTick then id for deterministic order
        emitters.sort { a, b in
            if a.spawnTick != b.spawnTick { return a.spawnTick < b.spawnTick }
            return a.id < b.id
        }

        return emitters
    }

    /// Computes light sources from emissive materials, published spell impacts,
    /// emissive creatures, the boss, player light, and ambient.
    private static func computeLightSources(
        snapshot: SimulationSnapshot,
        character: FixtureCharacter,
        viewport: FixtureViewport,
        particleEmitters: [RenderParticleEmitter],
        creatures: [Creature],
        boss: RenderBoss?
    ) -> [RenderLightSource] {
        var lights: [RenderLightSource] = []
        var nextId: UInt64 = 1000 // Start after fixed IDs

        let visibleChunks = viewport.visibleChunks

        // Emissive cells in active (visible) chunks only
        for chunk in snapshot.fullChunks where visibleChunks.contains(chunk.position) {
            for (index, material) in chunk.cells.enumerated() where material != .empty {
                let isPitchOrOil = material == .pitch || material == .oil
                let isBurning = isPitchOrOil ? chunk.thermalStates[index].isBurning : false
                if let emission = FixturePixels.emissiveLight(material: material, isBurning: isBurning) {
                    let type = RenderLightSource.LightType.emissiveMaterialType(material) ?? .point
                    let worldX = chunk.position.x * Simulation.chunkWidth + index % Simulation.chunkWidth
                    let worldY = chunk.position.y * Simulation.chunkWidth + index / Simulation.chunkWidth
                    lights.append(RenderLightSource(
                        id: nextId,
                        type: type,
                        position: CellPosition(x: worldX, y: worldY),
                        color: SIMD3<Float>(emission.r, emission.g, emission.b),
                        radius: emission.radius,
                        castsOcclusion: true,
                        intensity: emission.intensity,
                        shadowSoftness: RenderLightSource.defaultShadowSoftness
                    ))
                    nextId += 1
                }
            }
        }

        // Published spell impacts and blast flashes are already tick-aged
        // presentation data; derive their light without consulting wall time.
        for emitter in particleEmitters where emitter.type == .magic || emitter.type == .explosion {
            guard emitter.lifetime > 0, emitter.params.intensity > 0 else {
                continue
            }
            let age = snapshot.tick >= emitter.spawnTick ? snapshot.tick - emitter.spawnTick : 0
            let remaining = Float(emitter.lifetime) / (Float(emitter.lifetime) + Float(age))
            let radius = max(6, emitter.params.radius)
            let lightIntensity = emitter.params.intensity * remaining
            guard lightIntensity > 0 else { continue }
            lights.append(RenderLightSource(
                id: UInt64.max &- emitter.id,
                type: .spell,
                position: emitter.position,
                color: emitter.params.color,
                radius: radius,
                castsOcclusion: true,
                intensity: lightIntensity,
                shadowSoftness: RenderLightSource.defaultShadowSoftness
            ))
        }

        for creature in creatures where creature.alive && creature.kind == .emberwing {
            lights.append(RenderLightSource(
                id: 0x4000_0000_0000_0000 | (creature.id & 0x3fff_ffff_ffff_ffff),
                type: .creature,
                position: creature.center,
                color: SIMD3<Float>(1.0, 0.35, 0.08),
                radius: 14,
                castsOcclusion: true,
                intensity: 0.35,
                shadowSoftness: RenderLightSource.defaultShadowSoftness
            ))
        }

        if let boss {
            lights.append(contentsOf: boss.lightSources)
        }

        // Player light
        lights.append(RenderLightSource(
            id: 0,
            type: .player,
            position: character.cameraCenter,
            color: SIMD3<Float>(1.0, 1.0, 1.0),
            radius: 110.0,
            castsOcclusion: true,
            intensity: 0.6,
            shadowSoftness: RenderLightSource.defaultShadowSoftness
        ))

        // Ambient light
        lights.append(RenderLightSource(
            id: 1,
            type: .ambient,
            position: CellPosition(x: 0, y: 0), // Position unused for ambient
            color: SIMD3<Float>(repeating: RenderLightSource.defaultAmbientLevel),
            radius: 0,
            castsOcclusion: false,
            intensity: 1.0,
            shadowSoftness: 0
        ))

        // Sort by id
        return lights.sorted { $0.id < $1.id }
    }

    /// Computes the camera event for an explosion blast flash.
    /// Returns nil if the flash is nil, empty, or not created on the current tick.
    /// Center is the center of the bounding box of the flash cells (sub-cell precision).
    /// Radius is half the larger side of the bounding box (in cells), minimum 1.0.
    private static func computeExplosionCameraEvent(
        blastFlash: BlastFlash?,
        currentTick: UInt64
    ) -> CameraEvent? {
        guard let flash = blastFlash else { return nil }
        guard !flash.cells.isEmpty else { return nil }
        guard flash.tick == currentTick else { return nil }

        var minX = Int.max
        var maxX = Int.min
        var minY = Int.max
        var maxY = Int.min

        for cell in flash.cells {
            if cell.x < minX { minX = cell.x }
            if cell.x > maxX { maxX = cell.x }
            if cell.y < minY { minY = cell.y }
            if cell.y > maxY { maxY = cell.y }
        }

        let center = SIMD2<Float>(
            Float(minX + maxX) / 2.0,
            Float(minY + maxY) / 2.0
        )

        let boxWidth = Float(maxX - minX + 1)
        let boxHeight = Float(maxY - minY + 1)
        let rawRadius = max(boxWidth, boxHeight) / 2.0
        let shakeRadius = max(rawRadius, 1.0)

        return CameraEvent(kind: .explosion(radius: shakeRadius, center: center), tick: currentTick)
    }
}