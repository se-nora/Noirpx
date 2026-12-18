import Foundation
import InputAdapters
import SimulationCore
import XCTest

// The test view is 300 x 100 points. With the default bindings its zones lie
// in y 70...100: left x < 100, centre 100 <= x < 200, right x >= 200. The
// resolver maps a point to the cell with the same truncated coordinates.
private let leftPoint = CGPoint(x: 50, y: 85)
private let centrePoint = CGPoint(x: 150, y: 85)
private let rightPoint = CGPoint(x: 250, y: 85)
private let worldPoint = CGPoint(x: 150, y: 30)
private let withinSlopPoint = CGPoint(x: 155, y: 30)
private let pastSlopPoint = CGPoint(x: 165, y: 30)
private let offGridPoint = CGPoint(x: 1000, y: 30)

private func cell(_ point: CGPoint) -> CellPosition {
    CellPosition(x: Int(point.x), y: Int(point.y))
}

@MainActor
private func makeAdapter(_ bindings: BindingStore = .defaults) -> TouchAdapter {
    let adapter = TouchAdapter(bindings: bindings)
    adapter.viewSize = CGSize(width: 300, height: 100)
    adapter.cellResolver = { point in
        guard abs(point.x) < 1e6, abs(point.y) < 1e6, point.x < 1000 else { return nil }
        return CellPosition(x: Int(point.x), y: Int(point.y))
    }
    return adapter
}

extension TouchAdapter {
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

    /// The snapshot of the next tick, after a previous empty one.
    fileprivate func nextTick() -> InputSnapshot {
        tick(previous: .empty)
    }

    /// The snapshots of the next `count` ticks.
    fileprivate func ticks(_ count: Int) -> [InputSnapshot] {
        (0..<count).map { _ in nextTick() }
    }
}

private enum Step {
    case event(TouchInput)
    case tick
    case slop(CGFloat)
}

private struct LinearCongruential {
    var state: UInt64

    mutating func next(below bound: Int) -> Int {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Int((state >> 33) % UInt64(bound))
    }
}

/// A fixed script over a few ids (including the extreme ones), on- and
/// off-zone points, points that are not finite or far outside the view,
/// duplicate begins, unknown ids and a slop that is not a usable number.
private func scriptedSteps(seed: UInt64, count: Int) -> [Step] {
    var random = LinearCongruential(state: seed)
    let ids = [1, 2, 3, Int.max, Int.min]
    let points = [
        leftPoint, centrePoint, rightPoint, worldPoint, withinSlopPoint, pastSlopPoint, offGridPoint,
        CGPoint(x: CGFloat.nan, y: 30), CGPoint(x: 150, y: CGFloat.infinity),
        CGPoint(x: -CGFloat.infinity, y: CGFloat.nan),
        CGPoint(x: 1e300, y: -1e300), CGPoint(x: -5, y: 85), CGPoint(x: 300, y: 100), CGPoint(x: 200.5, y: 70),
    ]
    let slops: [CGFloat] = [.nan, .infinity, -3, 0, 10, 4]
    return (0..<count).flatMap { _ -> [Step] in
        let id = ids[random.next(below: ids.count)]
        let point = points[random.next(below: points.count)]
        switch random.next(below: 40) {
        case 0..<5: return [.event(.began(id: id, at: point))]
        case 5..<14: return [.event(.moved(id: id, at: point))]
        case 14..<16: return [.event(.ended(id: id, at: point))]
        case 16: return [.event(.cancelled(id: id))]
        case 17: return [.slop(slops[random.next(below: slops.count)])]
        case 18: return [.event(.began(id: id, at: point)), .event(.ended(id: id, at: point))]
        default: return [.tick]
        }
    }
}

@MainActor
private func play(_ steps: [Step], on adapter: TouchAdapter, check: (InputSnapshot) -> Void = { _ in }) -> [InputSnapshot] {
    var snapshots: [InputSnapshot] = []
    var previous = InputSnapshot.empty
    for step in steps {
        switch step {
        case let .event(input):
            adapter.handle(input)
        case let .slop(slop):
            adapter.dragSlop = slop
        case .tick:
            previous = adapter.tick(previous: previous)
            check(previous)
            snapshots.append(previous)
        }
    }
    return snapshots
}

