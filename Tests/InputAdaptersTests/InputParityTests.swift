#if os(macOS)
import Foundation
import InputAdapters
import SimulationCore
import XCTest

// Both adapters get the same resolver and the same world points. Touch holds
// its controls through `press` and `release`.
private let worldPoint = CGPoint(x: 150, y: 30)
private let nextPoint = CGPoint(x: 155, y: 30)
private let fartherPoint = CGPoint(x: 200, y: 40)

private let worldCell = CellPosition(x: 150, y: 30)
private let nextCell = CellPosition(x: 155, y: 30)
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
    }

    func keyDown(_ keyCode: UInt16) {
        keyboard.handle(.keyDown(keyCode: keyCode, isRepeat: false, modifiers: []))
    }

    func keyUp(_ keyCode: UInt16) {
        keyboard.handle(.keyUp(keyCode: keyCode))
    }

    func press(_ action: InputAction, _ id: Int) {
        touch.press(action, touch: id)
    }

    func release(_ id: Int) {
        touch.release(touch: id)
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
        adapters.press(.moveLeft, 1)
        adapters.assertTick(InputSnapshot(horizontal: -1))
        adapters.assertTick(InputSnapshot(horizontal: -1))
        adapters.keyUp(Key.a)
        adapters.release(1)
        adapters.assertTick(.empty)
    }

    func testParity_moveRight() {
        let adapters = Adapters()
        adapters.keyDown(Key.d)
        adapters.press(.moveRight, 1)
        adapters.assertTick(InputSnapshot(horizontal: 1))
        adapters.assertTick(InputSnapshot(horizontal: 1))
        adapters.keyUp(Key.d)
        adapters.release(1)
        adapters.assertTick(.empty)
    }

    func testParity_bothDirectionsHeld() {
        let adapters = Adapters()
        adapters.keyDown(Key.a)
        adapters.press(.moveLeft, 1)
        adapters.assertTick(InputSnapshot(horizontal: -1))
        adapters.keyDown(Key.d)
        adapters.press(.moveRight, 2)
        adapters.assertTick(.empty)
        adapters.keyUp(Key.a)
        adapters.release(1)
        adapters.assertTick(InputSnapshot(horizontal: 1))
        adapters.keyUp(Key.d)
        adapters.release(2)
        adapters.assertTick(.empty)
    }

    func testParity_heldJump() {
        let adapters = Adapters()
        adapters.keyDown(Key.space)
        adapters.press(.jump, 1)
        adapters.assertTick(InputSnapshot(heldJump: true, jump: true))
        adapters.assertTick(InputSnapshot(heldJump: true))
        adapters.keyDown(Key.w)
        adapters.press(.jump, 2)
        adapters.assertTick(InputSnapshot(heldJump: true))
        adapters.keyUp(Key.space)
        adapters.keyUp(Key.w)
        adapters.release(1)
        adapters.release(2)
        adapters.assertTick(.empty)
    }

    func testParity_jumpPressedAndReleasedBetweenTicks() {
        let adapters = Adapters()
        adapters.keyDown(Key.space)
        adapters.keyUp(Key.space)
        adapters.press(.jump, 1)
        adapters.release(1)
        adapters.assertTick(InputSnapshot(jump: true))
        adapters.assertTick(.empty)
    }

    func testParity_moveAndJumpTogether() {
        let adapters = Adapters()
        adapters.keyDown(Key.d)
        adapters.keyDown(Key.space)
        adapters.press(.moveRight, 1)
        adapters.press(.jump, 2)
        adapters.assertTick(InputSnapshot(horizontal: 1, heldJump: true, jump: true))
    }

    // MARK: - Cast

    /// Aims at `worldPoint` and starts the cast on both: the mouse button, and
    /// a world finger (id 1) with a finger on fire (id 2).
    private func holdCast(_ adapters: Adapters, file: StaticString = #filePath, line: UInt = #line) {
        adapters.keyboard.handle(.mouseDown(.right, at: worldPoint))
        adapters.touchDown(1, worldPoint)
        adapters.press(.cast, 2)
        adapters.assertTick(InputSnapshot(castHeld: true, castAim: worldCell, castPressed: true),
                            file: file, line: line)
    }

    func testParity_castFirstHeldSnapshot() {
        let adapters = Adapters()
        holdCast(adapters)
        adapters.assertTick(InputSnapshot(castHeld: true, castAim: worldCell))
        adapters.keyboard.handle(.mouseDragged(.right, at: nextPoint))
        adapters.touchMove(1, nextPoint)
        adapters.assertTick(InputSnapshot(castHeld: true, castAim: nextCell))
    }

    func testParity_castReleaseKeepsAimUntilPointerExit() {
        let adapters = Adapters()
        holdCast(adapters)
        adapters.keyboard.handle(.mouseDragged(.right, at: nextPoint))
        adapters.touchMove(1, nextPoint)
        adapters.assertTick(InputSnapshot(castHeld: true, castAim: nextCell))
        adapters.keyboard.handle(.mouseUp(.right, at: nextPoint))
        adapters.touchUp(1, nextPoint)
        adapters.release(2)
        adapters.assertTick(InputSnapshot(castAim: nextCell))
        adapters.keyboard.handle(.pointerExited)
        adapters.assertTick(keyboard: .empty, touch: InputSnapshot(castAim: nextCell))
    }

    // MARK: - Paint

    func testParity_paintDragHeldCell() {
        let adapters = Adapters()
        adapters.touch.paintMode = true
        adapters.keyboard.handle(.mouseDown(.left, at: worldPoint))
        adapters.touchDown(1, worldPoint)
        let pressed = adapters.tick()
        for snapshot in [pressed.keyboard, pressed.touch] {
            XCTAssertTrue(snapshot.paintPressed)
            XCTAssertEqual(snapshot.paintPressCell, worldCell)
            XCTAssertTrue(snapshot.paintHeld)
            XCTAssertEqual(snapshot.paintCell, worldCell)
        }

        adapters.keyboard.handle(.mouseDragged(.left, at: fartherPoint))
        adapters.touchMove(1, fartherPoint)
        let dragged = adapters.tick()
        for snapshot in [dragged.keyboard, dragged.touch] {
            XCTAssertFalse(snapshot.paintPressed)
            XCTAssertTrue(snapshot.paintHeld)
            XCTAssertEqual(snapshot.paintCell, fartherCell)
        }

        adapters.keyboard.handle(.mouseUp(.left, at: fartherPoint))
        adapters.touchUp(1, fartherPoint)
        let released = adapters.tick()
        for snapshot in [released.keyboard, released.touch] {
            XCTAssertFalse(snapshot.paintHeld)
            XCTAssertNil(snapshot.paintCell)
        }
    }

    func testPaintDifference_touchTapPressesWithoutClick() {
        let adapters = Adapters()
        adapters.touch.paintMode = true
        adapters.keyboard.handle(.mouseDown(.left, at: worldPoint))
        adapters.keyboard.handle(.mouseUp(.left, at: worldPoint))
        adapters.touchDown(1, worldPoint)
        adapters.touchUp(1, worldPoint)
        let clicks = [InputSnapshot.PaintClick(cell: worldCell, material: .water)]
        adapters.assertTick(
            keyboard: InputSnapshot(castAim: worldCell, brushRadius: 4, selectedMaterial: .water,
                                    paintPressed: true, paintPressCell: worldCell, paintClicks: clicks),
            touch: InputSnapshot(brushRadius: 4, selectedMaterial: .water,
                                 paintPressed: true, paintPressCell: worldCell),
            previous: InputSnapshot(brushRadius: 4, selectedMaterial: .water))
    }

    func testPaintDifference_touchPaintDoesNotMoveAim() {
        let adapters = Adapters()
        adapters.touch.paintMode = true
        adapters.keyboard.handle(.mouseDown(.left, at: worldPoint))
        adapters.touchDown(1, worldPoint)
        adapters.assertTick(
            keyboard: InputSnapshot(paintHeld: true, paintCell: worldCell, castAim: worldCell,
                                    paintPressed: true, paintPressCell: worldCell,
                                    paintClicks: [InputSnapshot.PaintClick(cell: worldCell, material: .sand)]),
            touch: InputSnapshot(paintHeld: true, paintCell: worldCell,
                                 paintPressed: true, paintPressCell: worldCell))

        adapters.keyboard.handle(.mouseDragged(.left, at: fartherPoint))
        adapters.touchMove(1, fartherPoint)
        adapters.assertTick(
            keyboard: InputSnapshot(paintHeld: true, paintCell: fartherCell, castAim: fartherCell),
            touch: InputSnapshot(paintHeld: true, paintCell: fartherCell))

        adapters.keyboard.handle(.mouseUp(.left, at: fartherPoint))
        adapters.touchUp(1, fartherPoint)
        adapters.assertTick(keyboard: InputSnapshot(castAim: fartherCell), touch: .empty)
    }

    func testPaintDifference_worldTouchWithPaintOffOnlyAims() {
        let adapters = Adapters()
        adapters.keyboard.handle(.mouseDown(.left, at: worldPoint))
        adapters.touchDown(1, worldPoint)
        let aimed = InputSnapshot(castAim: worldCell)
        adapters.assertTick(
            keyboard: InputSnapshot(paintHeld: true, paintCell: worldCell, castAim: worldCell,
                                    paintPressed: true, paintPressCell: worldCell,
                                    paintClicks: [InputSnapshot.PaintClick(cell: worldCell, material: .sand)]),
            touch: aimed)
        for _ in 0..<60 {
            adapters.assertTick(
                keyboard: InputSnapshot(paintHeld: true, paintCell: worldCell, castAim: worldCell), touch: aimed)
        }
        adapters.touchUp(1, worldPoint)
        XCTAssertEqual(adapters.touch.tick(previous: .empty), aimed)
    }
}
#endif
