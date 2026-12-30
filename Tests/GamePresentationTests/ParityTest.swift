import WorldTestSupport
import XCTest
@testable import GamePresentation
import SimulationCore
import Foundation

final class ParityTest: XCTestCase {
    /// The two raster paths shade a creature that is winding up differently, so
    /// the parity fixtures leave such a creature out of both. So do they a dead
    /// one: only the render frame draws its short death animation.
    private func parityCreatures(_ run: CaveRun) -> [Creature] {
        run.creatures.filter { $0.alive && $0.state != .windingUp }
    }

    func testRasterizeParitySingleTick() throws {
        let seed: UInt64 = DailyWorld.seed
        let config = CaveBiomeRoster.config(forLevel: 1, height: 256)
        var run = try CaveRun(seed: seed, width: 512, height: 256, level: 1, biomeConfig: config)
        let character = FixtureCharacter(position: run.world.spawn)
        var animationTracking = CreatureAnimationTracking()
        
        try run.advance(horizontal: 0, jump: false, heldJump: false, activeChunks: nil)
        let snapshot = run.simulation.snapshot
        
        let frame = RenderFrameBuilder.make(
            snapshot: snapshot,
            previousSnapshot: nil,
            character: run.character,
            witch: nil,
            creatures: parityCreatures(run),
            blastFlash: snapshot.blastFlash,
            projectileSnapshots: snapshot.projectiles,
            debrisSnapshots: snapshot.debris,
            rigidBodySnapshots: snapshot.rigidBodies,
            animationTracking: &animationTracking
        )
        
        let viewport = FixtureViewport(
            drawableWidth: Double(FixtureViewport.longEdgeCells),
            drawableHeight: Double(FixtureViewport.longEdgeCells),
            center: character.cameraCenter,
            longEdgeCells: FixtureViewport.longEdgeCells,
            worldBounds: nil
        )!
        
        // OLD rasterize
        let oldResult = FixturePixels.rasterize(
            snapshot: snapshot,
            viewport: viewport,
            character: character,
            creatures: parityCreatures(run),
            frame: snapshot.tick
        )
        
        // NEW rasterizeFromRenderFrame
        let renderCamera = RenderCamera(
            position: SIMD2<Float>(Float(character.cameraCenter.x), Float(character.cameraCenter.y)),
            columns: viewport.columns,
            rows: viewport.rows,
            longEdgeCells: FixtureViewport.longEdgeCells
        )
        let newResult = FixturePixels.rasterizeFromRenderFrame(
            renderFrame: frame,
            viewport: viewport,
            camera: renderCamera,
            snapshot: snapshot
        )
        
        // Compare
        XCTAssertEqual(oldResult.pixels.count, newResult.pixels.count, "Pixel buffer size differs")
        if oldResult.pixels.count == newResult.pixels.count {
            for i in 0..<oldResult.pixels.count {
                if oldResult.pixels[i] != newResult.pixels[i] {
                    XCTFail("Pixel mismatch at index \(i): old=\(String(format: "0x%02x", oldResult.pixels[i])) new=\(String(format: "0x%02x", newResult.pixels[i]))")
                    break
                }
            }
        }
        print("Parity single tick: PASS")
    }
    
