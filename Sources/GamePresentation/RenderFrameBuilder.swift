import Foundation
import SimulationCore

/// Builds a RenderFrame from simulation state.
/// Pure function — no side effects, deterministic.
public struct RenderFrameBuilder {

    /// Produces a RenderFrame from current snapshot and previous snapshot.
    /// - Parameters:
    ///   - snapshot: Current simulation snapshot.
    ///   - previousSnapshot: Previous simulation snapshot for dirty rect diff (nil on first frame).
    ///   - character: Current character state (for camera target and player light).
    ///   - creatures: All creatures in the run.
    ///   - blastFlash: Active blast flash from simulation.
    ///   - projectileSnapshots: Projectiles from snapshot.
    ///   - debrisSnapshots: Debris particles from snapshot.
    ///   - rigidBodySnapshots: Rigid bodies from snapshot.
    /// - Returns: A RenderFrame containing all renderer-visible state for this tick.
    public static func make(
        snapshot: SimulationSnapshot,
        previousSnapshot: SimulationSnapshot?,
        character: FixtureCharacter,
        creatures: [Creature],
        blastFlash: BlastFlash?,
        projectileSnapshots: [ProjectileSnapshot],
        debrisSnapshots: [DebrisParticleSnapshot],
        rigidBodySnapshots: [RigidBodySnapshot]
    ) -> RenderFrame {
        // 1. Material dirty rects: diff chunks (cells + thermalStates)
        let materialDirtyRects = computeMaterialDirtyRects(
            current: snapshot,
            previous: previousSnapshot
        )

        // 2. Creatures: map alive creatures to RenderCreature
        let renderCreatures = computeRenderCreatures(creatures: creatures)

        // 3. Particle emitters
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
        let lightSources = computeLightSources(
            snapshot: snapshot,
            character: character,
            viewport: viewport
        )

        // 5. Camera target
        let cameraTarget = character.cameraCenter

        let frame = RenderFrame(
            materialDirtyRects: materialDirtyRects,
            creatures: renderCreatures,
            particleEmitters: particleEmitters,
            lightSources: lightSources,
            cameraTarget: cameraTarget,
            tick: snapshot.tick,
            projectiles: projectileSnapshots,
            debris: debrisSnapshots,
            blastFlash: blastFlash ?? BlastFlash(cells: [], tick: 0)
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
            return current.chunks.map { chunk in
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
        for chunk in previous.chunks {
            previousChunks[chunk.position] = chunk
        }

        for currentChunk in current.chunks {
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

    /// Maps alive simulation creatures to RenderCreature.
    private static func computeRenderCreatures(creatures: [Creature]) -> [RenderCreature] {
        return creatures
            .filter { $0.alive }
            .sorted { $0.id < $1.id }
            .map { creature in
                RenderCreature(
                    id: creature.id,
                    position: creature.position,
                    kind: creature.kind,
                    state: creature.state,
                    facing: Int(creature.direction),
                    hitFlashTicksRemaining: min(creature.hitFlashTicksRemaining, 255),
                    animationPhase: creature.movementPhase
                )
            }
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
        if let blastFlash = blastFlash, !blastFlash.cells.isEmpty {
            let flashAge = Int(snapshot.tick) - Int(blastFlash.tick)
            let flashTtl = Int(BlastFlash.maxLifetimeTicks)
            if flashAge >= 0 && flashAge < flashTtl {
                // Compute centroid of flash cells
                var sumX = 0, sumY = 0
                for cell in blastFlash.cells {
                    sumX += cell.x
                    sumY += cell.y
                }
                let center = CellPosition(x: sumX / blastFlash.cells.count, y: sumY / blastFlash.cells.count)
                // Use exact fire color from FixturePixels: 0xffe74c3c (ABGR = 0xff e7 4c 3c -> RGB = 0x3c 0x4c 0xe7)
                let fireColor = SIMD3<Float>(
                    Float(0x3c) / 255.0,  // R
                    Float(0x4c) / 255.0,  // G
                    Float(0xe7) / 255.0   // B
                )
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
                        spellId: nil
                    ),
                    lifetime: Int(max(0, flashTtl - flashAge)),
                    spawnTick: blastFlash.tick
                ))
                emitterIdCounter += 1
            }
        }

        // Impacted projectiles → explosion emitters
        for projectile in projectileSnapshots where projectile.hasImpacted {
            let cell = projectile.position.cell()
            let blueprint = RecipeRegistry.blueprintById[projectile.blueprintId]
            let isMagic = blueprint?.flags.contains(.leavesTrail) ?? false
            let color: SIMD3<Float> = isMagic ? SIMD3<Float>(0.7, 0.2, 1.0) : SIMD3<Float>(1.0, 0.5, 0.0)
            let type: RenderParticleEmitter.EmitterType = isMagic ? .magic : .explosion
            emitters.append(RenderParticleEmitter(
                id: emitterIdCounter,
                type: type,
                position: cell,
                params: RenderParticleEmitter.EmitterParams(
                    radius: isMagic ? 4.0 : 6.0,
                    intensity: 1.0,
                    color: color,
                    particleCount: 0,
                    spread: 0.0,
                    spellId: isMagic ? projectile.blueprintId : nil
                ),
                lifetime: 6,
                spawnTick: snapshot.tick
            ))
            emitterIdCounter += 1
        }

        // Debris particles → environmental emitters
        for debris in debrisSnapshots {
            let materialColor = FixturePixels.materialColor(debris.material)
            let r = Float((materialColor >> 16) & 0xFF) / 255.0
            let g = Float((materialColor >> 8) & 0xFF) / 255.0
            let b = Float(materialColor & 0xFF) / 255.0
            let age = Int(debris.age)
            let remainingLifetime = max(0, Int(debris.lifetimeTicks) - age)
            if remainingLifetime > 0 {
                // Fix: prevent spawnTick underflow by clamping age to snapshot.tick
                let clampedAge = min(age, Int(snapshot.tick))
                emitters.append(RenderParticleEmitter(
                    id: debris.id,
                    type: .environmental,
                    position: debris.cell,
                    params: RenderParticleEmitter.EmitterParams(
                        radius: 0,
                        intensity: 1.0,
                        color: SIMD3<Float>(r, g, b),
                        particleCount: 1,
                        spread: 2.0,
                        spellId: nil
                    ),
                    lifetime: remainingLifetime,
                    spawnTick: snapshot.tick - UInt64(clampedAge)
                ))
            }
        }

        // Creature death blood emitters
        for creature in creatures where creature.diedThisTick {
            let bloodCount = species(for: creature.kind).bloodCellCount
            emitters.append(RenderParticleEmitter(
                id: emitterIdCounter,
                type: .blood,
                position: creature.position,
                params: RenderParticleEmitter.EmitterParams(
                    radius: 2.0,
                    intensity: 1.0,
                    color: SIMD3<Float>(0.8, 0.0, 0.0),
                    particleCount: bloodCount,
                    spread: 4.0,
                    spellId: nil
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

    /// Computes light sources from emissive materials in active chunks + player light + ambient.
    private static func computeLightSources(
        snapshot: SimulationSnapshot,
        character: FixtureCharacter,
        viewport: FixtureViewport
    ) -> [RenderLightSource] {
        var lights: [RenderLightSource] = []
        var nextId: UInt64 = 1000 // Start after fixed IDs

        let visibleChunks = viewport.visibleChunks

        // Emissive cells in active (visible) chunks only
        for chunk in snapshot.chunks where visibleChunks.contains(chunk.position) {
            for (index, material) in chunk.cells.enumerated() where material != .empty {
                let isPitchOrOil = material == .pitch || material == .oil
                let isBurning = isPitchOrOil ? chunk.thermalStates[index].isBurning : false
                if let emission = FixturePixels.emissiveLight(material: material, isBurning: isBurning) {
                    let worldX = chunk.position.x * Simulation.chunkWidth + index % Simulation.chunkWidth
                    let worldY = chunk.position.y * Simulation.chunkWidth + index / Simulation.chunkWidth
                    lights.append(RenderLightSource(
                        id: nextId,
                        type: .point,
                        position: CellPosition(x: worldX, y: worldY),
                        color: SIMD3<Float>(emission.r, emission.g, emission.b),
                        radius: emission.radius,
                        castsOcclusion: false,
                        intensity: emission.intensity
                    ))
                    nextId += 1
                }
            }
        }

        // Player light
        lights.append(RenderLightSource(
            id: 0,
            type: .point,
            position: character.cameraCenter,
            color: SIMD3<Float>(1.0, 1.0, 1.0),
            radius: 110.0,
            castsOcclusion: false,
            intensity: 0.6
        ))

        // Ambient light
        lights.append(RenderLightSource(
            id: 1,
            type: .ambient,
            position: CellPosition(x: 0, y: 0), // Position unused for ambient
            color: SIMD3<Float>(0.15, 0.15, 0.15),
            radius: 0,
            castsOcclusion: false,
            intensity: 1.0
        ))

        // Sort by id
        return lights.sorted { $0.id < $1.id }
    }
}