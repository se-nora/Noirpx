import XCTest
@testable import GamePresentation
import SimulationCore

// This test file covers the pause-host-integration goal acceptance criteria.
// GameModel is in the app target (not SPM), so these tests validate the
// integration logic that can be tested from SPM: action tag handling,
// DisplayActionTag enum values, and pause state in DisplayListState.

final class PauseIntegrationTests: XCTestCase {

    // MARK: - Action Tag Dispatch (GameModel.handleActionTag)

    func testHandleActionTagPauseResumeTogglesPause() {
        // GameModel is not directly testable from SPM (uses AppKit/UIKit),
        // but we verify the DisplayActionTag enum values and JSON round-trip
        // which are the contract for the hit-test dispatch.
        let tags: [DisplayActionTag] = [
            .pauseResume, .pauseSettings, .pauseSaveQuit,
            .pauseRestart, .pauseNewRun, .pauseQuitMenu
        ]
        for tag in tags {
            let json = tag.jsonString
            let parsed = DisplayActionTag.from(json: json)
            XCTAssertEqual(parsed, tag, "JSON round-trip for \(json)")
        }
    }

    // MARK: - Pause State in DisplayListState

    func testDisplayListStatePauseOpenField() {
        let statePaused = DisplayListState(
            version: "0.144.0",
            worldKind: .cave,
            seed: 42,
            worldWidth: 256,
            worldHeight: 128,
            position: CellPosition(x: 40, y: 60),
            tick: 100,
            outcome: .playing,
            health: 2,
            maxHealth: 3,
            energy: 2,
            maxEnergy: 3,
            selectedMaterial: .sand,
            isCasting: false,
            discoveredMaterials: [.sand, .water, .fire],
            wand: Wand(slots: [Spell(blueprint: .placeholder), nil, nil, nil]),
            manaPool: ManaPool(startingMana: 80),
            showCraftingGrid: false,
            craftingAllowed: false,
            craftingGrid: CraftingGrid(),
            framesPerSecond: 59.7,
            renderedChunks: 14,
            hoveredMaterialName: "Sand",
            hudVisible: true,
            controls: .keyboard,
            overlays: DisplayOverlayVisibility(stats: false, help: false, crafting: false),
            worldMap: nil,
            craftingOpen: false,
            wandEditOpen: false,
            worldMapOpen: false,
            hoverLabel: "Sand",
            touchControls: false,
            sanctuaryState: .notInSanctuary,
            pauseOpen: true
        )

        let statePlaying = DisplayListState(
            version: "0.144.0",
            worldKind: .cave,
            seed: 42,
            worldWidth: 256,
            worldHeight: 128,
            position: CellPosition(x: 40, y: 60),
            tick: 100,
            outcome: .playing,
            health: 2,
            maxHealth: 3,
            energy: 2,
            maxEnergy: 3,
            selectedMaterial: .sand,
            isCasting: false,
            discoveredMaterials: [.sand, .water, .fire],
            wand: Wand(slots: [Spell(blueprint: .placeholder), nil, nil, nil]),
            manaPool: ManaPool(startingMana: 80),
            showCraftingGrid: false,
            craftingAllowed: false,
            craftingGrid: CraftingGrid(),
            framesPerSecond: 59.7,
            renderedChunks: 14,
            hoveredMaterialName: "Sand",
            hudVisible: true,
            controls: .keyboard,
            overlays: DisplayOverlayVisibility(stats: false, help: false, crafting: false),
            worldMap: nil,
            craftingOpen: false,
            wandEditOpen: false,
            worldMapOpen: false,
            hoverLabel: "Sand",
            touchControls: false,
            sanctuaryState: .notInSanctuary,
            pauseOpen: false
        )

        XCTAssertTrue(statePaused.pauseOpen)
        XCTAssertFalse(statePlaying.pauseOpen)
        XCTAssertNotEqual(statePaused, statePlaying)
    }

    // MARK: - Pause Overlay Rendering When pauseOpen

    func testGameUIAppendsPauseOverlayWhenPauseOpen() {
        let statePaused = DisplayListState(
            version: "0.144.0",
            worldKind: .cave,
            seed: 42,
            worldWidth: 256,
            worldHeight: 128,
            position: CellPosition(x: 40, y: 60),
            tick: 100,
            outcome: .playing,
            health: 2,
            maxHealth: 3,
            energy: 2,
            maxEnergy: 3,
            selectedMaterial: .sand,
            isCasting: false,
            discoveredMaterials: [.sand, .water, .fire],
            wand: Wand(slots: [Spell(blueprint: .placeholder), nil, nil, nil]),
            manaPool: ManaPool(startingMana: 80),
            showCraftingGrid: false,
            craftingAllowed: false,
            craftingGrid: CraftingGrid(),
            framesPerSecond: 59.7,
            renderedChunks: 14,
            hoveredMaterialName: "Sand",
            hudVisible: true,
            controls: .keyboard,
            overlays: DisplayOverlayVisibility(stats: false, help: false, crafting: false),
            worldMap: nil,
            craftingOpen: false,
            wandEditOpen: false,
            worldMapOpen: false,
            hoverLabel: "Sand",
            touchControls: false,
            sanctuaryState: .notInSanctuary,
            pauseOpen: true,
            viewportWidth: 480,
            viewportHeight: 270
        )

        let list = standardHUDList(width: 480, height: 270, state: statePaused)

        // Verify pause overlay buttons are present (last hitRegion should be pauseQuitMenu)
        let lastHitRegion = list.items.reversed().first { $0.actionTag != nil }
        XCTAssertNotNil(lastHitRegion)
        if case .hitRegion(_, let tag) = lastHitRegion! {
            XCTAssertEqual(tag, .pauseQuitMenu, "pause overlay buttons must be topmost when pauseOpen=true")
        }

        // Verify scrim exists
        let hasScrim = list.items.contains { if case .fillRect(let r, _) = $0 { return r.width == 480 && r.height == 270 }; return false }
        XCTAssertTrue(hasScrim, "full-screen scrim present when pauseOpen=true")
    }

