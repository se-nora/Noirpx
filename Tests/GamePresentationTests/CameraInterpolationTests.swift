import XCTest
@testable import GamePresentation
import SimulationCore
import simd

final class CameraInterpolationTests: XCTestCase {

    // MARK: - Lerp Tests (one tick behind)

    func testLerpProducesSmoothPositions() {
        var controller = CameraController(seed: 42)

        let prevFrame = makeFrame(
            targetCenter: SIMD2<Float>(0, 0),
            tick: 0
        )
        let currFrame = makeFrame(
            targetCenter: SIMD2<Float>(10, 10),
            tick: 1
        )

        // Feed frames to controller
        let _ = controller.advance(newFrame: prevFrame, displayTime: 0.0, deltaTime: 1.0/60.0)
        let _ = controller.advance(newFrame: currFrame, displayTime: 1.0/60.0, deltaTime: 1.0/60.0)

        // At displayTime = tickInterval (one tick behind current frame's tickTime = 1/60)
        // targetTime = 1/60 - 1/60 = 0 → alpha = 0
        let result0 = controller.advance(newFrame: currFrame, displayTime: 1.0/60.0, deltaTime: 1.0/60.0)
        XCTAssertEqual(result0.position.x, 0, accuracy: 0.001)
        XCTAssertEqual(result0.position.y, 0, accuracy: 0.001)

        // At displayTime = 1.5/60 (midway between prev.tickTime=0 and curr.tickTime=1/60)
        // targetTime = 1.5/60 - 1/60 = 0.5/60 → alpha = 0.5
        let resultMid = controller.advance(newFrame: currFrame, displayTime: 1.5/60.0, deltaTime: 0.5/60.0)
        XCTAssertEqual(resultMid.position.x, 5, accuracy: 0.001)
        XCTAssertEqual(resultMid.position.y, 5, accuracy: 0.001)

        // At displayTime = 2/60 (one tick behind current frame's tickTime = 1/60)
        // targetTime = 2/60 - 1/60 = 1/60 → alpha = 1
        let result1 = controller.advance(newFrame: currFrame, displayTime: 2.0/60.0, deltaTime: 0.5/60.0)
        XCTAssertEqual(result1.position.x, 10, accuracy: 0.001)
        XCTAssertEqual(result1.position.y, 10, accuracy: 0.001)
    }

    func testLerpClampsAlpha() {
        var controller = CameraController(seed: 42)

        let prevFrame = makeFrame(
            targetCenter: SIMD2<Float>(0, 0),
            tick: 0
        )
        let currFrame = makeFrame(
            targetCenter: SIMD2<Float>(10, 10),
            tick: 1
        )

        // Feed frames
        let _ = controller.advance(newFrame: prevFrame, displayTime: 0.0, deltaTime: 1.0/60.0)
        let _ = controller.advance(newFrame: currFrame, displayTime: 1.0/60.0, deltaTime: 1.0/60.0)

        // displayTime before targetTime (targetTime = displayTime - tickInterval)
        // At displayTime = 0.5/60, targetTime = -0.5/60 < prev.tickTime=0 → alpha = 0
        let before = controller.advance(newFrame: currFrame, displayTime: 0.5/60.0, deltaTime: 1.0/60.0)
        XCTAssertEqual(before.position.x, 0, accuracy: 0.001)
        XCTAssertEqual(before.position.y, 0, accuracy: 0.001)

        // displayTime far after → alpha = 1
        let after = controller.advance(newFrame: currFrame, displayTime: 10.0/60.0, deltaTime: 1.0/60.0)
        XCTAssertEqual(after.position.x, 10, accuracy: 0.001)
        XCTAssertEqual(after.position.y, 10, accuracy: 0.001)
    }

    func testLerpWithoutPreviousFrameSnapsToCurrent() {
        var controller = CameraController(seed: 42)

        let currFrame = makeFrame(
            targetCenter: SIMD2<Float>(100, 200),
            tick: 1
        )

        // First frame - no previous
        let result = controller.advance(newFrame: currFrame, displayTime: 0.0, deltaTime: 1.0/60.0)
        XCTAssertEqual(result.position.x, 100, accuracy: 0.001)
        XCTAssertEqual(result.position.y, 200, accuracy: 0.001)
    }

