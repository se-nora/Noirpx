import XCTest
import GamePersistence
@testable import GamePresentation

/// Tests for title screen HUD layout: Continue button hit region,
/// slot metadata text presence and positioning.
final class TitleScreenLayoutTests: XCTestCase {

    private func baseState(
        continueEnabled: Bool = false,
        saveSlots: [SaveSlotMetadata] = [],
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
            brushRadius: 1,
            isCasting: false,
            hoveredMaterialName: nil,
            hudVisible: true,
            controls: .keyboard,
            overlays: DisplayOverlayVisibility(stats: false, help: false, crafting: false, map: false),
            worldMap: nil,
            craftingOpen: false,
            wandEditOpen: false,
            worldMapOpen: false,
            hoverLabel: nil,
            touchControls: false,
            sanctuaryState: .notInSanctuary,
            pauseOpen: false,
            titleScreen: true,
            continueEnabled: continueEnabled,
            versionString: "v0.69.0",
            saveSlots: saveSlots,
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

    private func makeSlot(
        slotIndex: Int = 1,
        level: Int = 3,
        biomeName: String = "caverns",
        depthY: Int = 150,
        runGold: Int = 500,
        playTimeTicks: UInt64 = 36000
    ) -> SaveSlotMetadata {
        SaveSlotMetadata(
            slotIndex: slotIndex,
            seed: 42,
            level: level,
            biomeName: biomeName,
            depthY: depthY,
            runGold: runGold,
            playTimeTicks: playTimeTicks,
            saveDate: Date(),
            formatVersion: 1,
            fileSize: 100
        )
    }

    // MARK: - Continue hit region present iff continueEnabled

    func testContinueHitRegionPresentWhenEnabled() {
        let state = baseState(continueEnabled: true)
        let list = HUDLayout.titleScreen(width: 480, height: 270, state: state)

        let continueHitRegions = list.items.compactMap { item -> (DisplayRect, DisplayActionTag)? in
            if case .hitRegion(let rect, let tag) = item, tag == .titleContinue { return (rect, tag) }
            return nil
        }
        XCTAssertEqual(continueHitRegions.count, 1, "Continue hit region present when continueEnabled == true")
    }

    func testContinueHitRegionAbsentWhenDisabled() {
        let state = baseState(continueEnabled: false)
        let list = HUDLayout.titleScreen(width: 480, height: 270, state: state)

        let continueHitRegions = list.items.compactMap { item -> (DisplayRect, DisplayActionTag)? in
            if case .hitRegion(let rect, let tag) = item, tag == .titleContinue { return (rect, tag) }
            return nil
        }
        XCTAssertTrue(continueHitRegions.isEmpty, "Continue hit region absent when continueEnabled == false")
    }

    func testHitTestAtContinueCenterReturnsTagWhenEnabled() {
        let state = baseState(continueEnabled: true)
        let list = HUDLayout.titleScreen(width: 480, height: 270, state: state)

        let hitRegions = list.items.compactMap { item -> (DisplayRect, DisplayActionTag)? in
            if case .hitRegion(let rect, let tag) = item, tag == .titleContinue { return (rect, tag) }
            return nil
        }
        XCTAssertEqual(hitRegions.count, 1)
        let rect = hitRegions[0].0
        let cx = rect.x + rect.width / 2
        let cy = rect.y + rect.height / 2
        let tag = list.hitTest(x: cx, y: cy) as DisplayActionTag?
        XCTAssertEqual(tag, .titleContinue, "hitTest at Continue center returns .titleContinue when enabled")
    }

    func testHitTestAtContinueCenterReturnsNilWhenDisabled() {
        let state = baseState(continueEnabled: false)
        let list = HUDLayout.titleScreen(width: 480, height: 270, state: state)

        // The Continue button would be at the vertical center band
        let centerX = 240
        let centerY = 135
        let tag = list.hitTest(x: centerX, y: centerY)
        XCTAssertNil(tag, "hitTest at Continue center returns nil when disabled")
    }

    // MARK: - Slot metadata text present iff saveSlots non-empty

    func testSlotMetadataTextPresentWhenSaveSlotsNonEmpty() {
        let slots = [makeSlot()]
        let state = baseState(continueEnabled: true, saveSlots: slots)
        let list = HUDLayout.titleScreen(width: 480, height: 270, state: state)

        // Find text items containing slot metadata (level, biome, depth, gold, playtime)
        let metadataTexts = list.items.compactMap { item -> String? in
            if case .text(let rect, let runs, _) = item,
               let first = runs.first,
               first.text.contains("Level") && first.text.contains("Gold") {
                return first.text
            }
            return nil
        }
        XCTAssertEqual(metadataTexts.count, 1, "Exactly one metadata text item when saveSlots non-empty")
        XCTAssertTrue(metadataTexts[0].contains("Level 3"))
        XCTAssertTrue(metadataTexts[0].contains("caverns"))
        XCTAssertTrue(metadataTexts[0].contains("Depth 150"))
        XCTAssertTrue(metadataTexts[0].contains("Gold 500"))
    }

    func testSlotMetadataTextAbsentWhenSaveSlotsEmpty() {
        let state = baseState(continueEnabled: true, saveSlots: [])
        let list = HUDLayout.titleScreen(width: 480, height: 270, state: state)

        let metadataTexts = list.items.compactMap { item -> String? in
            if case .text(let rect, let runs, _) = item,
               let first = runs.first,
               first.text.contains("Level") && first.text.contains("Gold") {
                return first.text
            }
            return nil
        }
        XCTAssertTrue(metadataTexts.isEmpty, "No metadata text when saveSlots empty")
    }

    func testSlotMetadataTextAbsentWhenContinueDisabled() {
        let slots = [makeSlot()]
        let state = baseState(continueEnabled: false, saveSlots: slots)
        let list = HUDLayout.titleScreen(width: 480, height: 270, state: state)

        let metadataTexts = list.items.compactMap { item -> String? in
            if case .text(let rect, let runs, _) = item,
               let first = runs.first,
               first.text.contains("Level") && first.text.contains("Gold") {
                return first.text
            }
            return nil
        }
        XCTAssertTrue(metadataTexts.isEmpty, "No metadata text when continueEnabled == false even if saveSlots non-empty")
    }

    // MARK: - Metadata below button, not overlapping

    func testMetadataBelowContinueButtonNotOverlapping() {
        let slots = [makeSlot()]
        let state = baseState(continueEnabled: true, saveSlots: slots)
        let list = HUDLayout.titleScreen(width: 480, height: 270, state: state)

        // Find Continue button hit region
        let continueRegions = list.items.compactMap { item -> DisplayRect? in
            if case .hitRegion(let rect, let tag) = item, tag == .titleContinue { return rect }
            return nil
        }
        XCTAssertEqual(continueRegions.count, 1)
        let continueRect = continueRegions[0]

        // Find metadata text rect
        let metadataItems = list.items.compactMap { item -> (DisplayRect, String)? in
            if case .text(let rect, let runs, _) = item,
               let first = runs.first,
               first.text.contains("Level") && first.text.contains("Gold") {
                return (rect, first.text)
            }
            return nil
        }
        XCTAssertEqual(metadataItems.count, 1)
        let metadataRect = metadataItems[0].0

        // Metadata should be at or below the button bottom (no overlap)
        XCTAssertGreaterThanOrEqual(metadataRect.y, continueRect.y + continueRect.height,
                                    "Metadata text y (\(metadataRect.y)) should be at or below Continue button bottom (\(continueRect.y + continueRect.height))")

        // Metadata should not overlap with button
        let metadataBottom = metadataRect.y + metadataRect.height
        XCTAssertLessThanOrEqual(metadataRect.y, metadataBottom) // sanity
        // The vertical gap should be non-negative (buttonHeight spacing places it exactly at button bottom)
        XCTAssertGreaterThanOrEqual(metadataRect.y - (continueRect.y + continueRect.height), 0,
                                    "Metadata should not overlap button")
    }

    func testMetadataPositionIndependentOfViewportSize() {
        let slots = [makeSlot()]
        let sizes = [(320, 180), (480, 270), (640, 360), (1920, 1080)]

        for (w, h) in sizes {
            let state = baseState(continueEnabled: true, saveSlots: slots, viewportWidth: w, viewportHeight: h)
            let list = HUDLayout.titleScreen(width: w, height: h, state: state)

            let continueRegions = list.items.compactMap { item -> DisplayRect? in
                if case .hitRegion(let rect, let tag) = item, tag == .titleContinue { return rect }
                return nil
            }
            let metadataItems = list.items.compactMap { item -> (DisplayRect, String)? in
                if case .text(let rect, let runs, _) = item,
                   let first = runs.first,
                   first.text.contains("Level") && first.text.contains("Gold") {
                    return (rect, first.text)
                }
                return nil
            }

            XCTAssertEqual(continueRegions.count, 1, "Continue button at \(w)x\(h)")
            XCTAssertEqual(metadataItems.count, 1, "Metadata at \(w)x\(h)")

            let continueRect = continueRegions[0]
            let metadataRect = metadataItems[0].0

            XCTAssertGreaterThanOrEqual(metadataRect.y, continueRect.y + continueRect.height,
                                 "Metadata at or below button at \(w)x\(h)")
        }
    }
}
