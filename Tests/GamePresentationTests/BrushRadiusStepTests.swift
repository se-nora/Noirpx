import XCTest
import SimulationCore
@testable import GamePresentation

/// The size controls' radius steps and the held brush's radius bound.
final class BrushRadiusStepTests: XCTestCase {
    func testStepsGrowPastTenAndStopAtTheBounds() {
        XCTAssertGreaterThan(BrushRadius.stepped(from: 10, direction: 1), 10)
        XCTAssertEqual(BrushRadius.stepped(from: BrushShape.maxRadius, direction: 1), 128)
        XCTAssertEqual(BrushRadius.stepped(from: 1, direction: -1), 1)
    }

    func testOneToTheBoundTakesNineteenStepsEachWay() {
        for (start, end, direction) in [(1, 128, 1), (128, 1, -1)] {
            var radius = start
            var count = 0
            while radius != end, count <= 30 {
                radius = BrushRadius.stepped(from: radius, direction: direction)
                count += 1
            }
            XCTAssertEqual(radius, end)
            XCTAssertEqual(count, 19)
        }
    }

    func testARadiusBetweenStepsMovesToItsNeighbours() {
        XCTAssertEqual(BrushRadius.stepped(from: 11, direction: 1), 12)
        XCTAssertEqual(BrushRadius.stepped(from: 11, direction: -1), 10)
        XCTAssertEqual(BrushRadius.stepped(from: 500, direction: 0), 128)
        XCTAssertEqual(BrushRadius.stepped(from: 0, direction: 0), 1)
    }

    func testTheHeldRadiusIsClampedToTheBrushBound() {
        var held = HeldInput()
        held.setBrushRadius(500)
        XCTAssertEqual(held.brushRadius, 128)
        held.setBrushRadius(0)
        XCTAssertEqual(held.brushRadius, 1)
    }
}