/// The actions among the five touch bindings that work under `bindings`, found
/// by performing each gesture on a fresh adapter.
@MainActor
private func workingActions(_ bindings: BindingStore) -> Set<InputAction> {
    var working: Set<InputAction> = []
    let left = makeAdapter(bindings)
    left.down(1, leftPoint)
    if left.nextTick().horizontal == -1 { working.insert(.moveLeft) }
    let right = makeAdapter(bindings)
    right.down(1, rightPoint)
    if right.nextTick().horizontal == 1 { working.insert(.moveRight) }
    let jump = makeAdapter(bindings)
    jump.down(1, centrePoint)
    let jumpSnapshot = jump.nextTick()
    if jumpSnapshot.jump, jumpSnapshot.heldJump { working.insert(.jump) }
    let paint = makeAdapter(bindings)
    paint.down(1, worldPoint)
    paint.move(1, pastSlopPoint)
    let paintSnapshot = paint.nextTick()
    if paintSnapshot.paintPressed, paintSnapshot.paintHeld { working.insert(.paint) }
    let cast = makeAdapter(bindings)
    cast.down(1, worldPoint)
    if let castSnapshot = cast.ticks(TouchAdapter.longPressTicks).last, castSnapshot.castPressed, castSnapshot.castHeld {
        working.insert(.cast)
    }
    return working
}

private let allFiveActions: Set<InputAction> = [.moveLeft, .moveRight, .jump, .paint, .cast]

@MainActor
final class TouchAdapterTests: XCTestCase {
    func testTouchAdapter_horizontal() {
        let adapter = makeAdapter()
        XCTAssertEqual(adapter.nextTick(), .empty)
        adapter.down(1, leftPoint)
        XCTAssertEqual(adapter.nextTick(), InputSnapshot(horizontal: -1))
        XCTAssertEqual(adapter.nextTick(), InputSnapshot(horizontal: -1))
        adapter.down(2, rightPoint)
        XCTAssertEqual(adapter.nextTick(), .empty)
        adapter.up(1, leftPoint)
        XCTAssertEqual(adapter.nextTick(), InputSnapshot(horizontal: 1))
        adapter.up(2, rightPoint)
        XCTAssertEqual(adapter.nextTick(), .empty)

        adapter.down(1, leftPoint)
        adapter.down(2, CGPoint(x: 60, y: 90))
        XCTAssertEqual(adapter.nextTick().horizontal, -1)
        adapter.up(1, leftPoint)
        XCTAssertEqual(adapter.nextTick().horizontal, -1)
        adapter.up(2, CGPoint(x: 60, y: 90))
        XCTAssertEqual(adapter.nextTick().horizontal, 0)

        adapter.down(1, rightPoint)
        adapter.down(2, CGPoint(x: 260, y: 90))
        XCTAssertEqual(adapter.nextTick().horizontal, 1)
    }

    func testTouchAdapter_jumpEdge() {
        let adapter = makeAdapter()
        adapter.down(1, centrePoint)
        XCTAssertEqual(adapter.nextTick(), InputSnapshot(heldJump: true, jump: true))
        XCTAssertEqual(adapter.nextTick(), InputSnapshot(heldJump: true))
        adapter.down(2, CGPoint(x: 160, y: 90))
        XCTAssertEqual(adapter.nextTick(), InputSnapshot(heldJump: true))
        adapter.up(1, centrePoint)
        XCTAssertEqual(adapter.nextTick(), InputSnapshot(heldJump: true))
        adapter.up(2, CGPoint(x: 160, y: 90))
        XCTAssertEqual(adapter.nextTick(), .empty)

        adapter.down(3, centrePoint)
        XCTAssertEqual(adapter.nextTick(), InputSnapshot(heldJump: true, jump: true))
        adapter.up(3, centrePoint)
        adapter.down(3, centrePoint)
        XCTAssertEqual(adapter.nextTick(), InputSnapshot(heldJump: true, jump: true))
        adapter.up(3, centrePoint)

        adapter.down(4, centrePoint)
        adapter.up(4, centrePoint)
        XCTAssertEqual(adapter.nextTick(), InputSnapshot(jump: true))
        XCTAssertEqual(adapter.nextTick(), .empty)
    }

