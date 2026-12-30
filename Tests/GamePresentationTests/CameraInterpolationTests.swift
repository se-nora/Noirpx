import WorldTestSupport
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

        // Tick 1 arrived at displayTime = 1/60; alpha is measured relative to arrival.
        // At displayTime = 1/60 (arrival) → alpha = 0
        let result0 = controller.advance(newFrame: currFrame, displayTime: 1.0/60.0, deltaTime: 1.0/60.0)
        XCTAssertEqual(result0.position.x, 0, accuracy: 0.001)
        XCTAssertEqual(result0.position.y, 0, accuracy: 0.001)

        // At displayTime = 1.5/60 (half an interval after arrival) → alpha = 0.5
        let resultMid = controller.advance(newFrame: currFrame, displayTime: 1.5/60.0, deltaTime: 0.5/60.0)
        XCTAssertEqual(resultMid.position.x, 5, accuracy: 0.001)
        XCTAssertEqual(resultMid.position.y, 5, accuracy: 0.001)

        // At displayTime = 2/60 (one interval after arrival) → alpha = 1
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

        // Tick 1 arrived at displayTime = 1/60; alpha is measured relative to arrival.
        // At displayTime = 0.5/60 (before arrival) → alpha = 0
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

        // At displayTime = 1/60 (tick 1's arrival, alpha = 0 relative to arrival)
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

    // MARK: - Multi-tick-per-frame Tests (gap catch-up)

    func testMultiTickGapMovesWithinOneInterval() {
        var controller = CameraController(seed: 42)

        // Simulate: tick 0 published, then tick 2 published (tick 1 dropped/catch-up)
        // Gap = 2 ticks, covered in one interval after tick 2's arrival
        let frame0 = makeFrame(targetCenter: SIMD2<Float>(0, 0), tick: 0)
        let frame2 = makeFrame(targetCenter: SIMD2<Float>(20, 0), tick: 2)

        let _ = controller.advance(newFrame: frame0, displayTime: 0.0, deltaTime: 1.0/60.0)
        let _ = controller.advance(newFrame: frame2, displayTime: 1.0/60.0, deltaTime: 1.0/60.0)

        // Tick 2 arrived at displayTime = 1/60; at displayTime = 1.25/60
        // alpha = (1.25/60 - 1/60) / (1/60) = 0.25 relative to arrival
        let result = controller.advance(newFrame: frame2, displayTime: 1.25/60.0, deltaTime: 0.25/60.0)
        XCTAssertEqual(result.position.x, 5, accuracy: 0.001) // 0 + 20 * 0.25
    }

    func testSingleTickGap() {
        var controller = CameraController(seed: 42)

        let frame0 = makeFrame(targetCenter: SIMD2<Float>(0, 0), tick: 0)
        let frame1 = makeFrame(targetCenter: SIMD2<Float>(10, 0), tick: 1)

        let _ = controller.advance(newFrame: frame0, displayTime: 0.0, deltaTime: 1.0/60.0)
        let _ = controller.advance(newFrame: frame1, displayTime: 1.0/60.0, deltaTime: 1.0/60.0)

        // Tick 1 arrived at displayTime = 1/60; at displayTime = 1.5/60
        // alpha = 0.5 relative to arrival
        let result = controller.advance(newFrame: frame1, displayTime: 1.5/60.0, deltaTime: 0.5/60.0)
        XCTAssertEqual(result.position.x, 5, accuracy: 0.001)
    }

    // MARK: - Display Clock Independence

    func testAlphaIgnoresDisplayClockBase() {
        // The host's display clock (systemUptime) is unrelated to tick * tickInterval: here it
        // starts at 100000 s while ticks start at 0. Draws run at 120 Hz and a new tick is
        // published on every second draw, so the draw between two publications is half an
        // interval past the newest tick's arrival.
        var controller = CameraController(seed: 42)
        let displayBase = 100_000.0
        var drawsBetweenTargets = 0
        for draw in 0..<12 {
            let tick = UInt64(draw / 2)
            let frame = makeFrame(targetCenter: SIMD2<Float>(4 * Float(tick), 0), tick: tick)
            let camera = controller.advance(
                newFrame: frame,
                displayTime: displayBase + Double(draw) / 120.0,
                deltaTime: 1.0 / 120.0
            )
            guard tick > 0 else { continue }
            let previousTarget = 4 * Float(tick - 1)
            let currentTarget = 4 * Float(tick)
            XCTAssertGreaterThanOrEqual(camera.position.x, previousTarget, "draw \(draw)")
            XCTAssertLessThanOrEqual(camera.position.x, currentTarget, "draw \(draw)")
            if camera.position.x > previousTarget + 0.001 && camera.position.x < currentTarget - 0.001 {
                drawsBetweenTargets += 1
            }
        }
        // Ticks 1...5 each get one mid-interval draw strictly between consecutive targets.
        XCTAssertEqual(drawsBetweenTargets, 5, "Mid-interval draws must land strictly between consecutive targets")
    }

    func testSameResultsAtAnyClockAndTickBase() {
        // One uneven draw sequence (draws 0.37 interval apart, a new tick each interval) replayed
        // on three bases. The target track is the same in all three: 4 cells per tick counted
        // from the run's first tick, so a loaded save at tick 1,000,000 keeps small coordinates.
        func positions(displayBase: Double, firstTick: UInt64) -> [SIMD2<Float>] {
            var controller = CameraController(seed: 42)
            return (0..<40).map { draw in
                let elapsedIntervals = Double(draw) * 0.37
                let tick = firstTick + UInt64(elapsedIntervals.rounded(.down))
                return controller.advance(
                    newFrame: makeMovingFrame(tick: tick, firstTick: firstTick),
                    displayTime: displayBase + elapsedIntervals / 60.0,
                    deltaTime: 0.37 / 60.0
                ).position
            }
        }
        let reference = positions(displayBase: 0, firstTick: 0)
        let farClock = positions(displayBase: 100_000, firstTick: 0)
        let loadedSave = positions(displayBase: 2, firstTick: 1_000_000)

        let movingDraws = reference.filter { $0.x.rounded() != $0.x }.count
        XCTAssertGreaterThan(movingDraws, 10, "The sequence must include sub-tick positions")
        for draw in reference.indices {
            XCTAssertEqual(farClock[draw].x, reference[draw].x, accuracy: 0.001, "display offset, draw \(draw)")
            XCTAssertEqual(farClock[draw].y, reference[draw].y, accuracy: 0.001, "display offset, draw \(draw)")
            XCTAssertEqual(loadedSave[draw].x, reference[draw].x, accuracy: 0.001, "tick base, draw \(draw)")
            XCTAssertEqual(loadedSave[draw].y, reference[draw].y, accuracy: 0.001, "tick base, draw \(draw)")
        }
    }

    func testStillTargetIsExact() {
        // Ticks 0...4 move the target 4 cells each; from tick 4 on it stays at (16, 3).
        var controller = CameraController(seed: 42)
        for draw in 0..<20 {
            let tick = UInt64(draw / 2)
            let target = SIMD2<Float>(4 * Float(min(tick, 4)), 3)
            let camera = controller.advance(
                newFrame: makeFrame(targetCenter: target, tick: tick),
                displayTime: 100_000 + Double(draw) / 120.0,
                deltaTime: 1.0 / 120.0
            )
            // Tick 5 is the second tick with the still target: both pair ends are (16, 3).
            if tick >= 5 {
                XCTAssertEqual(camera.position, SIMD2<Float>(16, 3), "draw \(draw)")
            }
        }
    }

    func testStallReturnsNewestTickExactly() {
        let interval = 1.0 / 60.0
        let displayBase = 100_000.0
        var controller = CameraController(seed: 42)
        let _ = controller.advance(newFrame: makeMovingFrame(tick: 0), displayTime: displayBase, deltaTime: interval)
        let _ = controller.advance(newFrame: makeMovingFrame(tick: 1), displayTime: displayBase + interval, deltaTime: interval)
        // No new tick for more than one interval after tick 1's arrival: tick 1's target exactly.
        for stalled in [1.25, 2.0, 5.0, 60.0] {
            let camera = controller.advance(
                newFrame: makeMovingFrame(tick: 1),
                displayTime: displayBase + interval * (1 + stalled),
                deltaTime: interval
            )
            XCTAssertEqual(camera.position, SIMD2<Float>(4, 0), "stalled \(stalled) intervals")
        }

        // A 2...4 tick gap is covered within one interval of its arrival, then held exactly.
        for gap in UInt64(2)...4 {
            var gapController = CameraController(seed: 42)
            let _ = gapController.advance(newFrame: makeMovingFrame(tick: 0), displayTime: displayBase, deltaTime: interval)
            let gapArrival = displayBase + Double(gap) * interval
            let _ = gapController.advance(newFrame: makeMovingFrame(tick: gap), displayTime: gapArrival, deltaTime: interval)
            let midway = gapController.advance(
                newFrame: makeMovingFrame(tick: gap),
                displayTime: gapArrival + 0.5 * interval,
                deltaTime: 0.5 * interval
            )
            XCTAssertEqual(midway.position.x, 2 * Float(gap), accuracy: 0.001, "gap \(gap) midway")
            for stalled in [1.25, 3.0] {
                let camera = gapController.advance(
                    newFrame: makeMovingFrame(tick: gap),
                    displayTime: gapArrival + stalled * interval,
                    deltaTime: interval
                )
                XCTAssertEqual(camera.position, SIMD2<Float>(4 * Float(gap), 0), "gap \(gap) stalled \(stalled)")
            }
        }
    }

    func testUnevenArrivalMonotonicNoOvershoot() {
        // Seeded uneven host timing: draw gaps of 0.25...1.75 intervals, 0...3 ticks published per
        // draw at a random moment inside the gap, late older-tick frames, and repeated same-tick
        // advances with deltaTime 0. The target only moves forward, so the camera
        // must never move backwards nor pass the newest delivered target.
        let interval = 1.0 / 60.0
        var random = SplitMix64(seed: 0x5EED_CA3E_2A)
        func unit() -> Double { Double(random.next() >> 11) / Double(UInt64(1) << 53) }

        var controller = CameraController(seed: 42)
        var displayTime = 100_000.0
        var deliveredTick: UInt64 = 0
        var newestTick: UInt64 = 0
        var publishedAt = displayTime
        var lastX = controller.advance(newFrame: makeMovingFrame(tick: 0), displayTime: displayTime, deltaTime: interval).position.x
        var drawsBetweenTargets = 0

        func observe(_ camera: RenderCamera, _ label: String) {
            XCTAssertGreaterThanOrEqual(camera.position.x, lastX, "moved backwards: \(label)")
            XCTAssertLessThanOrEqual(camera.position.x, 4 * Float(deliveredTick), "overshot: \(label)")
            XCTAssertEqual(camera.position.y, 0, "\(label)")
            lastX = camera.position.x
        }

        for draw in 0..<2_000 {
            let drawGap = interval * (0.25 + 1.5 * unit())
            displayTime += drawGap
            let published = random.next() % 4
            if published > 0 {
                newestTick += published
                publishedAt = displayTime - drawGap * unit()
            }
            if random.next() % 6 == 0, deliveredTick > 0 {
                // A late frame older than the current tick reaches the controller.
                let lateTick = deliveredTick - 1 - random.next() % min(deliveredTick, 3)
                let late = makeFrame(targetCenter: SIMD2<Float>(-100, 0), tick: lateTick)
                observe(controller.advance(newFrame: late, displayTime: displayTime, deltaTime: drawGap), "late, draw \(draw)")
            }
            deliveredTick = newestTick
            if random.next() % 3 == 0 {
                // The newest tick arrives once more before the draw's own advance.
                observe(
                    controller.advance(
                        newFrame: makeMovingFrame(tick: newestTick),
                        displayTime: displayTime,
                        deltaTime: 0,
                        arrivalTime: publishedAt
                    ),
                    "repeated tick, draw \(draw)"
                )
            }
            let camera = controller.advance(
                newFrame: makeMovingFrame(tick: newestTick),
                displayTime: displayTime,
                deltaTime: drawGap,
                arrivalTime: publishedAt
            )
            observe(camera, "draw \(draw)")
            if camera.position.x.rounded() != camera.position.x { drawsBetweenTargets += 1 }
        }
        XCTAssertGreaterThan(drawsBetweenTargets, 100, "Uneven timing must still produce sub-tick motion")

        // After the last tick, a stall longer than one interval holds the newest target exactly.
        let held = controller.advance(
            newFrame: makeMovingFrame(tick: newestTick),
            displayTime: displayTime + 1.5 * interval,
            deltaTime: 1.5 * interval
        )
        XCTAssertEqual(held.position, SIMD2<Float>(4 * Float(newestTick), 0))
    }

    func testOlderTickKeepsPairAndTrauma() {
        let interval = 1.0 / 60.0
        let displayBase = 100_000.0

        // Without trauma: a late tick-0 frame with another target does not move the camera back.
        var plain = CameraController(seed: 42)
        let _ = plain.advance(newFrame: makeMovingFrame(tick: 0), displayTime: displayBase, deltaTime: interval)
        let _ = plain.advance(newFrame: makeMovingFrame(tick: 1), displayTime: displayBase + interval, deltaTime: interval)
        let midway = plain.advance(newFrame: makeMovingFrame(tick: 1), displayTime: displayBase + 1.5 * interval, deltaTime: 0.5 * interval)
        XCTAssertEqual(midway.position.x, 2, accuracy: 0.001)
        let lateTarget = makeFrame(targetCenter: SIMD2<Float>(-40, 0), tick: 0)
        let afterLate = plain.advance(newFrame: lateTarget, displayTime: displayBase + 1.75 * interval, deltaTime: 0.25 * interval)
        XCTAssertEqual(afterLate.position.x, 3, accuracy: 0.001, "Late older frame keeps the pair and its arrival")

        // With trauma: the subject gets a late tick-0 frame carrying its own event, the control
        // re-receives tick 1 instead. Identical output means the pair, trauma, and event
        // bookkeeping are unchanged by the late frame (no re-delivery, no older event).
        let eventFrame = makeFrame(
            targetCenter: SIMD2<Float>(4, 0),
            tick: 1,
            events: [CameraEvent(kind: .playerHit, tick: 1)]
        )
        let lateEventFrame = makeFrame(
            targetCenter: SIMD2<Float>(-40, 0),
            tick: 0,
            events: [CameraEvent(kind: .playerHit, tick: 0)]
        )
        func primed() -> CameraController {
            var controller = CameraController(seed: 42)
            let _ = controller.advance(newFrame: makeMovingFrame(tick: 0), displayTime: displayBase, deltaTime: interval)
            let _ = controller.advance(newFrame: eventFrame, displayTime: displayBase + interval, deltaTime: interval)
            return controller
        }
        var subject = primed()
        var control = primed()
        let late = subject.advance(newFrame: lateEventFrame, displayTime: displayBase + 1.5 * interval, deltaTime: 0.5 * interval)
        let held = control.advance(newFrame: eventFrame, displayTime: displayBase + 1.5 * interval, deltaTime: 0.5 * interval)
        XCTAssertNotEqual(held.position, SIMD2<Float>(2, 0), "Trauma shake must be observable")
        XCTAssertEqual(late.position, held.position)
        XCTAssertEqual(late.zoom, held.zoom)

        let followUps: [(intervals: Double, frame: RenderFrame)] = [
            (2.0, eventFrame),
            (2.5, makeMovingFrame(tick: 2)),
            (3.0, makeMovingFrame(tick: 2)),
            (4.0, makeMovingFrame(tick: 2)),
        ]
        for followUp in followUps {
            let displayTime = displayBase + followUp.intervals * interval
            let subjectCamera = subject.advance(newFrame: followUp.frame, displayTime: displayTime, deltaTime: 0.5 * interval)
            let controlCamera = control.advance(newFrame: followUp.frame, displayTime: displayTime, deltaTime: 0.5 * interval)
            XCTAssertEqual(subjectCamera.position, controlCamera.position, "at \(followUp.intervals) intervals")
        }
    }

    func testSixtyHertzPublicationPhaseGivesSubTickMotion() {
        // Default vsync at 60 Hz equals the tick rate. Each tick is published 0.4 interval before
        // the draw that first reads it, so every draw is 40 % of the way to the newest target.
        let interval = 1.0 / 60.0
        var controller = CameraController(seed: 42)
        for draw in 0..<10 {
            let tick = UInt64(draw)
            let drawTime = 100_000 + Double(draw) * interval
            let camera = controller.advance(
                newFrame: makeMovingFrame(tick: tick),
                displayTime: drawTime,
                deltaTime: interval,
                arrivalTime: drawTime - 0.4 * interval
            )
            guard tick > 0 else { continue }
            XCTAssertEqual(camera.position.x, 4 * Float(tick) - 2.4, accuracy: 0.001, "draw \(draw)")
        }
    }

    func testRepeatedTickDoesNotRestampPair() {
        let interval = 1.0 / 60.0
        let displayBase = 100_000.0
        var controller = CameraController(seed: 42)
        let _ = controller.advance(newFrame: makeMovingFrame(tick: 0), displayTime: displayBase, deltaTime: interval, arrivalTime: displayBase)

        // Tick 1 arrives twice at the same frame start (first with deltaTime 0); the second
        // advance carries a later stamp.
        let drawTime = displayBase + interval
        let _ = controller.advance(newFrame: makeMovingFrame(tick: 1), displayTime: drawTime, deltaTime: 0, arrivalTime: drawTime - 0.25 * interval)
        let real = controller.advance(newFrame: makeMovingFrame(tick: 1), displayTime: drawTime, deltaTime: interval, arrivalTime: drawTime)
        XCTAssertEqual(real.position.x, 1, accuracy: 0.001, "alpha 0.25 from the first tick-1 arrival")

        // Next draw: another tick-1 advance with a later stamp still keeps the arrival.
        let nextDraw = drawTime + 0.5 * interval
        let _ = controller.advance(newFrame: makeMovingFrame(tick: 1), displayTime: nextDraw, deltaTime: 0, arrivalTime: nextDraw)
        let later = controller.advance(newFrame: makeMovingFrame(tick: 1), displayTime: nextDraw, deltaTime: 0.5 * interval, arrivalTime: nextDraw)
        XCTAssertEqual(later.position.x, 3, accuracy: 0.001, "alpha 0.75 from the original arrival")
    }

    func testDuplicateTickHoldsPair() {
        let interval = 1.0 / 60.0
        let displayBase = 100_000.0
        var controller = CameraController(seed: 42)
        let _ = controller.advance(newFrame: makeMovingFrame(tick: 0), displayTime: displayBase, deltaTime: interval)
        let _ = controller.advance(newFrame: makeMovingFrame(tick: 1), displayTime: displayBase + interval, deltaTime: interval)

        // A repeated tick 1 with different data neither replaces the pair nor restamps arrival.
        let duplicate = makeFrame(targetCenter: SIMD2<Float>(100, 50), zoom: 3, tick: 1)
        let mid = controller.advance(newFrame: duplicate, displayTime: displayBase + 1.5 * interval, deltaTime: 0.5 * interval)
        XCTAssertEqual(mid.position.x, 2, accuracy: 0.001)
        XCTAssertEqual(mid.position.y, 0, accuracy: 0.001)
        XCTAssertEqual(mid.zoom, 1, accuracy: 0.001)
        let threeQuarters = controller.advance(newFrame: duplicate, displayTime: displayBase + 1.75 * interval, deltaTime: 0.25 * interval)
        XCTAssertEqual(threeQuarters.position.x, 3, accuracy: 0.001)
        let done = controller.advance(newFrame: duplicate, displayTime: displayBase + 2.5 * interval, deltaTime: 0.75 * interval)
        XCTAssertEqual(done.position, SIMD2<Float>(4, 0))
        XCTAssertEqual(done.zoom, 1)
    }

    func testFirstFrameSnaps() {
        let target = SIMD2<Float>(12.5, -3)
        let cases: [(displayTime: Double, arrivalTime: Double?)] = [
            (0, nil),
            (100_000, nil),
            (100_000, 100_005), // published after the frame start
            (2, 1),
        ]
        for (index, timing) in cases.enumerated() {
            var controller = CameraController(seed: 42)
            let camera = controller.advance(
                newFrame: makeFrame(targetCenter: target, zoom: 1.5, tick: 1_000_000),
                displayTime: timing.displayTime,
                deltaTime: 1.0 / 60.0,
                arrivalTime: timing.arrivalTime
            )
            XCTAssertEqual(camera.position, target, "case \(index)")
            XCTAssertEqual(camera.zoom, 1.5, "case \(index)")

            // The next tick, published after this draw's frame start, starts from the first target.
            let next = controller.advance(
                newFrame: makeFrame(targetCenter: target + SIMD2<Float>(4, 0), zoom: 1.5, tick: 1_000_001),
                displayTime: timing.displayTime + 1.0 / 60.0,
                deltaTime: 1.0 / 60.0,
                arrivalTime: timing.displayTime + 1.5 / 60.0
            )
            XCTAssertEqual(next.position, target, "case \(index): alpha 0 before publication")
        }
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

    /// Creates a minimal SimulationSnapshot at a specific tick with a blast flash for testing.
    /// Returns a snapshot whose blastFlash contains the specified cells and tick.
    /// This mirrors the production path where RenderFrameBuilder receives snapshot.blastFlash.
    private func makeTestSnapshotWithFlash(
        targetTick: UInt64,
        cells: [CellPosition]
    ) -> SimulationSnapshot {
        let config = CaveBiomeRoster.config(forLevel: 1, height: 64)
        var run = try! CaveRun(seed: DailyWorld.seed, width: 128, height: 64, level: 1, biomeConfig: config)
        let runStartTick = run.currentTick
        let advancesNeeded = targetTick > runStartTick ? targetTick - runStartTick : 0
        for _ in 0..<Int(advancesNeeded) {
            try! run.advance(horizontal: 0, jump: false, heldJump: false, activeChunks: nil)
        }
        let baseSnapshot = run.simulation.snapshot
        // Construct a new snapshot with our test blastFlash, preserving all other fields.
        return SimulationSnapshot(
            tick: baseSnapshot.tick,
            seed: baseSnapshot.seed,
            randomState: baseSnapshot.randomState,
            chunks: baseSnapshot.chunks,
            blastFlash: BlastFlash(cells: cells, tick: baseSnapshot.tick),
            projectiles: baseSnapshot.projectiles,
            debris: baseSnapshot.debris,
            rigidBodies: baseSnapshot.rigidBodies
        )
    }

    /// Creates a FixtureCharacter centered at the given position.
    private func makeTestCharacter(at center: CellPosition = CellPosition(x: 0, y: 0)) -> FixtureCharacter {
        FixtureCharacter(position: CellPosition(x: center.x - FixtureCharacter.width/2, y: center.y - FixtureCharacter.height/2))
    }

    /// Builds a RenderFrame using RenderFrameBuilder with the snapshot's blastFlash.
    /// Uses snapshot.blastFlash to mirror the production code path.
    private func makeBuilderFrame(
        snapshot: SimulationSnapshot,
        characterCenter: CellPosition
    ) -> RenderFrame {
        var animationTracking = CreatureAnimationTracking()
        return RenderFrameBuilder.make(
            snapshot: snapshot,
            previousSnapshot: nil,
            character: makeTestCharacter(at: characterCenter),
            witch: nil,
            creatures: [],
            blastFlash: snapshot.blastFlash,
            projectileSnapshots: [],
            debrisSnapshots: [],
            rigidBodySnapshots: [],
            animationTracking: &animationTracking
        )
    }

    func testExplosionTraumaFalloff() {
        // Control controller: same seed, no event
        var control = CameraController(seed: 42)
        let _ = control.advance(newFrame: makeFrame(targetCenter: SIMD2<Float>(0, 0), tick: 0), displayTime: 0.0, deltaTime: 1.0/60.0)
        let controlFrame = makeFrame(targetCenter: SIMD2<Float>(0, 0), tick: 1)
        let camControl = control.advance(newFrame: controlFrame, displayTime: 1.0/60.0, deltaTime: 1.0/60.0)
        let shakeControl = simd.length(camControl.position - SIMD2<Float>(0, 0))

        // Builder-generated frame: 3x3 flash at (0,0)-(2,2) -> center (1,1), radius = 1.5
        // Camera target at (1,1) -> dist=0, falloff=1
        // Trauma = 0.3 * (1.5/20) * 1.0 = 0.0225
        let cellsCenter = (0...2).flatMap { x in (0...2).map { CellPosition(x: x, y: $0) } }
        let snapCenter = makeTestSnapshotWithFlash(targetTick: 1, cells: cellsCenter)
        let frameCenter = makeBuilderFrame(snapshot: snapCenter, characterCenter: CellPosition(x: 1, y: 1))

        var test = CameraController(seed: 42)
        let _ = test.advance(newFrame: makeFrame(targetCenter: SIMD2<Float>(1, 1), tick: 0), displayTime: 0.0, deltaTime: 1.0/60.0)
        let camCenter = test.advance(newFrame: frameCenter, displayTime: 1.0/60.0, deltaTime: 1.0/60.0)
        let shakeCenter = simd.length(camCenter.position - SIMD2<Float>(1, 1))

        // Shake at center must exceed control (trauma > 0 inside radius)
        // With radius=1.5, trauma=0.0225, shake = trauma^2 * perlinScale * perlinNoise
        // Actual value depends on perlin noise at this position; just verify > control
        XCTAssertGreaterThan(shakeCenter, shakeControl, "Trauma > 0 at center, exceeds noise floor")

        // Same explosion, camera target at (5,1) -> dist=4 > radius=1.5, falloff=0
        let snapEdge = makeTestSnapshotWithFlash(targetTick: 1, cells: cellsCenter)
        let frameEdge = makeBuilderFrame(snapshot: snapEdge, characterCenter: CellPosition(x: 5, y: 1))

        var test2 = CameraController(seed: 42)
        let _ = test2.advance(newFrame: makeFrame(targetCenter: SIMD2<Float>(5, 1), tick: 0), displayTime: 0.0, deltaTime: 1.0/60.0)
        let camEdge = test2.advance(newFrame: frameEdge, displayTime: 1.0/60.0, deltaTime: 1.0/60.0)
        let shakeEdge = simd.length(camEdge.position - SIMD2<Float>(5, 1))

        // Outside radius: shake equals control (only perlin noise, trauma = 0)
        XCTAssertEqual(shakeEdge, shakeControl, accuracy: 0.001, "Trauma = 0 outside radius, only perlin noise remains")
    }

    func testEventDeliveredExactlyOnceSkippedFrame() {
        // Event-bearing tick N followed by rendered tick N+1: event delivered exactly once
        // Builder frame at tick 1 with explosion event (3x3 -> radius 1.5)
        // Trauma = 0.0225, decays by 1/60 = 0.0167 per frame
        // Shake = trauma^2 * perlinScale * perlinNoise - very small
        let cells = (0...2).flatMap { x in (0...2).map { CellPosition(x: x, y: $0) } }
        let snap = makeTestSnapshotWithFlash(targetTick: 1, cells: cells)
        let frameTick1 = makeBuilderFrame(snapshot: snap, characterCenter: CellPosition(x: 1, y: 1))

        var controller = CameraController(seed: 42)
        // Prime with tick 0
        let _ = controller.advance(newFrame: makeFrame(targetCenter: SIMD2<Float>(1, 1), tick: 0), displayTime: 0.0, deltaTime: 1.0/60.0)

        // Advance to tick 1 (event-bearing frame) - event should be processed
        let cam1 = controller.advance(newFrame: frameTick1, displayTime: 1.0/60.0, deltaTime: 1.0/60.0)
        let shake1 = simd.length(cam1.position - SIMD2<Float>(1, 1))
        
        // Advance again with SAME frame (simulating skipped simulation tick, but renderer still gets frame tick 1)
        // CameraController should NOT process events again because lastProcessedEventTick == 1
        let cam2 = controller.advance(newFrame: frameTick1, displayTime: 2.0/60.0, deltaTime: 1.0/60.0)
        let shake2 = simd.length(cam2.position - SIMD2<Float>(1, 1))

        // Trauma should have decayed, but NOT increased (event not re-processed)
        // shake2 may be very small or 0 due to rapid decay; key assertion is no re-processing
        XCTAssertLessThanOrEqual(shake2, shake1, "Trauma does not increase (event not re-processed)")
        // First frame should have some trauma effect
        XCTAssertGreaterThan(shake1, 0, "First advance processes event, trauma > 0")
    }

    func testSameEventFrameRepeatedNoDoubleTrauma() {
        // Rendering same event-bearing frame repeatedly does not apply trauma twice
        // 3x3 flash -> radius 1.5 -> trauma 0.0225, decays by 1/60 = 0.0167 per frame
        // Frame 1: trauma = 0.0225, shake > 0
        // Frame 2: trauma = 0.0058, shake smaller
        // Frame 3: trauma = 0 (clamped), shake = perlin noise only
        let cells = (0...2).flatMap { x in (0...2).map { CellPosition(x: x, y: $0) } }
        let snap = makeTestSnapshotWithFlash(targetTick: 1, cells: cells)
        let frame = makeBuilderFrame(snapshot: snap, characterCenter: CellPosition(x: 1, y: 1))

        var controller = CameraController(seed: 42)
        let _ = controller.advance(newFrame: makeFrame(targetCenter: SIMD2<Float>(1, 1), tick: 0), displayTime: 0.0, deltaTime: 1.0/60.0)

        // First advance with event frame
        let cam1 = controller.advance(newFrame: frame, displayTime: 1.0/60.0, deltaTime: 1.0/60.0)
        let shake1 = simd.length(cam1.position - SIMD2<Float>(1, 1))
        
        // Second advance with SAME event frame (simulating renderer stalling)
        let cam2 = controller.advance(newFrame: frame, displayTime: 2.0/60.0, deltaTime: 1.0/60.0)
        let shake2 = simd.length(cam2.position - SIMD2<Float>(1, 1))
        
        // Third advance with SAME event frame
        let cam3 = controller.advance(newFrame: frame, displayTime: 3.0/60.0, deltaTime: 1.0/60.0)
        let shake3 = simd.length(cam3.position - SIMD2<Float>(1, 1))

        // First advance processes event (trauma > 0), second only decays (trauma smaller but > 0)
        XCTAssertGreaterThan(shake1, shake2, "First advance processes event, second only decays")
        // Third advance: trauma decayed to 0, shake = perlin noise only
        // shake3 should be approximately equal to noise floor (small)
        XCTAssertLessThan(shake3, 0.01, "Third advance: trauma decayed to 0, only noise remains")
    }

    func testNewRunCannotReceiveEventsFromPreviousRun() {
        // New run cannot receive events from previous run
        // First run: explosion at tick 1
        let cells = (0...2).flatMap { x in (0...2).map { CellPosition(x: x, y: $0) } }
        let snap1 = makeTestSnapshotWithFlash(targetTick: 1, cells: cells)
        let frameRun1 = makeBuilderFrame(snapshot: snap1, characterCenter: CellPosition(x: 1, y: 1))

        var controller = CameraController(seed: 42)
        let _ = controller.advance(newFrame: makeFrame(targetCenter: SIMD2<Float>(1, 1), tick: 0), displayTime: 0.0, deltaTime: 1.0/60.0)
        let _ = controller.advance(newFrame: frameRun1, displayTime: 1.0/60.0, deltaTime: 1.0/60.0)
        
        // Reset controller (simulating new run with new CameraController instance)
        controller = CameraController(seed: 123)  // Different seed for new run
        // No event frame this run
        let frameRun2 = makeFrame(targetCenter: SIMD2<Float>(1, 1), tick: 1)
        
        let cam = controller.advance(newFrame: frameRun2, displayTime: 1.0/60.0, deltaTime: 1.0/60.0)
        let shake = simd.length(cam.position - SIMD2<Float>(1, 1))

        // New controller has no knowledge of previous run's events
        // Shake should be only perlin noise (very small)
        XCTAssertLessThan(shake, 0.01, "New run controller has no trauma from previous run")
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

    func testApplyEventsShakesWithoutMovingThePair() {
        let interval = 1.0 / 60.0
        let displayBase = 100_000.0
        let hit = [CameraEvent(kind: .playerHit, tick: 2)]
        func primed(_ frame: (UInt64) -> RenderFrame) -> CameraController {
            var controller = CameraController(seed: 42)
            let _ = controller.advance(newFrame: frame(0), displayTime: displayBase, deltaTime: interval)
            let _ = controller.advance(newFrame: frame(1), displayTime: displayBase + interval, deltaTime: interval)
            return controller
        }
        var subject = primed { makeMovingFrame(tick: $0) }
        // Same history with the target held at zero: its position is the shake offset alone.
        var shake = primed { makeFrame(tick: $0) }
        // Tick 2 was never rendered; its events arrive on their own, the second time ignored.
        subject.applyEvents(hit, targetCenter: SIMD2<Float>(8, 0), tick: 2)
        subject.applyEvents(hit, targetCenter: SIMD2<Float>(8, 0), tick: 2)
        shake.applyEvents(hit, targetCenter: .zero, tick: 2)

        let drawTime = displayBase + 1.5 * interval
        let midway = subject.advance(newFrame: makeMovingFrame(tick: 1), displayTime: drawTime, deltaTime: 0.5 * interval)
        let offset = shake.advance(newFrame: makeFrame(tick: 1), displayTime: drawTime, deltaTime: 0.5 * interval)
        XCTAssertNotEqual(offset.position, .zero, "the applied event shakes")
        XCTAssertEqual(midway.position.x, 2 + offset.position.x, accuracy: 0.0001, "pair is still ticks 0 and 1")
        XCTAssertEqual(midway.position.y, offset.position.y, accuracy: 0.0001)

        // The real tick-2 frame carrying the same event adds nothing.
        var withoutEvent = subject
        let arrival = displayBase + 2 * interval
        let real = subject.advance(
            newFrame: makeFrame(targetCenter: SIMD2<Float>(8, 0), tick: 2, events: hit),
            displayTime: arrival, deltaTime: 0.5 * interval
        )
        let expected = withoutEvent.advance(
            newFrame: makeMovingFrame(tick: 2), displayTime: arrival, deltaTime: 0.5 * interval
        )
        XCTAssertEqual(real.position, expected.position)
    }

    // MARK: - Helpers

    /// Frame whose target moves 4 cells per tick along x, counted from `firstTick`.
    private func makeMovingFrame(tick: UInt64, firstTick: UInt64 = 0) -> RenderFrame {
        makeFrame(targetCenter: SIMD2<Float>(4 * Float(tick - firstTick), 0), tick: tick)
    }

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