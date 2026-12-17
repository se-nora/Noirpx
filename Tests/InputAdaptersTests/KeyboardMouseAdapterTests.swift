#if os(macOS)
import Foundation
import InputAdapters
import SimulationCore
import XCTest

/// macOS virtual key codes of the keys `BindingStore.defaults` binds, plus Q,
/// which it leaves unbound.
private enum Key {
    static let a: UInt16 = 0
    static let left: UInt16 = 123
    static let d: UInt16 = 2
    static let right: UInt16 = 124
    static let space: UInt16 = 49
    static let w: UInt16 = 13
    static let up: UInt16 = 126
    static let v: UInt16 = 9
    static let b: UInt16 = 11
    static let t: UInt16 = 17
    static let rightBracket: UInt16 = 30
    static let leftBracket: UInt16 = 33
    static let equal: UInt16 = 24
    static let minus: UInt16 = 27
    static let r: UInt16 = 15
    static let n: UInt16 = 45
    static let c: UInt16 = 8
    static let escape: UInt16 = 53
    static let m: UInt16 = 46
    static let tab: UInt16 = 48
    static let q: UInt16 = 12
}

private let cell = CellPosition(x: 3, y: -2)
private let cellPoint = CGPoint(x: 3, y: -2)
private let offGridPoint = CGPoint(x: 1000, y: 0)

@MainActor
private func makeAdapter(_ bindings: BindingStore = .defaults) -> KeyboardMouseAdapter {
    let adapter = KeyboardMouseAdapter(bindings: bindings)
    adapter.cellResolver = { $0.x >= 1000 ? nil : CellPosition(x: Int($0.x), y: Int($0.y)) }
    return adapter
}

extension KeyboardMouseAdapter {
    fileprivate func press(_ keyCode: UInt16, modifiers: KeyboardMouseInput.Modifiers = []) {
        handle(.keyDown(keyCode: keyCode, isRepeat: false, modifiers: modifiers))
    }

    fileprivate func repeatKey(_ keyCode: UInt16) {
        handle(.keyDown(keyCode: keyCode, isRepeat: true, modifiers: []))
    }

    fileprivate func release(_ keyCode: UInt16) {
        handle(.keyUp(keyCode: keyCode))
    }

    fileprivate func tap(_ keyCode: UInt16) {
        press(keyCode)
        release(keyCode)
    }

    /// Every key code 0...127, the code `key:70000` would wrap to, and both
    /// buttons, with the pointer on `cell`.
    fileprivate func pressEverything() {
        handle(.pointerMoved(to: cellPoint))
        for keyCode in UInt16(0)...UInt16(127) {
            press(keyCode)
        }
        press(UInt16(70000 - 65536))
        for button in KeyboardMouseInput.MouseButton.allCases {
            handle(.mouseDown(button, at: cellPoint))
        }
    }
}

/// A fixed script of `count` events over movement, jump, paint, cast, fluid,
/// wand, radius, crafting and run keys and on- and off-grid points.
private func scriptedEvents(count: Int) -> [KeyboardMouseInput] {
    let points = [cellPoint, CGPoint(x: -4, y: 9), offGridPoint, CGPoint(x: 12, y: -7)]
    let codes = [Key.a, Key.d, Key.space, Key.v, Key.rightBracket, Key.minus, Key.c, Key.equal, Key.r, Key.left]
    return (0..<count).map { index in
        let point = points[index % points.count]
        switch index % 8 {
        case 0: return .keyDown(keyCode: codes[index % codes.count], isRepeat: false, modifiers: [])
        case 1: return .mouseDown(.left, at: point)
        case 2: return .pointerMoved(to: point)
        case 3: return .keyUp(keyCode: codes[(index * 3) % codes.count])
        case 4: return .mouseDragged(.left, at: point)
        case 5: return .mouseDown(.right, at: point)
        case 6: return .mouseUp(index % 16 == 6 ? .left : .right, at: point)
        default: return .keyDown(keyCode: codes[(index * 7) % codes.count], isRepeat: index % 3 == 0, modifiers: [])
        }
    }
}

