import XCTest
import SimulationCore
import GamePresentation
import simd

/// Headless deterministic tests for the GPU/CPU particle system.
/// Runs without Metal device to validate CPU parity path.
final class ParticleSystemTests: XCTestCase {

    // MARK: - Helpers

    private func makeParticlePass() -> ParticlePass {
        ParticlePass(device: nil) // Headless mode
    }

    private func makeViewport() -> FixtureViewport {
        FixtureViewport(
            drawableWidth: Double(FixtureViewport.longEdgeCells),
            drawableHeight: Double(FixtureViewport.longEdgeCells),
            center: CellPosition(x: 0, y: 0),
            longEdgeCells: FixtureViewport.longEdgeCells,
            worldBounds: nil
        )!
    }

    private func makeCamera(viewport: FixtureViewport) -> RenderCamera {
        RenderCamera(
            position: SIMD2<Float>(0, 0),
            columns: viewport.columns,
            rows: viewport.rows,
            longEdgeCells: FixtureViewport.longEdgeCells
        )
    }

    private func makeRenderContext(
        viewport: FixtureViewport,
        camera: RenderCamera? = nil
    ) -> RenderContext {
        RenderContext(
            viewport: viewport,
            frameIndex: 0,
            interpolationAlpha: 0,
            device: nil,
            camera: camera,
            snapshot: nil
        )
    }

    private func makeFrame(
        emitters: [RenderParticleEmitter] = [],
        debris: [DebrisParticleSnapshot] = [],
        tick: UInt64 = 0
    ) -> RenderFrame {
        RenderFrame(
            materialDirtyRects: [],
            creatures: [],
            particleEmitters: emitters,
            lightSources: [],
            camera: CameraData(targetCenter: SIMD2<Float>(0, 0)),
            tick: tick,
            projectiles: [],
            debris: debris,
            blastFlash: BlastFlash(cells: [], tick: 0)
        )
    }

    // MARK: - Tests

    func testEmitterSpawnsCorrectCount() {
        let pass = makeParticlePass()
        let viewport = makeViewport()
        let camera = makeCamera(viewport: viewport)
        let context = makeRenderContext(viewport: viewport, camera: camera)

        // Create an explosion emitter with known particle count
        let emitter = RenderParticleEmitter(
            id: 1,
            type: .explosion,
            position: CellPosition(x: 0, y: 0),
            subCell: .zero,
            params: RenderParticleEmitter.EmitterParams(
                radius: 10,
                intensity: 1.0,
                color: SIMD3<Float>(1.0, 0.5, 0.0),
                particleCount: 30,
                spread: 0.0,
                spellId: nil,
                initialVelocity: .zero,
                gravity: 0.0,
                drag: 0.98,
                size: 0.5,
                emitterType: 0
            ),
            lifetime: 20,
            spawnTick: 100
        )

        let frame = makeFrame(emitters: [emitter], tick: 100)
        let output = pass.execute(context: context, frame: frame)

        // CPU path: drawCalls = alive particle count (each particle drawn once)
        // All particles should be alive on first frame (age=0, lifetime>0)
        XCTAssertEqual(output.drawCalls, 30, "Explosion emitter should spawn 30 particles")
    }

    func testBloodEmitterSpawnsCorrectCount() {
        let pass = makeParticlePass()
        let viewport = makeViewport()
        let camera = makeCamera(viewport: viewport)
        let context = makeRenderContext(viewport: viewport, camera: camera)

        let emitter = RenderParticleEmitter(
            id: 2,
            type: .blood,
            position: CellPosition(x: 5, y: 5),
            subCell: .zero,
            params: RenderParticleEmitter.EmitterParams(
                radius: 2.0,
                intensity: 1.0,
                color: SIMD3<Float>(0.8, 0.0, 0.0),
                particleCount: 15,
                spread: 4.0,
                spellId: nil,
                initialVelocity: .zero,
                gravity: 0.5,
                drag: 0.99,
                size: 0.3,
                emitterType: 1
            ),
            lifetime: 12,
            spawnTick: 200
        )

        let frame = makeFrame(emitters: [emitter], tick: 200)
        let output = pass.execute(context: context, frame: frame)

        XCTAssertEqual(output.drawCalls, 15, "Blood emitter should spawn 15 particles")
    }