    func testRasterizeParityMultiTick() throws {
        let seed: UInt64 = DailyWorld.seed
        let config = CaveBiomeRoster.config(forLevel: 1, height: 256)
        var run = try CaveRun(seed: seed, width: 512, height: 256, level: 1, biomeConfig: config)
        _ = FixtureCharacter(position: run.world.spawn)
        var previousSnapshot: SimulationSnapshot? = nil
        var animationTracking = CreatureAnimationTracking()
        
        for tick in 0..<50 {
            // Simulate some input
            let horizontal: Int = (tick % 20 < 10) ? 1 : -1
            let jump = tick % 60 == 0
            try run.advance(horizontal: horizontal, jump: jump, heldJump: jump, activeChunks: nil)
            
            let snapshot = run.simulation.snapshot
            let frame = RenderFrameBuilder.make(
                snapshot: snapshot,
                previousSnapshot: previousSnapshot,
                character: run.character,
                witch: nil,
                creatures: parityCreatures(run),
                blastFlash: snapshot.blastFlash,
                projectileSnapshots: snapshot.projectiles,
                debrisSnapshots: snapshot.debris,
                rigidBodySnapshots: snapshot.rigidBodies,
                animationTracking: &animationTracking
            )
            
            let viewport = FixtureViewport(
                drawableWidth: Double(FixtureViewport.longEdgeCells),
                drawableHeight: Double(FixtureViewport.longEdgeCells),
                center: run.character.cameraCenter,
                longEdgeCells: FixtureViewport.longEdgeCells,
                worldBounds: nil
            )!
            
            // OLD rasterize
            let oldResult = FixturePixels.rasterize(
                snapshot: snapshot,
                viewport: viewport,
                character: run.character,
                creatures: parityCreatures(run),
                frame: snapshot.tick
            )
            
            // NEW rasterizeFromRenderFrame
            let renderCamera = RenderCamera(
                position: SIMD2<Float>(Float(run.character.cameraCenter.x), Float(run.character.cameraCenter.y)),
                columns: viewport.columns,
                rows: viewport.rows,
                longEdgeCells: FixtureViewport.longEdgeCells
            )
            let newResult = FixturePixels.rasterizeFromRenderFrame(
                renderFrame: frame,
                viewport: viewport,
                camera: renderCamera,
                snapshot: snapshot
            )
            
            // Compare
            XCTAssertEqual(oldResult.pixels.count, newResult.pixels.count, "Tick \(tick): Pixel buffer size differs")
            if oldResult.pixels.count == newResult.pixels.count {
                var mismatchCount = 0
                for i in 0..<oldResult.pixels.count {
                    if oldResult.pixels[i] != newResult.pixels[i] {
                        mismatchCount += 1
                        if mismatchCount <= 5 {
                            print("Tick \(tick) mismatch at \(i): old=\(String(format: "0x%02x", oldResult.pixels[i])) new=\(String(format: "0x%02x", newResult.pixels[i]))")
                        }
                    }
                }
                if mismatchCount > 0 {
                    print("Tick \(tick): \(mismatchCount) mismatches")
                    XCTFail("Tick \(tick): \(mismatchCount) pixel mismatches")
                    break
                }
            }
            previousSnapshot = snapshot
        }
        print("Parity multi-tick: PASS")
    }
    
    func testLightMapParity() throws {
        let seed: UInt64 = DailyWorld.seed
        let config = CaveBiomeRoster.config(forLevel: 1, height: 256)
        var run = try CaveRun(seed: seed, width: 512, height: 256, level: 1, biomeConfig: config)
        let character = FixtureCharacter(position: run.world.spawn)
        var animationTracking = CreatureAnimationTracking()
        
        try run.advance(horizontal: 0, jump: false, heldJump: false, activeChunks: nil)
        let snapshot = run.simulation.snapshot
        let frame = RenderFrameBuilder.make(
            snapshot: snapshot,
            previousSnapshot: nil,
            character: run.character,
            witch: nil,
            creatures: run.creatures,
            blastFlash: snapshot.blastFlash,
            projectileSnapshots: snapshot.projectiles,
            debrisSnapshots: snapshot.debris,
            rigidBodySnapshots: snapshot.rigidBodies,
            animationTracking: &animationTracking
        )
        
        let viewport = FixtureViewport(
            drawableWidth: Double(FixtureViewport.longEdgeCells),
            drawableHeight: Double(FixtureViewport.longEdgeCells),
            center: character.cameraCenter,
            longEdgeCells: FixtureViewport.longEdgeCells,
            worldBounds: nil
        )!
        
        // OLD lightMap
        let oldLight = FixturePixels.lightMap(snapshot: snapshot, viewport: viewport, character: character)
        
        // NEW lightMapFromRenderFrame
        let newLight = FixturePixels.lightMapFromRenderFrame(
            renderFrame: frame,
            viewport: viewport,
            snapshot: snapshot,
            residentChunks: nil
        )

        // Compare
        XCTAssertEqual(oldLight.count, newLight.count, "Light map buffer size differs")
        if oldLight.count == newLight.count {
            for i in 0..<oldLight.count {
                if oldLight[i] != newLight[i] {
                    let x = (i / 4) % viewport.columns
                    let y = (i / 4) / viewport.columns
                    let ch = i % 4
                    XCTFail("Light map mismatch at index \(i) [x=\(x), y=\(y), ch=\(ch)]: old=\(oldLight[i]) new=\(newLight[i])")
                    break
                }
            }
        }
        print("LightMap parity: PASS")
    }
    
