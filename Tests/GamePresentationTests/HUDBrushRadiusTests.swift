import XCTest
@testable import GamePresentation
import SimulationCore

/// Tests that the HUD pill text includes the brush radius when > 1.
final class HUDBrushRadiusTests: XCTestCase {

    private func makeState(brushRadius: Int = 1, selectedMaterial: Material = .sand, isCasting: Bool = false) -> DisplayListState {
        DisplayListState(
            version: "0.70.0",
            worldKind: .cave,
            seed: 42,
            worldWidth: 256,
            worldHeight: 128,
            tick: 100,
            outcome: .playing,
            selectedMaterial: selectedMaterial,
            brushRadius: brushRadius,
            isCasting: isCasting,
            hudVisible: true,
            overlays: DisplayOverlayVisibility(stats: false, help: false, crafting: false)
        )
    }

    func testRadius1ShowsNoRadiusSuffix() {
        let state = makeState(brushRadius: 1, selectedMaterial: .sand)
        let list = HUDLayout.gameUI(width: 480, height: 270, state: state)
        // Find the bottom material pill text
        let pillTexts = list.items.compactMap { item -> String? in
            if case .text(_, let runs, _) = item {
                return runs.map { $0.text }.joined()
            }
            return nil
        }.joined(separator: " ")
        // Should contain "Sand" but NOT "R1"
        XCTAssertTrue(pillTexts.contains("Sand"))
        XCTAssertFalse(pillTexts.contains("R1"), "radius 1 must not show R suffix")
    }

    func testRadius3ShowsR3Suffix() {
        let state = makeState(brushRadius: 3, selectedMaterial: .sand)
        let list = HUDLayout.gameUI(width: 480, height: 270, state: state)
        let pillTexts = list.items.compactMap { item -> String? in
            if case .text(_, let runs, _) = item {
                return runs.map { $0.text }.joined()
            }
            return nil
        }.joined(separator: " ")
        XCTAssertTrue(pillTexts.contains("Sand R3"), "radius 3 must show 'R3' after material name")
    }

    func testEraseRadius3ShowsEraseR3() {
        let state = makeState(brushRadius: 3, selectedMaterial: .empty)
        let list = HUDLayout.gameUI(width: 480, height: 270, state: state)
        let pillTexts = list.items.compactMap { item -> String? in
            if case .text(_, let runs, _) = item {
                return runs.map { $0.text }.joined()
            }
            return nil
        }.joined(separator: " ")
        XCTAssertTrue(pillTexts.contains("Erase R3"), "erase at radius 3 must show 'Erase R3'")
    }

    func testCastingShowsRadiusAndCastingSuffix() {
        let state = makeState(brushRadius: 2, selectedMaterial: .water, isCasting: true)
        let list = HUDLayout.gameUI(width: 480, height: 270, state: state)
        let pillTexts = list.items.compactMap { item -> String? in
            if case .text(_, let runs, _) = item {
                return runs.map { $0.text }.joined()
            }
            return nil
        }.joined(separator: " ")
        XCTAssertTrue(pillTexts.contains("Water R2"), "casting state must still show radius")
        XCTAssertTrue(pillTexts.contains("(casting)"), "casting suffix must remain")
    }
}