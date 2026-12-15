import InputAdapters
import SimulationCore
import XCTest

@MainActor
final class GamepadAdapterTests: XCTestCase {
    func testGamepadAdapter_stub() {
        let bindings = BindingStore()
        let adapter = GamepadAdapter(bindings: bindings)

        // Returns a valid zeroed snapshot without crashing
        let snapshot = adapter.tick(previous: .empty)
        XCTAssertEqual(snapshot, InputSnapshot.empty)

        // deadZone constant exposed and defaults to 0.15
        XCTAssertEqual(adapter.deadZone, 0.15, accuracy: 0.001)

        // Multiple ticks return consistent empty snapshots
        for _ in 0..<3 {
            XCTAssertEqual(adapter.tick(previous: .empty), .empty)
        }

        // tick ignores any previous snapshot (invariant: no prior-state dependency)
        let nonEmptySnapshot = InputSnapshot(
            horizontal: 1,
            heldJump: true,
            paintHeld: true,
            paintCell: CellPosition(x: 5, y: 3),
            castHeld: true,
            castAim: CellPosition(x: 2, y: -1),
            brushRadius: 3,
            selectedMaterial: .sand,
            explosionBrushSelected: true,
            jump: true,
            paintPressed: true,
            paintPressCell: CellPosition(x: 2, y: 1),
            castPressed: true,
            paintClicks: [InputSnapshot.PaintClick(cell: CellPosition(x: 0, y: 0), material: .sand)],
            paintStrokes: [InputSnapshot.PaintStroke(from: CellPosition(x: 1, y: 1), to: CellPosition(x: 2, y: 2), radius: 2, material: .water)],
            fluidActions: [.collect(at: CellPosition(x: 3, y: 3))],
            wandSlotDelta: 2,
            craftingActions: [.tryCraft],
            runControl: .restart(newSeed: false)
        )
        XCTAssertEqual(adapter.tick(previous: nonEmptySnapshot), .empty)

        // reset is a no-op and does not crash
        adapter.reset()
        XCTAssertEqual(adapter.tick(previous: .empty), .empty)

        // updateBindings is a no-op and does not crash
        adapter.updateBindings(bindings)
        XCTAssertEqual(adapter.tick(previous: .empty), .empty)

        // Custom deadZone via init
        let customAdapter = GamepadAdapter(bindings: bindings, deadZone: 0.25)
        XCTAssertEqual(customAdapter.deadZone, 0.25, accuracy: 0.001)
    }

    func testGamepadAdapter_factory() {
        let bindings = BindingStore()
        let adapter = InputAdapterFactory.make("gamepad", bindings: bindings)

        XCTAssertNotNil(adapter)
        XCTAssertTrue(adapter is GamepadAdapter)
        XCTAssertEqual(GamepadAdapter.adapterID, "gamepad")
        XCTAssertEqual(GamepadAdapter.displayName, "Gamepad")

        // Factory returns the same type
        let snapshot = adapter?.tick(previous: .empty)
        XCTAssertEqual(snapshot, .empty)
    }

    func testGamepadAdapter_allAdaptersIncludesGamepad() {
        let ids = InputAdapterFactory.allAdapters.map { $0.adapterID }
        XCTAssertTrue(ids.contains("gamepad"))
        XCTAssertTrue(ids.contains("shim"))
    }

    func testGamepadAdapter_adapterIDsUnique() {
        let ids = InputAdapterFactory.allAdapters.map { $0.adapterID }
        XCTAssertEqual(Set(ids).count, ids.count)
    }
}