@MainActor
final class KeyboardMouseAdapterTests: XCTestCase {
    /// The snapshot of one tick of a fresh default adapter after `events`,
    /// with the pointer first moved onto `cell` when `pointerOnCell`.
    private func tickOnce(
        previous: InputSnapshot = .empty,
        pointerOnCell: Bool = true,
        _ events: (KeyboardMouseAdapter) -> Void
    ) -> InputSnapshot {
        let adapter = makeAdapter()
        if pointerOnCell {
            adapter.handle(.pointerMoved(to: cellPoint))
        }
        events(adapter)
        return adapter.tick(previous: previous)
    }

    func testKeyboardMouseAdapter_horizontal() {
        let adapter = makeAdapter()
        for (leftKey, rightKey) in [(Key.a, Key.d), (Key.left, Key.right)] {
            adapter.press(leftKey)
            XCTAssertEqual(adapter.tick(previous: .empty), InputSnapshot(horizontal: -1))
            adapter.press(rightKey)
            XCTAssertEqual(adapter.tick(previous: .empty), .empty)
            adapter.release(leftKey)
            XCTAssertEqual(adapter.tick(previous: .empty), InputSnapshot(horizontal: 1))
            adapter.release(rightKey)
            XCTAssertEqual(adapter.tick(previous: .empty), .empty)
        }
        adapter.press(Key.a)
        adapter.press(Key.left)
        adapter.release(Key.a)
        XCTAssertEqual(adapter.tick(previous: .empty).horizontal, -1)
        adapter.release(Key.left)
        XCTAssertEqual(adapter.tick(previous: .empty).horizontal, 0)
    }

    func testKeyboardMouseAdapter_jumpEdge() {
        let adapter = makeAdapter()
        adapter.press(Key.space)
        XCTAssertEqual(adapter.tick(previous: .empty), InputSnapshot(heldJump: true, jump: true))
        adapter.repeatKey(Key.space)
        adapter.repeatKey(Key.space)
        XCTAssertEqual(adapter.tick(previous: .empty), InputSnapshot(heldJump: true))
        adapter.press(Key.w)
        XCTAssertEqual(adapter.tick(previous: .empty), InputSnapshot(heldJump: true))
        adapter.release(Key.w)
        XCTAssertEqual(adapter.tick(previous: .empty), InputSnapshot(heldJump: true))
        adapter.release(Key.space)
        XCTAssertEqual(adapter.tick(previous: .empty), .empty)

        adapter.tap(Key.up)
        XCTAssertEqual(adapter.tick(previous: .empty), InputSnapshot(jump: true))
        XCTAssertEqual(adapter.tick(previous: .empty), .empty)

        adapter.tap(Key.space)
        adapter.press(Key.space)
        XCTAssertEqual(adapter.tick(previous: .empty), InputSnapshot(heldJump: true, jump: true))
        adapter.release(Key.space)
        XCTAssertEqual(adapter.tick(previous: .empty), .empty)
    }

    func testKeyboardMouseAdapter_paintClick() {
        let adapter = makeAdapter()
        let previous = InputSnapshot(selectedMaterial: .water)
        let pressCell = CellPosition(x: -6, y: -3)
        adapter.handle(.mouseDown(.left, at: CGPoint(x: -6, y: -3)))
        XCTAssertEqual(adapter.tick(previous: previous), InputSnapshot(
            paintHeld: true, paintCell: pressCell, castAim: pressCell, selectedMaterial: .water,
            paintPressed: true, paintPressCell: pressCell,
            paintClicks: [InputSnapshot.PaintClick(cell: pressCell, material: .water)]
        ))
        XCTAssertEqual(adapter.tick(previous: previous), InputSnapshot(
            paintHeld: true, paintCell: pressCell, castAim: pressCell, selectedMaterial: .water
        ))

        let dragCell = CellPosition(x: 4, y: 5)
        adapter.handle(.mouseDragged(.left, at: CGPoint(x: 4, y: 5)))
        XCTAssertEqual(adapter.tick(previous: previous), InputSnapshot(
            paintHeld: true, paintCell: dragCell, castAim: dragCell, selectedMaterial: .water
        ))
        adapter.handle(.mouseUp(.left, at: CGPoint(x: 4, y: 5)))
        XCTAssertEqual(adapter.tick(previous: previous), InputSnapshot(castAim: dragCell, selectedMaterial: .water))

        let first = CellPosition(x: 1, y: 1)
        let last = CellPosition(x: 7, y: 7)
        adapter.handle(.mouseDown(.left, at: CGPoint(x: 1, y: 1)))
        adapter.handle(.mouseDragged(.left, at: CGPoint(x: 2, y: 2)))
        adapter.handle(.mouseUp(.left, at: CGPoint(x: 2, y: 2)))
        adapter.handle(.mouseDown(.left, at: CGPoint(x: 7, y: 7)))
        XCTAssertEqual(adapter.tick(previous: previous), InputSnapshot(
            paintHeld: true, paintCell: last, castAim: last, selectedMaterial: .water,
            paintPressed: true, paintPressCell: last,
            paintClicks: [
                InputSnapshot.PaintClick(cell: first, material: .water),
                InputSnapshot.PaintClick(cell: last, material: .water),
            ]
        ))
    }