    func testFullPipelineParity() throws {
        let seed: UInt64 = DailyWorld.seed
        let config = CaveBiomeRoster.config(forLevel: 1, height: 256)
        var run = try CaveRun(seed: seed, width: 512, height: 256, level: 1, biomeConfig: config)
        _ = FixtureCharacter(position: run.world.spawn)
        var previousSnapshot: SimulationSnapshot? = nil
        var animationTracking = CreatureAnimationTracking()
        
        for tick in 0..<20 {
            let horizontal: Int = (tick % 20 < 10) ? 1 : -1
            let jump = tick % 60 == 0
            try run.advance(horizontal: horizontal, jump: jump, heldJump: jump, activeChunks: nil)
            
            let snapshot = run.simulation.snapshot
            let frame = RenderFrameBuilder.make(
                snapshot: snapshot,
                previousSnapshot: previousSnapshot,
                character: run.character,
                witch: nil,
                creatures: run.creatures,
                blastFlash: snapshot.blastFlash,
                projectileSnapshots: snapshot.projectiles,
                debrisSnapshots: snapshot.debris,
                rigidBodySnapshots: snapshot.rigidBodies,
                animationTracking: &animationTracking
            )
            previousSnapshot = snapshot

            let viewport = FixtureViewport(
                drawableWidth: Double(FixtureViewport.longEdgeCells),
                drawableHeight: Double(FixtureViewport.longEdgeCells),
                center: run.character.cameraCenter,
                longEdgeCells: FixtureViewport.longEdgeCells,
                worldBounds: nil
            )!

            // Both pipelines light the frame from the same packed lights every tick.
            let projection = LightingPass.projectionCamera(for: nil, viewport: viewport)
            let fixtureSources = LightingPass.fixtureLightSources(
                snapshot: snapshot,
                viewport: viewport,
                character: run.character
            )
            XCTAssertEqual(
                LightingPass.packedLights(from: fixtureSources, camera: projection, width: viewport.columns, height: viewport.rows),
                LightingPass.packedLights(from: frame.lightSources, camera: projection, width: viewport.columns, height: viewport.rows),
                "Tick \(tick): packed lights differ"
            )

            // The lit comparison runs both full light maps, so it covers the final tick only.
            // testRasterizeParityMultiTick compares the unlit rasters of this run on every tick.
            guard tick == 19 else { continue }
            let oldRaster = FixturePixels.rasterize(
                snapshot: snapshot,
                viewport: viewport,
                character: run.character,
                creatures: run.creatures,
                frame: snapshot.tick
            )
            let renderCamera = RenderCamera(
                position: SIMD2<Float>(Float(run.character.cameraCenter.x), Float(run.character.cameraCenter.y)),
                columns: viewport.columns,
                rows: viewport.rows,
                longEdgeCells: FixtureViewport.longEdgeCells
            )
            let newRaster = FixturePixels.rasterizeFromRenderFrame(
                renderFrame: frame,
                viewport: viewport,
                camera: renderCamera,
                snapshot: snapshot
            )
            let oldLight = FixturePixels.lightMap(snapshot: snapshot, viewport: viewport, character: run.character)
            var oldPixels = oldRaster.pixels
            FixturePixels.applyLightMap(to: &oldPixels, lightMap: oldLight, width: viewport.columns, height: viewport.rows, ambient: 0.15)
            let newLight = FixturePixels.lightMapFromRenderFrame(
                renderFrame: frame,
                viewport: viewport,
                snapshot: snapshot,
                residentChunks: nil
            )
            var newPixels = newRaster.pixels
            FixturePixels.applyLightMap(to: &newPixels, lightMap: newLight, width: viewport.columns, height: viewport.rows, ambient: 0.15)

            // Compare final lit pixels
            XCTAssertEqual(oldPixels.count, newPixels.count, "Tick \(tick): Final pixel buffer size differs")
            if oldPixels.count == newPixels.count {
                var mismatchCount = 0
                for i in 0..<oldPixels.count {
                    if oldPixels[i] != newPixels[i] {
                        mismatchCount += 1
                        if mismatchCount <= 5 {
                            print("Tick \(tick) final mismatch at \(i): old=\(String(format: "0x%02x", oldPixels[i])) new=\(String(format: "0x%02x", newPixels[i]))")
                        }
                    }
                }
                if mismatchCount > 0 {
                    print("Tick \(tick): \(mismatchCount) final mismatches")
                    XCTFail("Tick \(tick): \(mismatchCount) final pixel mismatches")
                    break
                }
            }
        }
        print("Full pipeline parity: PASS")
    }