    func testTouchAdapter_dragPaint() {
        let adapter = makeAdapter()
        adapter.down(1, worldPoint)
        XCTAssertEqual(adapter.nextTick(), .empty)
        adapter.move(1, withinSlopPoint)
        XCTAssertEqual(adapter.nextTick(), .empty)
        adapter.move(1, pastSlopPoint)
        XCTAssertEqual(
            adapter.nextTick(),
            InputSnapshot(
                paintHeld: true, paintCell: cell(pastSlopPoint), paintPressed: true,
                paintPressCell: cell(pastSlopPoint)
            )
        )
        XCTAssertEqual(adapter.nextTick(), InputSnapshot(paintHeld: true, paintCell: cell(pastSlopPoint)))
        adapter.move(1, CGPoint(x: 200, y: 40))
        XCTAssertEqual(adapter.nextTick(), InputSnapshot(paintHeld: true, paintCell: CellPosition(x: 200, y: 40)))
        adapter.move(1, offGridPoint)
        XCTAssertEqual(adapter.nextTick(), .empty)
        adapter.move(1, worldPoint)
        XCTAssertEqual(adapter.nextTick(), InputSnapshot(paintHeld: true, paintCell: cell(worldPoint)))
        adapter.up(1, worldPoint)
        XCTAssertEqual(adapter.nextTick(), .empty)

        let withoutResolver = makeAdapter()
        withoutResolver.cellResolver = nil
        withoutResolver.down(1, worldPoint)
        withoutResolver.move(1, pastSlopPoint)
        XCTAssertEqual(withoutResolver.nextTick(), .empty)
        withoutResolver.up(1, pastSlopPoint)
        XCTAssertEqual(withoutResolver.nextTick(), .empty)
    }

    func testTouchAdapter_dragSlopBoundary() {
        let adapter = makeAdapter()
        adapter.down(1, worldPoint)
        adapter.move(1, CGPoint(x: 160, y: 30))
        XCTAssertEqual(adapter.nextTick(), .empty, "exactly the slop away is not a drag")
        adapter.move(1, CGPoint(x: 161, y: 30))
        XCTAssertTrue(adapter.nextTick().paintPressed)
        adapter.move(1, worldPoint)
        XCTAssertEqual(
            adapter.nextTick(), InputSnapshot(paintHeld: true, paintCell: cell(worldPoint)),
            "a drag stays a drag after the touch returns near its start"
        )

        for slop: CGFloat in [.nan, .infinity, -5, 0] {
            let unusable = makeAdapter()
            unusable.dragSlop = slop
            unusable.down(1, worldPoint)
            unusable.move(1, worldPoint)
            XCTAssertFalse(unusable.nextTick().paintHeld, "slop \(slop), no movement")
            unusable.move(1, CGPoint(x: 150.5, y: 30))
            XCTAssertTrue(unusable.nextTick().paintPressed, "slop \(slop) counts as 0")
        }

        let narrow = makeAdapter()
        narrow.dragSlop = 3
        narrow.down(1, worldPoint)
        narrow.move(1, withinSlopPoint)
        XCTAssertTrue(narrow.nextTick().paintPressed)
    }

    func testTouchAdapter_flickEndsBeforeTick() {
        let adapter = makeAdapter()
        adapter.down(1, worldPoint)
        adapter.move(1, pastSlopPoint)
        adapter.up(1, pastSlopPoint)
        XCTAssertEqual(
            adapter.nextTick(),
            InputSnapshot(paintPressed: true, paintPressCell: cell(pastSlopPoint)),
            "a press without a held paint and without a click"
        )
        XCTAssertEqual(adapter.nextTick(), .empty)
    }

    func testTouchAdapter_tapClick() {
        let adapter = makeAdapter()
        adapter.down(1, worldPoint)
        XCTAssertEqual(adapter.nextTick(), .empty)
        adapter.up(1, worldPoint)
        let previous = InputSnapshot(brushRadius: 4, selectedMaterial: .water)
        XCTAssertEqual(
            adapter.tick(previous: previous),
            InputSnapshot(
                brushRadius: 4, selectedMaterial: .water,
                paintClicks: [InputSnapshot.PaintClick(cell: cell(worldPoint), material: .water)]
            )
        )
        XCTAssertEqual(adapter.nextTick(), .empty)

        adapter.down(1, worldPoint)
        adapter.move(1, withinSlopPoint)
        _ = adapter.ticks(TouchAdapter.longPressTicks - 1)
        adapter.up(1, CGPoint(x: 152, y: 31))
        XCTAssertEqual(
            adapter.nextTick().paintClicks,
            [InputSnapshot.PaintClick(cell: CellPosition(x: 152, y: 31), material: .sand)],
            "a tap that ends on the 20th tick still clicks, at the release point"
        )

        adapter.down(1, worldPoint)
        adapter.up(1, offGridPoint)
        XCTAssertEqual(adapter.nextTick(), .empty, "a release off the grid clicks nothing")

        adapter.down(1, worldPoint)
        adapter.up(2, worldPoint)
        adapter.up(1, worldPoint)
        XCTAssertEqual(adapter.nextTick().paintClicks.count, 1)

        adapter.down(1, worldPoint)
        adapter.up(1, worldPoint)
        adapter.down(2, withinSlopPoint)
        adapter.up(2, withinSlopPoint)
        XCTAssertEqual(
            adapter.nextTick().paintClicks.map(\.cell), [cell(worldPoint), cell(withinSlopPoint)],
            "taps between ticks click in order"
        )
    }