    func testKeyboardMouseAdapter_paintWithoutCell() {
        let adapter = makeAdapter()
        adapter.handle(.mouseDown(.left, at: offGridPoint))
        XCTAssertEqual(adapter.tick(previous: .empty), .empty)
        adapter.handle(.mouseDragged(.left, at: cellPoint))
        XCTAssertEqual(adapter.tick(previous: .empty), InputSnapshot(paintHeld: true, paintCell: cell, castAim: cell))
        adapter.handle(.mouseUp(.left, at: cellPoint))
        XCTAssertEqual(adapter.tick(previous: .empty), InputSnapshot(castAim: cell))

        let unresolved = KeyboardMouseAdapter(bindings: .defaults)
        unresolved.handle(.pointerMoved(to: cellPoint))
        unresolved.handle(.mouseDown(.left, at: cellPoint))
        unresolved.press(Key.v)
        XCTAssertEqual(unresolved.tick(previous: .empty), .empty)
    }

    func testKeyboardMouseAdapter_rightButtonCast() {
        let adapter = makeAdapter()
        adapter.handle(.mouseDown(.right, at: cellPoint))
        XCTAssertEqual(adapter.tick(previous: .empty), InputSnapshot(castHeld: true, castAim: cell, castPressed: true))
        adapter.handle(.mouseDown(.right, at: cellPoint))
        XCTAssertEqual(adapter.tick(previous: .empty), InputSnapshot(castHeld: true, castAim: cell))

        let moved = CellPosition(x: 7, y: 1)
        adapter.handle(.pointerMoved(to: CGPoint(x: 7, y: 1)))
        XCTAssertEqual(adapter.tick(previous: .empty), InputSnapshot(castHeld: true, castAim: moved))
        adapter.handle(.pointerExited)
        XCTAssertEqual(adapter.tick(previous: .empty), InputSnapshot(castHeld: true))
        adapter.handle(.mouseUp(.right, at: offGridPoint))
        XCTAssertEqual(adapter.tick(previous: .empty), .empty)

        adapter.handle(.mouseDown(.right, at: cellPoint))
        adapter.handle(.mouseUp(.right, at: cellPoint))
        XCTAssertEqual(adapter.tick(previous: .empty), InputSnapshot(castAim: cell, castPressed: true))
    }

