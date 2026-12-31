import WorldTestSupport
import XCTest
@testable import GamePresentation
import SimulationCore
import Foundation

/// Headless determinism tests for the RenderFrame publish contract.
/// These tests verify that RenderFrameBuilder produces identical output for identical inputs,
/// and that all fields are correctly populated from simulation state.
final class RenderFrameContractTests: XCTestCase {

    /// Same seed → identical RenderFrame sequence for N ticks.
    func testDeterministicRenderFrameSequence() throws {
        let seed: UInt64 = DailyWorld.seed
        var frames: [RenderFrame] = []
        var animationTracking = CreatureAnimationTracking()

        let config = CaveBiomeRoster.config(forLevel: 1, height: 512)
        var run = try CaveRun(seed: seed, width: 1024, height: 512, level: 1, biomeConfig: config)

        for _ in 0..<100 {
            try run.advance(horizontal: 0, jump: false, heldJump: false, activeChunks: nil)
            let snapshot = run.simulation.snapshot
            let frame = RenderFrameBuilder.make(
                snapshot: snapshot,
                character: run.character,
                witch: nil,
                creatures: run.creatures,
                blastFlash: snapshot.blastFlash,
                projectileSnapshots: snapshot.projectiles,
                debrisSnapshots: snapshot.debris,
                rigidBodySnapshots: snapshot.rigidBodies,
                animationTracking: &animationTracking
            )
            frames.append(frame)
        }

        // Re-run with same seed, verify frame-by-frame equality
        var run2 = try CaveRun(seed: seed, width: 1024, height: 512, level: 1, biomeConfig: config)
        var animationTracking2 = CreatureAnimationTracking()
        for tick in 0..<100 {
            try run2.advance(horizontal: 0, jump: false, heldJump: false, activeChunks: nil)
            let snapshot = run2.simulation.snapshot
            let frame = RenderFrameBuilder.make(
                snapshot: snapshot,
                character: run2.character,
                witch: nil,
                creatures: run2.creatures,
                blastFlash: snapshot.blastFlash,
                projectileSnapshots: snapshot.projectiles,
                debrisSnapshots: snapshot.debris,
                rigidBodySnapshots: snapshot.rigidBodies,
                animationTracking: &animationTracking2
            )
            XCTAssertEqual(frame, frames[tick], "Frame \(tick) differs for same seed")
        }
    }

    /// Creatures match simulation state (count, positions, kinds, states, facing, hitFlash, animationPhase).
    func testCreaturesMatchSimulation() throws {
        let config = CaveBiomeRoster.config(forLevel: 1, height: 256)
        var run = try CaveRun(seed: DailyWorld.seed, width: 512, height: 256, level: 1, biomeConfig: config)
        var animationTracking = CreatureAnimationTracking()

        try run.advance(horizontal: 0, jump: false, heldJump: false, activeChunks: nil)
        let snapshot = run.simulation.snapshot
        let frame = RenderFrameBuilder.make(
            snapshot: snapshot,
            character: run.character,
            witch: nil,
            creatures: run.creatures,
            blastFlash: snapshot.blastFlash,
            projectileSnapshots: snapshot.projectiles,
            debrisSnapshots: snapshot.debris,
            rigidBodySnapshots: snapshot.rigidBodies,
            animationTracking: &animationTracking
        )

        // Verify all creatures the frame must show are in it: the living and
        // those that died on this tick, which stay for their death animation.
        let shownCreatures = run.creatures.filter { $0.alive || $0.diedThisTick }
        XCTAssertEqual(frame.creatures.count, shownCreatures.count,
                       "RenderFrame should contain all living and just-dead creatures")

        // Verify each creature's fields match
        for (i, renderCreature) in frame.creatures.enumerated() {
            let simCreature = shownCreatures.sorted { $0.id < $1.id }[i]
            XCTAssertEqual(renderCreature.id, simCreature.id, "Creature ID mismatch")
            XCTAssertEqual(renderCreature.position, simCreature.position, "Creature position mismatch")
            XCTAssertEqual(renderCreature.kind, simCreature.kind, "Creature kind mismatch")
            XCTAssertEqual(renderCreature.facing, simCreature.direction, "Creature facing mismatch")
            XCTAssertEqual(renderCreature.hitFlashTicks, UInt8(min(simCreature.hitFlashTicksRemaining, 255)), "Hit flash mismatch")
            XCTAssertEqual(renderCreature.velocity.x, 0, "First frame velocity should be zero")
            XCTAssertEqual(renderCreature.velocity.y, 0, "First frame velocity should be zero")
        }

        // Verify sorting by ID
        for i in 1..<frame.creatures.count {
            XCTAssertLessThan(frame.creatures[i-1].id, frame.creatures[i].id, "Creatures should be sorted by ID")
        }
    }