    func testTouchAdapter_longPressCast() {
        let adapter = makeAdapter()
        adapter.down(1, worldPoint)
        for index in 1...20 {
            XCTAssertEqual(adapter.nextTick(), .empty, "snapshot \(index)")
        }
        XCTAssertEqual(
            adapter.nextTick(),
            InputSnapshot(castHeld: true, castAim: cell(worldPoint), castPressed: true),
            "snapshot 21"
        )
        for index in 22...25 {
            XCTAssertEqual(
                adapter.nextTick(), InputSnapshot(castHeld: true, castAim: cell(worldPoint)),
                "snapshot \(index)"
            )
        }
        adapter.move(1, withinSlopPoint)
        XCTAssertEqual(adapter.nextTick(), InputSnapshot(castHeld: true, castAim: cell(withinSlopPoint)))
        adapter.move(1, pastSlopPoint)
        XCTAssertEqual(
            adapter.nextTick(), InputSnapshot(castHeld: true, castAim: cell(pastSlopPoint)),
            "moving a long press never paints"
        )
        adapter.move(1, offGridPoint)
        XCTAssertEqual(adapter.nextTick(), InputSnapshot(castHeld: true), "off the grid the aim is nil")
        adapter.move(1, worldPoint)
        for _ in 0..<100 {
            XCTAssertFalse(adapter.nextTick().castPressed)
        }
        adapter.up(1, worldPoint)
        XCTAssertEqual(adapter.nextTick(), .empty, "no click after a long press")

        adapter.down(1, worldPoint)
        adapter.move(1, pastSlopPoint)
        for index in 1...40 {
            let snapshot = adapter.nextTick()
            XCTAssertFalse(snapshot.castHeld, "snapshot \(index)")
            XCTAssertFalse(snapshot.castPressed, "snapshot \(index)")
            XCTAssertTrue(snapshot.paintHeld, "snapshot \(index)")
        }

        let withoutResolver = makeAdapter()
        withoutResolver.cellResolver = nil
        withoutResolver.down(1, worldPoint)
        let snapshots = withoutResolver.ticks(TouchAdapter.longPressTicks)
        XCTAssertEqual(snapshots.last, InputSnapshot(castHeld: true, castPressed: true))
        XCTAssertTrue(snapshots.dropLast().allSatisfy { $0 == .empty })
    }

    func testTouchAdapter_primaryTouch() {
        let adapter = makeAdapter()
        adapter.down(1, worldPoint)
        adapter.down(2, CGPoint(x: 100, y: 20))
        XCTAssertEqual(adapter.nextTick(), .empty)
        adapter.move(2, CGPoint(x: 190, y: 60))
        adapter.up(2, CGPoint(x: 190, y: 60))
        XCTAssertEqual(adapter.nextTick(), .empty, "the second touch paints and clicks nothing")
        adapter.up(1, worldPoint)
        XCTAssertEqual(adapter.nextTick().paintClicks.map(\.cell), [cell(worldPoint)])

        adapter.down(1, worldPoint)
        adapter.down(2, CGPoint(x: 100, y: 20))
        adapter.up(1, worldPoint)
        adapter.move(2, CGPoint(x: 190, y: 60))
        XCTAssertEqual(
            adapter.nextTick(), InputSnapshot(paintClicks: [.init(cell: cell(worldPoint), material: .sand)]),
            "a touch ignored at its start stays ignored after the first one ends"
        )
        adapter.down(3, CGPoint(x: 200, y: 20))
        adapter.move(3, CGPoint(x: 230, y: 20))
        XCTAssertEqual(
            adapter.nextTick(),
            InputSnapshot(
                paintHeld: true, paintCell: CellPosition(x: 230, y: 20), paintPressed: true,
                paintPressCell: CellPosition(x: 230, y: 20)
            )
        )

        let withZone = makeAdapter()
        withZone.down(1, leftPoint)
        withZone.down(2, worldPoint)
        withZone.move(2, pastSlopPoint)
        XCTAssertEqual(
            withZone.nextTick(),
            InputSnapshot(
                horizontal: -1, paintHeld: true, paintCell: cell(pastSlopPoint), paintPressed: true,
                paintPressCell: cell(pastSlopPoint)
            ),
            "a zone touch does not take the world touch's place"
        )
    }