    func testKeyboardMouseAdapter_keyActions() {
        let onCell = InputSnapshot(castAim: cell)
        func expecting(_ change: (inout InputSnapshot) -> Void) -> InputSnapshot {
            var snapshot = onCell
            change(&snapshot)
            return snapshot
        }

        XCTAssertEqual(tickOnce { $0.tap(Key.r) }, expecting { $0.runControl = .restart(newSeed: false) })
        XCTAssertEqual(tickOnce { $0.tap(Key.n) }, expecting { $0.runControl = .newRun(seed: nil, modifiers: []) })
        XCTAssertEqual(
            tickOnce { $0.tap(Key.r); $0.tap(Key.n) },
            expecting { $0.runControl = .newRun(seed: nil, modifiers: []) }
        )

        XCTAssertEqual(tickOnce { $0.tap(Key.v) }, expecting { $0.fluidActions = [.collect(at: cell)] })
        XCTAssertEqual(tickOnce { $0.tap(Key.b) }, expecting { $0.fluidActions = [.pour(at: cell)] })
        XCTAssertEqual(tickOnce { $0.tap(Key.t) }, expecting { $0.fluidActions = [.throwFlask(at: cell)] })
        XCTAssertEqual(
            tickOnce { $0.tap(Key.v); $0.tap(Key.t) },
            expecting { $0.fluidActions = [.collect(at: cell), .throwFlask(at: cell)] }
        )
        for keyCode in [Key.v, Key.b, Key.t] {
            XCTAssertEqual(tickOnce(pointerOnCell: false) { $0.tap(keyCode) }, .empty)
        }
        let moved = CellPosition(x: 9, y: 9)
        XCTAssertEqual(
            tickOnce { adapter in
                adapter.press(Key.v)
                adapter.handle(.pointerMoved(to: CGPoint(x: 9, y: 9)))
                adapter.release(Key.v)
            },
            InputSnapshot(castAim: moved, fluidActions: [.collect(at: cell)])
        )

        XCTAssertEqual(tickOnce { $0.tap(Key.rightBracket) }, expecting { $0.wandSlotDelta = 1 })
        XCTAssertEqual(tickOnce { $0.tap(Key.leftBracket) }, expecting { $0.wandSlotDelta = -1 })
        XCTAssertEqual(
            tickOnce { $0.tap(Key.rightBracket); $0.tap(Key.rightBracket); $0.tap(Key.leftBracket) },
            expecting { $0.wandSlotDelta = 1 }
        )
        XCTAssertEqual(
            tickOnce { adapter in (0..<200).forEach { _ in adapter.tap(Key.rightBracket) } }.wandSlotDelta,
            127
        )
        XCTAssertEqual(
            tickOnce { adapter in (0..<200).forEach { _ in adapter.tap(Key.leftBracket) } }.wandSlotDelta,
            -128
        )

        func radius(from previous: UInt8, _ keyCodes: [UInt16]) -> UInt8 {
            var previousSnapshot = InputSnapshot.empty
            previousSnapshot.brushRadius = previous
            return tickOnce(previous: previousSnapshot) { adapter in keyCodes.forEach { adapter.tap($0) } }.brushRadius
        }
        XCTAssertEqual(radius(from: 5, [Key.equal]), 6)
        XCTAssertEqual(radius(from: 5, [Key.minus]), 4)
        XCTAssertEqual(radius(from: 128, [Key.equal]), 128)
        XCTAssertEqual(radius(from: 1, [Key.minus]), 1)
        XCTAssertEqual(radius(from: 128, [Key.equal, Key.minus]), 127)
        XCTAssertEqual(radius(from: 1, [Key.minus, Key.equal]), 2)
        XCTAssertEqual(radius(from: 0, []), 1)
        XCTAssertEqual(radius(from: 0, [Key.equal]), 2)
        XCTAssertEqual(radius(from: 200, []), 128)
        XCTAssertEqual(radius(from: 200, [Key.minus]), 127)

        XCTAssertEqual(tickOnce { $0.tap(Key.c) }, expecting { $0.craftingActions = [.toggleGrid] })
        XCTAssertEqual(
            tickOnce { $0.tap(Key.c); $0.tap(Key.c) },
            expecting { $0.craftingActions = [.toggleGrid, .toggleGrid] }
        )

        for keyCode in [Key.escape, Key.m, Key.tab] {
            XCTAssertEqual(tickOnce { $0.tap(keyCode) }, onCell)
        }

        let adapter = makeAdapter()
        adapter.handle(.pointerMoved(to: cellPoint))
        for keyCode in [Key.v, Key.rightBracket, Key.equal, Key.r, Key.c] {
            adapter.press(keyCode)
            adapter.repeatKey(keyCode)
            adapter.repeatKey(keyCode)
        }
        XCTAssertEqual(adapter.tick(previous: InputSnapshot(brushRadius: 5)), InputSnapshot(
            castAim: cell, brushRadius: 6, fluidActions: [.collect(at: cell)], wandSlotDelta: 1,
            craftingActions: [.toggleGrid], runControl: .restart(newSeed: false)
        ))
        for keyCode in [Key.v, Key.rightBracket, Key.equal, Key.r, Key.c] {
            adapter.repeatKey(keyCode)
        }
        XCTAssertEqual(adapter.tick(previous: InputSnapshot(brushRadius: 6)), InputSnapshot(castAim: cell, brushRadius: 6))
    }