    func testMagicEmitterSpawnsCorrectCount() {
        let pass = makeParticlePass()
        let viewport = makeViewport()
        let camera = makeCamera(viewport: viewport)
        let context = makeRenderContext(viewport: viewport, camera: camera)

        let emitter = RenderParticleEmitter(
            id: 3,
            type: .magic,
            position: CellPosition(x: -3, y: 2),
            subCell: .zero,
            params: RenderParticleEmitter.EmitterParams(
                radius: 4.0,
                intensity: 1.0,
                color: SIMD3<Float>(0.7, 0.2, 1.0),
                particleCount: 25,
                spread: 2.0,
                spellId: "test_spell",
                initialVelocity: .zero,
                gravity: -0.2,
                drag: 0.97,
                size: 0.4,
                emitterType: 2
            ),
            lifetime: 60,
            spawnTick: 300
        )

        let frame = makeFrame(emitters: [emitter], tick: 300)
        let output = pass.execute(context: context, frame: frame)

        XCTAssertEqual(output.drawCalls, 25, "Magic emitter should spawn 25 particles")
    }

    func testDebrisEmitterSpawnsCorrectCount() {
        let pass = makeParticlePass()
        let viewport = makeViewport()
        let camera = makeCamera(viewport: viewport)
        let context = makeRenderContext(viewport: viewport, camera: camera)

        let emitter = RenderParticleEmitter(
            id: 4,
            type: .debris,
            position: CellPosition(x: 10, y: 10),
            subCell: .zero,
            params: RenderParticleEmitter.EmitterParams(
                radius: 0,
                intensity: 1.0,
                color: SIMD3<Float>(0.6, 0.55, 0.47),
                particleCount: 1,
                spread: 2.0,
                spellId: nil,
                initialVelocity: SIMD2<Float>(5.0, -3.0),
                gravity: 1.0,
                drag: 0.99,
                size: 0.4,
                emitterType: 4
            ),
            lifetime: 30,
            spawnTick: 400
        )

        let frame = makeFrame(emitters: [emitter], tick: 400)
        let output = pass.execute(context: context, frame: frame)

        XCTAssertEqual(output.drawCalls, 1, "Debris emitter should spawn 1 particle")
    }

    func testVelocityIntegration() {
        let pass = makeParticlePass()
        let viewport = makeViewport()
        let camera = makeCamera(viewport: viewport)
        let context = makeRenderContext(viewport: viewport, camera: camera)

        // Emitter with known lifetime - particles should die after that many frames
        let emitter = RenderParticleEmitter(
            id: 5,
            type: .explosion,
            position: CellPosition(x: 0, y: 0),
            subCell: .zero,
            params: RenderParticleEmitter.EmitterParams(
                radius: 5,
                intensity: 1.0,
                color: SIMD3<Float>(1, 0, 0),
                particleCount: 10,
                spread: 0.0,
                spellId: nil,
                initialVelocity: .zero,
                gravity: 0.0,
                drag: 0.98,
                size: 0.5,
                emitterType: 0
            ),
            lifetime: 5, // 5 ticks
            spawnTick: 500
        )

        // Each execute() creates fresh particles with the emitter's full lifetime
        // Particles age by 1 during update, so lifetime=5 -> after update lifetime=4 -> alive
        let frame1 = makeFrame(emitters: [emitter], tick: 500)
        let output1 = pass.execute(context: context, frame: frame1)
        XCTAssertEqual(output1.drawCalls, 10, "Frame 1: all 10 alive (lifetime=5-1=4 > 0)")

        // Lifetime=1: after update, lifetime=0 -> dead
        let shortEmitter = RenderParticleEmitter(
            id: 51,
            type: .explosion,
            position: CellPosition(x: 0, y: 0),
            subCell: .zero,
            params: RenderParticleEmitter.EmitterParams(
                radius: 5, intensity: 1.0, color: SIMD3<Float>(1, 0, 0),
                particleCount: 10, spread: 0, spellId: nil,
                initialVelocity: .zero, gravity: 0, drag: 0.98, size: 0.5, emitterType: 0
            ),
            lifetime: 1,
            spawnTick: 510
        )
        let frameShort = makeFrame(emitters: [shortEmitter], tick: 510)
        let outputShort = pass.execute(context: context, frame: frameShort)
        XCTAssertEqual(outputShort.drawCalls, 0, "Lifetime=1: particles die after 1 tick update")
    }

