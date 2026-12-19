import Foundation
import InputAdapters
import SimulationCore
import XCTest

// The test view is 300 x 100 points, so the aim zone is x 150...300, y 0...100.
// The resolver maps a point to the cell with the same truncated coordinates.
private func standardResolver(_ point: CGPoint) -> CellPosition? {
    guard abs(point.x) < 1e6, abs(point.y) < 1e6, point.x < 1000 else { return nil }
    return CellPosition(x: Int(point.x), y: Int(point.y))
}

@MainActor
private func makeAim() -> TouchAimDrag {
    let aim = TouchAimDrag()
    aim.viewSize = CGSize(width: 300, height: 100)
    aim.cellResolver = standardResolver
    return aim
}

extension TouchAimDrag {
    fileprivate func down(_ id: Int, _ point: CGPoint) {
        handle(.began(id: id, at: point))
    }

    fileprivate func move(_ id: Int, _ point: CGPoint) {
        handle(.moved(id: id, at: point))
    }

    fileprivate func up(_ id: Int, _ point: CGPoint) {
        handle(.ended(id: id, at: point))
    }

    fileprivate func cancel(_ id: Int) {
        handle(.cancelled(id: id))
    }
}

private func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
    CGPoint(x: x, y: y)
}

/// Every field differs from `.empty`; `castAim` is (40, -12).
private let full = InputSnapshot(
    horizontal: -1,
    heldJump: true,
    paintHeld: true,
    paintCell: CellPosition(x: -3, y: 7),
    castHeld: true,
    castAim: CellPosition(x: 40, y: -12),
    brushRadius: 9,
    selectedMaterial: .water,
    explosionBrushSelected: true,
    jump: true,
    paintPressed: true,
    paintPressCell: CellPosition(x: -4, y: -5),
    castPressed: true,
    paintClicks: [
        .init(cell: CellPosition(x: 1, y: 2), material: .lava),
        .init(cell: CellPosition(x: -1, y: -2), material: .empty),
    ],
    paintStrokes: [
        .init(from: CellPosition(x: 0, y: 0), to: CellPosition(x: -8, y: 3), radius: 4, material: .oil),
        .init(from: CellPosition(x: -8, y: 3), to: CellPosition(x: 5, y: -6), radius: 128, material: .ice),
    ],
    fluidActions: [
        .collect(at: CellPosition(x: 1, y: 1)),
        .pour(at: CellPosition(x: -2, y: 2)),
        .throwFlask(at: CellPosition(x: 3, y: -3)),
    ],
    wandSlotDelta: -2,
    craftingActions: [
        .tryCraft,
        .placeInGrid(index: 4, material: .gold),
        .clearGridSlot(index: 8),
        .toggleGrid,
    ],
    runControl: .restart(newSeed: true)
)

@MainActor
final class TouchAimDragTests: XCTestCase {
    /// Asserts that the tick replaces only `castAim` of `previous`.
    private func assertAim(
        _ aim: TouchAimDrag,
        _ x: Int,
        _ y: Int,
        from previous: InputSnapshot = .empty,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        var expected = previous
        expected.castAim = CellPosition(x: x, y: y)
        XCTAssertEqual(aim.tick(previous: previous), expected, file: file, line: line)
        XCTAssertEqual(aim.aim, CellPosition(x: x, y: y), file: file, line: line)
    }

    func testTouchAimDrag_aimFollowsFinger() {
        let aim = makeAim()
        aim.down(1, point(200, 50))
        assertAim(aim, 200, 50)
        aim.move(1, point(250, 60))
        assertAim(aim, 250, 60)
        aim.move(1, point(299, 99))
        assertAim(aim, 299, 99)
        aim.down(2, point(50, 50))
        assertAim(aim, 299, 99)
        aim.move(2, point(220, 10))
        assertAim(aim, 299, 99)

        let edge = makeAim()
        edge.down(1, point(150, 50))
        assertAim(edge, 150, 50)

        let outside = makeAim()
        outside.down(1, point(149.9, 50))
        XCTAssertEqual(outside.tick(previous: full), full)
        outside.move(1, point(250, 50))
        XCTAssertEqual(outside.tick(previous: full), full)
    }

    func testTouchAimDrag_aimPersistsAfterLift() {
        let aim = makeAim()
        aim.down(1, point(200, 50))
        aim.move(1, point(260, 40))
        aim.up(1, point(270, 30))
        assertAim(aim, 270, 30)
        assertAim(aim, 270, 30)
        assertAim(aim, 270, 30)

        let cancelled = makeAim()
        cancelled.down(3, point(210, 20))
        cancelled.cancel(3)
        assertAim(cancelled, 210, 20)
        assertAim(cancelled, 210, 20)

        cancelled.reset()
        XCTAssertNil(cancelled.aim)
        XCTAssertEqual(cancelled.tick(previous: full), full)
        XCTAssertEqual(cancelled.tick(previous: full).castAim, CellPosition(x: 40, y: -12))
    }

    func testTouchAimDrag_tickOnlyReplacesCastAim() {
        let aim = makeAim()
        XCTAssertEqual(aim.tick(previous: full), full)
        aim.down(1, point(200, 50))
        var expected = full
        expected.castAim = CellPosition(x: 200, y: 50)
        XCTAssertEqual(aim.tick(previous: full), expected)

        var unclamped = InputSnapshot.empty
        unclamped.horizontal = 5
        unclamped.brushRadius = 0
        let result = aim.tick(previous: unclamped)
        XCTAssertEqual(result.horizontal, 5)
        XCTAssertEqual(result.brushRadius, 0)
        XCTAssertEqual(result.castAim, CellPosition(x: 200, y: 50))
    }