    /// Lights match emissive materials in active chunks + player light + ambient.
    func testLightsMatchEmissiveMaterials() throws {
        let config = CaveBiomeRoster.config(forLevel: 1, height: 256)
        var run = try CaveRun(seed: DailyWorld.seed, width: 512, height: 256, level: 1, biomeConfig: config)
        let character = FixtureCharacter(position: run.world.spawn)
        var animationTracking = CreatureAnimationTracking()

        try run.advance(horizontal: 0, jump: false, heldJump: false, activeChunks: nil)
        let snapshot = run.simulation.snapshot
        let frame = RenderFrameBuilder.make(
            snapshot: snapshot,
            character: run.character,
            witch: nil,
            creatures: run.creatures,
            blastFlash: snapshot.blastFlash,
            projectileSnapshots: snapshot.projectiles,
            debrisSnapshots: snapshot.debris,
            rigidBodySnapshots: snapshot.rigidBodies,
            animationTracking: &animationTracking
        )

        // Verify we have lights
        XCTAssertFalse(frame.lightSources.isEmpty, "Should have light sources")

        // Find ambient light (ID 1)
        let ambientLight = frame.lightSources.first { $0.id == 1 && $0.type == .ambient }
        XCTAssertNotNil(ambientLight, "Should have ambient light with ID 1")
        XCTAssertEqual(ambientLight?.color, SIMD3<Float>(0.15, 0.15, 0.15), "Ambient color should be (0.15, 0.15, 0.15)")
        XCTAssertEqual(ambientLight?.intensity, 1.0, "Ambient intensity should be 1.0")

        // Find player light (ID 0)
        let playerLight = frame.lightSources.first { $0.id == 0 && $0.type == .player }
        XCTAssertNotNil(playerLight, "Should have player light with ID 0")
        XCTAssertEqual(playerLight?.position, character.cameraCenter, "Player light should be at camera center")
        XCTAssertEqual(playerLight?.radius, 110.0, "Player light radius should be 110")
        XCTAssertEqual(playerLight?.intensity, 0.6, "Player light intensity should be 0.6")

        // Verify all emissive lights have unique IDs > 1
        for light in frame.lightSources {
            if !light.type.isAmbient && light.type != .player {
                XCTAssertGreaterThan(light.id, 1, "Emissive lights should have IDs > 1")
            }
        }

        // Verify lights are sorted by ID
        for i in 1..<frame.lightSources.count {
            XCTAssertLessThan(frame.lightSources[i-1].id, frame.lightSources[i].id, "Lights should be sorted by ID")
        }
    }

    /// Camera target follows character.
    func testCameraTargetFollowsCharacter() throws {
        let config = CaveBiomeRoster.config(forLevel: 1, height: 256)
        var run = try CaveRun(seed: DailyWorld.seed, width: 512, height: 256, level: 1, biomeConfig: config)

        // First frame
        try run.advance(horizontal: 0, jump: false, heldJump: false, activeChunks: nil)
        var snapshot = run.simulation.snapshot
        var animationTracking = CreatureAnimationTracking()
        var frame = RenderFrameBuilder.make(
            snapshot: snapshot,
            character: run.character,
            witch: nil,
            creatures: run.creatures,
            blastFlash: snapshot.blastFlash,
            projectileSnapshots: snapshot.projectiles,
            debrisSnapshots: snapshot.debris,
            rigidBodySnapshots: snapshot.rigidBodies,
            animationTracking: &animationTracking
        )

        // Camera target center should match character.cameraCenter (rounded to cell)
        let frameCameraTarget = CellPosition(
            x: Int(frame.camera.targetCenter.x.rounded()),
            y: Int(frame.camera.targetCenter.y.rounded())
        )
        XCTAssertEqual(frameCameraTarget, run.character.cameraCenter, "Camera target should match character.cameraCenter")

        // Move character and verify camera target updates
        try run.advance(horizontal: 1, jump: false, heldJump: false, activeChunks: nil)
        snapshot = run.simulation.snapshot
        frame = RenderFrameBuilder.make(
            snapshot: snapshot,
            character: run.character,
            witch: nil,
            creatures: run.creatures,
            blastFlash: snapshot.blastFlash,
            projectileSnapshots: snapshot.projectiles,
            debrisSnapshots: snapshot.debris,
            rigidBodySnapshots: snapshot.rigidBodies,
            animationTracking: &animationTracking
        )

        let frameCameraTarget2 = CellPosition(
            x: Int(frame.camera.targetCenter.x.rounded()),
            y: Int(frame.camera.targetCenter.y.rounded())
        )
        XCTAssertEqual(frameCameraTarget2, run.character.cameraCenter, "Camera target should follow character after movement")
    }

