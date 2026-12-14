import GamePresentation
import InputAdapters
import SimulationCore
import XCTest

@MainActor
final class ShimInputAdapterTests: XCTestCase {
    private let adapter = ShimInputAdapter(bindings: BindingStore())
    private let cell = CellPosition(x: -6, y: 11)

    func testHorizontalMapsThrough() {
        adapter.gameplayInput.setKeyboard(GameplayControls(right: true))
        XCTAssertEqual(tick().horizontal, 1)
        adapter.gameplayInput.setTouch(.left, pressed: true)
        XCTAssertEqual(tick().horizontal, 0)
        adapter.gameplayInput.setKeyboard(GameplayControls())
        XCTAssertEqual(tick().horizontal, -1)
        adapter.gameplayInput.setTouch(.left, pressed: false)
        XCTAssertEqual(tick().horizontal, 0)
        adapter.gameplayInput.activate(.left)
        XCTAssertEqual(tick().horizontal, -1)
        XCTAssertEqual(tick().horizontal, 0)
    }

    func testHeldStateMapsThroughAndPersists() {
        holdEverything()
        for _ in 0..<3 {
            let snapshot = tick()
            XCTAssertTrue(snapshot.heldJump)
            XCTAssertTrue(snapshot.paintHeld)
            XCTAssertEqual(snapshot.paintCell, cell)
            XCTAssertTrue(snapshot.castHeld)
            XCTAssertEqual(snapshot.castAim, cell)
            XCTAssertEqual(snapshot.brushRadius, 7)
            XCTAssertEqual(snapshot.selectedMaterial, .water)
            XCTAssertTrue(snapshot.explosionBrushSelected)
        }
    }

    func testJumpPaintCastPressesAppearOnExactlyOneTick() {
        holdEverything()
        let first = tick()
        XCTAssertTrue(first.jump)
        XCTAssertTrue(first.paintPressed)
        XCTAssertEqual(first.paintPressCell, cell)
        XCTAssertTrue(first.castPressed)

        let second = tick()
        XCTAssertFalse(second.jump)
        XCTAssertFalse(second.paintPressed)
        XCTAssertNil(second.paintPressCell)
        XCTAssertFalse(second.castPressed)
    }

    func testTapReleasedBeforeTickIsSeen() {
        adapter.gameplayInput.setKeyboard(GameplayControls(jump: true))
        adapter.gameplayInput.setKeyboard(GameplayControls())
        adapter.heldInput.setPaintHeld(true, cell: cell)
        adapter.heldInput.setPaintHeld(false, cell: nil)
        adapter.heldInput.setCastHeld(true)
        adapter.heldInput.setCastHeld(false)

        XCTAssertEqual(tick(), InputSnapshot(jump: true, paintPressed: true, paintPressCell: cell,
                                             castPressed: true))
        XCTAssertEqual(tick(), .empty)
    }

    func testOneShotArraysStayEmpty() {
        holdEverything()
        adapter.gameplayInput.activate(.right)
        let snapshot = tick()
        XCTAssertTrue(snapshot.paintClicks.isEmpty)
        XCTAssertTrue(snapshot.paintStrokes.isEmpty)
        XCTAssertTrue(snapshot.fluidActions.isEmpty)
        XCTAssertEqual(snapshot.wandSlotDelta, 0)
        XCTAssertTrue(snapshot.craftingActions.isEmpty)
        XCTAssertNil(snapshot.runControl)
    }

    func testResetReturnsEmpty() {
        holdEverything()
        adapter.gameplayInput.activate(.right)
        adapter.reset()
        XCTAssertEqual(tick(), .empty)
    }

    private func tick() -> InputSnapshot {
        adapter.tick(previous: .empty)
    }

    private func holdEverything() {
        adapter.gameplayInput.setKeyboard(GameplayControls(jump: true))
        adapter.heldInput.setPaintHeld(true, cell: cell)
        adapter.heldInput.setCastHeld(true)
        adapter.heldInput.setBrushRadius(7)
        adapter.castAim = cell
        adapter.selectedMaterial = .water
        adapter.explosionBrushSelected = true
    }
}