    /// Both rasterize paths draw the cave biome's background identically.
    func testRasterizeParityWithBiomeBackground() throws {
        let config = CaveBiomeRoster.config(forLevel: 1, height: 256)
        var run = try CaveRun(seed: DailyWorld.seed, width: 512, height: 256, level: 1, biomeConfig: config)
        let character = FixtureCharacter(position: run.world.spawn)
        var animationTracking = CreatureAnimationTracking()
        try run.advance(horizontal: 0, jump: false, heldJump: false, activeChunks: nil)
        let snapshot = run.simulation.snapshot
        let background = BackgroundBiomeSource.cave(run.biomeName)
        guard case .uniform = background else {
            return XCTFail("level 1 biome \(run.biomeName) has a background style")
        }
        let frame = RenderFrameBuilder.make(
            snapshot: snapshot,
            previousSnapshot: nil,
            character: run.character,
            witch: nil,
            creatures: parityCreatures(run),
            blastFlash: snapshot.blastFlash,
            projectileSnapshots: snapshot.projectiles,
            debrisSnapshots: snapshot.debris,
            rigidBodySnapshots: snapshot.rigidBodies,
            animationTracking: &animationTracking,
            background: background
        )
        let viewport = try XCTUnwrap(FixtureViewport(
            drawableWidth: Double(FixtureViewport.longEdgeCells),
            drawableHeight: Double(FixtureViewport.longEdgeCells),
            center: character.cameraCenter,
            longEdgeCells: FixtureViewport.longEdgeCells,
            worldBounds: nil
        ))
        let renderCamera = RenderCamera(
            position: SIMD2<Float>(Float(character.cameraCenter.x), Float(character.cameraCenter.y)),
            columns: viewport.columns,
            rows: viewport.rows,
            longEdgeCells: FixtureViewport.longEdgeCells
        )
        let legacy = FixturePixels.rasterize(
            snapshot: snapshot, viewport: viewport, character: character, creatures: parityCreatures(run), frame: snapshot.tick
        )
        let old = FixturePixels.rasterize(
            snapshot: snapshot, viewport: viewport, character: character, creatures: parityCreatures(run),
            frame: snapshot.tick, background: background
        )
        let new = FixturePixels.rasterizeFromRenderFrame(
            renderFrame: frame, viewport: viewport, camera: renderCamera, snapshot: snapshot
        )
        XCTAssertEqual(old.pixels, new.pixels, "rasterize and rasterizeFromRenderFrame agree with the biome background")
        XCTAssertNotEqual(old.pixels, legacy.pixels, "the biome background reaches the raster")
    }
}
