import GamePresentation
import InputAdapters
import XCTest

@MainActor
final class InputAdapterFactoryTests: XCTestCase {
    func testMakeShim() {
        let adapter = InputAdapterFactory.make("shim", bindings: BindingStore())
        XCTAssertTrue(adapter is ShimInputAdapter)
    }

    func testMakeTouch() {
        let adapter = InputAdapterFactory.make("touch", bindings: .defaults)
        XCTAssertTrue(adapter is TouchAdapter)
        XCTAssertEqual(TouchAdapter.adapterID, "touch")
        XCTAssertEqual(TouchAdapter.displayName, "Touch Screen")
    }

    func testMakeUnknownIDReturnsNil() {
        XCTAssertNil(InputAdapterFactory.make("no-such-adapter", bindings: BindingStore()))
        XCTAssertNil(InputAdapterFactory.make("", bindings: BindingStore()))
    }

    #if os(macOS)
    func testMakeKeyboardMouse() {
        let adapter = InputAdapterFactory.make("keyboard-mouse", bindings: .defaults)
        XCTAssertTrue(adapter is KeyboardMouseAdapter)
        XCTAssertEqual(KeyboardMouseAdapter.adapterID, "keyboard-mouse")
        XCTAssertEqual(KeyboardMouseAdapter.displayName, "Keyboard & Mouse")
    }
    #endif

    func testAdapterIDsUnique() {
        let ids = InputAdapterFactory.allAdapters.map { $0.adapterID }
        XCTAssertEqual(Set(ids).count, ids.count)
    }

    func testUpdateBindingsDefaultIsNoOp() {
        let adapter = ShimInputAdapter(bindings: BindingStore())
        adapter.gameplayInput.setKeyboard(GameplayControls(right: true))
        adapter.updateBindings(BindingStore(keyboard: [.moveRight: ["key:2"]]))
        let snapshot = adapter.tick(previous: .empty)
        XCTAssertEqual(snapshot.horizontal, 1)
    }
}
