import XCTest
@testable import GamePresentation
import SimulationCore

/// Regression: every hit on a volume slider set the volume to 0.
final class SliderTrackHitRegressionTests: XCTestCase {

    func testAHitThreeQuartersAlongEachDrawnTrackDoesNotYieldVolumeZero() {
        let state = DisplayListState(
            version: "0.44.0", worldKind: .cave, seed: 42, worldWidth: 256, worldHeight: 128,
            position: CellPosition(x: 40, y: 60), tick: 100, outcome: .playing,
            health: 2, maxHealth: 3, energy: 2, maxEnergy: 3, selectedMaterial: .sand,
            wand: Wand(slots: [Spell(blueprint: .placeholder), nil, nil, nil]),
            manaPool: ManaPool(startingMana: 80), showCraftingGrid: false, craftingAllowed: false,
            craftingGrid: CraftingGrid(), pauseOpen: false, settingsOpen: true, settingsTab: .audio,
            masterVolume: 0.5, sfxVolume: 0.5, musicVolume: 0.5, isMuted: false)
        let list = HUDLayout.settingsScreen(width: 480, height: 270, state: state)

        // The outline of each 8 px high track, as drawn.
        let tracks = list.items.compactMap { item -> DisplayRect? in
            if case .strokeRect(let rect, _, _) = item, rect.height == 8 { return rect }
            return nil
        }
        XCTAssertEqual(tracks.count, 3)

        for (slider, track) in zip(["Master", "SFX", "Music"], tracks) {
            let tag = list.hitTest(x: track.x + track.width * 3 / 4, y: track.y + track.height / 2)
            // A volume tag's JSON ends in its percentage.
            let percent = tag?.jsonString.split(whereSeparator: { $0 == ":" || $0 == "," }).last.flatMap { Int($0) }
            XCTAssertNotEqual(percent, 0, "\(slider): \(tag?.jsonString ?? "no hit")")
            XCTAssertEqual(Double(percent ?? -1), 76, accuracy: 6, "\(slider): \(tag?.jsonString ?? "no hit")")
        }
    }
}
