import Foundation
import InputAdapters
import SimulationCore
import XCTest

// The resolver maps a point to the cell with the same truncated coordinates and
// has no cell at x >= 1000 or far outside.
private let pointA = CGPoint(x: 150, y: 30)
private let pointB = CGPoint(x: 165, y: 40)
private let pointC = CGPoint(x: 200, y: 50)
private let offGridPoint = CGPoint(x: 1000, y: 30)
private let fallbackCell = CellPosition(x: 7, y: 9)
private let carried = InputSnapshot(brushRadius: 4, selectedMaterial: .water, explosionBrushSelected: true)

private func cell(_ point: CGPoint, shiftedBy shift: Int = 0) -> CellPosition {
    CellPosition(x: Int(point.x) + shift, y: Int(point.y))
}

private func resolve(_ point: CGPoint) -> CellPosition? {
    guard abs(point.x) < 1e6, abs(point.y) < 1e6, point.x < 1000 else { return nil }
    return cell(point)
}

/// An adapter with the resolver and no fallback aim.
@MainActor
private func makeAdapter(_ bindings: BindingStore = .defaults) -> TouchAdapter {
    let adapter = TouchAdapter(bindings: bindings)
    adapter.cellResolver = resolve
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

/// Aim stored at `pointA`, paint mode on, cast, jump and moveRight held, a
/// pending left pulse and a world touch at `pointB`. No tick inside.
@MainActor
private func setUpBusy(_ adapter: TouchAdapter) {
    adapter.down(1, pointA)
    adapter.up(1, pointA)
    adapter.paintMode = true
    adapter.press(.cast, touch: 2)
    adapter.press(.jump, touch: 3)
    adapter.press(.moveRight, touch: 4)
    adapter.pulse(.moveLeft)
    adapter.down(5, pointB)
}

/// The snapshot with nothing held after `setUpBusy`: the aim at `pointA` and
/// the carried selections.
private let idleAfterBusy: InputSnapshot = {
    var snapshot = carried
    snapshot.castAim = cell(pointA)
    return snapshot
}()

private enum Step {
    case event(TouchInput)
    case press(InputAction, Int)
    case release(Int)
    case pulse(InputAction)
    case paintMode(Bool)
    case clearAim
    case reset
    case tick
}

private struct LinearCongruential {
    var state: UInt64

    mutating func next(below bound: Int) -> Int {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Int((state >> 33) % UInt64(bound))
    }
}

/// A fixed script over a few ids (including the extreme ones), usable, off-grid
/// and non-finite points, reused and unknown ids, supported and unsupported
/// actions, and the mode, aim and reset calls.
private func scriptedSteps(seed: UInt64, count: Int) -> [Step] {
    var random = LinearCongruential(state: seed)
    let ids = [1, 2, 3, Int.max, Int.min]
    let points = [
        pointA, pointB, pointC, offGridPoint,
        CGPoint(x: CGFloat.nan, y: 30), CGPoint(x: 150, y: CGFloat.infinity),
        CGPoint(x: -CGFloat.infinity, y: CGFloat.nan),
        CGPoint(x: 1e300, y: -1e300), CGPoint(x: -5, y: 85), CGPoint(x: 200.5, y: 70),
    ]
    let actions: [InputAction] = [.moveLeft, .moveRight, .jump, .cast, .paint, .pause]
    return (0..<count).flatMap { _ -> [Step] in
        let id = ids[random.next(below: ids.count)]
        let point = points[random.next(below: points.count)]
        let action = actions[random.next(below: actions.count)]
        switch random.next(below: 40) {
        case 0..<4: return [.event(.began(id: id, at: point))]
        case 4..<10: return [.event(.moved(id: id, at: point))]
        case 10..<12: return [.event(.ended(id: id, at: point))]
        case 12: return [.event(.cancelled(id: id))]
        case 13..<17: return [.press(action, id)]
        case 17..<19: return [.release(id)]
        case 19: return [.pulse(action)]
        case 20: return [.paintMode(random.next(below: 2) == 0)]
        case 21: return [.clearAim]
        case 22: return [.reset]
        case 23: return [.event(.began(id: id, at: point)), .event(.ended(id: id, at: point))]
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
        case let .press(action, id):
            adapter.press(action, touch: id)
        case let .release(id):
            adapter.release(touch: id)
        case let .pulse(action):
            adapter.pulse(action)
        case let .paintMode(paintMode):
            adapter.paintMode = paintMode
        case .clearAim:
            adapter.clearAim()
        case .reset:
            adapter.reset()
        case .tick:
            previous = adapter.tick(previous: previous)
            check(previous)
            snapshots.append(previous)
        }
    }
    return snapshots
}

@MainActor
final class TouchAdapterTests: XCTestCase {
    func testTouchAdapter_worldTouchNeverCasts() {
        for paintMode in [false, true] {
            let adapter = makeAdapter()
            adapter.paintMode = paintMode
            adapter.down(1, pointA)
            var snapshots = adapter.ticks(120)
            for step in 0..<120 {
                adapter.move(1, CGPoint(x: 10 + step, y: 40))
                snapshots.append(adapter.nextTick())
            }
            adapter.up(1, pointB)
            snapshots.append(adapter.nextTick())
            XCTAssertFalse(snapshots.contains { $0.castPressed || $0.castHeld }, "paint mode \(paintMode)")
            XCTAssertEqual(snapshots.contains { $0.paintHeld }, paintMode, "paint mode \(paintMode)")
            XCTAssertEqual(snapshots.contains { $0.paintPressed }, paintMode, "paint mode \(paintMode)")
        }
    }

    func testTouchAdapter_aimFollowsResolverWithoutTouchEvent() {
        let adapter = makeAdapter()
        var camera = 0
        adapter.cellResolver = { cell($0, shiftedBy: camera) }
        adapter.down(1, pointA)
        XCTAssertEqual(adapter.nextTick(), InputSnapshot(castAim: cell(pointA)))
        camera = 100
        XCTAssertEqual(adapter.nextTick(), InputSnapshot(castAim: cell(pointA, shiftedBy: 100)))
        adapter.up(1, pointA)
        camera = 200
        XCTAssertEqual(adapter.nextTick(), InputSnapshot(castAim: cell(pointA, shiftedBy: 200)))
    }

    func testTouchAdapter_aimFallbackPersistAndClear() {
        let adapter = makeAdapter()
        XCTAssertNil(adapter.nextTick().castAim, "no fallback supplied")
        var fallback: CellPosition? = fallbackCell
        adapter.fallbackAim = { fallback }
        XCTAssertEqual(adapter.nextTick(), InputSnapshot(castAim: fallbackCell))
        fallback = cell(pointC)
        XCTAssertEqual(adapter.nextTick().castAim, cell(pointC), "the fallback is asked every tick")
        fallback = fallbackCell

        adapter.down(1, pointA)
        XCTAssertEqual(adapter.nextTick().castAim, cell(pointA))
        adapter.up(1, pointB)
        XCTAssertEqual(adapter.nextTick().castAim, cell(pointB))
        XCTAssertEqual(adapter.nextTick().castAim, cell(pointB), "the aim persists after the lift")
        adapter.clearAim()
        XCTAssertEqual(adapter.nextTick().castAim, fallbackCell)
        adapter.fallbackAim = nil
        XCTAssertNil(adapter.nextTick().castAim)
    }

    func testTouchAdapter_unresolvedAimUsesFallbackAndKeepsPoint() {
        let adapter = makeAdapter()
        adapter.fallbackAim = { fallbackCell }
        var visible = true
        adapter.cellResolver = { visible ? resolve($0) : nil }
        adapter.down(1, pointA)
        adapter.up(1, pointA)
        XCTAssertEqual(adapter.nextTick().castAim, cell(pointA))
        visible = false
        XCTAssertEqual(adapter.nextTick().castAim, fallbackCell)
        visible = true
        XCTAssertEqual(adapter.nextTick().castAim, cell(pointA), "the stored point is kept")
        adapter.cellResolver = nil
        XCTAssertEqual(adapter.nextTick(), InputSnapshot(castAim: fallbackCell))
        adapter.cellResolver = resolve
        adapter.down(2, offGridPoint)
        XCTAssertEqual(adapter.nextTick().castAim, fallbackCell, "a point off the grid replaces the aim")
    }

    func testTouchAdapter_clearAimWithFingerDown() {
        let adapter = makeAdapter()
        adapter.fallbackAim = { fallbackCell }
        adapter.down(1, pointA)
        XCTAssertEqual(adapter.nextTick().castAim, cell(pointA))
        adapter.clearAim()
        XCTAssertEqual(adapter.nextTick().castAim, fallbackCell)
        adapter.move(1, pointA)
        XCTAssertEqual(adapter.nextTick().castAim, fallbackCell, "a move to the same point is no movement")
        adapter.up(1, pointA)
        XCTAssertEqual(adapter.nextTick().castAim, fallbackCell, "lifting in place does not restore the aim")

        adapter.down(1, pointA)
        adapter.clearAim()
        adapter.move(1, pointB)
        XCTAssertEqual(adapter.nextTick().castAim, cell(pointB))
        adapter.clearAim()
        adapter.up(1, pointC)
        XCTAssertEqual(adapter.nextTick().castAim, cell(pointC), "a lift that moved sets the aim")
    }

    func testTouchAdapter_fireHeldWhileSecondFingerAims() {
        let adapter = makeAdapter()
        adapter.press(.cast, touch: 1)
        XCTAssertEqual(adapter.nextTick(), InputSnapshot(castHeld: true, castPressed: true))
        adapter.down(2, pointA)
        XCTAssertEqual(adapter.nextTick(), InputSnapshot(castHeld: true, castAim: cell(pointA)))
        adapter.move(2, pointB)
        XCTAssertEqual(adapter.nextTick(), InputSnapshot(castHeld: true, castAim: cell(pointB)))
        adapter.up(2, pointB)
        XCTAssertEqual(adapter.nextTick(), InputSnapshot(castHeld: true, castAim: cell(pointB)))
        adapter.release(touch: 1)
        XCTAssertEqual(adapter.nextTick(), InputSnapshot(castAim: cell(pointB)))
    }

    func testTouchAdapter_castEdgeAndHold() {
        let adapter = makeAdapter()
        adapter.press(.cast, touch: 1)
        XCTAssertEqual(adapter.nextTick(), InputSnapshot(castHeld: true, castPressed: true))
        XCTAssertTrue(adapter.ticks(60).allSatisfy { $0 == InputSnapshot(castHeld: true) })
        adapter.release(touch: 1)
        XCTAssertEqual(adapter.nextTick(), .empty)
        adapter.press(.cast, touch: 1)
        XCTAssertEqual(adapter.nextTick(), InputSnapshot(castHeld: true, castPressed: true))
    }

    func testTouchAdapter_pressReleasedBeforeTickKeepsEdge() {
        let adapter = makeAdapter()
        adapter.press(.jump, touch: 1)
        adapter.release(touch: 1)
        adapter.press(.cast, touch: 2)
        adapter.cancel(2)
        XCTAssertEqual(adapter.nextTick(), InputSnapshot(jump: true, castPressed: true))
        XCTAssertEqual(adapter.nextTick(), .empty)
    }

    func testTouchAdapter_twoFingersOnOneControl() {
        let controls: [(action: InputAction, first: InputSnapshot, held: InputSnapshot)] = [
            (.moveLeft, InputSnapshot(horizontal: -1), InputSnapshot(horizontal: -1)),
            (.moveRight, InputSnapshot(horizontal: 1), InputSnapshot(horizontal: 1)),
            (.jump, InputSnapshot(heldJump: true, jump: true), InputSnapshot(heldJump: true)),
            (.cast, InputSnapshot(castHeld: true, castPressed: true), InputSnapshot(castHeld: true)),
        ]
        for (action, first, held) in controls {
            for (lifted, last) in [(1, 2), (2, 1)] {
                let adapter = makeAdapter()
                adapter.press(action, touch: 1)
                XCTAssertEqual(adapter.nextTick(), first, "\(action)")
                adapter.press(action, touch: 2)
                XCTAssertEqual(adapter.nextTick(), held, "\(action): no second edge")
                adapter.release(touch: lifted)
                XCTAssertEqual(adapter.nextTick(), held, "\(action): still held by \(last)")
                adapter.release(touch: last)
                XCTAssertEqual(adapter.nextTick(), .empty, "\(action)")
            }
        }
    }

    func testTouchAdapter_horizontal() {
        let adapter = makeAdapter()
        adapter.press(.moveLeft, touch: 1)
        XCTAssertEqual(adapter.nextTick(), InputSnapshot(horizontal: -1))
        adapter.press(.moveRight, touch: 2)
        XCTAssertEqual(adapter.nextTick(), .empty)
        adapter.press(.moveLeft, touch: 3)
        XCTAssertEqual(adapter.nextTick(), .empty, "two left fingers against one right")
        adapter.release(touch: 2)
        XCTAssertEqual(adapter.nextTick(), InputSnapshot(horizontal: -1))
        adapter.release(touch: 1)
        XCTAssertEqual(adapter.nextTick(), InputSnapshot(horizontal: -1))
        adapter.release(touch: 3)
        XCTAssertEqual(adapter.nextTick(), .empty)
    }

    func testTouchAdapter_rolesFixedAtLanding() {
        let adapter = makeAdapter()
        adapter.press(.moveLeft, touch: 1)
        adapter.down(2, pointA)
        let held = InputSnapshot(horizontal: -1, castAim: cell(pointA))
        XCTAssertEqual(adapter.nextTick(), held)
        adapter.move(1, pointB)
        XCTAssertEqual(adapter.nextTick(), held, "a control finger does not aim")
        adapter.down(3, pointB)
        adapter.move(3, pointC)
        XCTAssertEqual(adapter.nextTick(), held, "a second world finger is ignored")
        adapter.up(2, pointA)
        adapter.move(3, pointB)
        XCTAssertEqual(adapter.nextTick(), held, "and stays ignored after the first one lifts")
        adapter.down(4, pointC)
        XCTAssertEqual(adapter.nextTick(), InputSnapshot(horizontal: -1, castAim: cell(pointC)))
    }

    func testTouchAdapter_sharedTouchIDs() {
        let adapter = makeAdapter()
        adapter.down(1, pointA)
        adapter.press(.moveLeft, touch: 1)
        XCTAssertEqual(adapter.nextTick(), InputSnapshot(horizontal: -1, castAim: cell(pointA)))
        adapter.move(1, pointB)
        XCTAssertEqual(
            adapter.nextTick(), InputSnapshot(horizontal: -1, castAim: cell(pointA)),
            "a press cancels the world touch with the same id"
        )
        adapter.down(1, pointB)
        XCTAssertEqual(adapter.nextTick(), InputSnapshot(castAim: cell(pointB)), "began cancels the control")

        adapter.press(.moveRight, touch: 2)
        adapter.press(.moveLeft, touch: 2)
        XCTAssertEqual(adapter.nextTick(), InputSnapshot(horizontal: -1, castAim: cell(pointB)))
        adapter.press(.jump, touch: 2)
        XCTAssertEqual(adapter.nextTick(), InputSnapshot(heldJump: true, castAim: cell(pointB), jump: true))
        adapter.press(.jump, touch: 2)
        XCTAssertEqual(
            adapter.nextTick(), InputSnapshot(heldJump: true, castAim: cell(pointB), jump: true),
            "a press with a live id is a new press"
        )

        let ends: [(name: String, end: (TouchAdapter) -> Void)] = [
            ("release", { $0.release(touch: 1) }),
            ("ended", { $0.up(1, pointC) }),
            ("cancelled", { $0.cancel(1) }),
        ]
        for (name, end) in ends {
            let control = makeAdapter()
            control.press(.moveLeft, touch: 1)
            XCTAssertEqual(control.nextTick(), InputSnapshot(horizontal: -1), name)
            end(control)
            XCTAssertEqual(control.nextTick(), .empty, name)
        }

        let released = makeAdapter()
        released.down(1, pointA)
        released.release(touch: 1)
        released.move(1, pointB)
        XCTAssertEqual(released.nextTick(), InputSnapshot(castAim: cell(pointA)), "release ends a world touch")
    }

    func testTouchAdapter_unsupportedActionsDoNothing() {
        let supported: Set<InputAction> = [.moveLeft, .moveRight, .jump, .cast]
        for action in InputAction.allCases where !supported.contains(action) {
            let adapter = makeAdapter()
            adapter.press(action, touch: 1)
            XCTAssertEqual(adapter.nextTick(), .empty, "press \(action)")
            adapter.pulse(action)
            XCTAssertEqual(adapter.nextTick(), .empty, "pulse \(action)")
        }

        let adapter = makeAdapter()
        adapter.press(.jump, touch: 1)
        adapter.press(.pause, touch: 1)
        XCTAssertEqual(adapter.nextTick(), InputSnapshot(jump: true), "the live record with that id is dropped")
    }

    func testTouchAdapter_pulseLastsOneTick() {
        let pulses: [(action: InputAction, expected: InputSnapshot)] = [
            (.moveLeft, InputSnapshot(horizontal: -1)),
            (.moveRight, InputSnapshot(horizontal: 1)),
            (.jump, InputSnapshot(jump: true)),
            (.cast, InputSnapshot(castPressed: true)),
        ]
        let adapter = makeAdapter()
        for (action, expected) in pulses {
            adapter.pulse(action)
            XCTAssertEqual(adapter.nextTick(), expected, "\(action)")
            XCTAssertEqual(adapter.nextTick(), .empty, "\(action) holds nothing")
        }
        adapter.pulse(.moveLeft)
        adapter.pulse(.moveRight)
        XCTAssertEqual(adapter.nextTick(), InputSnapshot(horizontal: 1), "the last pulse wins")

        adapter.press(.moveLeft, touch: 1)
        adapter.pulse(.moveRight)
        XCTAssertEqual(adapter.nextTick(), InputSnapshot(horizontal: -1), "held movement wins")
        adapter.release(touch: 1)
        XCTAssertEqual(adapter.nextTick(), .empty, "the ignored pulse is gone")
        adapter.press(.moveLeft, touch: 1)
        adapter.press(.moveRight, touch: 2)
        adapter.pulse(.moveLeft)
        XCTAssertEqual(adapter.nextTick(), InputSnapshot(horizontal: -1), "both held give no direction")
        XCTAssertEqual(adapter.nextTick(), .empty)
    }

    func testTouchAdapter_paintPressHeldAndCell() {
        let adapter = makeAdapter()
        var camera = 0
        adapter.cellResolver = { cell($0, shiftedBy: camera) }
        adapter.down(1, pointA)
        adapter.up(1, pointA)
        XCTAssertEqual(adapter.nextTick(), InputSnapshot(castAim: cell(pointA)))
        adapter.paintMode = true
        adapter.down(2, pointB)
        XCTAssertEqual(
            adapter.nextTick(),
            InputSnapshot(
                paintHeld: true, paintCell: cell(pointB), castAim: cell(pointA), paintPressed: true,
                paintPressCell: cell(pointB)
            )
        )
        XCTAssertEqual(
            adapter.nextTick(), InputSnapshot(paintHeld: true, paintCell: cell(pointB), castAim: cell(pointA))
        )
        adapter.move(2, pointC)
        XCTAssertEqual(
            adapter.nextTick(), InputSnapshot(paintHeld: true, paintCell: cell(pointC), castAim: cell(pointA)),
            "painting does not move the aim"
        )
        camera = 100
        XCTAssertEqual(
            adapter.nextTick(),
            InputSnapshot(
                paintHeld: true, paintCell: cell(pointC, shiftedBy: 100), castAim: cell(pointA, shiftedBy: 100)
            )
        )
        camera = 0

        adapter.press(.cast, touch: 3)
        adapter.press(.moveRight, touch: 4)
        adapter.press(.jump, touch: 5)
        XCTAssertEqual(
            adapter.nextTick(),
            InputSnapshot(
                horizontal: 1, heldJump: true, paintHeld: true, paintCell: cell(pointC), castHeld: true,
                castAim: cell(pointA), jump: true, castPressed: true
            )
        )
        adapter.up(2, pointC)
        XCTAssertEqual(
            adapter.nextTick(), InputSnapshot(horizontal: 1, heldJump: true, castHeld: true, castAim: cell(pointA))
        )
    }

    func testTouchAdapter_paintPressWaitsForFirstResolvedCell() {
        let moved = makeAdapter()
        moved.paintMode = true
        moved.down(1, offGridPoint)
        XCTAssertEqual(moved.nextTick(), .empty)
        moved.move(1, pointA)
        XCTAssertEqual(
            moved.nextTick(),
            InputSnapshot(paintHeld: true, paintCell: cell(pointA), paintPressed: true, paintPressCell: cell(pointA))
        )

        let adapter = makeAdapter()
        var visible = false
        adapter.cellResolver = { visible ? resolve($0) : nil }
        adapter.paintMode = true
        adapter.down(1, pointA)
        XCTAssertEqual(adapter.nextTick(), .empty)
        visible = true
        XCTAssertEqual(
            adapter.nextTick(),
            InputSnapshot(paintHeld: true, paintCell: cell(pointA), paintPressed: true, paintPressCell: cell(pointA))
        )
        XCTAssertEqual(adapter.nextTick(), InputSnapshot(paintHeld: true, paintCell: cell(pointA)))
        visible = false
        XCTAssertEqual(adapter.nextTick(), .empty)
        visible = true
        XCTAssertEqual(
            adapter.nextTick(), InputSnapshot(paintHeld: true, paintCell: cell(pointA)), "one press per touch"
        )
    }

    func testTouchAdapter_paintTapBetweenTicks() {
        let adapter = makeAdapter()
        var camera = 0
        adapter.cellResolver = { cell($0, shiftedBy: camera) }
        adapter.paintMode = true
        adapter.down(1, pointA)
        adapter.up(1, pointA)
        camera = 100
        XCTAssertEqual(
            adapter.nextTick(), InputSnapshot(paintPressed: true, paintPressCell: cell(pointA)),
            "the cell of the event, not of the tick"
        )
        XCTAssertEqual(adapter.nextTick(), .empty)

        camera = 0
        adapter.down(1, pointA)
        adapter.up(1, pointA)
        adapter.down(2, pointB)
        adapter.up(2, pointB)
        XCTAssertEqual(adapter.nextTick(), InputSnapshot(paintPressed: true, paintPressCell: cell(pointB)))
    }

    func testTouchAdapter_paintModeChangeEndsWorldTouch() {
        let adapter = makeAdapter()
        adapter.down(1, pointA)
        adapter.paintMode = true
        adapter.move(1, pointB)
        XCTAssertEqual(adapter.nextTick(), InputSnapshot(castAim: cell(pointA)), "the old finger is dead")
        adapter.down(2, pointB)
        XCTAssertTrue(adapter.nextTick().paintHeld, "a new finger lands")
        adapter.up(2, pointB)

        adapter.down(3, pointC)
        adapter.paintMode = false
        XCTAssertEqual(
            adapter.nextTick(),
            InputSnapshot(castAim: cell(pointA), paintPressed: true, paintPressCell: cell(pointC)),
            "the pending press is kept"
        )
        adapter.move(3, pointB)
        adapter.up(3, pointB)
        XCTAssertEqual(adapter.nextTick(), InputSnapshot(castAim: cell(pointA)))
        adapter.down(4, pointB)
        XCTAssertEqual(adapter.nextTick().castAim, cell(pointB))

        adapter.paintMode = false
        adapter.move(4, pointC)
        XCTAssertEqual(adapter.nextTick().castAim, cell(pointC), "the same value ends nothing")
        adapter.paintMode = true
        adapter.down(5, pointA)
        XCTAssertTrue(adapter.nextTick().paintHeld)
        adapter.paintMode = true
        adapter.move(5, pointB)
        XCTAssertEqual(adapter.nextTick().paintCell, cell(pointB), "the same value ends nothing")
    }

    func testTouchAdapter_paintModeChangeKeepsPendingControlEdges() {
        let adapter = makeAdapter()
        for paintMode in [true, false] {
            adapter.press(.jump, touch: 1)
            adapter.press(.cast, touch: 2)
            adapter.paintMode = paintMode
            XCTAssertEqual(
                adapter.nextTick(),
                InputSnapshot(heldJump: true, castHeld: true, jump: true, castPressed: true),
                "paint mode \(paintMode): held controls and their edges are kept"
            )
            adapter.release(touch: 1)
            adapter.release(touch: 2)
        }
    }

    func testTouchAdapter_cancelledWorldTouch() {
        let adapter = makeAdapter()
        adapter.down(1, pointA)
        adapter.cancel(1)
        adapter.move(1, pointB)
        XCTAssertEqual(adapter.nextTick(), InputSnapshot(castAim: cell(pointA)), "the aim is kept")

        adapter.paintMode = true
        adapter.down(2, pointB)
        XCTAssertTrue(adapter.nextTick().paintHeld)
        adapter.cancel(2)
        adapter.move(2, pointC)
        XCTAssertEqual(adapter.nextTick(), InputSnapshot(castAim: cell(pointA)), "painting stops")
        adapter.down(3, pointC)
        XCTAssertEqual(adapter.nextTick().paintCell, cell(pointC), "a new finger lands")
    }

    func testTouchAdapter_paintModeAndClearAimApplyWhileSuspended() {
        let adapter = makeAdapter()
        adapter.fallbackAim = { fallbackCell }
        adapter.down(1, pointA)
        adapter.up(1, pointA)
        XCTAssertEqual(adapter.nextTick().castAim, cell(pointA))
        adapter.suspend()
        adapter.paintMode = true
        adapter.clearAim()
        XCTAssertEqual(adapter.nextTick(), InputSnapshot(castAim: fallbackCell))
        adapter.resume()
        adapter.down(2, pointB)
        XCTAssertEqual(
            adapter.nextTick(),
            InputSnapshot(
                paintHeld: true, paintCell: cell(pointB), castAim: fallbackCell, paintPressed: true,
                paintPressCell: cell(pointB)
            )
        )
    }

    func testTouchAdapter_resetDropsFingersKeepsAim() {
        let control = makeAdapter()
        setUpBusy(control)
        XCTAssertEqual(
            control.tick(previous: carried),
            InputSnapshot(
                horizontal: 1, heldJump: true, paintHeld: true, paintCell: cell(pointB), castHeld: true,
                castAim: cell(pointA), brushRadius: 4, selectedMaterial: .water, explosionBrushSelected: true,
                jump: true, paintPressed: true, paintPressCell: cell(pointB), castPressed: true
            )
        )

        let adapter = makeAdapter()
        setUpBusy(adapter)
        adapter.reset()
        XCTAssertFalse(adapter.isSuspended)
        XCTAssertEqual(adapter.tick(previous: carried), idleAfterBusy)
        adapter.move(5, pointC)
        adapter.up(5, pointC)
        for id in 2...4 {
            adapter.release(touch: id)
        }
        XCTAssertEqual(adapter.tick(previous: carried), idleAfterBusy, "events of dropped fingers do nothing")

        adapter.down(6, pointC)
        XCTAssertEqual(
            adapter.tick(previous: carried),
            InputSnapshot(
                paintHeld: true, paintCell: cell(pointC), castAim: cell(pointA), brushRadius: 4,
                selectedMaterial: .water, explosionBrushSelected: true, paintPressed: true,
                paintPressCell: cell(pointC)
            ),
            "paint mode is kept"
        )
    }

    func testTouchAdapter_suspendDropsInputKeepsAim() {
        let adapter = makeAdapter()
        setUpBusy(adapter)
        adapter.suspend()
        XCTAssertTrue(adapter.isSuspended)
        XCTAssertEqual(adapter.tick(previous: carried), idleAfterBusy)

        adapter.down(5, pointC)
        adapter.down(6, pointC)
        adapter.move(6, pointB)
        adapter.down(10, pointC)
        adapter.up(10, pointC)
        adapter.press(.cast, touch: 2)
        adapter.press(.jump, touch: 7)
        adapter.press(.moveRight, touch: 8)
        for action: InputAction in [.moveLeft, .moveRight, .jump, .cast] {
            adapter.pulse(action)
        }
        XCTAssertEqual(adapter.tick(previous: carried), idleAfterBusy, "input is dropped while suspended")
        adapter.reset()
        XCTAssertTrue(adapter.isSuspended, "reset keeps the suspension")
        adapter.resume()
        XCTAssertFalse(adapter.isSuspended)
        XCTAssertEqual(adapter.tick(previous: carried), idleAfterBusy)
        adapter.move(5, pointC)
        adapter.up(5, pointC)
        for id in 2...4 {
            adapter.release(touch: id)
        }
        XCTAssertEqual(adapter.tick(previous: carried), idleAfterBusy, "old fingers are unknown")
        adapter.press(.jump, touch: 9)
        var jumping = idleAfterBusy
        jumping.jump = true
        jumping.heldJump = true
        XCTAssertEqual(adapter.tick(previous: carried), jumping)

        let untouched = makeAdapter()
        setUpBusy(untouched)
        untouched.suspend()
        untouched.resume()
        XCTAssertEqual(untouched.tick(previous: carried), idleAfterBusy, "suspend drops pending one-shots")
    }

    func testTouchAdapter_bindingsAreIgnored() {
        let filled = BindingStore(touch: [
            .moveLeft: ["key:0"], .jump: ["anything"], .cast: [], .paint: ["mouse:left"],
        ])
        let steps = scriptedSteps(seed: 5, count: 500)
        let expected = play(steps, on: makeAdapter(BindingStore()))
        XCTAssertTrue(expected.contains { $0 != .empty })
        XCTAssertEqual(play(steps, on: makeAdapter(.defaults)), expected)
        XCTAssertEqual(play(steps, on: makeAdapter(filled)), expected)

        let adapter = makeAdapter()
        adapter.press(.jump, touch: 1)
        XCTAssertEqual(adapter.nextTick(), InputSnapshot(heldJump: true, jump: true))
        adapter.updateBindings(filled)
        XCTAssertEqual(adapter.nextTick(), InputSnapshot(heldJump: true), "held fingers are kept")
    }

    func testTouchAdapter_nonFinitePoints() {
        let adapter = makeAdapter()
        var asked: [CGPoint] = []
        adapter.cellResolver = { point in
            asked.append(point)
            return resolve(point)
        }
        let invalid = [
            CGPoint(x: CGFloat.nan, y: 30), CGPoint(x: 150, y: CGFloat.nan), CGPoint(x: CGFloat.infinity, y: 30),
            CGPoint(x: 150, y: -CGFloat.infinity),
        ]
        for point in invalid {
            adapter.down(1, point)
            adapter.move(1, pointA)
            adapter.up(1, point)
        }
        XCTAssertEqual(adapter.nextTick(), .empty, "a began that is not finite creates no touch")
        adapter.press(.moveLeft, touch: 2)
        adapter.down(2, invalid[0])
        XCTAssertEqual(adapter.nextTick(), .empty, "but still cancels the live id")

        adapter.down(1, pointA)
        for point in invalid {
            adapter.move(1, point)
        }
        XCTAssertEqual(adapter.nextTick(), InputSnapshot(castAim: cell(pointA)), "moved is ignored")
        adapter.up(1, invalid[1])
        adapter.move(1, pointB)
        XCTAssertEqual(adapter.nextTick(), InputSnapshot(castAim: cell(pointA)), "ended ends the touch in place")

        adapter.paintMode = true
        adapter.down(3, invalid[2])
        adapter.down(4, pointB)
        XCTAssertTrue(adapter.nextTick().paintHeld)
        XCTAssertFalse(asked.isEmpty)
        XCTAssertTrue(asked.allSatisfy { $0.x.isFinite && $0.y.isFinite })

        let far = makeAdapter()
        far.down(1, CGPoint(x: 1e300, y: -1e300))
        far.move(1, CGPoint(x: -1e300, y: 1e300))
        XCTAssertEqual(far.nextTick(), .empty, "finite points far away have no cell")
    }

    func testTouchAdapter_carryForward() {
        let adapter = makeAdapter()
        let previous = InputSnapshot(
            horizontal: 1, heldJump: true, paintHeld: true, paintCell: cell(pointA), castHeld: true,
            castAim: cell(pointA), brushRadius: 7, selectedMaterial: .lava, explosionBrushSelected: true,
            jump: true, paintPressed: true, paintPressCell: cell(pointA), castPressed: true,
            paintClicks: [.init(cell: cell(pointA), material: .lava)],
            paintStrokes: [.init(from: cell(pointA), to: cell(pointB), radius: 2, material: .lava)],
            fluidActions: [.collect(at: cell(pointA))], wandSlotDelta: 1,
            craftingActions: [.toggleGrid], runControl: .restart(newSeed: false)
        )
        XCTAssertEqual(
            adapter.tick(previous: previous),
            InputSnapshot(brushRadius: 7, selectedMaterial: .lava, explosionBrushSelected: true),
            "only the selections carry over"
        )
        adapter.paintMode = true
        adapter.down(1, pointA)
        adapter.move(1, pointB)
        adapter.up(1, pointB)
        adapter.press(.moveLeft, touch: 2)
        XCTAssertEqual(
            adapter.tick(previous: InputSnapshot(brushRadius: 3, selectedMaterial: .acid)),
            InputSnapshot(
                horizontal: -1, brushRadius: 3, selectedMaterial: .acid, paintPressed: true,
                paintPressCell: cell(pointA)
            )
        )
    }

    func testTouchAdapter_rangeInvariants() {
        var jumps = 0
        var movements = 0
        var paints = 0
        var presses = 0
        var casts = 0
        var aims = 0
        let adapter = makeAdapter()
        adapter.fallbackAim = { fallbackCell }
        let snapshots = play(scriptedSteps(seed: 1, count: 500), on: adapter) { snapshot in
            XCTAssertTrue((-1...1).contains(snapshot.horizontal))
            XCTAssertTrue((1...InputSnapshot.maxBrushRadius).contains(snapshot.brushRadius))
            XCTAssertEqual(snapshot.paintHeld, snapshot.paintCell != nil)
            XCTAssertEqual(snapshot.paintPressed, snapshot.paintPressCell != nil)
            XCTAssertNotNil(snapshot.castAim)
            XCTAssertTrue(snapshot.paintClicks.isEmpty && snapshot.paintStrokes.isEmpty)
            XCTAssertTrue(snapshot.fluidActions.isEmpty)
            XCTAssertTrue(snapshot.craftingActions.isEmpty && snapshot.runControl == nil && snapshot.wandSlotDelta == 0)
            if snapshot.jump { jumps += 1 }
            if snapshot.horizontal != 0 { movements += 1 }
            if snapshot.paintHeld { paints += 1 }
            if snapshot.paintPressed { presses += 1 }
            if snapshot.castHeld { casts += 1 }
            if snapshot.castAim != fallbackCell { aims += 1 }
        }
        XCTAssertGreaterThan(snapshots.count, 100)
        XCTAssertGreaterThan(jumps, 0, "the script jumps")
        XCTAssertGreaterThan(movements, 0, "the script moves")
        XCTAssertGreaterThan(paints, 0, "the script paints")
        XCTAssertGreaterThan(presses, 0, "the script presses paint")
        XCTAssertGreaterThan(casts, 0, "the script casts")
        XCTAssertGreaterThan(aims, 0, "the script aims")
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