    func testTouchAdapter_zonesCapturedAtDown() {
        let leftToWorld = makeAdapter()
        leftToWorld.down(1, leftPoint)
        leftToWorld.move(1, worldPoint)
        leftToWorld.move(1, pastSlopPoint)
        XCTAssertEqual(leftToWorld.nextTick(), InputSnapshot(horizontal: -1), "a zone touch stays in its zone")
        leftToWorld.up(1, worldPoint)
        XCTAssertEqual(leftToWorld.nextTick(), .empty)

        let worldToLeft = makeAdapter()
        worldToLeft.down(1, worldPoint)
        worldToLeft.move(1, leftPoint)
        XCTAssertEqual(
            worldToLeft.nextTick(),
            InputSnapshot(
                paintHeld: true, paintCell: cell(leftPoint), paintPressed: true, paintPressCell: cell(leftPoint)
            ),
            "a world touch that enters a zone rectangle is still a world touch"
        )

        let resized = makeAdapter()
        resized.down(1, leftPoint)
        resized.viewSize = CGSize(width: 10, height: 10)
        XCTAssertEqual(resized.nextTick(), InputSnapshot(horizontal: -1))

        let zones: [(point: CGPoint, expected: InputSnapshot?)] = [
            (CGPoint(x: 0, y: 70), InputSnapshot(horizontal: -1)),
            (CGPoint(x: 99.9, y: 100), InputSnapshot(horizontal: -1)),
            (CGPoint(x: 100, y: 70), InputSnapshot(heldJump: true, jump: true)),
            (CGPoint(x: 199.9, y: 100), InputSnapshot(heldJump: true, jump: true)),
            (CGPoint(x: 200, y: 85), InputSnapshot(horizontal: 1)),
            (CGPoint(x: 300, y: 100), InputSnapshot(horizontal: 1)),
            (CGPoint(x: 300.1, y: 85), nil),
            (CGPoint(x: -0.1, y: 85), nil),
            (CGPoint(x: 150, y: 69.9), nil),
            (CGPoint(x: 150, y: 100.1), nil),
        ]
        for (point, expected) in zones {
            let adapter = makeAdapter()
            adapter.down(1, point)
            let snapshot = adapter.nextTick()
            if let expected {
                XCTAssertEqual(snapshot, expected, "\(point)")
            } else {
                XCTAssertEqual(snapshot, .empty, "\(point) is a world touch")
                adapter.up(1, point)
                XCTAssertEqual(adapter.nextTick().paintClicks.count, 1, "\(point) is a world touch")
            }
        }
    }

    func testTouchAdapter_bindings() {
        XCTAssertEqual(workingActions(.defaults), allFiveActions)
        XCTAssertEqual(workingActions(BindingStore()), [])
        for action in allFiveActions {
            var bindings = BindingStore.defaults
            bindings.touch[action] = nil
            XCTAssertEqual(workingActions(bindings), allFiveActions.subtracting([action]), "\(action) removed")
        }

        let malformed = BindingStore(touch: [
            .moveLeft: ["", "touch:leftThird ", "TOUCH:LEFTTHIRD", "touch:", "key:0", "touch:drag", "touch:longPress"],
            .moveRight: ["touch:rightThird\n", "mouse:left"],
            .jump: ["touch:drag", "touch:longPress", "touch:center"],
            .paint: ["touch:leftThird", "touch:longPress", "touch:drag ", "touch:Drag"],
            .cast: ["touch:drag", "mouse:right", "touch:longPress "],
        ])
        XCTAssertEqual(workingActions(malformed), [])
        var mixed = malformed
        mixed.touch[.moveLeft] = ["bogus", "touch:leftThird"]
        XCTAssertEqual(workingActions(mixed), [.moveLeft])

        let crossed = BindingStore(touch: [.moveRight: ["touch:leftThird"], .jump: ["touch:rightThird"]])
        let crossedAdapter = makeAdapter(crossed)
        crossedAdapter.down(1, leftPoint)
        XCTAssertEqual(crossedAdapter.nextTick(), InputSnapshot(horizontal: 1), "a binding picks its zone")
        crossedAdapter.down(2, rightPoint)
        XCTAssertEqual(crossedAdapter.nextTick(), InputSnapshot(horizontal: 1, heldJump: true, jump: true))

        let onlyPaint = BindingStore(touch: [.paint: ["touch:drag"], .pause: ["touch:leftThird"]])
        let unbound = makeAdapter(onlyPaint)
        unbound.down(1, leftPoint)
        unbound.move(1, CGPoint(x: 70, y: 85))
        XCTAssertEqual(
            unbound.nextTick(),
            InputSnapshot(
                paintHeld: true, paintCell: CellPosition(x: 70, y: 85), paintPressed: true,
                paintPressCell: CellPosition(x: 70, y: 85)
            ),
            "the rectangle of a zone nothing is bound to is a world touch"
        )
    }

