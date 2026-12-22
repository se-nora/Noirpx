import XCTest
@testable import SimulationCore

/// A rig resolves names at construction, measures its rods from the reference
/// pose, and refuses bad data with a typed error.
final class RagdollRigTests: XCTestCase {

    private typealias Joint = RagdollRig.JointDefinition
    private typealias Rod = RagdollRig.RodDefinition
    private typealias Limit = RagdollRig.BendLimitDefinition

    private func joint(_ name: String, _ x: Int32, _ y: Int32, inverseMass: Int = 1,
                       groundRadius: Int32 = 0) -> Joint {
        Joint(name: name, referencePosition: FixedPoint(x: x, y: y), inverseMass: inverseMass,
              groundRadius: groundRadius)
    }

    /// Two joints 5 cells apart, not along an axis.
    private var pair: [Joint] { [joint("a", 0, 0), joint("b", 768, 1024)] }

    /// A hanging limb whose middle joint is on the forward side.
    private var limb: [Joint] { [joint("a", 0, 1024), joint("b", 64, 512), joint("c", 0, 0)] }

    private func makeRig(_ joints: [Joint], rods: [Rod] = [], limits: [Limit] = [],
                         tuning: RagdollTuning = .init()) throws -> RagdollRig {
        try RagdollRig(joints: joints, rods: rods, bendLimits: limits, tuning: tuning)
    }

