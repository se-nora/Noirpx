import XCTest
import SimulationCore
@testable import GamePresentation

/// The explosion brush's trail rule, driven one tick at a time as the worker
/// does: ask the trail, then clear the paint press.
final class PaintedBlastTrailTests: XCTestCase {
    private func p(_ x: Int, _ y: Int) -> CellPosition { .init(x: x, y: y) }

    private func tick(_ held: inout HeldInput, _ trail: inout PaintedBlastTrail) -> CellPosition? {
        let blast = trail.blastThisTick(held: held)
        held.clearPaintPress()
        return blast
    }

    private func held(radius: Int, at cell: CellPosition) -> HeldInput {
        var held = HeldInput()
        held.setBrushRadius(radius)
        held.setPaintHeld(true, cell: cell)
        return held
    }

    func testPaintPressLatchesOnTheEdgeOnly() {
        var input = held(radius: 1, at: p(1, 2))
        XCTAssertTrue(input.paintPressed)
        XCTAssertEqual(input.paintPressCell, p(1, 2))
        input.clearPaintPress()
        input.setPaintHeld(true, cell: p(3, 4))
        XCTAssertFalse(input.paintPressed)
        XCTAssertNil(input.paintPressCell)
        input.latchPaintPress(cell: p(5, 6))
        XCTAssertTrue(input.paintPressed)
        XCTAssertEqual(input.paintPressCell, p(5, 6))
    }

    func testATapReleasedBeforeTheTickBlastsExactlyOnce() {
        var input = held(radius: 8, at: p(10, 10))
        input.setPaintHeld(false, cell: nil)
        var trail = PaintedBlastTrail()
        XCTAssertEqual(tick(&input, &trail), p(10, 10))
        for _ in 0..<40 {
            XCTAssertNil(tick(&input, &trail))
        }
    }

    func testHoldingStillBlastsOnlyAtTheRepeatInterval() {
        XCTAssertTrue((10...30).contains(PaintedBlastTrail.repeatTicks))
        var input = held(radius: 8, at: p(0, 0))
        var trail = PaintedBlastTrail()
        let fired = (0..<46).filter { _ in tick(&input, &trail) != nil }
        XCTAssertEqual(fired, [0, 15, 30, 45])
    }

    func testADragSpacesBlastsOneRadiusApart() {
        var input = held(radius: 8, at: p(0, 0))
        var trail = PaintedBlastTrail()
        var blasts: [CellPosition] = []
        for step in 0..<60 {
            input.updatePaintCell(p(3 * step, 0))
            if let blast = tick(&input, &trail) { blasts.append(blast) }
        }
        XCTAssertEqual(blasts, (0..<20).map { p(9 * $0, 0) })
    }

    func testADiagonalDragUsesEuclideanDistance() {
        var input = held(radius: 8, at: p(0, 0))
        var trail = PaintedBlastTrail()
        var blasts: [CellPosition] = []
        for step in 0..<7 {
            input.updatePaintCell(p(step, step))
            if let blast = tick(&input, &trail) { blasts.append(blast) }
        }
        // (5, 5) is 7.07 cells away, (6, 6) is 8.49.
        XCTAssertEqual(blasts, [p(0, 0), p(6, 6)])
    }

    func testRadiusOneStillNeedsTheCursorToMove() {
        var input = held(radius: 1, at: p(0, 0))
        var trail = PaintedBlastTrail()
        XCTAssertEqual(tick(&input, &trail), p(0, 0))
        XCTAssertNil(tick(&input, &trail))
        input.updatePaintCell(p(1, 0))
        XCTAssertEqual(tick(&input, &trail), p(1, 0))
    }

    func testReleaseResetsTheTrail() {
        var input = held(radius: 8, at: p(0, 0))
        var trail = PaintedBlastTrail()
        XCTAssertNotNil(tick(&input, &trail))
        input.setPaintHeld(false, cell: nil)
        XCTAssertNil(tick(&input, &trail))
        XCTAssertEqual(trail, PaintedBlastTrail())
        input.setPaintHeld(true, cell: p(0, 0))
        XCTAssertEqual(tick(&input, &trail), p(0, 0))
    }

    func testAClickAndADragThroughBothPathsGiveAtMostOneBlastPerTick() {
        var input = held(radius: 8, at: p(0, 0))
        var trail = PaintedBlastTrail()
        var previous = p(0, 0)
        var blasts = 0
        for step in 0..<10 {
            let cell = p(3 * step, 0)
            input.updatePaintCell(cell)
            let actions = [
                BrushAction.perCell(from: previous, to: cell, radius: 8, material: .sand, explosionSelected: true),
                input.brushAction(explosionSelected: true, material: .sand, trail: &trail),
            ].compactMap { $0 }
            input.clearPaintPress()
            XCTAssertLessThanOrEqual(actions.count, 1, "tick \(step)")
            if step == 0 { XCTAssertEqual(actions, [.blast(center: p(0, 0), radius: 8)], "a click is one blast") }
            blasts += actions.count
            previous = cell
        }
        XCTAssertEqual(blasts, 4)
    }

    func testAMaterialBrushStrokesAndForgetsTheTrail() {
        var input = held(radius: 4, at: p(2, 3))
        var trail = PaintedBlastTrail()
        XCTAssertNotNil(input.brushAction(explosionSelected: true, material: .water, trail: &trail))
        XCTAssertEqual(input.brushAction(explosionSelected: false, material: .water, trail: &trail),
                       .stroke(from: p(2, 3), to: p(2, 3), radius: 4, material: .water))
        XCTAssertEqual(trail, PaintedBlastTrail())
        XCTAssertEqual(BrushAction.perCell(from: p(0, 0), to: p(5, 0), radius: 4, material: .water,
                                           explosionSelected: false),
                       .stroke(from: p(0, 0), to: p(5, 0), radius: 4, material: .water))
        input.setPaintHeld(false, cell: nil)
        XCTAssertNil(input.brushAction(explosionSelected: false, material: .water, trail: &trail))
    }
}