    func testKeyboardMouseAdapter_defaultBindingsTable() throws {
        let base = InputSnapshot(castAim: cell, brushRadius: 5)
        func expecting(_ change: (inout InputSnapshot) -> Void) -> InputSnapshot {
            var snapshot = base
            change(&snapshot)
            return snapshot
        }
        let moveLeft = expecting { $0.horizontal = -1 }
        let moveRight = expecting { $0.horizontal = 1 }
        let jump = expecting { $0.jump = true; $0.heldJump = true }
        let table: [String: InputSnapshot] = [
            "key:0": moveLeft,
            "key:123": moveLeft,
            "key:2": moveRight,
            "key:124": moveRight,
            "key:49": jump,
            "key:13": jump,
            "key:126": jump,
            "mouse:left": expecting {
                $0.paintHeld = true
                $0.paintCell = cell
                $0.paintPressed = true
                $0.paintPressCell = cell
                $0.paintClicks = [InputSnapshot.PaintClick(cell: cell, material: .sand)]
            },
            "mouse:right": expecting { $0.castHeld = true; $0.castPressed = true },
            "key:9": expecting { $0.fluidActions = [.collect(at: cell)] },
            "key:11": expecting { $0.fluidActions = [.pour(at: cell)] },
            "key:17": expecting { $0.fluidActions = [.throwFlask(at: cell)] },
            "key:30": expecting { $0.wandSlotDelta = 1 },
            "key:33": expecting { $0.wandSlotDelta = -1 },
            "key:24": expecting { $0.brushRadius = 6 },
            "key:27": expecting { $0.brushRadius = 4 },
            "key:15": expecting { $0.runControl = .restart(newSeed: false) },
            "key:45": expecting { $0.runControl = .newRun(seed: nil, modifiers: []) },
            "key:53": base,
            "key:46": base,
            "key:48": base,
            "key:8": expecting { $0.craftingActions = [.toggleGrid] },
        ]
        XCTAssertEqual(Set(BindingStore.defaults.keyboard.values.joined()), Set(table.keys))

        for (binding, expected) in table.sorted(by: { $0.key < $1.key }) {
            let adapter = makeAdapter()
            adapter.handle(.pointerMoved(to: cellPoint))
            switch binding {
            case "mouse:left":
                adapter.handle(.mouseDown(.left, at: cellPoint))
            case "mouse:right":
                adapter.handle(.mouseDown(.right, at: cellPoint))
            default:
                let keyCode = try XCTUnwrap(UInt16(binding.dropFirst("key:".count)), binding)
                adapter.press(keyCode)
            }
            XCTAssertEqual(adapter.tick(previous: InputSnapshot(brushRadius: 5)), expected, binding)
        }
    }

    func testKeyboardMouseAdapter_carryForward() {
        let adapter = makeAdapter()
        let previous = InputSnapshot(
            horizontal: 1, heldJump: true, paintHeld: true, paintCell: cell, castHeld: true, castAim: cell,
            brushRadius: 7, selectedMaterial: .water, explosionBrushSelected: true, jump: true,
            paintPressed: true, paintPressCell: cell, castPressed: true,
            paintClicks: [InputSnapshot.PaintClick(cell: cell, material: .water)],
            fluidActions: [.pour(at: cell)], wandSlotDelta: 3, craftingActions: [.tryCraft],
            runControl: .restart(newSeed: true)
        )
        XCTAssertEqual(
            adapter.tick(previous: previous),
            InputSnapshot(brushRadius: 7, selectedMaterial: .water, explosionBrushSelected: true)
        )
    }

    func testKeyboardMouseAdapter_emptyBindingsBindNothing() {
        let adapter = makeAdapter(BindingStore())
        adapter.pressEverything()
        XCTAssertEqual(adapter.tick(previous: .empty), InputSnapshot(castAim: cell))
    }

    func testKeyboardMouseAdapter_customBindings() {
        let adapter = makeAdapter(BindingStore(keyboard: [.moveLeft: ["key:12"]]))
        adapter.press(Key.a)
        XCTAssertEqual(adapter.tick(previous: .empty), .empty)
        adapter.press(Key.q)
        XCTAssertEqual(adapter.tick(previous: .empty), InputSnapshot(horizontal: -1))
    }

    func testKeyboardMouseAdapter_updateBindingsWhileHeld() {
        let adapter = makeAdapter()
        adapter.press(Key.a)
        XCTAssertEqual(adapter.tick(previous: .empty), InputSnapshot(horizontal: -1))
        adapter.updateBindings(BindingStore(keyboard: [.moveRight: ["key:0"]]))
        XCTAssertEqual(adapter.tick(previous: .empty), InputSnapshot(horizontal: 1))
        adapter.updateBindings(BindingStore())
        XCTAssertEqual(adapter.tick(previous: .empty), .empty)
        adapter.press(Key.q)
        adapter.updateBindings(BindingStore(keyboard: [.jump: ["key:12"]]))
        XCTAssertEqual(adapter.tick(previous: .empty), InputSnapshot(heldJump: true))
        adapter.release(Key.q)
        adapter.release(Key.a)
        XCTAssertEqual(adapter.tick(previous: .empty), .empty)
    }