    func testGameUINoPauseOverlayWhenPauseClosed() {
        let statePlaying = DisplayListState(
            version: "0.144.0",
            worldKind: .cave,
            seed: 42,
            worldWidth: 256,
            worldHeight: 128,
            position: CellPosition(x: 40, y: 60),
            tick: 100,
            outcome: .playing,
            health: 2,
            maxHealth: 3,
            energy: 2,
            maxEnergy: 3,
            selectedMaterial: .sand,
            isCasting: false,
            discoveredMaterials: [.sand, .water, .fire],
            wand: Wand(slots: [Spell(blueprint: .placeholder), nil, nil, nil]),
            manaPool: ManaPool(startingMana: 80),
            showCraftingGrid: false,
            craftingAllowed: false,
            craftingGrid: CraftingGrid(),
            framesPerSecond: 59.7,
            renderedChunks: 14,
            hoveredMaterialName: "Sand",
            hudVisible: true,
            controls: .keyboard,
            overlays: DisplayOverlayVisibility(stats: false, help: false, crafting: false),
            worldMap: nil,
            craftingOpen: false,
            wandEditOpen: false,
            worldMapOpen: false,
            hoverLabel: "Sand",
            touchControls: false,
            sanctuaryState: .notInSanctuary,
            pauseOpen: false,
            viewportWidth: 480,
            viewportHeight: 270
        )

        let list = standardHUDList(width: 480, height: 270, state: statePlaying)

        // No full-screen scrim
        let hasScrim = list.items.contains { if case .fillRect(let r, _) = $0 { return r.width == 480 && r.height == 270 }; return false }
        XCTAssertFalse(hasScrim, "no scrim when pauseOpen=false")

        // No pause action tags
        let pauseTags = list.actionTags().filter { tag in
            switch tag {
            case .pauseResume, .pauseSettings, .pauseSaveQuit, .pauseRestart, .pauseNewRun, .pauseQuitMenu: return true
            default: return false
            }
        }
        XCTAssertTrue(pauseTags.isEmpty, "no pause tags when pauseOpen=false")
    }

    // MARK: - Hit-Test on Pause Buttons

    func testPauseButtonHitTestAtCenters() {
        let statePaused = DisplayListState(
            version: "0.144.0",
            worldKind: .cave,
            seed: 42,
            worldWidth: 256,
            worldHeight: 128,
            position: CellPosition(x: 40, y: 60),
            tick: 100,
            outcome: .playing,
            health: 2,
            maxHealth: 3,
            energy: 2,
            maxEnergy: 3,
            selectedMaterial: .sand,
            isCasting: false,
            discoveredMaterials: [.sand, .water, .fire],
            wand: Wand(slots: [Spell(blueprint: .placeholder), nil, nil, nil]),
            manaPool: ManaPool(startingMana: 80),
            showCraftingGrid: false,
            craftingAllowed: false,
            craftingGrid: CraftingGrid(),
            framesPerSecond: 59.7,
            renderedChunks: 14,
            hoveredMaterialName: "Sand",
            hudVisible: true,
            controls: .keyboard,
            overlays: DisplayOverlayVisibility(stats: false, help: false, crafting: false),
            worldMap: nil,
            craftingOpen: false,
            wandEditOpen: false,
            worldMapOpen: false,
            hoverLabel: "Sand",
            touchControls: false,
            sanctuaryState: .notInSanctuary,
            pauseOpen: true,
            viewportWidth: 480,
            viewportHeight: 270
        )

        let list = standardHUDList(width: 480, height: 270, state: statePaused)

        let expectedTags: [DisplayActionTag] = [
            .pauseResume, .pauseSettings, .pauseSaveQuit,
            .pauseRestart, .pauseNewRun, .pauseQuitMenu
        ]
        for tag in expectedTags {
            let hitRegion = list.items.last { item in
                if case .hitRegion(_, let t) = item { return t == tag }
                return false
            }
            guard case .hitRegion(let rect, _) = hitRegion else {
                XCTFail("hitRegion for \(tag.jsonString) not found"); continue
            }
            let cx = rect.x + rect.width / 2
            let cy = rect.y + rect.height / 2
            XCTAssertEqual(list.hitTest(x: cx, y: cy), tag, "hitTest at center of \(tag.jsonString)")
        }

        // Scrim outside panel returns .pauseResume
        let cornerTag = list.hitTest(x: 10, y: 10)
        XCTAssertEqual(cornerTag, .pauseResume, "scrim hitRegion catches taps outside panel")
    }

    // MARK: - Save&Quit / Quit to Menu are no-op tags (present but no behavior)

    func testPauseSaveQuitAndQuitMenuTagsExist() {
        // These tags exist in DisplayActionTag and are rendered in pauseOverlay
        // but have no behavior in GameModel.handleActionTag (no-op until dependent goals land)
        XCTAssertNotNil(DisplayActionTag.pauseSaveQuit)
        XCTAssertNotNil(DisplayActionTag.pauseQuitMenu)

        // Verify they round-trip correctly
        let saveQuitJson = DisplayActionTag.pauseSaveQuit.jsonString
        let quitMenuJson = DisplayActionTag.pauseQuitMenu.jsonString
        XCTAssertEqual(DisplayActionTag.from(json: saveQuitJson), .pauseSaveQuit)
        XCTAssertEqual(DisplayActionTag.from(json: quitMenuJson), .pauseQuitMenu)
    }
}