    func testTouchAdapter_updateBindingsKeepsHeldTouches() {
        let adapter = makeAdapter()
        adapter.down(1, leftPoint)
        adapter.down(2, worldPoint)
        adapter.move(2, pastSlopPoint)
        adapter.down(3, centrePoint)
        let held = InputSnapshot(
            horizontal: -1, heldJump: true, paintHeld: true, paintCell: cell(pastSlopPoint)
        )
        var expected = held
        expected.jump = true
        expected.paintPressed = true
        expected.paintPressCell = cell(pastSlopPoint)
        XCTAssertEqual(adapter.nextTick(), expected)

        adapter.updateBindings(.defaults)
        XCTAssertEqual(adapter.nextTick(), held, "no press edge after an update")
        adapter.updateBindings(BindingStore())
        XCTAssertEqual(adapter.nextTick(), .empty, "actions follow the bindings at tick time")
        adapter.updateBindings(.defaults)
        XCTAssertEqual(adapter.nextTick(), held, "the touches were kept")

        adapter.up(3, centrePoint)
        adapter.down(4, centrePoint)
        adapter.updateBindings(BindingStore())
        XCTAssertTrue(adapter.nextTick().jump, "pending one-shots survive an update")
    }

    func testTouchAdapter_viewSizeWithoutZones() {
        let sizes = [
            CGSize.zero, CGSize(width: 300, height: 0), CGSize(width: 0, height: 100), CGSize(width: -300, height: -100),
            CGSize(width: CGFloat.nan, height: 100), CGSize(width: 300, height: CGFloat.infinity),
        ]
        for size in sizes {
            let adapter = makeAdapter()
            adapter.viewSize = size
            adapter.down(1, leftPoint)
            adapter.move(1, CGPoint(x: 70, y: 85))
            let snapshot = adapter.nextTick()
            XCTAssertEqual(snapshot.horizontal, 0, "\(size)")
            XCTAssertTrue(snapshot.paintHeld, "\(size): every touch is a world touch")
        }
    }