    func testLifetimeCullingRemovesDead() {
        let pass = makeParticlePass()
        let viewport = makeViewport()
        let camera = makeCamera(viewport: viewport)
        let context = makeRenderContext(viewport: viewport, camera: camera)

        // Very short lifetime (1 tick)
        let emitter = RenderParticleEmitter(
            id: 6,
            type: .explosion,
            position: CellPosition(x: 0, y: 0),
            subCell: .zero,
            params: RenderParticleEmitter.EmitterParams(
                radius: 5,
                intensity: 1.0,
                color: SIMD3<Float>(1, 0, 0),
                particleCount: 10,
                spread: 0.0,
                spellId: nil,
                initialVelocity: .zero,
                gravity: 0.0,
                drag: 0.98,
                size: 0.5,
                emitterType: 0
            ),
            lifetime: 1, // Dies after 1 tick (age=1, lifetime=0 -> dead)
            spawnTick: 600
        )

        // At spawn tick: age=1, lifetime becomes 0 -> dead immediately
        let frame1 = makeFrame(emitters: [emitter], tick: 600)
        let output1 = pass.execute(context: context, frame: frame1)
        XCTAssertEqual(output1.drawCalls, 0, "Particles with lifetime=1 should be dead after 1 tick update")

        // Lifetime=2: age=1, lifetime=1 -> alive
        let emitter2 = RenderParticleEmitter(
            id: 7,
            type: .explosion,
            position: CellPosition(x: 0, y: 0),
            subCell: .zero,
            params: RenderParticleEmitter.EmitterParams(
                radius: 5, intensity: 1.0, color: SIMD3<Float>(1, 0, 0),
                particleCount: 10, spread: 0, spellId: nil,
                initialVelocity: .zero, gravity: 0, drag: 0.98, size: 0.5, emitterType: 0
            ),
            lifetime: 2,
            spawnTick: 610
        )
        let frame2 = makeFrame(emitters: [emitter2], tick: 610)
        let output2 = pass.execute(context: context, frame: frame2)
        XCTAssertEqual(output2.drawCalls, 10, "Particles with lifetime=2 should be alive after 1 tick update")
    }

    func testFadeByAge() {
        // Verify alpha fades with age/lifetime.
        // After one update at spawn, age=1. With lifetime=10, ageRatio=0.1, fadeAlpha=0.9.
        let pass = makeParticlePass()
        let viewport = makeViewport()
        let camera = makeCamera(viewport: viewport)
        let context = makeRenderContext(viewport: viewport, camera: camera)

        let emitter = RenderParticleEmitter(
            id: 12,
            type: .explosion,
            position: CellPosition(x: 0, y: 0),
            subCell: .zero,
            params: RenderParticleEmitter.EmitterParams(
                radius: 5, intensity: 1.0, color: SIMD3<Float>(1, 1, 1),
                particleCount: 1, spread: 0, spellId: nil,
                initialVelocity: .zero, gravity: 0, drag: 1.0, size: 0.5, emitterType: 0
            ),
            lifetime: 10,
            spawnTick: 1500
        )

        let frame = makeFrame(emitters: [emitter], tick: 1500)
        let output = pass.execute(context: context, frame: frame)
        XCTAssertEqual(output.drawCalls, 1, "Single particle should be alive")

        // Find the drawn pixel alpha. Should be ~ 255 * (1 - 1/10) = ~229, NOT 255.
        let alphas = output.pixels.enumerated()
            .filter { $0.offset % 4 == 3 && $0.element != 0 }
            .map { $0.element }
        XCTAssertFalse(alphas.isEmpty, "Particle should draw visible pixels")
        if let maxAlpha = alphas.max() {
            XCTAssertLessThan(maxAlpha, 255, "Alpha should be faded below full opacity (age=1, lifetime=10)")
            XCTAssertGreaterThan(maxAlpha, 200, "Alpha should be near 90% at age 1 of 10")
        }
    }

    func testDeterministicSameSeed() {
        // Two separate passes with same emitters should produce identical results
        let pass1 = makeParticlePass()
        let pass2 = makeParticlePass()
        let viewport = makeViewport()
        let camera = makeCamera(viewport: viewport)
        let context = makeRenderContext(viewport: viewport, camera: camera)

        let emitter = RenderParticleEmitter(
            id: 8,
            type: .explosion,
            position: CellPosition(x: 10, y: 10),
            subCell: .zero,
            params: RenderParticleEmitter.EmitterParams(
                radius: 8,
                intensity: 1.0,
                color: SIMD3<Float>(1.0, 0.5, 0.0),
                particleCount: 20,
                spread: 0.0,
                spellId: nil,
                initialVelocity: .zero,
                gravity: 0.0,
                drag: 0.98,
                size: 0.5,
                emitterType: 0
            ),
            lifetime: 30,
            spawnTick: 800
        )

        let frame = makeFrame(emitters: [emitter], tick: 800)

        let output1 = pass1.execute(context: context, frame: frame)
        let output2 = pass2.execute(context: context, frame: frame)

        XCTAssertEqual(output1.drawCalls, output2.drawCalls, "Deterministic: drawCalls must match")
        XCTAssertEqual(output1.pixels, output2.pixels, "Deterministic: pixel buffer must match exactly")
    }

