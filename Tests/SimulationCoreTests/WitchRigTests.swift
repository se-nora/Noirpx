import XCTest
@testable import SimBenchmark
@testable import SimulationCore

/// The witch's rig data, reference pose and coordinate helpers. Expected values
/// are literals, so that no change to the data passes unnoticed.
final class WitchRigTests: XCTestCase {

    private static let names = [
        "root", "chest", "head", "hatBase", "hatFront", "hatBack", "hatTip",
        "kneeNear", "footNear", "kneeFar", "footFar",
        "elbowNear", "handNear", "wandTip", "elbowFar", "handFar",
        "hairTip", "hemFront", "hemBack",
    ]

    /// The figure 9 cells tall, times 16/9.
    private static let positions: [[Int32]] = [
        [0, 1707], [0, 2560], [28, 3072], [0, 3356], [484, 3328], [-484, 3385], [-171, 4011],
        [366, 999], [171, 228], [197, 933], [-171, 228],
        [142, 2062], [569, 2219], [711, 2722], [-171, 2076], [-57, 1636],
        [-398, 2532], [398, 910], [-455, 910],
    ]

    func testJointNamesAndReferencePose() {
        XCTAssertEqual(WitchRig.rig.jointNames, Self.names)
        XCTAssertEqual(WitchRig.referencePose, Self.positions.map { FixedPoint(x: $0[0], y: $0[1]) })
        XCTAssertEqual(WitchRig.Joint.allCases.count, 19)
        for joint in WitchRig.Joint.allCases {
            XCTAssertEqual(WitchRig.rig.jointIndex(named: "\(joint)"), joint.rawValue)
        }
    }

    func testRodsLimitsAndDrivenJoints() {
        let rods = [
            [4, 6, 8], [5, 6, 8], [1, 16, 8], [17, 18, 8],
            [0, 1, 256], [1, 2, 256], [2, 3, 256], [2, 4, 256], [3, 4, 256], [2, 5, 256], [3, 5, 256],
            [4, 5, 256], [3, 6, 256], [0, 7, 256], [7, 8, 256], [0, 9, 256], [9, 10, 256], [1, 11, 256],
            [11, 12, 256], [12, 13, 256], [11, 13, 256], [1, 14, 256], [14, 15, 256], [2, 16, 256],
            [0, 17, 256], [0, 18, 256],
        ]
        XCTAssertEqual(WitchRig.rig.rods.map { [$0.from, $0.to, Int($0.stiffness)] }, rods)
        XCTAssertEqual(WitchRig.rig.rods.count, 26)
        XCTAssertEqual(WitchRig.rig.rods.filter { $0.stiffness == 256 }.count, 22)
        XCTAssertEqual(WitchRig.rig.rods.filter { $0.stiffness == 8 }.count, 4)

        // Upper, middle, lower, direction sign, minimum span.
        let bendLimits = [
            [0, 7, 8, 1, 455],
            [0, 9, 10, 1, 455],
            [1, 11, 12, -1, 228],
            [1, 14, 15, -1, 228],
        ]
        XCTAssertEqual(WitchRig.rig.bendLimits.count, 4)
        XCTAssertEqual(WitchRig.rig.bendLimits.map {
            [$0.upper, $0.middle, $0.lower, Int($0.directionSign), Int($0.minimumSpan)]
        }, bendLimits)

        let driven = WitchRig.drivenJoints.map(\.rawValue)
        XCTAssertEqual(driven, [0, 1, 2, 3, 4, 5, 7, 8, 9, 10, 11, 12, 13, 14, 15])
        XCTAssertEqual(WitchRig.Joint.allCases.filter { !WitchRig.drivenJoints.contains($0) },
                       [.hatTip, .hairTip, .hemFront, .hemBack])
    }

    func testTuning() {
        XCTAssertEqual(WitchRig.rig.tuning, RagdollTuning(
            gravity: 64, substeps: 4, iterations: 8, damping: 4, friction: 32, speedCap: 4096))
    }

    func testMassesAndGroundRadii() {
        let inverseMasses = WitchRig.rig.joints.map(\.inverseMass)
        XCTAssertEqual(inverseMasses, [1, 1, 1, 1, 1, 1, 4, 1, 1, 1, 1, 1, 1, 1, 1, 1, 4, 4, 4])
        let driven = WitchRig.drivenJoints.map { inverseMasses[$0.rawValue] }
        let free = WitchRig.Joint.allCases.filter { !WitchRig.drivenJoints.contains($0) }
            .map { inverseMasses[$0.rawValue] }
        XCTAssertGreaterThan(free.min() ?? 0, driven.max() ?? 256)

        let radii = WitchRig.rig.joints.map(\.groundRadius)
        XCTAssertEqual(radii, [370, 327, 384, 199, 85, 85, 85, 156, 228, 156, 228, 142, 142, 85, 142, 142, 142, 85, 85])
        XCTAssertEqual(radii[WitchRig.Joint.footNear.rawValue], 228)
        XCTAssertEqual(radii[WitchRig.Joint.footFar.rawValue], 228)
    }