    private func assertRefused(_ expected: RagdollRigError, _ joints: [Joint], rods: [Rod] = [],
                               limits: [Limit] = [], tuning: RagdollTuning = .init(),
                               file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try makeRig(joints, rods: rods, limits: limits, tuning: tuning),
                             "\(expected)", file: file, line: line) {
            XCTAssertEqual($0 as? RagdollRigError, expected, file: file, line: line)
        }
    }

    private func limit(_ upper: String, _ middle: String, _ lower: String,
                       _ direction: RagdollBendDirection = .forward, minimumSpan: Int32 = 0) -> Limit {
        Limit(upper: upper, middle: middle, lower: lower, direction: direction, minimumSpan: minimumSpan)
    }

    func testRodLengthsComeFromReferencePose() throws {
        let rig = try makeRig(pair, rods: [Rod(from: "b", to: "a", stiffness: 128)])
        XCTAssertEqual(rig.jointNames, ["a", "b"])
        XCTAssertEqual(rig.jointCount, 2)
        XCTAssertEqual(rig.jointIndex(named: "b"), 1)
        XCTAssertNil(rig.jointIndex(named: "c"))
        XCTAssertEqual(rig.rods.map(\.restLength), [1280])
        XCTAssertEqual(rig.rods.map(\.from), [1])
        XCTAssertEqual(rig.rods.map(\.to), [0])
    }

    func testAcceptsSmallAndLargeRigs() throws {
        XCTAssertEqual(try RagdollFixture.single().rig.jointCount, 1)
        XCTAssertEqual(try RagdollFixture.wand().rig.jointCount, 2)
        XCTAssertEqual(try RagdollFixture.hat().rig.jointCount, 4)
        XCTAssertEqual(try RagdollFixture.hanging().rig.jointCount, 11)
        let twice = [Rod(from: "a", to: "b", stiffness: 256), Rod(from: "a", to: "b", stiffness: 256)]
        XCTAssertEqual(try makeRig(pair, rods: twice).rods.count, 2)
    }

    func testRefusesRodToMissingJoint() {
        assertRefused(.rodJointMissing(rod: 1, name: "x"), pair,
                      rods: [Rod(from: "a", to: "b", stiffness: 256), Rod(from: "a", to: "x", stiffness: 256)])
        assertRefused(.rodJointMissing(rod: 0, name: "y"), pair, rods: [Rod(from: "y", to: "b", stiffness: 256)])
    }

    func testRefusesRodToItself() {
        assertRefused(.rodJoinsJointToItself(rod: 0), pair, rods: [Rod(from: "b", to: "b", stiffness: 256)])
    }

    func testRefusesRepeatedJointName() {
        assertRefused(.duplicateJointName("a"), pair + [joint("a", 0, 512)])
    }

    func testRefusesBendLimitWithMissingJoint() {
        assertRefused(.bendLimitJointMissing(bendLimit: 0, name: "x"), limb, limits: [limit("x", "b", "c")])
        assertRefused(.bendLimitJointMissing(bendLimit: 0, name: "x"), limb, limits: [limit("a", "x", "c")])
        assertRefused(.bendLimitJointMissing(bendLimit: 0, name: "x"), limb, limits: [limit("a", "b", "x")])
    }

    func testRefusesSpeedCapAboveSixteenCells() {
        assertRefused(.speedCapOutOfRange(4097), pair, tuning: .init(speedCap: 4097))
        assertRefused(.speedCapOutOfRange(3), pair, tuning: .init(gravity: 0, speedCap: 3))
        XCTAssertNoThrow(try makeRig(pair, tuning: .init(speedCap: 4096)))
        XCTAssertNoThrow(try makeRig(pair, tuning: .init(gravity: 0, speedCap: 4)))
    }

    func testRefusesOtherBadJointsRodsAndLimits() {
        assertRefused(.noJoints, [])
        assertRefused(.invalidInverseMass(joint: 1), [joint("a", 0, 0), joint("b", 0, 256, inverseMass: 0)])
        assertRefused(.invalidInverseMass(joint: 0), [joint("a", 0, 0, inverseMass: 257)])
        assertRefused(.invalidGroundRadius(joint: 0), [joint("a", 0, 0, groundRadius: -1)])
        assertRefused(.invalidGroundRadius(joint: 0), [joint("a", 0, 0, groundRadius: 1025)])
        let edge = Int32(SimulationGrid.coordinateLimit) * 256
        assertRefused(.referencePositionOutOfBounds(joint: 1), [joint("a", 0, 0), joint("b", edge + 256, 0)])
        assertRefused(.referencePositionOutOfBounds(joint: 0), [joint("a", 0, -edge - 1)])
        XCTAssertNoThrow(try makeRig([joint("a", edge + 255, -edge)]))

        assertRefused(.invalidStiffness(rod: 0), pair, rods: [Rod(from: "a", to: "b", stiffness: 0)])
        assertRefused(.invalidStiffness(rod: 0), pair, rods: [Rod(from: "a", to: "b", stiffness: 257)])
        assertRefused(.rodHasNoLength(rod: 0), [joint("a", 5, 5), joint("b", 5, 5)],
                      rods: [Rod(from: "a", to: "b", stiffness: 256)])

        assertRefused(.bendLimitRepeatsJoint(bendLimit: 0), limb, limits: [limit("a", "a", "c")])
        assertRefused(.bendLimitRepeatsJoint(bendLimit: 0), limb, limits: [limit("a", "b", "a")])
        assertRefused(.invalidMinimumSpan(bendLimit: 0), limb, limits: [limit("a", "b", "c", minimumSpan: -1)])
        assertRefused(.bendLimitBrokenByReferencePose(bendLimit: 0), limb, limits: [limit("a", "b", "c", .backward)])
        assertRefused(.bendLimitBrokenByReferencePose(bendLimit: 0), limb,
                      limits: [limit("a", "b", "c", minimumSpan: 1025)])
        assertRefused(.bendLimitBrokenByReferencePose(bendLimit: 0),
                      [joint("a", 0, 0), joint("b", 64, 0), joint("c", 0, 0)], limits: [limit("a", "b", "c")])
        XCTAssertNoThrow(try makeRig(limb, limits: [limit("a", "b", "c", minimumSpan: 1024)]))
    }

    /// Joints on one straight line satisfy any limit's reference pose, so only
    /// the middle rule can refuse these.
    func testMiddleJointMustNotBelongToAnEarlierLimit() throws {
        let line = ["a", "b", "c", "d", "e", "x", "y"].enumerated().map { joint($1, 0, Int32($0) * -256) }
        XCTAssertThrowsError(try makeRig(line, limits: [limit("a", "b", "c"), limit("x", "c", "y")])) {
            XCTAssertEqual($0 as? RagdollRigError, .bendLimitMiddleInEarlierLimit(bendLimit: 1))
        }
        XCTAssertNoThrow(try makeRig(line, limits: [limit("x", "c", "y"), limit("a", "b", "c")]))
        assertRefused(.bendLimitMiddleInEarlierLimit(bendLimit: 1), line,
                      limits: [limit("a", "b", "c"), limit("b", "c", "d")])
        assertRefused(.bendLimitMiddleInEarlierLimit(bendLimit: 1), line,
                      limits: [limit("b", "c", "d"), limit("a", "b", "c")])
        XCTAssertNoThrow(try makeRig(line, limits: [limit("a", "b", "c"), limit("a", "d", "e")]))
        XCTAssertEqual(try RagdollFixture.hanging().rig.bendLimits.count, 4)
    }

    func testRefusesTuningOutOfRange() {
        let rows: [(String, RagdollTuning, RagdollTuning)] = [
            ("gravity", .init(gravity: -16), .init(gravity: 4112)),
            ("substeps", .init(substeps: 0), .init(substeps: 17)),
            ("iterations", .init(iterations: 0), .init(iterations: 65)),
            ("damping", .init(damping: -1), .init(damping: 257)),
            ("friction", .init(friction: -1), .init(friction: 4097)),
        ]
        for (field, low, high) in rows {
            assertRefused(.tuningOutOfRange(field: field), pair, tuning: low)
            assertRefused(.tuningOutOfRange(field: field), pair, tuning: high)
        }
        assertRefused(.gravityNotDivisible(60), pair, tuning: .init(gravity: 60))
    }

    /// A body whose one-tick fall stays within the rest radius would never wake.
    func testRefusesGravityThatCannotWakeARestingBody() throws {
        XCTAssertEqual(RagdollTuning().fallInOneTick, 34)
        XCTAssertEqual(RagdollTuning(speedCap: 8).fallInOneTick, 4)
        XCTAssertEqual(RagdollTuning(speedCap: 12).fallInOneTick, 8)
        XCTAssertEqual(RagdollTuning(speedCap: 16).fallInOneTick, 13)
        assertRefused(.gravityTooWeak(64), pair, tuning: .init(speedCap: 8))
        assertRefused(.gravityTooWeak(64), pair, tuning: .init(speedCap: 12))
        XCTAssertNoThrow(try makeRig(pair, tuning: .init(speedCap: 16)))
        XCTAssertNoThrow(try makeRig(pair, tuning: .init(gravity: 0, speedCap: 8)))
        // 1 Q8 per sub-step, which full damping never lets build up.
        assertRefused(.gravityTooWeak(16), pair, tuning: .init(gravity: 16, damping: 256))
    }
}