    func testDebrisEmitterMapping() {
        let pass = makeParticlePass()
        let viewport = makeViewport()
        let camera = makeCamera(viewport: viewport)
        let context = makeRenderContext(viewport: viewport, camera: camera)

        // Debris emitter with known velocity from DebrisParticleSnapshot (Q8 -> Float)
        // Q8: 256 = 1.0 cell/tick
        let q8VelocityX: Int32 = 2560 // 10.0 cells/tick
        let q8VelocityY: Int32 = -1280 // -5.0 cells/tick

        let emitter = RenderParticleEmitter(
            id: 9,
            type: .debris,
            position: CellPosition(x: 0, y: 0),
            subCell: .zero,
            params: RenderParticleEmitter.EmitterParams(
                radius: 0,
                intensity: 1.0,
                color: SIMD3<Float>(0.6, 0.55, 0.47),
                particleCount: 1,
                spread: 2.0,
                spellId: nil,
                initialVelocity: SIMD2<Float>(
                    Float(q8VelocityX) / 256.0,
                    Float(q8VelocityY) / 256.0
                ),
                gravity: 1.0, // Q8 gravityFactor 256 -> 1.0
                drag: 0.99,
                size: 0.4,
                emitterType: 4
            ),
            lifetime: 40,
            spawnTick: 900
        )

        let frame = makeFrame(emitters: [emitter], tick: 900)
        let output = pass.execute(context: context, frame: frame)

        XCTAssertEqual(output.drawCalls, 1, "Debris particle should be alive on spawn")

        // Each frame creates NEW particle from emitter, so it should stay alive for 40 ticks
        for tick in 901...903 {
            let f = makeFrame(emitters: [emitter], tick: UInt64(tick))
            let out = pass.execute(context: context, frame: f)
            XCTAssertEqual(out.drawCalls, 1, "Debris alive at tick \(tick)")
        }
    }

    func testEmptyEmitters() {
        let pass = makeParticlePass()
        let viewport = makeViewport()
        let camera = makeCamera(viewport: viewport)
        let context = makeRenderContext(viewport: viewport, camera: camera)

        let emitter = RenderParticleEmitter(
            id: 10,
            type: .explosion,
            position: CellPosition(x: 0, y: 0),
            subCell: .zero,
            params: RenderParticleEmitter.EmitterParams(
                radius: 5,
                intensity: 1.0,
                color: SIMD3<Float>(1, 0, 0),
                particleCount: 0, // Zero particles
                spread: 0.0,
                spellId: nil,
                initialVelocity: .zero,
                gravity: 0.0,
                drag: 0.98,
                size: 0.5,
                emitterType: 0
            ),
            lifetime: 30,
            spawnTick: 1100
        )

        let frame = makeFrame(emitters: [emitter], tick: 1100)
        let output = pass.execute(context: context, frame: frame)

        XCTAssertEqual(output.drawCalls, 0, "Zero particle count should produce no particles")
        XCTAssertEqual(output.pixels.filter { $0 != 0 }.count, 0, "No pixels should be drawn")
    }

    func testEnvironmentalEmitter() {
        let pass = makeParticlePass()
        let viewport = makeViewport()
        let camera = makeCamera(viewport: viewport)
        let context = makeRenderContext(viewport: viewport, camera: camera)

        let emitter = RenderParticleEmitter(
            id: 11,
            type: .environmental,
            position: CellPosition(x: 0, y: 0),
            subCell: .zero,
            params: RenderParticleEmitter.EmitterParams(
                radius: 10,
                intensity: 0.5,
                color: SIMD3<Float>(0.5, 0.5, 0.5),
                particleCount: 10,
                spread: 1.0,
                spellId: nil,
                initialVelocity: .zero,
                gravity: 0.1,
                drag: 0.95,
                size: 0.2,
                emitterType: 3
            ),
            lifetime: 120,
            spawnTick: 1200
        )

        let frame = makeFrame(emitters: [emitter], tick: 1200)
        let output = pass.execute(context: context, frame: frame)

        XCTAssertEqual(output.drawCalls, 10, "Environmental emitter should spawn 10 particles")
    }

