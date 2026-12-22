import XCTest
@testable import SimBenchmark
@testable import SimulationCore

/// A uniquely owned ragdoll moves without heap allocations.
final class RagdollAllocationTests: XCTestCase {

    /// The measured calls. `while` rather than `for ... in`, which can allocate
    /// per iteration in Debug.
    private static func run(_ body: inout RagdollBody, pose: [FixedPoint],
                            isBlocked: (CellPosition) -> Bool) throws {
        body.step(isBlocked: isBlocked)
        try body.place(pose, facing: .right)
        var remaining = 600
        while remaining > 0 {
            body.step(isBlocked: isBlocked)
            remaining -= 1
        }
    }

    /// Covers the first step after `init` and after `place`: a body sharing the
    /// caller's pose array would copy it there.
    func testStepDoesNotAllocate() throws {
        let meter = try AllocationMeter()
        defer { meter.remove() }
        let fixture = try RagdollFixture.hat()
        let isBlocked: (CellPosition) -> Bool = { $0.y < 0 }
        let pose = fixture.pose(cellX: 0, cellY: 6)

        var warmUp = try RagdollBody(rig: fixture.rig, pose: fixture.pose(cellX: 0, cellY: 6), facing: .right)
        try Self.run(&warmUp, pose: fixture.pose(cellX: 0, cellY: 6), isBlocked: isBlocked)

        var body = try RagdollBody(rig: fixture.rig, pose: pose, facing: .right)
        let count = try meter.count { try Self.run(&body, pose: pose, isBlocked: isBlocked) }

        XCTAssertEqual(count.callingThread, 0)
        XCTAssertTrue(body.isResting)
        // Also keeps `pose` alive through the measured steps.
        XCTAssertNotEqual(body.positions, pose)
    }

    /// Drives, releases, lands and closes a cell on a joint. Returns whether
    /// that joint was pushed out.
    private static func throwAndTrap(_ body: inout RagdollBody, pose: [FixedPoint]) throws -> Bool {
        var remaining = 20
        while remaining > 0 {
            try body.drive(joint: 0, to: pose[0] + FixedPoint(x: Int32(20 - remaining) * 60, y: 0))
            body.step(isBlocked: { $0.y < 0 })
            remaining -= 1
        }
        try body.release(from: RagdollGeometry.cell(body.positions[0]), impulse: FixedPoint(x: 500, y: 300),
                         isBlocked: { $0.y < 0 })
        remaining = 300
        while remaining > 0 {
            body.step(isBlocked: { $0.y < 0 })
            remaining -= 1
        }
        let closed = RagdollGeometry.cell(body.positions[1])
        body.step(isBlocked: { $0.y < 0 || $0 == closed })
        return RagdollGeometry.cell(body.positions[1]) != closed && !body.isBuried
    }

    func testHangingRigDriveReleaseAndPushOutDoNotAllocate() throws {
        let meter = try AllocationMeter()
        defer { meter.remove() }
        let fixture = try RagdollFixture.hanging()
        let pose = fixture.pose(cellX: 0, cellY: 6)

        var warmUp = try RagdollBody(rig: fixture.rig, pose: fixture.pose(cellX: 0, cellY: 6), facing: .right)
        _ = try Self.throwAndTrap(&warmUp, pose: pose)

        var body = try RagdollBody(rig: fixture.rig, pose: fixture.pose(cellX: 0, cellY: 6), facing: .right)
        var pushedOut = false
        let count = try meter.count { pushedOut = try Self.throwAndTrap(&body, pose: pose) }

        XCTAssertEqual(count.callingThread, 0)
        XCTAssertTrue(pushedOut)
    }
}