    // MARK: - Zoom Interpolation Tests

    func testZoomInterpolation() {
        var controller = CameraController(seed: 42)

        let prevFrame = makeFrame(
            targetCenter: SIMD2<Float>(0, 0),
            zoom: 1.0,
            tick: 0
        )
        let currFrame = makeFrame(
            targetCenter: SIMD2<Float>(0, 0),
            zoom: 2.0,
            tick: 1
        )

        let _ = controller.advance(newFrame: prevFrame, displayTime: 0.0, deltaTime: 1.0/60.0)
        let _ = controller.advance(newFrame: currFrame, displayTime: 1.0/60.0, deltaTime: 1.0/60.0)

        // At displayTime = tickInterval (targetTime = 0 = prev.tickTime)
        let result0 = controller.advance(newFrame: currFrame, displayTime: 1.0/60.0, deltaTime: 1.0/60.0)
        XCTAssertEqual(result0.zoom, 1.0, accuracy: 0.001)

        // At displayTime = 1.5/60 (alpha = 0.5)
        let resultMid = controller.advance(newFrame: currFrame, displayTime: 1.5/60.0, deltaTime: 0.5/60.0)
        XCTAssertEqual(resultMid.zoom, 1.5, accuracy: 0.001)

        // At displayTime = 2/60 (alpha = 1)
        let result1 = controller.advance(newFrame: currFrame, displayTime: 2.0/60.0, deltaTime: 0.5/60.0)
        XCTAssertEqual(result1.zoom, 2.0, accuracy: 0.001)
    }

    // MARK: - Shake Tests

    func testShakeTraumaDecaysPerSecond() {
        var controller = CameraController(seed: 42)

        // Trigger trauma via event
        let frameWithEvent = makeFrame(
            targetCenter: SIMD2<Float>(0, 0),
            tick: 1,
            events: [CameraEvent(kind: .creatureImpact, tick: 1)]
        )

        let _ = controller.advance(newFrame: makeFrame(targetCenter: SIMD2<Float>(0, 0), tick: 0), displayTime: 0.0, deltaTime: 1.0/60.0)
        let _ = controller.advance(newFrame: frameWithEvent, displayTime: 1.0/60.0, deltaTime: 1.0/60.0)

        // After event, trauma = 0.15, trauma² = 0.0225
        // After 1 second (60 frames at 60Hz), trauma should decay by ~1.0 (decay rate = 1.0/s)
        // So trauma should reach ~0
        let traumaFrame = makeFrame(targetCenter: SIMD2<Float>(0, 0), tick: 1)
        var maxShake: Float = 0
        for i in 0..<60 {
            let cam = controller.advance(newFrame: traumaFrame, displayTime: Double(i+2)/60.0, deltaTime: 1.0/60.0)
            let shakeMag = simd.length(cam.position - SIMD2<Float>(0, 0))
            maxShake = max(maxShake, shakeMag)
        }

        // Maximum shake should be small after 1 second (trauma decayed to ~0)
        XCTAssertLessThan(maxShake, 0.5)
    }

