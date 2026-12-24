import XCTest
@testable import SimulationCore

/// The poses of each state, before any blending.
final class WitchPoseTests: XCTestCase {
    private static let sentinel = FixedPoint(x: -9999, y: -9999)
    private static let stillStates: [WitchMotion.State] = [.idle, .rising, .falling, .levitating]

    private static func pose(_ state: WitchMotion.State, phase: Int = 416, impulseDip: Int = 0,
                             facing: RagdollFacing = .right) -> [FixedPoint] {
        var buffer = Array(repeating: sentinel, count: WitchRig.referencePose.count)
        WitchMotion.writePose(WitchMotion.targets(for: state, phase: phase), impulseDip: impulseDip,
                              facing: facing, into: &buffer)
        return buffer
    }

    /// The largest per-axis difference of any driven joint.
    private static func difference(_ first: [FixedPoint], _ second: [FixedPoint]) -> Int32 {
        WitchPoseGeometry.drivenIndices.reduce(0) {
            max($0, abs(first[$1].x - second[$1].x), abs(first[$1].y - second[$1].y))
        }
    }

    func testIdleIsTheReferencePose() {
        var buffer = Array(repeating: Self.sentinel, count: WitchRig.referencePose.count)
        WitchMotion().writePose(into: &buffer)
        for joint in WitchRig.drivenJoints {
            XCTAssertEqual(buffer[joint.rawValue], WitchRig.referencePose[joint.rawValue], "\(joint)")
        }
    }

    func testEveryStateAndPhaseKeepsTheGeometry() {
        var targets = (0..<4096).map { (WitchMotion.State.run, $0) }
        targets += Self.stillStates.map { ($0, 416) }
        var buffer = Array(repeating: Self.sentinel, count: WitchRig.referencePose.count)
        var violationCount = 0
        var firstViolation = ""
        for (state, phase) in targets {
            let anchors = WitchMotion.targets(for: state, phase: phase)
            for impulseDip in stride(from: 0, through: 220, by: 20) {
                for facing in [RagdollFacing.right, .left] {
                    WitchMotion.writePose(anchors, impulseDip: impulseDip, facing: facing, into: &buffer)
                    let rootDip = min(320, Int(anchors.baseDip) + impulseDip)
                    guard let violation = WitchPoseGeometry.violation(
                        pose: buffer, facing: facing, rootDip: rootDip) else { continue }
                    if violationCount == 0 {
                        firstViolation = "\(state) phase \(phase) dip \(impulseDip) \(facing): \(violation)"
                    }
                    violationCount += 1
                }
            }
        }
        XCTAssertEqual(violationCount, 0, firstViolation)
    }

    func testStatesAreDistinct() {
        var runPhases = (0..<16).map { 160 + 256 * $0 }
        runPhases += stride(from: 0, to: 4096, by: 32)
        for (index, state) in Self.stillStates.enumerated() {
            let still = Self.pose(state)
            for other in Self.stillStates.dropFirst(index + 1) {
                XCTAssertGreaterThanOrEqual(Self.difference(still, Self.pose(other)), 128, "\(state) \(other)")
            }
            for phase in runPhases {
                XCTAssertGreaterThanOrEqual(Self.difference(still, Self.pose(.run, phase: phase)), 128,
                                            "\(state) run \(phase)")
            }
        }
    }

    func testFreeJointsAreNotWritten() {
        let free = WitchRig.Joint.allCases.filter { !WitchRig.drivenJoints.contains($0) }
        XCTAssertEqual(free, [.hatTip, .hairTip, .hemFront, .hemBack])
        for state in WitchMotion.State.allCases {
            for facing in [RagdollFacing.right, .left] {
                let pose = Self.pose(state, facing: facing)
                for joint in free {
                    XCTAssertEqual(pose[joint.rawValue], Self.sentinel, "\(state) \(joint)")
                }
                for joint in WitchRig.drivenJoints {
                    XCTAssertNotEqual(pose[joint.rawValue], Self.sentinel, "\(state) \(joint)")
                }
            }
        }
    }

    func testLeftMirrorsRight() {
        let targets = [(WitchMotion.State.run, 672), (.run, 1440), (.run, 3232)]
            + Self.stillStates.map { ($0, 416) }
        for (state, phase) in targets {
            let right = Self.pose(state, phase: phase, impulseDip: 100)
            let left = Self.pose(state, phase: phase, impulseDip: 100, facing: .left)
            for joint in WitchRig.drivenJoints {
                let index = joint.rawValue
                XCTAssertEqual(left[index], FixedPoint(x: -right[index].x, y: right[index].y),
                               "\(state) \(phase) \(joint)")
            }
        }
    }
}
