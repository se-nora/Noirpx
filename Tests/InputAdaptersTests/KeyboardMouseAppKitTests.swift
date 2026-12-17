#if os(macOS)
import AppKit
import Foundation
import InputAdapters
import SimulationCore
import XCTest

/// The AppKit translator and window attachment. The monitor's window filter
/// and event routing need a live event loop and are not exercised here.
@MainActor
final class KeyboardMouseAppKitTests: XCTestCase {
    private static let moveLeftKey: UInt16 = 0
    private var windows: [NSWindow] = []

    override func setUp() async throws {
        try await super.setUp()
        _ = NSApplication.shared
    }

    override func tearDown() async throws {
        windows.removeAll()
        try await super.tearDown()
    }

    // MARK: Helpers

    private func makeWindow() -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 80, height: 60),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        windows.append(window)
        return window
    }

    private func drainMainQueue() {
        let drained = expectation(description: "main queue drained")
        OperationQueue.main.addOperation { drained.fulfill() }
        wait(for: [drained], timeout: 2)
    }

    private func keyEvent(
        _ type: NSEvent.EventType,
        keyCode: UInt16,
        flags: NSEvent.ModifierFlags = [],
        isRepeat: Bool = false
    ) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(
            with: type, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
            context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: isRepeat, keyCode: keyCode
        ))
    }

    private func mouseEvent(_ type: NSEvent.EventType, at point: CGPoint) throws -> NSEvent {
        try XCTUnwrap(NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: [], timestamp: 0, windowNumber: 0,
            context: nil, eventNumber: 0, clickCount: 1, pressure: 1
        ))
    }

    private func pressMoveLeft(_ adapter: KeyboardMouseAdapter) {
        adapter.handle(.keyDown(keyCode: Self.moveLeftKey, isRepeat: false, modifiers: []))
    }

    // MARK: Translator

    func testKeyboardMouseAppKit_keyDownKeepsOnlyTheFourModifiersAndRepeat() throws {
        let event = try keyEvent(.keyDown, keyCode: 0, flags: [.command, .shift, .function], isRepeat: true)
        XCTAssertEqual(
            KeyboardMouseInput(event),
            .keyDown(keyCode: 0, isRepeat: true, modifiers: [.command, .shift])
        )
    }

    func testKeyboardMouseAppKit_arrowKeyFlagsDoNotCountAsModifiers() throws {
        let event = try keyEvent(.keyDown, keyCode: 123, flags: [.function, .numericPad])
        XCTAssertEqual(
            KeyboardMouseInput(event),
            .keyDown(keyCode: 123, isRepeat: false, modifiers: [])
        )
    }

    func testKeyboardMouseAppKit_controlAndOptionAreKept() throws {
        let event = try keyEvent(.keyDown, keyCode: 9, flags: [.control, .option])
        XCTAssertEqual(
            KeyboardMouseInput(event),
            .keyDown(keyCode: 9, isRepeat: false, modifiers: [.control, .option])
        )
    }

    func testKeyboardMouseAppKit_keyUp() throws {
        let event = try keyEvent(.keyUp, keyCode: 49)
        XCTAssertEqual(KeyboardMouseInput(event), .keyUp(keyCode: 49))
    }

    func testKeyboardMouseAppKit_mouseButtonsKeepTheirPoints() throws {
        let point = CGPoint(x: 12, y: 34)
        let cases: [(NSEvent.EventType, KeyboardMouseInput)] = [
            (.leftMouseDown, .mouseDown(.left, at: point)),
            (.leftMouseDragged, .mouseDragged(.left, at: point)),
            (.leftMouseUp, .mouseUp(.left, at: point)),
            (.rightMouseDown, .mouseDown(.right, at: point)),
            (.rightMouseDragged, .mouseDragged(.right, at: point)),
            (.rightMouseUp, .mouseUp(.right, at: point)),
            (.mouseMoved, .pointerMoved(to: point)),
        ]
        for (type, expected) in cases {
            let event = try mouseEvent(type, at: point)
            XCTAssertEqual(KeyboardMouseInput(event), expected, "\(type)")
        }
    }

    func testKeyboardMouseAppKit_mouseExitedIsPointerExited() throws {
        let event = try XCTUnwrap(NSEvent.enterExitEvent(
            with: .mouseExited, location: CGPoint(x: 5, y: 6), modifierFlags: [], timestamp: 0,
            windowNumber: 0, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil
        ))
        XCTAssertEqual(KeyboardMouseInput(event), .pointerExited)
    }

    func testKeyboardMouseAppKit_otherEventTypesAreIgnored() throws {
        let entered = try XCTUnwrap(NSEvent.enterExitEvent(
            with: .mouseEntered, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: 0, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil
        ))
        XCTAssertNil(KeyboardMouseInput(entered))
        XCTAssertNil(KeyboardMouseInput(try mouseEvent(.otherMouseDown, at: .zero)))
    }

    // MARK: Attachment

    func testKeyboardMouseAppKit_attachTwiceThenDetachOnceIsDetached() {
        let adapter = KeyboardMouseAdapter(bindings: .defaults)
        let window = makeWindow()
        XCTAssertFalse(adapter.isAttached)
        adapter.attach(to: window)
        adapter.attach(to: window)
        XCTAssertTrue(adapter.isAttached)
        adapter.detach()
        XCTAssertFalse(adapter.isAttached)
    }

    func testKeyboardMouseAppKit_detachTwiceIsHarmless() {
        let adapter = KeyboardMouseAdapter(bindings: .defaults)
        adapter.attach(to: makeWindow())
        adapter.detach()
        adapter.detach()
        XCTAssertFalse(adapter.isAttached)
    }

    func testKeyboardMouseAppKit_detachWithoutAttachIsHarmless() {
        let adapter = KeyboardMouseAdapter(bindings: .defaults)
        adapter.detach()
        XCTAssertFalse(adapter.isAttached)
    }

    func testKeyboardMouseAppKit_detachClearsState() {
        let adapter = KeyboardMouseAdapter(bindings: .defaults)
        adapter.attach(to: makeWindow())
        pressMoveLeft(adapter)
        adapter.detach()
        let snapshot = adapter.tick(previous: .empty)
        XCTAssertEqual(snapshot.horizontal, 0)
        XCTAssertEqual(snapshot, .empty)
    }

    // MARK: Resign key

    func testKeyboardMouseAppKit_resignKeyOfAttachedWindowResets() {
        let adapter = KeyboardMouseAdapter(bindings: .defaults)
        let window = makeWindow()
        adapter.attach(to: window)
        pressMoveLeft(adapter)
        XCTAssertEqual(adapter.tick(previous: .empty).horizontal, -1)

        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: window)
        drainMainQueue()
        XCTAssertEqual(adapter.tick(previous: .empty), .empty)
    }

    func testKeyboardMouseAppKit_resignKeyResetsAfterReattach() {
        let adapter = KeyboardMouseAdapter(bindings: .defaults)
        let first = makeWindow()
        let second = makeWindow()
        adapter.attach(to: first)
        adapter.attach(to: second)
        pressMoveLeft(adapter)

        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: second)
        drainMainQueue()
        XCTAssertEqual(adapter.tick(previous: .empty), .empty)
    }

    func testKeyboardMouseAppKit_resignKeyOfAnotherWindowKeepsState() {
        let adapter = KeyboardMouseAdapter(bindings: .defaults)
        let attached = makeWindow()
        let other = makeWindow()
        adapter.attach(to: attached)
        pressMoveLeft(adapter)

        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: other)
        drainMainQueue()
        XCTAssertEqual(adapter.tick(previous: .empty).horizontal, -1)
    }

    func testKeyboardMouseAppKit_resignKeyOfPreviousWindowAfterReattachKeepsState() {
        let adapter = KeyboardMouseAdapter(bindings: .defaults)
        let first = makeWindow()
        let second = makeWindow()
        adapter.attach(to: first)
        adapter.attach(to: second)
        pressMoveLeft(adapter)

        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: first)
        drainMainQueue()
        XCTAssertEqual(adapter.tick(previous: .empty).horizontal, -1)
    }
}
#endif