    func testTouchAdapter_lifecycle() {
        let adapter = makeAdapter()
        adapter.down(1, leftPoint)
        adapter.down(2, worldPoint)
        adapter.move(2, pastSlopPoint)
        adapter.down(3, centrePoint)
        adapter.up(2, pastSlopPoint)
        adapter.down(4, worldPoint)
        adapter.up(4, worldPoint)
        adapter.reset()
        XCTAssertFalse(adapter.isSuspended)
        XCTAssertEqual(adapter.nextTick(), .empty, "reset drops touches and pending one-shots")
        adapter.up(1, leftPoint)
        adapter.move(3, centrePoint)
        XCTAssertEqual(adapter.nextTick(), .empty, "reset touches are unknown")
        adapter.down(1, leftPoint)
        XCTAssertEqual(adapter.nextTick(), InputSnapshot(horizontal: -1), "reset keeps bindings, size and resolver")
        adapter.down(2, worldPoint)
        adapter.move(2, pastSlopPoint)
        XCTAssertTrue(adapter.nextTick().paintHeld)

        adapter.suspend()
        XCTAssertTrue(adapter.isSuspended)
        XCTAssertEqual(adapter.nextTick(), .empty, "suspend resets")
        adapter.down(1, leftPoint)
        adapter.down(2, centrePoint)
        adapter.down(3, worldPoint)
        adapter.up(3, worldPoint)
        XCTAssertEqual(adapter.nextTick(), .empty, "events are dropped while suspended")
        adapter.reset()
        XCTAssertTrue(adapter.isSuspended, "reset keeps the suspension")
        adapter.resume()
        XCTAssertFalse(adapter.isSuspended)
        XCTAssertEqual(adapter.nextTick(), .empty)
        adapter.up(1, leftPoint)
        XCTAssertEqual(adapter.nextTick(), .empty, "a touch from before the suspension is unknown")
        adapter.down(1, leftPoint)
        XCTAssertEqual(adapter.nextTick(), InputSnapshot(horizontal: -1))
        adapter.up(1, leftPoint)

        adapter.down(1, worldPoint)
        adapter.move(1, pastSlopPoint)
        adapter.cancel(1)
        XCTAssertEqual(
            adapter.nextTick(),
            InputSnapshot(paintPressed: true, paintPressCell: cell(pastSlopPoint)),
            "a cancelled drag ends and keeps the press already made"
        )
        adapter.down(1, worldPoint)
        adapter.cancel(1)
        adapter.up(1, worldPoint)
        XCTAssertEqual(adapter.nextTick(), .empty, "a cancelled tap clicks nothing")
        adapter.down(1, worldPoint)
        _ = adapter.ticks(TouchAdapter.longPressTicks)
        adapter.cancel(1)
        XCTAssertEqual(adapter.nextTick(), .empty, "a cancelled long press ends")
        adapter.down(1, leftPoint)
        adapter.cancel(1)
        XCTAssertEqual(adapter.nextTick(), .empty, "a cancelled zone touch lets go")
        adapter.down(1, worldPoint)
        adapter.down(2, CGPoint(x: 160, y: 20))
        adapter.cancel(1)
        adapter.move(2, CGPoint(x: 190, y: 20))
        XCTAssertEqual(adapter.nextTick(), .empty, "a cancelled world touch does not hand over to an ignored one")
        adapter.down(3, worldPoint)
        adapter.move(3, pastSlopPoint)
        XCTAssertTrue(adapter.nextTick().paintHeld, "the world touch slot is free again")
        adapter.reset()

        adapter.down(1, worldPoint)
        let before = adapter.nextTick()
        adapter.move(99, pastSlopPoint)
        adapter.up(99, pastSlopPoint)
        adapter.cancel(99)
        adapter.up(Int.max, worldPoint)
        XCTAssertEqual(adapter.nextTick(), before, "unknown ids change nothing")
        adapter.up(1, worldPoint)
        adapter.up(1, worldPoint)
        XCTAssertEqual(adapter.nextTick().paintClicks.count, 1, "a second end of the same touch is unknown")
    }

    func testTouchAdapter_duplicateBegin() {
        let adapter = makeAdapter()
        adapter.down(1, worldPoint)
        adapter.down(1, leftPoint)
        XCTAssertEqual(adapter.nextTick(), InputSnapshot(horizontal: -1), "the old world touch was cancelled")
        adapter.move(1, pastSlopPoint)
        XCTAssertEqual(adapter.nextTick(), InputSnapshot(horizontal: -1))
        adapter.down(1, centrePoint)
        XCTAssertEqual(adapter.nextTick(), InputSnapshot(heldJump: true, jump: true), "the old zone touch was cancelled")
        adapter.up(1, centrePoint)

        adapter.down(2, worldPoint)
        _ = adapter.ticks(10)
        adapter.down(2, worldPoint)
        for index in 1...20 {
            XCTAssertFalse(adapter.nextTick().castHeld, "snapshot \(index) of the second touch")
        }
        XCTAssertTrue(adapter.nextTick().castPressed)
        adapter.up(2, worldPoint)
        XCTAssertEqual(adapter.nextTick(), .empty, "one end releases everything")
    }

    func testTouchAdapter_nonFinitePoints() {
        let adapter = makeAdapter()
        let invalid = [
            CGPoint(x: CGFloat.nan, y: 30), CGPoint(x: 150, y: CGFloat.nan), CGPoint(x: CGFloat.infinity, y: 30),
            CGPoint(x: 150, y: -CGFloat.infinity),
        ]
        for point in invalid {
            adapter.down(1, point)
            adapter.move(1, pastSlopPoint)
            adapter.up(1, point)
        }
        XCTAssertEqual(adapter.nextTick(), .empty, "a began that is not finite is ignored")

        adapter.down(1, worldPoint)
        for point in invalid {
            adapter.move(1, point)
        }
        XCTAssertEqual(adapter.nextTick(), .empty, "a moved that is not finite is ignored")
        adapter.move(1, pastSlopPoint)
        adapter.move(1, invalid[0])
        XCTAssertEqual(
            adapter.nextTick(),
            InputSnapshot(
                paintHeld: true, paintCell: cell(pastSlopPoint), paintPressed: true,
                paintPressCell: cell(pastSlopPoint)
            )
        )
        adapter.up(1, invalid[1])
        XCTAssertEqual(adapter.nextTick(), .empty, "an ended that is not finite ends where the touch was")
        adapter.down(1, worldPoint)
        adapter.up(1, invalid[2])
        XCTAssertEqual(adapter.nextTick().paintClicks.map(\.cell), [cell(worldPoint)])

        adapter.down(1, CGPoint(x: 1e300, y: -1e300))
        adapter.move(1, CGPoint(x: -1e300, y: 1e300))
        XCTAssertEqual(adapter.nextTick(), .empty, "finite points far away have no cell")
    }

