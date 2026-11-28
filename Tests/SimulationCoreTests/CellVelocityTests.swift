import XCTest
@testable import SimulationCore

final class CellVelocityTests: XCTestCase {
    func testConstructionAndProperties() {
        let vel = CellVelocity(dx: 7, dy: -3)
        XCTAssertEqual(vel.dx, 7)
        XCTAssertEqual(vel.dy, -3)
    }

    func testZeroVelocity() {
        XCTAssertEqual(CellVelocity.zero.dx, 0)
        XCTAssertEqual(CellVelocity.zero.dy, 0)
    }

    func testEquality() {
        XCTAssertEqual(CellVelocity(dx: 1, dy: 2), CellVelocity(dx: 1, dy: 2))
        XCTAssertNotEqual(CellVelocity(dx: 1, dy: 2), CellVelocity(dx: 1, dy: 3))
        XCTAssertNotEqual(CellVelocity(dx: 1, dy: 2), CellVelocity(dx: 2, dy: 2))
    }

    func testHashing() {
        var set = Set<CellVelocity>()
        set.insert(CellVelocity(dx: 5, dy: 5))
        set.insert(CellVelocity(dx: 5, dy: 5))
        set.insert(CellVelocity(dx: 5, dy: 6))
        XCTAssertEqual(set.count, 2)
    }

    func testBoundaryValues() {
        // Int8.min / Int8.max must round-trip through Equatable.
        let min = CellVelocity(dx: .min, dy: .min)
        let max = CellVelocity(dx: .max, dy: .max)
        XCTAssertEqual(min, min)
        XCTAssertEqual(max, max)
        XCTAssertNotEqual(min, max)
    }

    func testSendableConformance() {
        // If this compiles, CellVelocity is Sendable.
        let vel: any Sendable = CellVelocity(dx: 1, dy: 1)
        XCTAssertNotNil(vel)
    }
}