    func testKeyboardMouseAdapter_malformedBindingsIgnored() {
        let adapter = makeAdapter(BindingStore(keyboard: [
            .moveLeft: ["key:", "key:x", "key:-1", "key:+5", "key:70000", "mouse:left"],
            .moveRight: ["key:x", "key:7"],
            .paint: ["key:0", "mouse:middle", "button:A"],
            .cast: ["mouse:", "touch:longPress"],
        ]))
        adapter.pressEverything()
        XCTAssertEqual(adapter.tick(previous: .empty), InputSnapshot(horizontal: 1, castAim: cell))
    }

    func testKeyboardMouseAdapter_severalKeysOnOneAction() {
        let adapter = makeAdapter(BindingStore(keyboard: [.jump: ["key:1", "key:3"], .moveLeft: ["key:1"]]))
        adapter.press(1)
        XCTAssertEqual(adapter.tick(previous: .empty), InputSnapshot(horizontal: -1, heldJump: true, jump: true))
        adapter.press(3)
        XCTAssertEqual(adapter.tick(previous: .empty), InputSnapshot(horizontal: -1, heldJump: true))
        adapter.release(1)
        XCTAssertEqual(adapter.tick(previous: .empty), InputSnapshot(heldJump: true))
        adapter.release(3)
        XCTAssertEqual(adapter.tick(previous: .empty), .empty)
    }

    func testKeyboardMouseAdapter_swappedMouseButtons() {
        let adapter = makeAdapter(BindingStore(keyboard: [.paint: ["mouse:right"], .cast: ["mouse:left"]]))
        adapter.handle(.mouseDown(.right, at: cellPoint))
        adapter.handle(.mouseDown(.left, at: cellPoint))
        XCTAssertEqual(adapter.tick(previous: .empty), InputSnapshot(
            paintHeld: true, paintCell: cell, castHeld: true, castAim: cell,
            paintPressed: true, paintPressCell: cell, castPressed: true,
            paintClicks: [InputSnapshot.PaintClick(cell: cell, material: .sand)]
        ))
    }

    func testKeyboardMouseAdapter_pendingSurvivesUpdateBindings() {
        let adapter = makeAdapter()
        adapter.handle(.pointerMoved(to: cellPoint))
        adapter.press(Key.v)
        adapter.updateBindings(BindingStore())
        XCTAssertEqual(adapter.tick(previous: .empty), InputSnapshot(castAim: cell, fluidActions: [.collect(at: cell)]))
    }

    func testKeyboardMouseAdapter_modifiers() {
        let blocking: [KeyboardMouseInput.Modifiers] = [.command, .control, .option, [.shift, .command]]
        for modifiers in blocking {
            let adapter = makeAdapter()
            adapter.handle(.pointerMoved(to: cellPoint))
            for keyCode in UInt16(0)...UInt16(127) {
                adapter.press(keyCode, modifiers: modifiers)
            }
            XCTAssertEqual(adapter.tick(previous: .empty), InputSnapshot(castAim: cell), "\(modifiers)")
        }

        let shifted = tickOnce { adapter in
            adapter.press(Key.a, modifiers: .shift)
            adapter.press(Key.space, modifiers: .shift)
            adapter.press(Key.v, modifiers: .shift)
        }
        XCTAssertEqual(shifted, InputSnapshot(
            horizontal: -1, heldJump: true, castAim: cell, jump: true, fluidActions: [.collect(at: cell)]
        ))
    }

