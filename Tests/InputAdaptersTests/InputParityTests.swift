#if os(macOS)
import Foundation
import InputAdapters
import SimulationCore
import XCTest

// The touch view is 300 x 100 points. With the default bindings its zones lie
// in y 70...100: left x < 100, centre 100 <= x < 200, right x >= 200. Both
// adapters get the same resolver and the same world points.
private let leftPoint = CGPoint(x: 50, y: 85)
private let centrePoint = CGPoint(x: 150, y: 85)
private let rightPoint = CGPoint(x: 250, y: 85)
private let worldPoint = CGPoint(x: 150, y: 30)
private let withinSlopPoint = CGPoint(x: 155, y: 30)
private let pastSlopPoint = CGPoint(x: 165, y: 30)
private let fartherPoint = CGPoint(x: 200, y: 40)

private let worldCell = CellPosition(x: 150, y: 30)
private let withinSlopCell = CellPosition(x: 155, y: 30)
private let pastSlopCell = CellPosition(x: 165, y: 30)
private let fartherCell = CellPosition(x: 200, y: 40)

/// macOS virtual key codes bound by `BindingStore.defaults`.
private enum Key {
    static let a: UInt16 = 0
    static let d: UInt16 = 2
    static let space: UInt16 = 49
    static let w: UInt16 = 13
}

@MainActor
private struct Adapters {
    let keyboard = KeyboardMouseAdapter(bindings: .defaults)
    let touch = TouchAdapter(bindings: .defaults)

    init() {
        let resolver: (CGPoint) -> CellPosition? = { point in
            point.x >= 1000 ? nil : CellPosition(x: Int(point.x), y: Int(point.y))
        }
        keyboard.cellResolver = resolver
        touch.cellResolver = resolver
        touch.viewSize = CGSize(width: 300, height: 100)
    }

    func keyDown(_ keyCode: UInt16) {
        keyboard.handle(.keyDown(keyCode: keyCode, isRepeat: false, modifiers: []))
    }

    func keyUp(_ keyCode: UInt16) {
        keyboard.handle(.keyUp(keyCode: keyCode))
    }

    func touchDown(_ id: Int, _ point: CGPoint) {
        touch.handle(.began(id: id, at: point))
    }

    func touchMove(_ id: Int, _ point: CGPoint) {
        touch.handle(.moved(id: id, at: point))
    }

    func touchUp(_ id: Int, _ point: CGPoint) {
        touch.handle(.ended(id: id, at: point))
    }

    func tick(previous: InputSnapshot = .empty) -> (keyboard: InputSnapshot, touch: InputSnapshot) {
        (keyboard.tick(previous: previous), touch.tick(previous: previous))
    }

    /// One tick of each adapter, both compared with `expected`.
    func assertTick(_ expected: InputSnapshot, previous: InputSnapshot = .empty,
                    file: StaticString = #filePath, line: UInt = #line) {
        assertTick(keyboard: expected, touch: expected, previous: previous, file: file, line: line)
    }

    /// One tick of each adapter, each compared with its own expectation.
    func assertTick(keyboard expectedKeyboard: InputSnapshot, touch expectedTouch: InputSnapshot,
                    previous: InputSnapshot = .empty, file: StaticString = #filePath, line: UInt = #line) {
        let snapshots = tick(previous: previous)
        XCTAssertEqual(snapshots.keyboard, expectedKeyboard, "keyboard", file: file, line: line)
        XCTAssertEqual(snapshots.touch, expectedTouch, "touch", file: file, line: line)
    }
}

/// What the same player intent gives through `KeyboardMouseAdapter` and
/// `TouchAdapter`. The `testPaintDifference_` tests pin where paint differs.
@MainActor
final class InputParityTests: XCTestCase {
    // MARK: - Movement and jump

    func testParity_moveLeft() {
        let adapters = Adapters()
        adapters.keyDown(Key.a)
        adapters.touchDown(1, leftPoint)
        adapters.assertTick(InputSnapshot(horizontal: -1))
        adapters.assertTick(InputSnapshot(horizontal: -1))
        adapters.keyUp(Key.a)
        adapters.touchUp(1, leftPoint)
        adapters.assertTick(.empty)
    }

    func testParity_moveRight() {
        let adapters = Adapters()
        adapters.keyDown(Key.d)
        adapters.touchDown(1, rightPoint)
        adapters.assertTick(InputSnapshot(horizontal: 1))
        adapters.assertTick(InputSnapshot(horizontal: 1))
        adapters.keyUp(Key.d)
        adapters.touchUp(1, rightPoint)
        adapters.assertTick(.empty)
    }

    func testParity_bothDirectionsHeld() {
        let adapters = Adapters()
        adapters.keyDown(Key.a)
        adapters.touchDown(1, leftPoint)
        adapters.assertTick(InputSnapshot(horizontal: -1))
        adapters.keyDown(Key.d)
        adapters.touchDown(2, rightPoint)
        adapters.assertTick(.empty)
        adapters.keyUp(Key.a)
        adapters.touchUp(1, leftPoint)
        adapters.assertTick(InputSnapshot(horizontal: 1))
        adapters.keyUp(Key.d)
        adapters.touchUp(2, rightPoint)
        adapters.assertTick(.empty)
    }