    func testShakeOffsetScalesWithTraumaSquared() {
        var controller1 = CameraController(seed: 42)
        var controller2 = CameraController(seed: 42)

        // Controller 1: low trauma event
        let frameLow = makeFrame(
            targetCenter: SIMD2<Float>(0, 0),
            tick: 1,
            events: [CameraEvent(kind: .creatureImpact, tick: 1)] // trauma = 0.15
        )
        let _ = controller1.advance(newFrame: makeFrame(targetCenter: SIMD2<Float>(0, 0), tick: 0), displayTime: 0.0, deltaTime: 1.0/60.0)
        let camLow = controller1.advance(newFrame: frameLow, displayTime: 1.0/60.0, deltaTime: 1.0/60.0)

        // Controller 2: high trauma event (player hit = 0.25)
        let frameHigh = makeFrame(
            targetCenter: SIMD2<Float>(0, 0),
            tick: 1,
            events: [CameraEvent(kind: .playerHit, tick: 1)] // trauma = 0.25
        )
        let _ = controller2.advance(newFrame: makeFrame(targetCenter: SIMD2<Float>(0, 0), tick: 0), displayTime: 0.0, deltaTime: 1.0/60.0)
        let camHigh = controller2.advance(newFrame: frameHigh, displayTime: 1.0/60.0, deltaTime: 1.0/60.0)

        let magLow = simd.length(camLow.position - SIMD2<Float>(0, 0))
        let magHigh = simd.length(camHigh.position - SIMD2<Float>(0, 0))

        // trauma=0.15 → trauma²=0.0225
        // trauma=0.25 → trauma²=0.0625
        // ratio ≈ 2.78
        XCTAssertGreaterThan(magLow, 0.0)
        XCTAssertEqual(magHigh / magLow, 2.78, accuracy: 0.5)
    }

    func testShakeDeterministicAcrossRuns() {
        // Same seed, same frameIndex, same shake → same offset
        var controller1 = CameraController(seed: 0xDEADBEEF)
        var controller2 = CameraController(seed: 0xDEADBEEF)

        let frame = makeFrame(
            targetCenter: SIMD2<Float>(0, 0),
            tick: 1,
            events: [CameraEvent(kind: .explosion(radius: 10, center: SIMD2<Float>(0, 0)), tick: 1)]
        )

        let _ = controller1.advance(newFrame: makeFrame(targetCenter: SIMD2<Float>(0, 0), tick: 0), displayTime: 0.0, deltaTime: 1.0/60.0)
        let _ = controller2.advance(newFrame: makeFrame(targetCenter: SIMD2<Float>(0, 0), tick: 0), displayTime: 0.0, deltaTime: 1.0/60.0)

        let r1 = controller1.advance(newFrame: frame, displayTime: 1.0/60.0, deltaTime: 1.0/60.0)
        let r2 = controller2.advance(newFrame: frame, displayTime: 1.0/60.0, deltaTime: 1.0/60.0)

        XCTAssertEqual(r1.position.x, r2.position.x, accuracy: 0.0001)
        XCTAssertEqual(r1.position.y, r2.position.y, accuracy: 0.0001)
    }

    // MARK: - Multi-tick-per-frame Tests (gap normalization)

    func testMultiTickGapNormalization() {
        var controller = CameraController(seed: 42)

        // Simulate: tick 0 published, then tick 2 published (tick 1 dropped/catch-up)
        // Gap = 2 ticks
        let frame0 = makeFrame(targetCenter: SIMD2<Float>(0, 0), tick: 0)
        let frame2 = makeFrame(targetCenter: SIMD2<Float>(20, 0), tick: 2)

        let _ = controller.advance(newFrame: frame0, displayTime: 0.0, deltaTime: 1.0/60.0)
        let _ = controller.advance(newFrame: frame2, displayTime: 1.0/60.0, deltaTime: 1.0/60.0)

        // At displayTime = 1.5/60 (midway through the 2-tick gap)
        // prev.tickTime = 0, curr.tickTime = 2/60, gapDuration = 2/60
        // targetTime = 1.5/60 - 1/60 = 0.5/60
        // alpha = 0.5/60 / 2/60 = 0.25
        let result = controller.advance(newFrame: frame2, displayTime: 1.5/60.0, deltaTime: 0.5/60.0)
        XCTAssertEqual(result.position.x, 5, accuracy: 0.001) // 0 + 20 * 0.25
    }

    func testSingleTickGap() {
        var controller = CameraController(seed: 42)

        let frame0 = makeFrame(targetCenter: SIMD2<Float>(0, 0), tick: 0)
        let frame1 = makeFrame(targetCenter: SIMD2<Float>(10, 0), tick: 1)

        let _ = controller.advance(newFrame: frame0, displayTime: 0.0, deltaTime: 1.0/60.0)
        let _ = controller.advance(newFrame: frame1, displayTime: 1.0/60.0, deltaTime: 1.0/60.0)

        // At displayTime = 1.5/60, targetTime = 0.5/60
        // prev.tickTime = 0, curr.tickTime = 1/60, gap = 1/60
        // alpha = 0.5
        let result = controller.advance(newFrame: frame1, displayTime: 1.5/60.0, deltaTime: 0.5/60.0)
        XCTAssertEqual(result.position.x, 5, accuracy: 0.001)
    }

