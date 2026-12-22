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
}