    func testParity_heldJump() {
        let adapters = Adapters()
        adapters.keyDown(Key.space)
        adapters.touchDown(1, centrePoint)
        adapters.assertTick(InputSnapshot(heldJump: true, jump: true))
        adapters.assertTick(InputSnapshot(heldJump: true))
        adapters.keyDown(Key.w)
        adapters.touchDown(2, centrePoint)
        adapters.assertTick(InputSnapshot(heldJump: true))
        adapters.keyUp(Key.space)
        adapters.keyUp(Key.w)
        adapters.touchUp(1, centrePoint)
        adapters.touchUp(2, centrePoint)
        adapters.assertTick(.empty)
    }

    func testParity_jumpPressedAndReleasedBetweenTicks() {
        let adapters = Adapters()
        adapters.keyDown(Key.space)
        adapters.keyUp(Key.space)
        adapters.touchDown(1, centrePoint)
        adapters.touchUp(1, centrePoint)
        adapters.assertTick(InputSnapshot(jump: true))
        adapters.assertTick(.empty)
    }

    func testParity_moveAndJumpTogether() {
        let adapters = Adapters()
        adapters.keyDown(Key.d)
        adapters.keyDown(Key.space)
        adapters.touchDown(1, rightPoint)
        adapters.touchDown(2, centrePoint)
        adapters.assertTick(InputSnapshot(horizontal: 1, heldJump: true, jump: true))
    }

    // MARK: - Cast

    /// Starts the cast on both and ticks until touch reaches it: the keyboard
    /// casts from the first tick, touch from `longPressTicks`.
    private func holdCast(_ adapters: Adapters, file: StaticString = #filePath, line: UInt = #line) {
        adapters.keyboard.handle(.mouseDown(.right, at: worldPoint))
        adapters.touchDown(1, worldPoint)
        let first = adapters.keyboard.tick(previous: .empty)
        XCTAssertEqual(first, InputSnapshot(castHeld: true, castAim: worldCell, castPressed: true),
                       "keyboard", file: file, line: line)
        for tick in 1..<TouchAdapter.longPressTicks {
            XCTAssertEqual(adapters.touch.tick(previous: .empty), .empty, "touch tick \(tick)",
                           file: file, line: line)
        }
        XCTAssertEqual(adapters.touch.tick(previous: .empty), first, "touch", file: file, line: line)
    }

    func testParity_castFirstHeldSnapshot() {
        let adapters = Adapters()
        holdCast(adapters)
        adapters.assertTick(InputSnapshot(castHeld: true, castAim: worldCell))
        adapters.keyboard.handle(.mouseDragged(.right, at: withinSlopPoint))
        adapters.touchMove(1, withinSlopPoint)
        adapters.assertTick(InputSnapshot(castHeld: true, castAim: withinSlopCell))
    }

    func testParity_castReleaseDiffersOnlyInHoverAim() {
        let adapters = Adapters()
        holdCast(adapters)
        adapters.keyboard.handle(.mouseDragged(.right, at: withinSlopPoint))
        adapters.touchMove(1, withinSlopPoint)
        adapters.assertTick(InputSnapshot(castHeld: true, castAim: withinSlopCell))
        adapters.keyboard.handle(.mouseUp(.right, at: withinSlopPoint))
        adapters.touchUp(1, withinSlopPoint)
        var released = adapters.tick()
        XCTAssertEqual(released.keyboard, InputSnapshot(castAim: withinSlopCell))
        XCTAssertEqual(released.touch, .empty)
        released.keyboard.castAim = nil
        XCTAssertEqual(released.keyboard, released.touch)
        adapters.keyboard.handle(.pointerExited)
        adapters.assertTick(.empty)
    }

    // MARK: - Paint

    func testParity_paintDragHeldCell() {
        let adapters = Adapters()
        adapters.keyboard.handle(.mouseDown(.left, at: worldPoint))
        adapters.touchDown(1, worldPoint)
        XCTAssertEqual(adapters.tick().touch, .empty)

        adapters.keyboard.handle(.mouseDragged(.left, at: pastSlopPoint))
        adapters.touchMove(1, pastSlopPoint)
        let crossing = adapters.tick()
        XCTAssertTrue(crossing.keyboard.paintHeld)
        XCTAssertTrue(crossing.touch.paintHeld)
        XCTAssertEqual(crossing.keyboard.paintCell, pastSlopCell)
        XCTAssertEqual(crossing.touch.paintCell, pastSlopCell)

        adapters.keyboard.handle(.mouseDragged(.left, at: fartherPoint))
        adapters.touchMove(1, fartherPoint)
        var dragged = adapters.tick()
        XCTAssertEqual(dragged.keyboard,
                       InputSnapshot(paintHeld: true, paintCell: fartherCell, castAim: fartherCell))
        XCTAssertEqual(dragged.touch, InputSnapshot(paintHeld: true, paintCell: fartherCell))
        dragged.keyboard.castAim = nil
        XCTAssertEqual(dragged.keyboard, dragged.touch)

        adapters.keyboard.handle(.mouseUp(.left, at: fartherPoint))
        adapters.touchUp(1, fartherPoint)
        let released = adapters.tick()
        XCTAssertFalse(released.keyboard.paintHeld)
        XCTAssertFalse(released.touch.paintHeld)
        XCTAssertNil(released.keyboard.paintCell)
        XCTAssertNil(released.touch.paintCell)
    }