    func testKeyboardMouseAdapter_lifecycle() {
        let adapter = makeAdapter()
        adapter.handle(.pointerMoved(to: cellPoint))
        for keyCode in [Key.a, Key.space, Key.v, Key.rightBracket, Key.equal, Key.r, Key.c] {
            adapter.press(keyCode)
        }
        adapter.handle(.mouseDown(.left, at: cellPoint))
        adapter.handle(.mouseDown(.right, at: cellPoint))
        adapter.reset()
        XCTAssertFalse(adapter.isSuspended)
        XCTAssertEqual(adapter.tick(previous: InputSnapshot(brushRadius: 5)), InputSnapshot(brushRadius: 5))

        adapter.press(Key.a)
        adapter.handle(.pointerMoved(to: cellPoint))
        XCTAssertEqual(adapter.tick(previous: .empty), InputSnapshot(horizontal: -1, castAim: cell))

        adapter.suspend()
        XCTAssertTrue(adapter.isSuspended)
        XCTAssertEqual(adapter.tick(previous: .empty), .empty)
        adapter.press(Key.space)
        adapter.handle(.pointerMoved(to: cellPoint))
        adapter.handle(.mouseDown(.left, at: cellPoint))
        XCTAssertEqual(adapter.tick(previous: .empty), .empty)
        adapter.reset()
        XCTAssertTrue(adapter.isSuspended)

        adapter.resume()
        XCTAssertFalse(adapter.isSuspended)
        adapter.repeatKey(Key.space)
        adapter.handle(.mouseDragged(.left, at: cellPoint))
        XCTAssertEqual(
            adapter.tick(previous: .empty),
            InputSnapshot(heldJump: true, paintHeld: true, paintCell: cell, castAim: cell)
        )
    }

    func testKeyboardMouseAdapter_determinism() {
        func run(_ script: [KeyboardMouseInput]) -> [InputSnapshot] {
            let adapter = makeAdapter()
            var previous = InputSnapshot.empty
            var snapshots: [InputSnapshot] = []
            for (index, event) in script.enumerated() {
                adapter.handle(event)
                if index % 3 == 2 || index == script.count - 1 {
                    previous = adapter.tick(previous: previous)
                    snapshots.append(previous)
                }
            }
            return snapshots
        }
        let script = scriptedEvents(count: 40)
        XCTAssertEqual(script.count, 40)
        let first = run(script)
        let second = run(script)
        XCTAssertEqual(first, second)
        XCTAssertTrue(first.contains { !$0.paintClicks.isEmpty })
        XCTAssertTrue(first.contains { $0.castPressed })
    }

    func testKeyboardMouseAdapter_rangeInvariants() {
        for startRadius: UInt8 in [0, 1, 127, 128, 200] {
            let adapter = makeAdapter()
            var previous = InputSnapshot.empty
            previous.brushRadius = startRadius
            for (index, event) in scriptedEvents(count: 300).enumerated() {
                adapter.handle(event)
                if index % 2 == 1 {
                    adapter.tap(index % 4 == 1 ? Key.equal : Key.minus)
                }
                let snapshot = adapter.tick(previous: previous)
                XCTAssertTrue((-1...1).contains(snapshot.horizontal))
                XCTAssertTrue((1...InputSnapshot.maxBrushRadius).contains(snapshot.brushRadius))
                XCTAssertEqual(
                    snapshot.characterInput,
                    CharacterInput(horizontal: Int(snapshot.horizontal), jump: snapshot.jump, heldJump: snapshot.heldJump)
                )
                XCTAssertEqual(snapshot.paintHeld, snapshot.paintCell != nil)
                XCTAssertEqual(snapshot.paintPressed, snapshot.paintPressCell != nil)
                XCTAssertEqual(snapshot.paintPressCell, snapshot.paintClicks.last?.cell)
                XCTAssertTrue(snapshot.paintStrokes.isEmpty)
                previous = snapshot
            }
        }
    }

    func testKeyboardMouseAdapter_doubleTick() {
        let adapter = makeAdapter()
        adapter.handle(.pointerMoved(to: cellPoint))
        for keyCode in [Key.a, Key.space, Key.v, Key.rightBracket, Key.equal, Key.r, Key.c] {
            adapter.press(keyCode)
        }
        adapter.handle(.mouseDown(.left, at: cellPoint))
        adapter.handle(.mouseDown(.right, at: cellPoint))
        let first = adapter.tick(previous: InputSnapshot(brushRadius: 5, selectedMaterial: .water))
        XCTAssertTrue(first.jump)
        XCTAssertTrue(first.paintPressed)
        XCTAssertTrue(first.castPressed)
        XCTAssertEqual(first.brushRadius, 6)
        XCTAssertEqual(first.wandSlotDelta, 1)

        let second = adapter.tick(previous: first)
        var expected = first
        expected.clearOneShots()
        XCTAssertEqual(second, expected)
    }
}
#endif