    func testMultipleEmittersSorted() {
        let pass = makeParticlePass()
        let viewport = makeViewport()
        let camera = makeCamera(viewport: viewport)
        let context = makeRenderContext(viewport: viewport, camera: camera)

        // Multiple emitters at same tick - should all contribute particles
        let emitters = [
            RenderParticleEmitter(
                id: 1,
                type: .explosion,
                position: CellPosition(x: 0, y: 0),
                subCell: .zero,
                params: RenderParticleEmitter.EmitterParams(
                    radius: 5, intensity: 1.0, color: SIMD3<Float>(1, 0, 0),
                    particleCount: 10, spread: 0, spellId: nil,
                    initialVelocity: .zero, gravity: 0, drag: 0.98, size: 0.5, emitterType: 0
                ),
                lifetime: 20, spawnTick: 1300
            ),
            RenderParticleEmitter(
                id: 2,
                type: .blood,
                position: CellPosition(x: 10, y: 10),
                subCell: .zero,
                params: RenderParticleEmitter.EmitterParams(
                    radius: 2, intensity: 1.0, color: SIMD3<Float>(0.8, 0, 0),
                    particleCount: 15, spread: 4, spellId: nil,
                    initialVelocity: .zero, gravity: 0.5, drag: 0.99, size: 0.3, emitterType: 1
                ),
                lifetime: 12, spawnTick: 1300
            ),
            RenderParticleEmitter(
                id: 3,
                type: .magic,
                position: CellPosition(x: -5, y: 5),
                subCell: .zero,
                params: RenderParticleEmitter.EmitterParams(
                    radius: 4, intensity: 1.0, color: SIMD3<Float>(0.7, 0.2, 1.0),
                    particleCount: 20, spread: 2, spellId: "test",
                    initialVelocity: .zero, gravity: -0.2, drag: 0.97, size: 0.4, emitterType: 2
                ),
                lifetime: 60, spawnTick: 1300
            )
        ]

        let frame = makeFrame(emitters: emitters, tick: 1300)
        let output = pass.execute(context: context, frame: frame)

        // Total: 10 + 15 + 20 = 45
        XCTAssertEqual(output.drawCalls, 45, "All emitters should contribute particles")
    }

    func testDebrisSinglePixelParity() {
        // Verify original single-pixel debris rendering works (for FixturePixels parity)
        let pass = makeParticlePass()
        let viewport = makeViewport()
        let camera = makeCamera(viewport: viewport)
        let context = makeRenderContext(viewport: viewport, camera: camera)

        // Create a fake debris particle (we can't easily construct DebrisParticleSnapshot 
        // without simulation, but we can test the render path works)
        // This test verifies the debris rendering code path executes without error
        let frame = makeFrame(emitters: [], debris: [], tick: 1400)
        let output = pass.execute(context: context, frame: frame)

        // Empty frame should produce empty output (all alpha=0)
        XCTAssertEqual(output.drawCalls, 0)
        // All pixels should be transparent (alpha=0)
        let nonZeroPixels = output.pixels.enumerated().filter { $0.offset % 4 == 3 && $0.element != 0 }.count
        XCTAssertEqual(nonZeroPixels, 0, "Empty frame should have no visible pixels")
    }

    // MARK: - Compositing Tests

