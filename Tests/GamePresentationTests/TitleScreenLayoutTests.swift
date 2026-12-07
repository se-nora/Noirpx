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

    func testHitTestAtContinueCenterReturnsNilWhenDisabled() throws {
        // Continue sits at the same place enabled or not; take its rect from the enabled layout.
        let enabled = HUDLayout.titleScreen(width: 480, height: 270,
                                            state: baseState(saveSlotStatuses: [.occupied(makeSlot()), .empty, .empty]))
        let continueRect = try XCTUnwrap(continueRegions(enabled).first)
        let list = HUDLayout.titleScreen(width: 480, height: 270, state: baseState())

        let centerX = continueRect.x + continueRect.width / 2
        let centerY = continueRect.y + continueRect.height / 2
        let tag = list.hitTest(x: centerX, y: centerY)
        XCTAssertNil(tag, "hitTest at Continue center returns nil when disabled")
    }

    // MARK: - Sandbox button and the full button stack across canvases

    /// Every title button (including the disabled Continue) stays inside the
    /// canvas, no two overlap, every label fits its button, and Sandbox is
    /// present: the window-size matrix plus phone portrait and landscape, with
    /// Continue enabled and disabled.
    func testTitleButtonsFitWithSandboxAcrossCanvases() throws {
        var drawables: [(Int, Int)] = []
        for drawableHeight in [450, 612, 900, 1224, 2000, 2880] {
            for aspect in [(16, 9), (4, 3), (21, 9)] {
                drawables.append((drawableHeight * aspect.0 / aspect.1, drawableHeight))
            }
        }
        drawables += [(1179, 2556), (2556, 1179), (750, 1334), (1334, 750)]

        for (drawableWidth, drawableHeight) in drawables {
            let canvas = try XCTUnwrap(HUDCanvas(destinationWidth: drawableWidth, destinationHeight: drawableHeight))
            for continueEnabled in [false, true] {
                let context = "\(drawableWidth)x\(drawableHeight) canvas \(canvas.width)x\(canvas.height) continue \(continueEnabled)"
                let statuses: [SaveSlotStatus] = continueEnabled ? [.occupied(makeSlot()), .empty, .empty] : SaveSlotStatus.allEmpty
                let state = baseState(saveSlotStatuses: statuses,
                                      viewportWidth: canvas.width, viewportHeight: canvas.height)
                let list = HUDLayout.titleScreen(width: canvas.width, height: canvas.height, state: state)

                // Buttons: each roundRect, followed by its stroke, label, and (when enabled) hit region.
                var buttons: [DisplayRect] = []
                for (index, item) in list.items.enumerated() {
                    guard case .roundRect(let rect, _, _) = item else { continue }
                    buttons.append(rect)
                    guard case .text(let labelRect, let runs, _)? = list.items.dropFirst(index + 2).first else {
                        XCTFail("button without a label: \(context)")
                        continue
                    }
                    let label = runs.map(\.text).joined()
                    XCTAssertLessThanOrEqual(BitmapFont.textWidth(label), rect.width, "\(label) fits: \(context)")
                    XCTAssertGreaterThanOrEqual(labelRect.x, rect.x, "\(label) inside its button: \(context)")
                    XCTAssertLessThanOrEqual(labelRect.x + labelRect.width, rect.x + rect.width,
                                             "\(label) inside its button: \(context)")
                }
                #if os(macOS)
                XCTAssertEqual(buttons.count, 7, context)
                #else
                XCTAssertEqual(buttons.count, 6, context)
                #endif
                XCTAssertTrue(list.actionTags().contains(.titleSandbox), "Sandbox present: \(context)")
                for rect in buttons {
                    XCTAssertTrue(rect.x >= 0 && rect.y >= 0 && rect.x + rect.width <= canvas.width
                                  && rect.y + rect.height <= canvas.height, "\(rect) inside: \(context)")
                }
                for (index, a) in buttons.enumerated() {
                    for b in buttons[(index + 1)...] {
                        XCTAssertFalse(overlaps(a, b), "\(a) overlaps \(b): \(context)")
                    }
                }
            }
        }
    }

    private func overlaps(_ a: DisplayRect, _ b: DisplayRect) -> Bool {
        a.x < b.x + b.width && b.x < a.x + a.width && a.y < b.y + b.height && b.y < a.y + a.height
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