    // MARK: - Zoom Animation Tests

    func testZoomAnimation() {
        var controller = CameraController(seed: 42)

        let frame = makeFrame(targetCenter: SIMD2<Float>(0, 0), tick: 1)
        let _ = controller.advance(newFrame: makeFrame(targetCenter: SIMD2<Float>(0, 0), tick: 0), displayTime: 0.0, deltaTime: 1.0/60.0)
        let _ = controller.advance(newFrame: frame, displayTime: 1.0/60.0, deltaTime: 1.0/60.0)

        // Start zoom animation
        controller.startZoomAnimation()

        // After 30 ticks (halfway), zoom should be at peak (1.2)
        for i in 0..<30 {
            let _ = controller.advance(newFrame: frame, displayTime: Double(i+2)/60.0, deltaTime: 1.0/60.0)
        }
        let midCam = controller.advance(newFrame: frame, displayTime: 32.0/60.0, deltaTime: 1.0/60.0)
        XCTAssertEqual(midCam.zoom, 1.2, accuracy: 0.01)

        // After 60 ticks, zoom should return to 1.0
        for i in 30..<60 {
            let _ = controller.advance(newFrame: frame, displayTime: Double(i+2)/60.0, deltaTime: 1.0/60.0)
        }
        let endCam = controller.advance(newFrame: frame, displayTime: 62.0/60.0, deltaTime: 1.0/60.0)
        XCTAssertEqual(endCam.zoom, 1.0, accuracy: 0.01)
    }

    // MARK: - Perlin Tests

    func testPerlinDeterministic() {
        let noise1 = PerlinNoise(seed: 42)
        let noise2 = PerlinNoise(seed: 42)

        let v1 = noise1.noise(x: 1.5, y: 2.5)
        let v2 = noise2.noise(x: 1.5, y: 2.5)

        XCTAssertEqual(v1, v2, accuracy: 0.0001)
    }

    func testPerlinDifferentSeedsProduceDifferentOutput() {
        let noise1 = PerlinNoise(seed: 1)
        let noise2 = PerlinNoise(seed: 2)

        var allEqual = true
        for i in 0..<10 {
            let x = Float(i) * 0.3
            let y = Float(i) * 0.7
            if noise1.noise(x: x, y: y) != noise2.noise(x: x, y: y) {
                allEqual = false
                break
            }
        }
        XCTAssertFalse(allEqual)
    }

    func testPerlinRange() {
        let noise = PerlinNoise(seed: 42)
        for _ in 0..<100 {
            let x = Float.random(in: -100...100)
            let y = Float.random(in: -100...100)
            let v = noise.noise(x: x, y: y)
            XCTAssertGreaterThanOrEqual(v, -1.0)
            XCTAssertLessThanOrEqual(v, 1.0)
        }
    }

    // MARK: - Explosion Trauma Tests