    /// A click and a tap at `worldPoint`, then one tick after `previous`.
    private func clickAndTap(previous: InputSnapshot) -> (keyboard: InputSnapshot, touch: InputSnapshot) {
        let adapters = Adapters()
        adapters.keyboard.handle(.mouseDown(.left, at: worldPoint))
        adapters.keyboard.handle(.mouseUp(.left, at: worldPoint))
        adapters.touchDown(1, worldPoint)
        adapters.touchUp(1, worldPoint)
        return adapters.tick(previous: previous)
    }

    func testParity_clickAndTapPaintClicks() {
        let snapshots = clickAndTap(previous: InputSnapshot(brushRadius: 4, selectedMaterial: .water))
        let clicks = [InputSnapshot.PaintClick(cell: worldCell, material: .water)]
        for snapshot in [snapshots.keyboard, snapshots.touch] {
            XCTAssertEqual(snapshot.paintClicks, clicks)
            XCTAssertEqual(snapshot.brushRadius, 4)
            XCTAssertEqual(snapshot.selectedMaterial, .water)
        }
    }

    func testPaintDifference_touchTapHasNoPaintPress() {
        let snapshots = clickAndTap(previous: InputSnapshot(brushRadius: 4, selectedMaterial: .water))
        let clicks = [InputSnapshot.PaintClick(cell: worldCell, material: .water)]
        XCTAssertEqual(snapshots.keyboard,
                       InputSnapshot(castAim: worldCell, brushRadius: 4, selectedMaterial: .water,
                                     paintPressed: true, paintPressCell: worldCell, paintClicks: clicks))
        XCTAssertEqual(snapshots.touch,
                       InputSnapshot(brushRadius: 4, selectedMaterial: .water, paintClicks: clicks))
    }

    func testPaintDifference_touchDragPressesAtSlopCrossingWithoutClick() {
        let adapters = Adapters()
        adapters.keyboard.handle(.mouseDown(.left, at: worldPoint))
        adapters.touchDown(1, worldPoint)
        adapters.assertTick(
            keyboard: InputSnapshot(paintHeld: true, paintCell: worldCell, castAim: worldCell,
                                    paintPressed: true, paintPressCell: worldCell,
                                    paintClicks: [InputSnapshot.PaintClick(cell: worldCell, material: .sand)]),
            touch: .empty)

        adapters.keyboard.handle(.mouseDragged(.left, at: pastSlopPoint))
        adapters.touchMove(1, pastSlopPoint)
        adapters.assertTick(
            keyboard: InputSnapshot(paintHeld: true, paintCell: pastSlopCell, castAim: pastSlopCell),
            touch: InputSnapshot(paintHeld: true, paintCell: pastSlopCell,
                                 paintPressed: true, paintPressCell: pastSlopCell))

        adapters.keyboard.handle(.mouseDragged(.left, at: fartherPoint))
        adapters.touchMove(1, fartherPoint)
        adapters.assertTick(
            keyboard: InputSnapshot(paintHeld: true, paintCell: fartherCell, castAim: fartherCell),
            touch: InputSnapshot(paintHeld: true, paintCell: fartherCell))

        adapters.keyboard.handle(.mouseUp(.left, at: fartherPoint))
        adapters.touchUp(1, fartherPoint)
        adapters.assertTick(keyboard: InputSnapshot(castAim: fartherCell), touch: .empty)
    }

    func testPaintDifference_touchStationaryHoldCastsInsteadOfPainting() {
        let adapters = Adapters()
        adapters.keyboard.handle(.mouseDown(.left, at: worldPoint))
        adapters.touchDown(1, worldPoint)
        let held = InputSnapshot(paintHeld: true, paintCell: worldCell, castAim: worldCell)
        let pressed = InputSnapshot(paintHeld: true, paintCell: worldCell, castAim: worldCell,
                                    paintPressed: true, paintPressCell: worldCell,
                                    paintClicks: [InputSnapshot.PaintClick(cell: worldCell, material: .sand)])
        let longPressed = InputSnapshot(castHeld: true, castAim: worldCell, castPressed: true)
        for tick in 1...TouchAdapter.longPressTicks {
            let snapshots = adapters.tick()
            XCTAssertEqual(snapshots.keyboard, tick == 1 ? pressed : held, "keyboard tick \(tick)")
            XCTAssertEqual(snapshots.touch, tick < TouchAdapter.longPressTicks ? .empty : longPressed,
                           "touch tick \(tick)")
        }
        adapters.touchUp(1, worldPoint)
        XCTAssertEqual(adapters.touch.tick(previous: .empty), .empty)
    }
}
#endif