    func testBodyAcceptsReferencePoseInBothFacings() throws {
        for facing in [RagdollFacing.right, .left] {
            var pose = WitchRig.referencePose
            WitchRig.writePose(WitchRig.referencePose, from: .right, to: facing, into: &pose)
            let body = try RagdollBody(rig: WitchRig.rig, pose: pose, facing: facing)
            XCTAssertEqual(body.positions, pose)
            for position in pose {
                XCTAssertTrue((-896...896).contains(position.x), "\(facing) x \(position.x)")
                XCTAssertTrue((0...4096).contains(position.y), "\(facing) y \(position.y)")
            }
            for foot in [WitchRig.Joint.footNear, .footFar] {
                XCTAssertEqual(pose[foot.rawValue].y, WitchRig.rig.joints[foot.rawValue].groundRadius)
            }
        }
    }

    func testMirroring() {
        // A root off x = 0, so that the mirror axis is the pose's own root.
        let origin = FixedPoint(x: 3200, y: 1024)
        var world = WitchRig.referencePose
        WitchRig.writeWorldPose(WitchRig.referencePose, boxOrigin: origin, into: &world)

        for pose in [WitchRig.referencePose, world] {
            var mirrored = pose
            WitchRig.writePose(pose, from: .right, to: .left, into: &mirrored)
            XCTAssertNotEqual(mirrored, pose)
            XCTAssertEqual(mirrored[0], pose[0])

            var twice = pose
            WitchRig.writePose(mirrored, from: .left, to: .right, into: &twice)
            XCTAssertEqual(twice, pose)

            for rod in WitchRig.rig.rods {
                XCTAssertEqual(Self.squaredLength(mirrored[rod.from], mirrored[rod.to]),
                               Self.squaredLength(pose[rod.from], pose[rod.to]), "rod \(rod.from)-\(rod.to)")
            }

            for facing in [RagdollFacing.right, .left] {
                var copy = WitchRig.referencePose
                WitchRig.writePose(pose, from: facing, to: facing, into: &copy)
                XCTAssertEqual(copy, pose)
            }
        }

        var mirrored = WitchRig.referencePose
        WitchRig.writePose(WitchRig.referencePose, from: .right, to: .left, into: &mirrored)
        var translatedMirror = mirrored
        WitchRig.writeWorldPose(mirrored, boxOrigin: origin, into: &translatedMirror)
        var mirroredWorld = world
        WitchRig.writePose(world, from: .right, to: .left, into: &mirroredWorld)
        XCTAssertEqual(mirroredWorld, translatedMirror)

        // The mirror keeps the joint order: the near foot stays the near foot.
        XCTAssertEqual(mirrored[WitchRig.Joint.footNear.rawValue], FixedPoint(x: -171, y: 228))
        XCTAssertEqual(mirrored[WitchRig.Joint.footFar.rawValue], FixedPoint(x: 171, y: 228))
    }

    private static func squaredLength(_ from: FixedPoint, _ to: FixedPoint) -> Int64 {
        let x = Int64(to.x) - Int64(from.x)
        let y = Int64(to.y) - Int64(from.y)
        return x * x + y * y
    }

    func testBoxOriginAndWorldPositions() {
        XCTAssertEqual(WitchRig.boxOrigin(at: CellPosition(x: 0, y: 0)), FixedPoint(x: 896, y: 0))
        XCTAssertEqual(WitchRig.boxOrigin(at: CellPosition(x: 10, y: 4)), FixedPoint(x: 3456, y: 1024))
        let origin = WitchRig.boxOrigin(at: CellPosition(x: -3, y: -7))
        XCTAssertEqual(origin, FixedPoint(x: 128, y: -1792))

        let expected: [(joint: WitchRig.Joint, right: FixedPoint, left: FixedPoint)] = [
            (.root, FixedPoint(x: 128, y: -85), FixedPoint(x: 128, y: -85)),
            (.hatTip, FixedPoint(x: -43, y: 2219), FixedPoint(x: 299, y: 2219)),
            (.footNear, FixedPoint(x: 299, y: -1564), FixedPoint(x: -43, y: -1564)),
            (.wandTip, FixedPoint(x: 839, y: 930), FixedPoint(x: -583, y: 930)),
        ]
        let right = Self.worldPose(facing: .right, at: CellPosition(x: -3, y: -7))
        let left = Self.worldPose(facing: .left, at: CellPosition(x: -3, y: -7))
        for row in expected {
            XCTAssertEqual(right[row.joint.rawValue], row.right, "\(row.joint)")
            XCTAssertEqual(left[row.joint.rawValue], row.left, "\(row.joint)")
        }
    }

