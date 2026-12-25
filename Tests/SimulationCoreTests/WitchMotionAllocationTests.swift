import XCTest
@testable import SimBenchmark
@testable import SimulationCore

/// Advancing and posing into a caller-owned buffer creates no array, and the
/// pose code stays integer and self-contained.
final class WitchMotionAllocationTests: XCTestCase {
    /// 600 ticks through every state, with step-ups and landings.
    private static func script() -> [WitchMotionInput] {
        (0..<600).map { tick in
            let spell = (tick / 12) % 5
            let previousSpell = tick == 0 ? 0 : ((tick - 1) / 12) % 5
            let isAirborne = spell >= 2
            return WitchMotionInput(
                dx: spell == 0 ? 0 : 1, dy: spell == 1 && tick % 8 == 0 ? 1 : 0,
                groundedBefore: previousSpell < 2, groundedAfter: !isAirborne,
                verticalDirection: spell == 2 ? 1 : (spell == 3 ? -1 : 0), isLevitating: spell == 4,
                facing: (tick / 60) % 2 == 0 ? .right : .left,
                landingImpact: !isAirborne && previousSpell >= 2 ? 8 : 0)
        }
    }

    /// The measured calls, returning one bit per state reached. `while` rather
    /// than `for ... in`, which can allocate per iteration in Debug.
    private static func run(_ motion: inout WitchMotion, inputs: [WitchMotionInput],
                            into buffer: inout [FixedPoint]) -> Int {
        var reached = 0
        var index = 0
        while index < inputs.count {
            motion.advance(inputs[index])
            motion.writePose(into: &buffer)
            switch motion.state {
            case .idle: reached |= 1
            case .run: reached |= 2
            case .rising: reached |= 4
            case .falling: reached |= 8
            case .levitating: reached |= 16
            }
            index += 1
        }
        return reached
    }

    func testAdvanceAndWritePoseDoNotAllocate() throws {
        let meter = try AllocationMeter()
        defer { meter.remove() }
        let inputs = Self.script()

        var warmUp = WitchMotion()
        var warmUpBuffer = WitchRig.referencePose.map { $0 }
        _ = Self.run(&warmUp, inputs: inputs, into: &warmUpBuffer)

        var motion = WitchMotion()
        var buffer = WitchRig.referencePose.map { $0 }
        var reached = 0
        let count = try meter.count { reached = Self.run(&motion, inputs: inputs, into: &buffer) }

        XCTAssertEqual(count.callingThread, 0)
        XCTAssertEqual(reached, 31)
        XCTAssertNotEqual(buffer, WitchRig.referencePose)
    }

    func testPoseSourcesUseOnlyIntegers() throws {
        let entities = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/SimulationCore/Entities")
        for file in ["WitchMotion", "WitchMotionInput", "WitchPoseTargets", "WitchLimb", "WitchBody"] {
            let source = try String(contentsOf: entities.appendingPathComponent("\(file).swift"),
                                    encoding: .utf8)
            for word in ["Float", "Double", "CGFloat", "Date", "random", "import "] {
                XCTAssertFalse(source.contains(word), "\(file).swift contains '\(word)'")
            }
        }
    }
}
