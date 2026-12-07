import XCTest
import GamePersistence
@testable import GamePresentation

/// Tests for title screen HUD layout: Continue hit region (enabled unless every
/// save slot is empty) and the title staying inert behind an open slot picker.
final class TitleScreenLayoutTests: XCTestCase {

    private func baseState(
        saveSlotStatuses: [SaveSlotStatus] = SaveSlotStatus.allEmpty,
        slotPicker: SlotPickerMode? = nil,
        statusError: String? = nil,
        viewportWidth: Int = 480,
        viewportHeight: Int = 270
    ) -> DisplayListState {
        DisplayListState(
            version: "v0.69.0",
            worldKind: .cave,
            seed: 42,
            worldWidth: 0,
            worldHeight: 0,
            tick: 0,
            selectedMaterial: .sand,
            worldMap: nil,
            statusError: statusError,
            worldMapOpen: false,
            hoverLabel: nil,
            touchControls: false,
            sanctuaryState: .notInSanctuary,
            pauseOpen: false,
            titleScreen: true,
            versionString: "v0.69.0",
            saveSlotStatuses: saveSlotStatuses,
            slotPicker: slotPicker,
            seedEntryOpen: false,
            seedEntryValue: "",
            pendingRunModifiers: .none,
            settingsOpen: false,
            settingsTab: .audio,
            masterVolume: 1.0,
            sfxVolume: 1.0,
            musicVolume: 1.0,
            isMuted: false,
            textScale: 1.0,
            reducedMotion: false,
            highContrast: false,
            colorblindMode: "none",
            viewportWidth: viewportWidth,
            viewportHeight: viewportHeight
        )
    }

    private func makeSlot(slotIndex: Int = 1) -> SaveSlotMetadata {
        SaveSlotMetadata(
            slotIndex: slotIndex,
            seed: 42,
            level: 3,
            biomeName: "caverns",
            depthY: 150,
            runGold: 500,
            playTimeTicks: 36000,
            saveDate: Date(timeIntervalSince1970: 1_765_000_000),
            formatVersion: 1,
            fileSize: 100
        )
    }

    private func continueRegions(_ list: DisplayList) -> [DisplayRect] {
        list.items.compactMap { item -> DisplayRect? in
            if case .hitRegion(let rect, let tag) = item, tag == .titleContinue { return rect }
            return nil
        }
    }

    /// The title screen, rasterized at the HUD canvas for a range of window
    /// sizes, fills exactly that canvas and keeps every button on screen.
    func testTitleFitsHUDCanvasAcrossWindowSizes() throws {
        for drawableHeight in [450, 612, 900, 1224, 2000, 2880] {
            for aspect in [(16, 9), (4, 3), (21, 9)] {
                let drawableWidth = drawableHeight * aspect.0 / aspect.1
                let canvas = try XCTUnwrap(HUDCanvas(destinationWidth: drawableWidth, destinationHeight: drawableHeight))
                var ui = GameUI(outputHeight: canvas.height, designHeight: canvas.height)
                ui.addChild(TitleScreenComponent())
                let list = ui.displayList(state: baseState(viewportWidth: canvas.width, viewportHeight: canvas.height))
                XCTAssertEqual(list.width, canvas.width)
                XCTAssertEqual(list.height, canvas.height)
                let regions = list.items.compactMap { item -> DisplayRect? in
                    item.actionTag == nil ? nil : item.frame
                }
                XCTAssertGreaterThanOrEqual(regions.count, 4, "\(drawableWidth)x\(drawableHeight)")
                for rect in regions {
                    XCTAssertGreaterThanOrEqual(rect.y, 0)
                    XCTAssertLessThanOrEqual(rect.y + rect.height, canvas.height,
                                             "button off screen at \(drawableWidth)x\(drawableHeight)")
                    XCTAssertLessThanOrEqual(rect.x + rect.width, canvas.width)
                }
            }
        }
    }

    // MARK: - Continue enabled unless every slot is empty

