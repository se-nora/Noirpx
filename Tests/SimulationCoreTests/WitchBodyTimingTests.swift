import Foundation
@testable import SimulationCore
import XCTest

/// Prints how long one call of the witch's body takes on the CPU.
final class WitchBodyTimingTests: XCTestCase {
    private static let warmUpCalls = 200
    private static let timedCalls = 2_000
    /// One `writePose` is too short for the clock, so this many are timed together.
    private static let posesPerSample = 16

    func testWitchBodyTiming() throws {
        guard ProcessInfo.processInfo.environment["NOIRPX_BENCHMARK"] == "1" else {
            throw XCTSkip("Set NOIRPX_BENCHMARK=1 to time the witch's body.")
        }
        let floor: (CellPosition) -> Bool = { $0.y < 0 }

        for (name, step) in [("standing", 0), ("walking", 1)] {
            var character = Self.standing(x: 0)
            var body = WitchBody(at: character.position)
            report(name) {
                let next = Self.standing(x: character.position.x + step)
                body.advance(before: character, after: next, horizontal: step, isBlocked: floor)
                character = next
            }
            XCTAssertNil(body.lastError)
            XCTAssertEqual(body.discontinuityCount, 1, "she was followed, not placed anew")
        }

        let character = Self.standing(x: 0)
        var body = WitchBody(at: character.position)
        var collapses = 0
        report("collapse", prepare: {
            guard collapses == 0 || body.isCollapseFinished else { return }
            // Only a body that followed her for a tick has a pose to release.
            body.place(at: character.position)
            body.advance(before: character, after: character, horizontal: 0, isBlocked: floor)
            collapses += 1
        }, call: {
            body.collapse(floorY: -100, isBlocked: floor)
        })
        XCTAssertNil(body.lastError)
        XCTAssertLessThan(collapses, Self.timedCalls / 10, "each collapse takes many ticks")

        let motion = WitchMotion()
        var pose = WitchRig.referencePose
        report("write_pose", callsPerSample: Self.posesPerSample) {
            for _ in 0..<Self.posesPerSample { motion.writePose(into: &pose) }
        }
        XCTAssertEqual(pose.count, WitchRig.referencePose.count)
    }

    private static func standing(x: Int) -> FixtureCharacter {
        FixtureCharacter(position: CellPosition(x: x, y: 0), grounded: true, verticalVelocity: 0, verticalRemainder: 0)
    }

    /// Prints the median and the 95th percentile per call; `prepare` is not timed.
    private func report(_ name: String, callsPerSample: Int = 1, prepare: () -> Void = {}, call: () -> Void) {
        var nanoseconds: [UInt64] = []
        nanoseconds.reserveCapacity(Self.timedCalls)
        for index in 0..<(Self.warmUpCalls + Self.timedCalls) {
            prepare()
            let start = DispatchTime.now().uptimeNanoseconds
            call()
            let elapsed = DispatchTime.now().uptimeNanoseconds - start
            if index >= Self.warmUpCalls { nanoseconds.append(elapsed) }
        }
        nanoseconds.sort()
        let scale = 1_000 * Double(callsPerSample)
        let median = Double(nanoseconds[Self.timedCalls / 2]) / scale
        let slow = Double(nanoseconds[Self.timedCalls * 95 / 100]) / scale
        print("WITCH_BODY_BENCH \(name) median_us=\(String(format: "%.3f", median))"
            + " p95_us=\(String(format: "%.3f", slow)) samples=\(Self.timedCalls)")
    }
}