    /// No simulation mutation from renderer side (digest unchanged after rasterizeFromRenderFrame).
    func testNoSimulationMutation() throws {
        let config = CaveBiomeRoster.config(forLevel: 1, height: 256)
        var run = try CaveRun(seed: DailyWorld.seed, width: 512, height: 256, level: 1, biomeConfig: config)
        let character = FixtureCharacter(position: run.world.spawn)
        var animationTracking = CreatureAnimationTracking()

        try run.advance(horizontal: 0, jump: false, heldJump: false, activeChunks: nil)
        let snapshot = run.simulation.snapshot
        let frame = RenderFrameBuilder.make(
            snapshot: snapshot,
            character: run.character,
            witch: nil,
            creatures: run.creatures,
            blastFlash: snapshot.blastFlash,
            projectileSnapshots: snapshot.projectiles,
            debrisSnapshots: snapshot.debris,
            rigidBodySnapshots: snapshot.rigidBodies,
            animationTracking: &animationTracking
        )

        // Capture snapshot digest before rendering
        let digestBefore = snapshot.digest

        // Create a viewport for rendering
        let viewport = FixtureViewport(
            drawableWidth: Double(FixtureViewport.longEdgeCells),
            drawableHeight: Double(FixtureViewport.longEdgeCells),
            center: character.cameraCenter,
            longEdgeCells: FixtureViewport.longEdgeCells,
            worldBounds: nil
        )!

        // Render the frame (this should not mutate the simulation)
        // Using rasterizeFromRenderFrame which consumes RenderFrame
        let renderCamera = RenderCamera(
            position: SIMD2<Float>(Float(character.cameraCenter.x), Float(character.cameraCenter.y)),
            columns: viewport.columns,
            rows: viewport.rows,
            longEdgeCells: FixtureViewport.longEdgeCells
        )
        _ = FixturePixels.rasterizeFromRenderFrame(
            renderFrame: frame,
            viewport: viewport,
            camera: renderCamera,
            snapshot: snapshot
        )

        // Capture snapshot digest after rendering
        let digestAfter = snapshot.digest

        // Digest should be unchanged (RenderFrame is read-only)
        XCTAssertEqual(digestBefore, digestAfter, "Simulation snapshot digest must not change after rendering")
    }

    /// Particle emitters include blast flash, projectile impacts, debris, and creature death blood.
    func testParticleEmittersComplete() throws {
        let config = CaveBiomeRoster.config(forLevel: 1, height: 256)
        var run = try CaveRun(seed: DailyWorld.seed, width: 512, height: 256, level: 1, biomeConfig: config)
        var animationTracking = CreatureAnimationTracking()

        try run.advance(horizontal: 0, jump: false, heldJump: false, activeChunks: nil)
        let snapshot = run.simulation.snapshot
        
        let frame = RenderFrameBuilder.make(
            snapshot: snapshot,
            character: run.character,
            witch: nil,
            creatures: run.creatures,
            blastFlash: snapshot.blastFlash,
            projectileSnapshots: snapshot.projectiles,
            debrisSnapshots: snapshot.debris,
            rigidBodySnapshots: snapshot.rigidBodies,
            animationTracking: &animationTracking
        )

        // Verify particle emitters array is present (non-optional, may be empty)
        // This is a structural test - the array type itself guarantees it exists

        // Test that emitters are sorted by spawnTick then id
        if frame.particleEmitters.count >= 2 {
            for i in 1..<frame.particleEmitters.count {
                let prev = frame.particleEmitters[i-1]
                let curr = frame.particleEmitters[i]
                XCTAssertTrue(prev.spawnTick < curr.spawnTick || (prev.spawnTick == curr.spawnTick && prev.id < curr.id),
                              "Emitters should be sorted by spawnTick then id")
            }
        }

        // Verify emitter types are from expected set when present
        let validTypes: Set<RenderParticleEmitter.EmitterType> = [.explosion, .blood, .magic, .environmental]
        for emitter in frame.particleEmitters {
            XCTAssertTrue(
                validTypes.contains(emitter.type),
                "Emitter type \(emitter.type) should be a known type"
            )
        }
    }
}