    func testTouchAimDrag_nonFinitePointIgnored() {
        var resolved: [CGPoint] = []
        let aim = makeAim()
        aim.cellResolver = { point in
            resolved.append(point)
            return standardResolver(point)
        }

        aim.down(1, point(.nan, 50))
        aim.move(1, point(250, 50))
        XCTAssertNil(aim.aim)
        aim.down(5, point(.infinity, 50))
        aim.move(5, point(250, 50))
        XCTAssertNil(aim.aim)
        XCTAssertEqual(aim.tick(previous: full), full)

        aim.down(1, point(200, 50))
        assertAim(aim, 200, 50)
        aim.move(1, point(.infinity, 50))
        assertAim(aim, 200, 50)
        aim.move(1, point(240, 50))
        assertAim(aim, 240, 50)
        aim.move(1, point(250, -.infinity))
        assertAim(aim, 240, 50)
        aim.down(1, point(.nan, .nan))
        aim.move(1, point(245, 50))
        assertAim(aim, 245, 50)
        aim.move(1, point(240, 50))
        aim.up(1, point(.nan, .nan))
        assertAim(aim, 240, 50)
        aim.move(1, point(250, 50))
        assertAim(aim, 240, 50)
        aim.down(2, point(260, 50))
        assertAim(aim, 260, 50)

        XCTAssertFalse(resolved.isEmpty)
        XCTAssertTrue(resolved.allSatisfy { $0.x.isFinite && $0.y.isFinite })
    }

    func testTouchAimDrag_nilResolverResultKeepsLastAim() {
        let aim = makeAim()
        aim.down(1, point(200, 50))
        aim.move(1, point(1200, 50))
        assertAim(aim, 200, 50)
        aim.up(1, point(1300, 50))
        assertAim(aim, 200, 50)

        let noResolver = makeAim()
        noResolver.cellResolver = nil
        noResolver.down(1, point(200, 50))
        XCTAssertNil(noResolver.aim)
        XCTAssertEqual(noResolver.tick(previous: full), full)
    }

    func testTouchAimDrag_beganWithNilResultStillClaims() {
        var resolves = false
        let aim = makeAim()
        aim.cellResolver = { point in resolves ? standardResolver(point) : nil }

        aim.down(1, point(200, 50))
        XCTAssertNil(aim.aim)
        resolves = true
        aim.down(2, point(260, 50))
        XCTAssertNil(aim.aim)
        aim.move(2, point(270, 50))
        XCTAssertNil(aim.aim)
        aim.move(1, point(210, 50))
        assertAim(aim, 210, 50)
    }

    func testTouchAimDrag_noViewSizeNoAimTouch() {
        let sizes = [
            CGSize.zero,
            CGSize(width: 0, height: 100),
            CGSize(width: -300, height: 100),
            CGSize(width: CGFloat.infinity, height: 100),
            CGSize(width: 300, height: CGFloat.nan),
        ]
        for size in sizes {
            let aim = makeAim()
            aim.viewSize = size
            aim.down(1, point(200, 50))
            aim.move(1, point(250, 50))
            XCTAssertNil(aim.aim, "view size \(size)")
            XCTAssertEqual(aim.tick(previous: full), full, "view size \(size)")
        }

        for outside in [point(301, 50), point(200, -1), point(200, 101)] {
            let aim = makeAim()
            aim.down(1, outside)
            aim.move(1, point(250, 50))
            XCTAssertNil(aim.aim, "point \(outside)")
        }

        let edges = makeAim()
        edges.down(1, point(300, 100))
        assertAim(edges, 300, 100)
    }

    func testTouchAimDrag_secondRightFingerIgnoredUntilFirstEnds() {
        let aim = makeAim()
        aim.down(1, point(200, 50))
        aim.down(2, point(280, 50))
        aim.move(2, point(290, 60))
        assertAim(aim, 200, 50)
        aim.up(1, point(210, 50))
        assertAim(aim, 210, 50)
        aim.move(2, point(295, 70))
        assertAim(aim, 210, 50)
        aim.down(3, point(230, 40))
        assertAim(aim, 230, 40)
    }

    func testTouchAimDrag_resetMidTouchDropsTouch() {
        let aim = makeAim()
        aim.down(1, point(200, 50))
        aim.reset()
        XCTAssertNil(aim.aim)
        aim.move(1, point(250, 50))
        XCTAssertNil(aim.aim)
        aim.down(2, point(260, 50))
        assertAim(aim, 260, 50)
    }

    func testTouchAimDrag_roleFixedAtBegan() {
        let aim = makeAim()
        aim.down(1, point(200, 50))
        aim.move(1, point(20, 50))
        assertAim(aim, 20, 50)
        aim.down(1, point(40, 50))
        assertAim(aim, 20, 50)
        aim.move(1, point(250, 50))
        assertAim(aim, 20, 50)

        let leftBegan = makeAim()
        leftBegan.down(2, point(50, 50))
        leftBegan.move(2, point(250, 50))
        XCTAssertNil(leftBegan.aim)

        let resized = makeAim()
        resized.down(1, point(200, 50))
        resized.viewSize = CGSize(width: 1000, height: 100)
        resized.move(1, point(210, 50))
        assertAim(resized, 210, 50)
    }
}