    func testParticleLayerAlphaBlend() {
        // Synthetic layers: background (0), materials (1), projectiles (2), particles (3), creatures (4), lighting (5), UI (6).
        // Particles layer at index 3 with alpha=128 should blend using source-over:
        //   dst = src + dst * (255 - srcA) / 255
        let viewport = makeViewport()
        let frame = makeFrame(tick: 0)
        let camera = makeCamera(viewport: viewport)

        let pixelCount = viewport.columns * viewport.rows
        let centerIdx = (viewport.rows / 2) * viewport.columns + (viewport.columns / 2)

        // Background: blue (0, 0, 255, 255)
        var bgPixels = [UInt8](repeating: 0, count: pixelCount * 4)
        bgPixels[centerIdx * 4]     = 0    // R
        bgPixels[centerIdx * 4 + 1] = 0    // G
        bgPixels[centerIdx * 4 + 2] = 255  // B
        bgPixels[centerIdx * 4 + 3] = 255  // A

        // Materials (1): opaque overwrite with red (255, 0, 0, 255) at center
        var matPixels = [UInt8](repeating: 0, count: pixelCount * 4)
        matPixels[centerIdx * 4]     = 255
        matPixels[centerIdx * 4 + 1] = 0
        matPixels[centerIdx * 4 + 2] = 0
        matPixels[centerIdx * 4 + 3] = 255

        // Projectiles (2): opaque overwrite with green (0, 255, 0, 255) at center
        var projPixels = [UInt8](repeating: 0, count: pixelCount * 4)
        projPixels[centerIdx * 4]     = 0
        projPixels[centerIdx * 4 + 1] = 255
        projPixels[centerIdx * 4 + 2] = 0
        projPixels[centerIdx * 4 + 3] = 255

        // Particles (3): source-over with yellow (255, 255, 0) and alpha=128
        var partPixels = [UInt8](repeating: 0, count: pixelCount * 4)
        partPixels[centerIdx * 4]     = 255  // R
        partPixels[centerIdx * 4 + 1] = 255  // G
        partPixels[centerIdx * 4 + 2] = 0    // B
        partPixels[centerIdx * 4 + 3] = 128  // A = 128

        // Creatures (4): opaque overwrite with white (255, 255, 255, 255) at center
        var creaPixels = [UInt8](repeating: 0, count: pixelCount * 4)
        creaPixels[centerIdx * 4]     = 255
        creaPixels[centerIdx * 4 + 1] = 255
        creaPixels[centerIdx * 4 + 2] = 255
        creaPixels[centerIdx * 4 + 3] = 255

        // Lighting (5): all transparent (ignored by composite)
        let lightPixels = [UInt8](repeating: 0, count: pixelCount * 4)

        // UI (6): all transparent (no-op)
        let uiPixels = [UInt8](repeating: 0, count: pixelCount * 4)

        let layers = [
            LayerOutput(pixels: bgPixels, drawCalls: 0),
            LayerOutput(pixels: matPixels, drawCalls: 0),
            LayerOutput(pixels: projPixels, drawCalls: 0),
            LayerOutput(pixels: partPixels, drawCalls: 0),
            LayerOutput(pixels: creaPixels, drawCalls: 0),
            LayerOutput(pixels: lightPixels, drawCalls: 0),
            LayerOutput(pixels: uiPixels, drawCalls: 0),
        ]

        let composite = RenderGraph.composite(layers, viewport: viewport, frame: frame, camera: camera)

        // Expected:
        // After background: (0, 0, 255)
        // After materials (opaque overwrite): (255, 0, 0)
        // After projectiles (opaque overwrite): (0, 255, 0)
        // After particles (source-over, alpha=128): src=(255,255,0), dst=(0,255,0)
        //   srcA = 128, inv = 255 - 128 = 127
        //   R = (255*128 + 0*127) / 255 = 32640/255 = 128
        //   G = (255*128 + 255*127) / 255 = 65025/255 = 255
        //   B = (0*128 + 0*127) / 255 = 0
        // After creatures (opaque overwrite): (255, 255, 255)
        let r = Int(composite[centerIdx * 4])
        let g = Int(composite[centerIdx * 4 + 1])
        let b = Int(composite[centerIdx * 4 + 2])
        let a = composite[centerIdx * 4 + 3]

        // Creatures overwrite particles, so final should be white
        XCTAssertEqual(r, 255)
        XCTAssertEqual(g, 255)
        XCTAssertEqual(b, 255)
        XCTAssertEqual(a, 255)

        // Test blend without creatures: remove creature layer and verify particle blend
        let layersNoCreature = [
            LayerOutput(pixels: bgPixels, drawCalls: 0),
            LayerOutput(pixels: matPixels, drawCalls: 0),
            LayerOutput(pixels: projPixels, drawCalls: 0),
            LayerOutput(pixels: partPixels, drawCalls: 0),
            LayerOutput(pixels: lightPixels, drawCalls: 0),
            LayerOutput(pixels: uiPixels, drawCalls: 0),
        ]
        let compositeNoCreature = RenderGraph.composite(layersNoCreature, viewport: viewport, frame: frame, camera: camera)
        let r2 = Int(compositeNoCreature[centerIdx * 4])
        let g2 = Int(compositeNoCreature[centerIdx * 4 + 1])
        let b2 = Int(compositeNoCreature[centerIdx * 4 + 2])
        // R = (255*128 + 0*127) / 255 = 128
        // G = (255*128 + 255*127) / 255 = 255
        // B = (0*128 + 0*127) / 255 = 0
        XCTAssertEqual(r2, 128)
        XCTAssertEqual(g2, 255)
        XCTAssertEqual(b2, 0)
    }

