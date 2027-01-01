import XCTest
@testable import SimulationCore

/// Velocity added to a ragdoll between its steps.
final class RagdollImpulseTests: XCTestCase {
    private static let none = RagdollVector(x: 0, y: 0)

    private func makeBody(_ fixture: RagdollFixture) throws -> RagdollBody {
        try RagdollBody(rig: fixture.rig, pose: fixture.pose(cellX: 10, cellY: 10), facing: .right)
    }

    private func assertVelocity(_ body: RagdollBody, _ x: Int64, _ y: Int64, of joint: Int = 0,
                                file: StaticString = #filePath, line: UInt = #line) {
        let velocity = body.velocity(of: joint)
        XCTAssertEqual(velocity.x, x, file: file, line: line)
        XCTAssertEqual(velocity.y, y, file: file, line: line)
    }

    func testAddVelocityMovesAFreeJointFromTheNextStep() throws {
        var body = try makeBody(.single())
        let start = body.positions[0]

        body.addVelocity(RagdollVector(x: 400, y: -200), to: 0, restartsRest: false)
        XCTAssertEqual(body.positions[0], start)
        assertVelocity(body, 400, -200)
        body.addVelocity(RagdollVector(x: 4, y: 0), to: 0, restartsRest: false)
        assertVelocity(body, 404, -200)
        let moving = body
        body.addVelocity(Self.none, to: 0, restartsRest: true)
        XCTAssertEqual(body, moving)

        body.step(isBlocked: { _ in false })
        XCTAssertEqual(body.positions[0], start + FixedPoint(x: 404, y: -200))
    }

    func testAddVelocityLeavesDrivenAndBuriedJoints() throws {
        var driven = try makeBody(.wand())
        try driven.drive(joint: 0, to: driven.positions[0] + FixedPoint(x: 512, y: 0))
        let beforeDriven = driven
        driven.addVelocity(RagdollVector(x: 400, y: 400), to: 0, restartsRest: true)
        XCTAssertEqual(driven, beforeDriven)
        assertVelocity(driven, 0, 0)

        var buried = try makeBody(.single(tuning: .init()))
        for _ in 0..<4 { buried.step(isBlocked: { _ in true }) }
        XCTAssertTrue(buried.isBuried)
        let beforeBuried = buried
        buried.addVelocity(RagdollVector(x: 400, y: 400), to: 0, restartsRest: true)
        XCTAssertEqual(buried, beforeBuried)
        assertVelocity(buried, 0, 0)
    }

    func testAddedVelocityStopsAtTheSpeedCap() throws {
        let cap = Int64(RagdollTuning().speedCap)
        var body = try makeBody(.single())

        body.addVelocity(RagdollVector(x: 3000, y: 0), to: 0, restartsRest: false)
        body.addVelocity(RagdollVector(x: 3000, y: 0), to: 0, restartsRest: false)
        assertVelocity(body, cap, 0)
        body.addVelocity(RagdollVector(x: -2 * cap, y: 0), to: 0, restartsRest: false)
        assertVelocity(body, -cap, 0)

        body = try makeBody(.single())
        body.addVelocity(RagdollVector(x: 301, y: -403), to: 0, restartsRest: false)
        body.addVelocity(RagdollVector(x: -301, y: 403), to: 0, restartsRest: false)
        XCTAssertLessThanOrEqual(abs(body.velocity(of: 0).x), 4)
        XCTAssertLessThanOrEqual(abs(body.velocity(of: 0).y), 4)

        // Far past the limit of the squares in `clampedLength`.
        body.addVelocity(RagdollVector(x: 1 << 40, y: 1 << 40), to: 0, restartsRest: false)
        let capped = body.velocity(of: 0)
        XCTAssertEqual(capped.x, capped.y)
        XCTAssertLessThanOrEqual(capped.length, cap + 4)
        XCTAssertGreaterThanOrEqual(capped.length, cap - 8)
    }

    func testABlastPushWakesTheRestWatchAndACurrentDoesNot() throws {
        let floor: (CellPosition) -> Bool = { $0.y < 10 }
        var resting = try makeBody(.single(tuning: .init()))
        for _ in 0..<200 where !resting.isResting { resting.step(isBlocked: floor) }
        XCTAssertTrue(resting.isResting)
        let place = resting.positions
        let push = RagdollVector(x: 512, y: 512)

        var current = resting
        current.addVelocity(push, to: 0, restartsRest: false)
        XCTAssertTrue(current.isResting)
        current.step(isBlocked: floor)
        XCTAssertTrue(current.isResting)
        XCTAssertEqual(current.positions, place)

        var blasted = resting
        blasted.addVelocity(push, to: 0, restartsRest: true)
        XCTAssertFalse(blasted.isResting)
        blasted.step(isBlocked: floor)
        XCTAssertNotEqual(blasted.positions, place)
    }
}
