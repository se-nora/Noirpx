#if os(macOS)
import XCTest
import AppKit
@testable import Noirpx

@MainActor
final class InputMetalViewAcceptsFirstMouseTests: XCTestCase {
    func testAcceptsFirstMouseReturnsTrue() {
        let view = InputMetalView(frame: .zero)
        XCTAssertTrue(view.acceptsFirstMouse(for: nil))
        let event = NSEvent.mouseEvent(with: .leftMouseDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
        XCTAssertTrue(view.acceptsFirstMouse(for: event))
    }
}
#endif