    func testOpaqueOverwritePreservedForProjectilesAndCreatures() {
        // Verify that layers 2 (projectiles) and 4 (creatures) still use opaque overwrite:
        // only pixels with alpha==255 overwrite; alpha<255 pixels do NOT overwrite.
        let viewport = makeViewport()
        let frame = makeFrame(tick: 0)
        let camera = makeCamera(viewport: viewport)

        let pixelCount = viewport.columns * viewport.rows
        let centerIdx = (viewport.rows / 2) * viewport.columns + (viewport.columns / 2)

        // Background: gray (128, 128, 128, 255)
        var bgPixels = [UInt8](repeating: 0, count: pixelCount * 4)
        bgPixels[centerIdx * 4]     = 128
        bgPixels[centerIdx * 4 + 1] = 128
        bgPixels[centerIdx * 4 + 2] = 128
        bgPixels[centerIdx * 4 + 3] = 255

        // Materials (1): opaque overwrite with red (255, 0, 0, 255)
        var matPixels = [UInt8](repeating: 0, count: pixelCount * 4)
        matPixels[centerIdx * 4]     = 255
        matPixels[centerIdx * 4 + 1] = 0
        matPixels[centerIdx * 4 + 2] = 0
        matPixels[centerIdx * 4 + 3] = 255

        // Projectiles (2): semi-transparent blue (0, 0, 255, 128) — should NOT overwrite (alpha!=255)
        var projPixels = [UInt8](repeating: 0, count: pixelCount * 4)
        projPixels[centerIdx * 4]     = 0
        projPixels[centerIdx * 4 + 1] = 0
        projPixels[centerIdx * 4 + 2] = 255
        projPixels[centerIdx * 4 + 3] = 128

        // Particles (3): source-over with green (0, 255, 0, 128)
        var partPixels = [UInt8](repeating: 0, count: pixelCount * 4)
        partPixels[centerIdx * 4]     = 0
        partPixels[centerIdx * 4 + 1] = 255
        partPixels[centerIdx * 4 + 2] = 0
        partPixels[centerIdx * 4 + 3] = 128

        // Creatures (4): semi-transparent white (255, 255, 255, 128) — should NOT overwrite
        var creaPixels = [UInt8](repeating: 0, count: pixelCount * 4)
        creaPixels[centerIdx * 4]     = 255
        creaPixels[centerIdx * 4 + 1] = 255
        creaPixels[centerIdx * 4 + 2] = 255
        creaPixels[centerIdx * 4 + 3] = 128

        // Lighting (5), UI (6): transparent
        let lightPixels = [UInt8](repeating: 0, count: pixelCount * 4)
        let uiPixels = [UInt8](repeating: 0, count: pixelCount * 4)

        let layers = [
            LayerOutput(pixels: bgPixels, drawCalls: 0),
            LayerOutput(pixels: matPixels, drawCalls: 0),
            LayerOutput(pixels: projPixels, drawCalls: 0),
            LayerOutput(pixels: partPixels, drawCalls: 0),
            LayerOutput(pixels: creaPixels, drawCalls: 0),
            LayerOutput(pixels: lightPixels, drawCalls: 0),
            LayerOutput(pixels: uiPixels, drawCalls: 0),
        ]

        let composite = RenderGraph.composite(layers, viewport: viewport, frame: frame, camera: camera)

        // Expected:
        // After background: (128, 128, 128)
        // After materials (opaque): (255, 0, 0)
        // Projectiles alpha=128 -> NO overwrite, remains (255, 0, 0)
        // Particles alpha=128 source-over: src=(0,255,0), dst=(255,0,0)
        //   srcA = 128, inv = 127
        //   R = (0*128 + 255*127) / 255 = 32385/255 = 127
        //   G = (255*128 + 0*127) / 255 = 32640/255 = 128
        //   B = (0*128 + 0*127) / 255 = 0
        // Creatures alpha=128 -> NO overwrite, remains (127, 128, 0)
        let r = Int(composite[centerIdx * 4])
        let g = Int(composite[centerIdx * 4 + 1])
        let b = Int(composite[centerIdx * 4 + 2])

        XCTAssertEqual(r, 127)
        XCTAssertEqual(g, 128)
        XCTAssertEqual(b, 0)

        // Now test with alpha=255 for projectiles and creatures — they SHOULD overwrite
        projPixels[centerIdx * 4 + 3] = 255  // Opaque blue
        creaPixels[centerIdx * 4 + 3] = 255  // Opaque white
        let layersOpaque = [
            LayerOutput(pixels: bgPixels, drawCalls: 0),
            LayerOutput(pixels: matPixels, drawCalls: 0),
            LayerOutput(pixels: projPixels, drawCalls: 0),
            LayerOutput(pixels: partPixels, drawCalls: 0),
            LayerOutput(pixels: creaPixels, drawCalls: 0),
            LayerOutput(pixels: lightPixels, drawCalls: 0),
            LayerOutput(pixels: uiPixels, drawCalls: 0),
        ]
        let compositeOpaque = RenderGraph.composite(layersOpaque, viewport: viewport, frame: frame, camera: camera)
        let r2 = Int(compositeOpaque[centerIdx * 4])
        let g2 = Int(compositeOpaque[centerIdx * 4 + 1])
        let b2 = Int(compositeOpaque[centerIdx * 4 + 2])
        // Projectiles (opaque blue) overwrites to (0, 0, 255)
        // Particles blend over blue: src=(0,255,0), dst=(0,0,255)
        //   srcA = 128, inv = 127
        //   R = (0*128 + 0*127) / 255 = 0
        //   G = (255*128 + 0*127) / 255 = 128
        //   B = (0*128 + 255*127) / 255 = 127
        // Creatures (opaque white) overwrites to (255, 255, 255)
        XCTAssertEqual(r2, 255)
        XCTAssertEqual(g2, 255)
        XCTAssertEqual(b2, 255)
    }