    private static func worldPose(facing: RagdollFacing, at position: CellPosition) -> [FixedPoint] {
        var drawn = WitchRig.referencePose
        WitchRig.writePose(WitchRig.referencePose, from: .right, to: facing, into: &drawn)
        var world = drawn
        WitchRig.writeWorldPose(drawn, boxOrigin: WitchRig.boxOrigin(at: position), into: &world)
        return world
    }

    func testReleasedWitchComesToRest() throws {
        let isBlocked: (CellPosition) -> Bool = { $0.y < 0 }
        for facing in [RagdollFacing.right, .left] {
            for impulse in [FixedPoint.zero, FixedPoint(x: 768, y: 768)] {
                let label = "facing=\(facing) impulse=(\(impulse.x),\(impulse.y))"
                let pose = Self.worldPose(facing: facing, at: CellPosition(x: 0, y: 0))
                var body = try RagdollBody(rig: WitchRig.rig, pose: pose, facing: facing)
                for joint in WitchRig.drivenJoints {
                    try body.drive(joint: joint.rawValue, to: pose[joint.rawValue])
                }
                let anchor = RagdollGeometry.cell(body.positions[0])
                XCTAssertEqual(anchor, CellPosition(x: 3, y: 6))
                try body.release(from: anchor, impulse: impulse, isBlocked: isBlocked)
                XCTAssertEqual(body.positions, pose, label)

                var restTick: Int?
                var tick = 0
                while tick < 600, restTick == nil {
                    body.step(isBlocked: isBlocked)
                    tick += 1
                    guard assertJointsAreFree(body, "\(label) tick \(tick)", isBlocked: isBlocked) else { return }
                    if body.isResting { restTick = tick }
                }
                guard let ticks = restTick else {
                    XCTFail("still awake after 600 ticks: \(label)")
                    continue
                }

                let rest = body.positions
                for still in 1...60 {
                    body.step(isBlocked: isBlocked)
                    XCTAssertTrue(body.isResting, "\(label) still tick \(still)")
                    XCTAssertEqual(body.positions, rest, "\(label) still tick \(still)")
                    XCTAssertFalse(body.isBuried, "\(label) still tick \(still)")
                    guard assertJointsAreFree(body, "\(label) still tick \(still)", isBlocked: isBlocked) else {
                        return
                    }
                }
                print("WITCH-REST \(label) ticks=\(ticks) rootY=\(body.positions[0].y)")
            }
        }
    }

    func testTerminalFallSpeed() throws {
        let isBlocked: (CellPosition) -> Bool = { _ in false }
        var body = try RagdollBody(rig: WitchRig.rig, pose: WitchRig.referencePose, facing: .right)
        for _ in 0..<40 { body.step(isBlocked: isBlocked) }
        for tick in 1...20 {
            let before = body.positions[0].y
            body.step(isBlocked: isBlocked)
            XCTAssertEqual(before - body.positions[0].y, 772, "tick \(tick)")
        }
    }

    /// The measured calls. `while` rather than `for ... in`, which can allocate
    /// per iteration in Debug.
    private static func runHelpers(drawn: inout [FixedPoint], world: inout [FixedPoint]) {
        var remaining = 100
        while remaining > 0 {
            let origin = WitchRig.boxOrigin(at: CellPosition(x: remaining, y: -remaining))
            WitchRig.writePose(WitchRig.referencePose, from: .right, to: .left, into: &drawn)
            WitchRig.writeWorldPose(drawn, boxOrigin: origin, into: &world)
            remaining -= 1
        }
    }

    func testHelpersDoNotAllocate() throws {
        let meter = try AllocationMeter()
        defer { meter.remove() }
        var drawn = WitchRig.referencePose
        var world = WitchRig.referencePose
        // The warm-up also gives each buffer its own storage.
        Self.runHelpers(drawn: &drawn, world: &world)

        let count = try meter.count { Self.runHelpers(drawn: &drawn, world: &world) }

        XCTAssertEqual(count.callingThread, 0)
        // Box origin (1152, -256) of the last call, root at x = 0.
        XCTAssertEqual(world[0], FixedPoint(x: 1152, y: 1451))
    }
}
