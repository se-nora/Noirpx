import XCTest
import SimulationCore
@testable import GamePresentation

/// The per-tick rules the host applies to the held brush and cast fields,
/// `BrushAction.held` and `HeldCastRule`.
final class HeldRuleTests: XCTestCase {

    private let heldCell = CellPosition(x: 40, y: 12)
    private let pressCell = CellPosition(x: 3, y: 4)

    /// One tick of the held brush, with no field set unless named.
    private func brush(paintHeld: Bool = false, paintCell: CellPosition? = nil, paintPressed: Bool = false,
                       paintPressCell: CellPosition? = nil, brushRadius: Int = 2,
                       explosionSelected: Bool) -> BrushAction? {
        var trail = PaintedBlastTrail()
        return BrushAction.held(paintHeld: paintHeld, paintCell: paintCell, paintPressed: paintPressed,
                                paintPressCell: paintPressCell, brushRadius: brushRadius,
                                explosionSelected: explosionSelected, material: .water, trail: &trail)
    }

    func testUnheldPaintCellIsIgnored() {
        XCTAssertNil(brush(paintCell: heldCell, explosionSelected: false))
        XCTAssertNil(brush(paintCell: heldCell, explosionSelected: true))
        XCTAssertNil(brush(paintCell: heldCell, paintPressed: true, explosionSelected: true),
                     "a press without its own cell does not fall back to the unheld cell")
        XCTAssertEqual(brush(paintCell: heldCell, paintPressed: true, paintPressCell: pressCell, explosionSelected: true),
                       .blast(center: pressCell, radius: 2))
    }

    func testPressCellWithoutPressIsIgnored() {
        XCTAssertNil(brush(paintPressCell: pressCell, explosionSelected: true))
        XCTAssertNil(brush(paintPressCell: pressCell, explosionSelected: false))
        XCTAssertNil(brush(paintHeld: true, paintPressCell: pressCell, explosionSelected: true),
                     "held outside the world, the old press cell is not used")
    }

    func testHeldCellWinsOverPressCell() {
        XCTAssertEqual(brush(paintHeld: true, paintCell: heldCell, paintPressed: true, paintPressCell: pressCell,
                             explosionSelected: true),
                       .blast(center: heldCell, radius: 2))
        XCTAssertEqual(brush(paintHeld: true, paintCell: heldCell, paintPressed: true, paintPressCell: pressCell,
                             explosionSelected: false),
                       .stroke(from: heldCell, to: heldCell, radius: 2, material: .water))
    }

    func testRadiusIsClampedForDabAndBlast() {
        for (radius, expected) in [(-3, 1), (0, 1), (1, 1), (BrushShape.maxRadius, BrushShape.maxRadius),
                                   (BrushShape.maxRadius + 1, BrushShape.maxRadius)] {
            XCTAssertEqual(brush(paintHeld: true, paintCell: heldCell, brushRadius: radius, explosionSelected: false),
                           .stroke(from: heldCell, to: heldCell, radius: expected, material: .water),
                           "dab radius \(radius)")
            XCTAssertEqual(brush(paintPressed: true, paintPressCell: pressCell, brushRadius: radius,
                                 explosionSelected: true),
                           .blast(center: pressCell, radius: expected), "blast radius \(radius)")
        }
    }

    /// The ticks on which a held explosion brush dragged 70 cells per tick
    /// toward negative coordinates fires, with its trail kept across ticks.
    private func firingTicks(brushRadius: Int, step: Int) -> [Int] {
        var trail = PaintedBlastTrail()
        return (0..<32).filter { tick in
            BrushAction.held(paintHeld: true, paintCell: CellPosition(x: -step * tick, y: -5), paintPressed: false,
                             paintPressCell: nil, brushRadius: brushRadius, explosionSelected: true,
                             material: .water, trail: &trail) != nil
        }
    }

    func testBlastRepeatSpacingUsesTheClampedRadius() {
        // Held still: radius 1 repeats only at the interval, not every tick.
        for radius in [-3, 0, 1] {
            XCTAssertEqual(firingTicks(brushRadius: radius, step: 0), [0, 15, 30], "radius \(radius)")
        }
        // Dragged: 140 cells clear the maximum radius, 70 do not.
        for radius in [BrushShape.maxRadius, BrushShape.maxRadius + 72] {
            XCTAssertEqual(firingTicks(brushRadius: radius, step: 70), Array(stride(from: 0, to: 32, by: 2)),
                           "radius \(radius)")
        }
    }

    func testCastRuleTruthTable() {
        // The rows that start a cast; every other combination does not.
        let starting: Set<[Bool]> = [[true, false], [false, true], [true, true]]
        for castHeld in [false, true] {
            for isCasting in [false, true] {
                XCTAssertEqual(HeldCastRule.shouldStop(castHeld: castHeld, isCasting: isCasting),
                               [castHeld, isCasting] == [false, true], "held \(castHeld) casting \(isCasting)")
                for castPressed in [false, true] {
                    for attackBlocked in [false, true] {
                        let expected = starting.contains([castHeld, castPressed])
                            && [isCasting, attackBlocked] == [false, false]
                        XCTAssertEqual(
                            HeldCastRule.shouldAttempt(castHeld: castHeld, castPressed: castPressed,
                                                       isCasting: isCasting, attackBlocked: attackBlocked),
                            expected,
                            "held \(castHeld) pressed \(castPressed) casting \(isCasting) blocked \(attackBlocked)")
                    }
                }
            }
        }
        XCTAssertTrue(HeldCastRule.shouldAttempt(castHeld: true, castPressed: false, isCasting: false),
                      "attack is not blocked by default")
    }
}