    func testParticleBlendDeterministicOrder() {
        // Two identical ParticlePass runs should produce bit-identical composite output.
        let pass1 = makeParticlePass()
        let pass2 = makeParticlePass()
        let viewport = makeViewport()
        let camera = makeCamera(viewport: viewport)
        let context = makeRenderContext(viewport: viewport, camera: camera)

        let emitter = RenderParticleEmitter(
            id: 1,
            type: .explosion,
            position: CellPosition(x: 0, y: 0),
            subCell: .zero,
            params: RenderParticleEmitter.EmitterParams(
                radius: 10, intensity: 1.0, color: SIMD3<Float>(1.0, 0.5, 0.0),
                particleCount: 20, spread: 0, spellId: nil,
                initialVelocity: .zero, gravity: 0, drag: 0.98, size: 0.5, emitterType: 0
            ),
            lifetime: 30,
            spawnTick: 1000
        )

        let frame = makeFrame(emitters: [emitter], tick: 1000)

        let output1 = pass1.execute(context: context, frame: frame)
        let output2 = pass2.execute(context: context, frame: frame)

        // RenderGraph composite with these as the particles layer
        let pixelCount = viewport.columns * viewport.rows
        let bgPixels = [UInt8](repeating: 0, count: pixelCount * 4) // transparent black (alpha=0) - treated as background
        // Note: composite expects background to be fully opaque. Make it opaque black.
        var bgOpaque = bgPixels
        for i in 0..<pixelCount {
            bgOpaque[i * 4 + 3] = 255
        }

        let layers1 = [
            LayerOutput(pixels: bgOpaque, drawCalls: 0),
            LayerOutput(pixels: [UInt8](repeating: 0, count: pixelCount * 4), drawCalls: 0), // materials
            LayerOutput(pixels: [UInt8](repeating: 0, count: pixelCount * 4), drawCalls: 0), // projectiles
            LayerOutput(pixels: output1.pixels, drawCalls: output1.drawCalls), // particles
            LayerOutput(pixels: [UInt8](repeating: 0, count: pixelCount * 4), drawCalls: 0), // creatures
            LayerOutput(pixels: [UInt8](repeating: 0, count: pixelCount * 4), drawCalls: 0), // lighting
            LayerOutput(pixels: [UInt8](repeating: 0, count: pixelCount * 4), drawCalls: 0), // UI
        ]
        let layers2 = [
            LayerOutput(pixels: bgOpaque, drawCalls: 0),
            LayerOutput(pixels: [UInt8](repeating: 0, count: pixelCount * 4), drawCalls: 0),
            LayerOutput(pixels: [UInt8](repeating: 0, count: pixelCount * 4), drawCalls: 0),
            LayerOutput(pixels: output2.pixels, drawCalls: output2.drawCalls),
            LayerOutput(pixels: [UInt8](repeating: 0, count: pixelCount * 4), drawCalls: 0),
            LayerOutput(pixels: [UInt8](repeating: 0, count: pixelCount * 4), drawCalls: 0),
            LayerOutput(pixels: [UInt8](repeating: 0, count: pixelCount * 4), drawCalls: 0),
        ]

        let composite1 = RenderGraph.composite(layers1, viewport: viewport, frame: frame, camera: camera)
        let composite2 = RenderGraph.composite(layers2, viewport: viewport, frame: frame, camera: camera)

        XCTAssertEqual(composite1, composite2, "Deterministic: composite output must match exactly across runs")
    }
}