import XCTest
@testable import GamePresentation
import SimulationCore

/// The volume sliders' position-to-percent mapping, which the macOS and iOS
/// presses and drags share.
final class SliderHitTestTests: XCTestCase {

    /// A 300 px track at x 100 with a 24 px thumb: its centre travels 112...388.
    private func sliders(progress: Int) -> [DisplayActionTag] {
        [.adjustMasterVolume(trackX: 100, trackY: 200, trackW: 300, trackH: 8, thumbSize: 24, progress: progress),
         .adjustSfxVolume(trackX: 100, trackY: 200, trackW: 300, trackH: 8, thumbSize: 24, progress: progress),
         .adjustMusicVolume(trackX: 100, trackY: 200, trackW: 300, trackH: 8, thumbSize: 24, progress: progress)]
    }

    func testSliderTagAtListXMapsTheTrackToPercent() {
        let positions = [(-500, 0), (100, 0), (112, 0), (181, 25), (250, 50), (319, 75), (388, 100), (400, 100), (900, 100)]
        for (x, percent) in positions {
            for (pressed, expected) in zip(sliders(progress: 40), sliders(progress: percent)) {
                XCTAssertEqual(pressed.sliderTag(atListX: x), expected, "x \(x)")
            }
        }
        XCTAssertNil(DisplayActionTag.settingsToggleMute.sliderTag(atListX: 250))
        XCTAssertEqual(DisplayActionTag.computeSliderProgress(listX: 110, trackX: 100, trackW: 24, thumbSize: 24), 0)
    }

    func testATrackNoWiderThanItsThumbKeepsItsProgress() {
        let narrow = DisplayActionTag.adjustMasterVolume(trackX: 100, trackY: 200, trackW: 24, trackH: 8, thumbSize: 24, progress: 40)
        for x in [0, 112, 900] {
            XCTAssertEqual(narrow.sliderTag(atListX: x), narrow, "x \(x)")
        }
    }

    func testHitTestsSetProgressFromThePosition() {
        let rect = DisplayRect(x: 100, y: 190, width: 300, height: 28)
        let stored = sliders(progress: 40)[0]
        var registry = HitRectRegistry()
        registry.register(rect: rect, tag: stored)
        var list = DisplayList(width: 480, height: 270)
        list.append(.hitRegion(rect: rect, actionTag: stored))

        XCTAssertEqual(registry.hitTest(x: 181, y: 200), sliders(progress: 25)[0])
        XCTAssertEqual(list.hitTest(x: 181, y: 200), sliders(progress: 25)[0])
    }

    func testSettingsShowEveryPercentThatWasSet() {
        for percent in 0...100 {
            let volume = Float(percent) / 100
            let state = DisplayListState(
                version: "0.44.0", worldKind: .cave, seed: 42, worldWidth: 256, worldHeight: 128,
                position: CellPosition(x: 40, y: 60), tick: 100, outcome: .playing,
                health: 2, maxHealth: 3, energy: 2, maxEnergy: 3, selectedMaterial: .sand,
                wand: Wand(slots: [Spell(blueprint: .placeholder), nil, nil, nil]),
                manaPool: ManaPool(startingMana: 80), showCraftingGrid: false, craftingAllowed: false,
                craftingGrid: CraftingGrid(), pauseOpen: false, settingsOpen: true, settingsTab: .audio,
                masterVolume: volume, sfxVolume: volume, musicVolume: volume, isMuted: false)
            let items = HUDLayout.settingsScreen(width: 480, height: 270, state: state).items

            let labels = items.flatMap { item -> [String] in
                if case .text(_, let runs, _) = item { return runs.map(\.text) }
                return []
            }
            XCTAssertEqual(labels.filter { $0 == "\(percent)%" }.count, 3, "labels at \(percent)%")
            let tags = items.compactMap(\.actionTag).filter(\.isSliderDrag)
            XCTAssertEqual(tags.map { $0.jsonString.hasSuffix(",\(percent)") }, [true, true, true], "tags at \(percent)%")
        }
    }
}