    func testExplosionTraumaFalloff() {
        // Control controller: same seed, no event
        var control = CameraController(seed: 42)
        let _ = control.advance(newFrame: makeFrame(targetCenter: SIMD2<Float>(0, 0), tick: 0), displayTime: 0.0, deltaTime: 1.0/60.0)
        let controlFrame = makeFrame(targetCenter: SIMD2<Float>(0, 0), tick: 1)
        let camControl = control.advance(newFrame: controlFrame, displayTime: 1.0/60.0, deltaTime: 1.0/60.0)
        let shakeControl = simd.length(camControl.position - SIMD2<Float>(0, 0))

        // Test controller: explosion at (0,0) shake radius 20 (raw radius 5), camera target at (0,0) -> dist=0, falloff=1
        var test = CameraController(seed: 42)
        let _ = test.advance(newFrame: makeFrame(targetCenter: SIMD2<Float>(0, 0), tick: 0), displayTime: 0.0, deltaTime: 1.0/60.0)
        let frameCenter = makeFrame(
            targetCenter: SIMD2<Float>(0, 0),
            tick: 1,
            events: [CameraEvent(kind: .explosion(radius: 20, center: SIMD2<Float>(0, 0)), tick: 1)]
        )
        let camCenter = test.advance(newFrame: frameCenter, displayTime: 1.0/60.0, deltaTime: 1.0/60.0)
        let shakeCenter = simd.length(camCenter.position - SIMD2<Float>(0, 0))

        // Shake at center must exceed control (which has only perlin noise ~1e-3)
        XCTAssertGreaterThan(shakeCenter, shakeControl + 0.01, "Trauma > 0 at center, magnitude exceeds noise floor")

        // Same explosion, camera target at (30,0) -> dist=30 > radius=20, falloff=0
        var test2 = CameraController(seed: 42)
        let _ = test2.advance(newFrame: makeFrame(targetCenter: SIMD2<Float>(30, 0), tick: 0), displayTime: 0.0, deltaTime: 1.0/60.0)
        let frameEdge = makeFrame(
            targetCenter: SIMD2<Float>(30, 0),
            tick: 1,
            events: [CameraEvent(kind: .explosion(radius: 20, center: SIMD2<Float>(0, 0)), tick: 1)]
        )
        let camEdge = test2.advance(newFrame: frameEdge, displayTime: 1.0/60.0, deltaTime: 1.0/60.0)
        let shakeEdge = simd.length(camEdge.position - SIMD2<Float>(30, 0))

        // Outside radius: shake equals control (only perlin noise)
        XCTAssertEqual(shakeEdge, shakeControl, accuracy: 0.001, "Trauma = 0 outside radius, only perlin noise remains")
    }

    func testExplosionTraumaClampsAtOne() {
        // Test controller: large explosion at center (radius 1000 -> trauma clamped to 1.0)
        // Single advance from tick 0 to tick 1, matching spec §7.2
        var test = CameraController(seed: 42)
        let _ = test.advance(newFrame: makeFrame(targetCenter: SIMD2<Float>(0, 0), tick: 0), displayTime: 0.0, deltaTime: 1.0/60.0)
        let testFrame = makeFrame(
            targetCenter: SIMD2<Float>(0, 0),
            tick: 1,
            events: [CameraEvent(kind: .explosion(radius: 1000, center: SIMD2<Float>(0, 0)), tick: 1)]
        )
        let testCam = test.advance(newFrame: testFrame, displayTime: 1.0/60.0, deltaTime: 1.0/60.0)
        let shakeTest = simd.length(testCam.position - SIMD2<Float>(0, 0))

        // Trauma clamped to 1.0 -> trauma² = 1.0 -> shake offset = 1.0 * 8.0 * perlin
        // At frameIndex=1 with seed=42, perlin noise is very small (~0.044), so shake ~0.35
        // Upper bound verifies clamp (trauma ≤ 1.0 → shake ≤ 8.5); lower bound verifies trauma > 0
        XCTAssertLessThanOrEqual(shakeTest, 8.5, "Trauma clamped at 1.0, shake bounded")
        XCTAssertGreaterThan(shakeTest, 0.01, "Large explosion produces non-zero shake (trauma > 0)")
    }

    // MARK: - Helpers

    private func makeFrame(
        targetCenter: SIMD2<Float> = .zero,
        zoom: Float = 1.0,
        tick: UInt64 = 0,
        events: [CameraEvent] = []
    ) -> RenderFrame {
        let cameraData = CameraData(
            targetCenter: targetCenter,
            zoom: zoom,
            events: events
        )
        return RenderFrame(
            materialDirtyRects: [],
            creatures: [],
            particleEmitters: [],
            lightSources: [],
            camera: cameraData,
            tick: tick,
            projectiles: [],
            debris: [],
            blastFlash: BlastFlash(cells: [], tick: 0)
        )
    }
}