    func testContinueHasNoHitRegionWhenAllSlotsEmpty() {
        let list = HUDLayout.titleScreen(width: 480, height: 270, state: baseState())
        XCTAssertTrue(continueRegions(list).isEmpty, "Continue disabled when every slot is empty")
    }

    func testContinueHasOneHitRegionWithOccupiedSlot() {
        let state = baseState(saveSlotStatuses: [.occupied(makeSlot()), .empty, .empty])
        XCTAssertTrue(state.continueEnabled)
        let list = HUDLayout.titleScreen(width: 480, height: 270, state: state)
        XCTAssertEqual(continueRegions(list).count, 1)
    }

    func testContinueHasOneHitRegionWithOnlyCorruptedSlot() {
        let state = baseState(saveSlotStatuses: [.corrupted, .empty, .empty])
        XCTAssertTrue(state.continueEnabled)
        let list = HUDLayout.titleScreen(width: 480, height: 270, state: state)
        XCTAssertEqual(continueRegions(list).count, 1)
    }

    func testHitTestAtContinueCenterReturnsTagWhenEnabled() {
        let state = baseState(saveSlotStatuses: [.occupied(makeSlot()), .empty, .empty])
        let list = HUDLayout.titleScreen(width: 480, height: 270, state: state)

        let regions = continueRegions(list)
        XCTAssertEqual(regions.count, 1)
        let rect = regions[0]
        let tag = list.hitTest(x: rect.x + rect.width / 2, y: rect.y + rect.height / 2)
        XCTAssertEqual(tag, .titleContinue, "hitTest at Continue center returns .titleContinue when enabled")
    }

    func testHitTestAtContinueCenterReturnsNilWhenDisabled() {
        let list = HUDLayout.titleScreen(width: 480, height: 270, state: baseState())

        // The Continue button would be at the vertical center band
        let tag = list.hitTest(x: 240, y: 135)
        XCTAssertNil(tag, "hitTest at Continue center returns nil when disabled")
    }

    // MARK: - No metadata line under Continue

    func testTitleShowsNoSlotMetadataText() {
        let state = baseState(saveSlotStatuses: [.occupied(makeSlot()), .empty, .empty])
        let list = HUDLayout.titleScreen(width: 480, height: 270, state: state)

        for item in list.items {
            guard case .text(_, let runs, _) = item else { continue }
            let text = runs.map(\.text).joined()
            XCTAssertFalse(text.contains("Level") && text.contains("Gold"), "slot metadata line on title: \(text)")
        }
    }

    // MARK: - Slot picker open

    func testOpenPickerRemovesAllTitleHitRegions() {
        let state = baseState(saveSlotStatuses: [.occupied(makeSlot()), .empty, .empty], slotPicker: .load)
        let list = HUDLayout.titleScreen(width: 480, height: 270, state: state)

        let regions = list.items.filter { $0.actionTag != nil }
        XCTAssertTrue(regions.isEmpty, "title emits no hit regions while the picker is open")
        XCTAssertTrue(list.items.contains { item in
            if case .text(_, let runs, _) = item { return runs.first?.text == "NOIRPX" }
            return false
        }, "logo still draws behind the picker")
    }

    func testOpenPickerKeepsStatusErrorLine() {
        let state = baseState(slotPicker: .load)
        let withError = baseState(slotPicker: .load, statusError: "Failed to load run from slot 1")
        let plain = HUDLayout.titleScreen(width: 480, height: 270, state: state)
        let list = HUDLayout.titleScreen(width: 480, height: 270, state: withError)

        func errorTexts(_ list: DisplayList) -> [String] {
            list.items.compactMap { item -> String? in
                if case .text(_, let runs, _) = item, let run = runs.first, run.color == HUDPanelStyle.error {
                    return run.text
                }
                return nil
            }
        }
        XCTAssertEqual(errorTexts(plain), [])
        XCTAssertEqual(errorTexts(list), ["Failed to load run from slot 1"])
    }
}