    func testTouchAdapter_carryForward() {
        let adapter = makeAdapter()
        let previous = InputSnapshot(
            horizontal: 1, heldJump: true, paintHeld: true, paintCell: cell(worldPoint), castHeld: true,
            castAim: cell(worldPoint), brushRadius: 7, selectedMaterial: .lava, explosionBrushSelected: true,
            jump: true, paintPressed: true, paintPressCell: cell(worldPoint), castPressed: true,
            paintClicks: [.init(cell: cell(worldPoint), material: .lava)],
            paintStrokes: [.init(from: cell(worldPoint), to: cell(pastSlopPoint), radius: 2, material: .lava)],
            fluidActions: [.collect(at: cell(worldPoint))], wandSlotDelta: 1,
            craftingActions: [.toggleGrid], runControl: .restart(newSeed: false)
        )
        XCTAssertEqual(
            adapter.tick(previous: previous),
            InputSnapshot(brushRadius: 7, selectedMaterial: .lava, explosionBrushSelected: true),
            "only the selections carry over"
        )
        adapter.down(1, worldPoint)
        adapter.up(1, worldPoint)
        adapter.down(2, leftPoint)
        let snapshot = adapter.tick(previous: InputSnapshot(brushRadius: 3, selectedMaterial: .acid))
        XCTAssertEqual(
            snapshot,
            InputSnapshot(
                horizontal: -1, brushRadius: 3, selectedMaterial: .acid,
                paintClicks: [.init(cell: cell(worldPoint), material: .acid)]
            )
        )
        XCTAssertTrue(snapshot.paintStrokes.isEmpty)
        XCTAssertTrue(snapshot.fluidActions.isEmpty)
        XCTAssertEqual(snapshot.wandSlotDelta, 0)
        XCTAssertTrue(snapshot.craftingActions.isEmpty)
        XCTAssertNil(snapshot.runControl)
    }

    func testTouchAdapter_rangeInvariants() {
        var jumps = 0
        var movements = 0
        var paints = 0
        var casts = 0
        var clicks = 0
        let snapshots = play(scriptedSteps(seed: 1, count: 500), on: makeAdapter()) { snapshot in
            XCTAssertTrue((-1...1).contains(snapshot.horizontal))
            XCTAssertTrue((1...InputSnapshot.maxBrushRadius).contains(snapshot.brushRadius))
            XCTAssertEqual(snapshot.paintHeld, snapshot.paintCell != nil)
            XCTAssertEqual(snapshot.paintPressed, snapshot.paintPressCell != nil)
            XCTAssertTrue(snapshot.castHeld || snapshot.castAim == nil)
            XCTAssertTrue(snapshot.castHeld || !snapshot.castPressed)
            XCTAssertFalse(snapshot.paintHeld && snapshot.castHeld)
            XCTAssertTrue(snapshot.paintStrokes.isEmpty && snapshot.fluidActions.isEmpty)
            XCTAssertTrue(snapshot.craftingActions.isEmpty && snapshot.runControl == nil && snapshot.wandSlotDelta == 0)
            if snapshot.jump { jumps += 1 }
            if snapshot.horizontal != 0 { movements += 1 }
            if snapshot.paintHeld { paints += 1 }
            if snapshot.castHeld { casts += 1 }
            clicks += snapshot.paintClicks.count
        }
        XCTAssertGreaterThan(snapshots.count, 100)
        XCTAssertGreaterThan(jumps, 0, "the script jumps")
        XCTAssertGreaterThan(movements, 0, "the script moves")
        XCTAssertGreaterThan(paints, 0, "the script paints")
        XCTAssertGreaterThan(casts, 0, "the script casts")
        XCTAssertGreaterThan(clicks, 0, "the script clicks")
    }

    func testTouchAdapter_determinism() {
        for seed: UInt64 in [1, 2, 99] {
            let steps = scriptedSteps(seed: seed, count: 500)
            let first = play(steps, on: makeAdapter())
            let second = play(steps, on: makeAdapter())
            XCTAssertEqual(first, second, "seed \(seed)")
            XCTAssertTrue(first.contains { $0 != .empty }, "seed \(seed) produces input")
        }
    }
}
