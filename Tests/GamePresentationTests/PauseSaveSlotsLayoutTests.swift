import XCTest
import GamePersistence
@testable import GamePresentation
import SimulationCore

/// Save & Quit on the pause overlay, the save-mode slot picker over it, and the
/// overwrite confirmation dialog: content, layering, hit regions, and fit.
final class PauseSaveSlotsLayoutTests: XCTestCase {

    /// HUD canvas sizes (`HUDCanvas`) of the destinations the app runs in, as
    /// in `SlotPickerLayoutTests`.
    private static let canvases: [(name: String, destinationWidth: Int, destinationHeight: Int)] = [
        ("iPhone 16 portrait", 1179, 2556),
        ("iPhone 16 Pro Max portrait", 1320, 2868),
        ("iPhone SE portrait", 750, 1334),
        ("iPad portrait", 2048, 2732),
        ("iPhone 16 landscape", 2556, 1179),
        ("iPad landscape", 2732, 2048),
        ("macOS 1280x800 window", 2560, 1600),
        ("design 16:9", 800, 450),
        ("design 4:3", 600, 450),
    ]

    private static let fixedDate = Date(timeIntervalSince1970: 1_765_000_000)
    private static let grey = DisplayColor.rgba(120, 120, 120, 255)
    private static let normalSaveQuitTags: [DisplayActionTag] = [
        .pauseResume, .pauseResume, .pauseSettings, .pauseSaveQuit, .pauseRestart, .pauseNewRun, .pauseQuitMenu,
    ]

    private var occupied: SaveSlotMetadata {
        SaveSlotMetadata(
            slotIndex: 1, seed: 12345, level: 3, biomeName: "caverns", depthY: 150, runGold: 500,
            playTimeTicks: 36000, saveDate: Self.fixedDate, formatVersion: 1, fileSize: 100
        )
    }

    private var previewed: SaveSlotMetadata {
        var metadata = occupied
        metadata.health = 73
        metadata.maxHealth = 100
        metadata.wandSummary = "Firebolt +2"
        return metadata
    }

    private func state(
        width: Int = 480,
        height: Int = 270,
        picker: SlotPickerMode? = nil,
        confirmation: SlotConfirmation? = nil,
        statuses: [SaveSlotStatus]? = nil,
        titleScreen: Bool = false,
        pauseOpen: Bool = true,
        settingsOpen: Bool = false,
        runModifiers: RunModifiers = .none,
        inSanctuary: Bool = false,
        minimumTouchTarget: Int = 44,
        statusError: String? = nil
    ) -> DisplayListState {
        let inventory = SanctuaryShopInventory(spellOffers: [], wandOffer: nil, generationSeed: 42)
        return DisplayListState(
            version: "v0", worldKind: .cave, seed: 42, runModifiers: runModifiers,
            worldWidth: 1024, worldHeight: 512, tick: 0, outcome: .playing,
            selectedMaterial: .sand, statusError: statusError, minimumTouchTarget: minimumTouchTarget,
            sanctuaryState: inSanctuary ? .inSanctuary(SanctuaryVisit(
                level: 1, shopInventory: inventory, enteredAtTick: 0, perkChoice: .empty)) : nil,
            pauseOpen: pauseOpen, titleScreen: titleScreen, versionString: "v0",
            saveSlotStatuses: statuses ?? [.occupied(occupied), .corrupted, .empty],
            slotPicker: picker, slotConfirmation: confirmation,
            settingsOpen: settingsOpen,
            viewportWidth: width, viewportHeight: height
        )
    }

    private func texts(_ list: DisplayList) -> [(rect: DisplayRect, text: String, color: DisplayColor)] {
        list.items.compactMap { item in
            if case .text(let rect, let runs, _) = item {
                return (rect, runs.map(\.text).joined(), runs.first?.color ?? .rgba(0, 0, 0, 0))
            }
            return nil
        }
    }

    private func cardRects(_ list: DisplayList) -> [DisplayRect] {
        list.items.compactMap { item in
            if case .roundRect(let rect, _, _) = item, rect.height > 30 { return rect }
            return nil
        }
    }

    private func contains(_ outer: DisplayRect, _ inner: DisplayRect) -> Bool {
        inner.x >= outer.x && inner.y >= outer.y
            && inner.x + inner.width <= outer.x + outer.width
            && inner.y + inner.height <= outer.y + outer.height
    }

    private func overlaps(_ a: DisplayRect, _ b: DisplayRect) -> Bool {
        a.x < b.x + b.width && b.x < a.x + a.width && a.y < b.y + b.height && b.y < a.y + a.height
    }

    private func rect(of item: DisplayItem) -> DisplayRect? {
        switch item {
        case .fillRect(let rect, _), .strokeRect(let rect, _, _), .roundRect(let rect, _, _),
             .text(let rect, _, _), .hitRegion(let rect, _):
            return rect
        default:
            return nil
        }
    }

    private func standardUI(_ spec: (name: String, destinationWidth: Int, destinationHeight: Int)) throws -> (GameUI, HUDCanvas) {
        let canvas = try XCTUnwrap(HUDCanvas(destinationWidth: spec.destinationWidth,
                                             destinationHeight: spec.destinationHeight), spec.name)
        return (GameUI.standard(canvas: canvas), canvas)
    }

    private func roundRects(_ list: DisplayList) -> [DisplayRect] {
        list.items.compactMap { item in
            if case .roundRect(let rect, _, _) = item { return rect }
            return nil
        }
    }

    // MARK: - Save & Quit availability (pause overlay)

    func testNormalRunOffersExactlyOneSaveQuitRegion() {
        let list = HUDLayout.pauseOverlay(width: 480, height: 270, state: state())
        let tags = list.items.compactMap(\.actionTag)
        XCTAssertEqual(tags, Self.normalSaveQuitTags)
        XCTAssertEqual(tags.filter { $0 == .pauseSaveQuit }.count, 1)
        let label = texts(list).first { $0.text == "Save & Quit" }
        XCTAssertEqual(label?.color, .rgba(255, 255, 255, 255))
    }

    func testSanctuaryEnablesSaveQuitRegion() {
        let list = HUDLayout.pauseOverlay(width: 480, height: 270, state: state(inSanctuary: true))
        let tags = list.items.compactMap(\.actionTag)
        XCTAssertEqual(tags.filter { $0 == .pauseSaveQuit }.count, 1)
        XCTAssertEqual(tags, Self.normalSaveQuitTags)
        let label = texts(list).first { $0.text == "Save & Quit" }
        XCTAssertEqual(label?.color, .rgba(255, 255, 255, 255))
    }

    func testHardcoreGreysSaveQuitWithoutRegion() throws {
        let normal = HUDLayout.pauseOverlay(width: 480, height: 270, state: state())
        let expectedTags = Self.normalSaveQuitTags.filter { $0 != .pauseSaveQuit }
        let blocked: [(String, DisplayListState)] = [
            ("hardcore", state(runModifiers: .hardcore)),
            ("hardcore in sanctuary", state(runModifiers: .hardcore, inSanctuary: true)),
        ]
        for (name, blockedState) in blocked {
            let list = HUDLayout.pauseOverlay(width: 480, height: 270, state: blockedState)
            XCTAssertEqual(list.items.compactMap(\.actionTag), expectedTags, name)
            let label = try XCTUnwrap(texts(list).first { $0.text == "Save & Quit" }, name)
            XCTAssertEqual(label.color, Self.grey, name)
            XCTAssertEqual(roundRects(list), roundRects(normal), "\(name): the button keeps its place")
            for other in texts(list) where other.text != "Save & Quit" {
                XCTAssertNotEqual(other.color, Self.grey, "\(name): only Save & Quit is greyed (\(other.text))")
            }
        }
    }

    func testOtherRunModifiersKeepSaveQuitEnabled() {
        for modifiers in [RunModifiers.noSanctuary, .pacifist] {
            let list = HUDLayout.pauseOverlay(width: 480, height: 270, state: state(runModifiers: modifiers))
            XCTAssertEqual(list.items.compactMap(\.actionTag), Self.normalSaveQuitTags)
        }
    }

    // MARK: - Save-mode picker content

    func testSavePickerTagsAndThreeSelectableCards() {
        let list = HUDLayout.slotPicker(width: 480, height: 270, state: state(picker: .save))
        XCTAssertEqual(list.items.compactMap(\.actionTag),
                       [.hudPanel, .slotPickerSelect(1), .slotPickerSelect(2), .slotDeleteRequest(2),
                        .slotPickerSelect(3), .slotPickerClose])
        let filled = list.items.filter { item in
            if case .roundRect(_, let color, _) = item { return color == SlotPickerStyle.cardBackground }
            return false
        }
        XCTAssertEqual(filled.count, 3, "all three cards use the selectable card background")
    }

    func testSavePickerHeaderAndFirstItemsHaveNoScrim() throws {
        let list = HUDLayout.slotPicker(width: 480, height: 270, state: state(picker: .save))
        // The dim scrim comes from the pause overlay beneath, so the picker adds none.
        XCTAssertFalse(list.items.contains { if case .fillRect(let rect, _) = $0 { return rect.width == 480 } else { return false } })
        XCTAssertEqual(list.items[0], .hitRegion(rect: DisplayRect(x: 0, y: 0, width: 480, height: 270),
                                                 actionTag: .hudPanel))
        let header = try XCTUnwrap(texts(list).first { $0.text == "Choose a slot to save" })
        XCTAssertEqual(header.color, .rgba(255, 255, 255, 255))
        XCTAssertEqual(header.rect.x, (480 - header.rect.width) / 2, "header is centred")
        let cards = cardRects(list)
        XCTAssertLessThanOrEqual(header.rect.y + header.rect.height, try XCTUnwrap(cards.map(\.y).min()))
        XCTAssertFalse(texts(list).contains { $0.text == "NOIRPX" }, "no title header in save mode")
    }

    func testSavePickerShowsStatusErrorInHeaderLine() throws {
        for (width, height) in [(320, 240), (480, 270), (895, 511)] {
            let plain = state(width: width, height: height, picker: .save)
            let normalList = HUDLayout.slotPicker(width: width, height: height, state: plain)
            let normalHeader = try XCTUnwrap(texts(normalList).first { $0.text == "Choose a slot to save" })
            let failed = state(width: width, height: height, picker: .save, statusError: "Slot 3: could not delete the save")
            let list = HUDLayout.slotPicker(width: width, height: height, state: failed)
            let error = try XCTUnwrap(texts(list).first { $0.text == "Slot 3: could not delete the save" })
            XCTAssertEqual(error.color, HUDPanelStyle.error)
            XCTAssertEqual(error.rect.y, normalHeader.rect.y, "same line as the header")
            XCTAssertFalse(texts(list).contains { $0.text == "Choose a slot to save" })
            XCTAssertEqual(cardRects(list), cardRects(normalList), "frame unchanged")
        }
    }

    func testSavePickerCardContent() throws {
        let list = HUDLayout.slotPicker(width: 480, height: 270, state: state(picker: .save))
        let cards = cardRects(list)
        XCTAssertEqual(cards.count, 3)
        let allTexts = texts(list)
        func cardTexts(_ card: DisplayRect) -> [(text: String, color: DisplayColor)] {
            allTexts.filter { contains(card, $0.rect) }.map { ($0.text, $0.color) }
        }

        let first = cardTexts(cards[0]).map(\.text)
        XCTAssertTrue(first.contains("Seed 12345"), "\(first)")
        XCTAssertTrue(first.contains(SlotPickerStyle.dateText(Self.fixedDate)), "\(first)")

        let second = cardTexts(cards[1]).map(\.text)
        XCTAssertTrue(second.contains("Corrupted"), "\(second)")
        for word in ["Seed", "Level", "Gold", "Depth"] {
            XCTAssertFalse(second.contains { $0.contains(word) }, "corrupted card shows \(word): \(second)")
        }
        let badges = list.items.compactMap { item -> DisplayRect? in
            if case .fillRect(let rect, let color) = item, color == SlotPickerStyle.corruptedBadge { return rect }
            return nil
        }
        XCTAssertEqual(badges.count, 1)
        XCTAssertTrue(contains(cards[1], try XCTUnwrap(badges.first)))

        let third = cardTexts(cards[2])
        let empty = try XCTUnwrap(third.first { $0.text == "Empty" })
        XCTAssertEqual(empty.color, SlotPickerStyle.detail, "save mode keeps Empty readable")
    }

    func testSavePickerDrawsNothingOnTitleOrWithoutPause() {
        XCTAssertTrue(HUDLayout.slotPicker(width: 480, height: 270,
                                           state: state(picker: .save, titleScreen: true)).items.isEmpty)
        XCTAssertTrue(HUDLayout.slotPicker(width: 480, height: 270,
                                           state: state(picker: .save, pauseOpen: false)).items.isEmpty)
        XCTAssertTrue(HUDLayout.slotPicker(width: 480, height: 270,
                                           state: state(picker: .save, settingsOpen: true)).items.isEmpty)
        var list = DisplayList(width: 480, height: 270)
        var component = SlotPickerComponent()
        let provider = ScaledFrameProvider(scale: 1, outerPadding: 8, fontSize: 12, lineHeight: 14)
        component.renderScaled(into: &list, state: state(picker: .save, pauseOpen: false), provider: provider)
        component.renderScaled(into: &list, state: state(picker: .save, titleScreen: true), provider: provider)
        XCTAssertTrue(list.items.isEmpty)
    }

    func testSavePickerFitsEveryCanvasThroughStandardHUD() throws {
        for spec in Self.canvases {
            var (ui, canvas) = try standardUI(spec)
            let label = "\(spec.name) \(canvas.width)x\(canvas.height)"
            let canvasState = state(width: canvas.width, height: canvas.height, picker: .save)
            let list = ui.displayList(state: canvasState)

            for item in list.items {
                guard let itemRect = rect(of: item) else { continue }
                XCTAssertTrue(itemRect.x >= 0 && itemRect.y >= 0
                              && itemRect.x + itemRect.width <= canvas.width
                              && itemRect.y + itemRect.height <= canvas.height,
                              "\(label): \(item) leaves the canvas")
            }

            let pickerList = HUDLayout.slotPicker(width: canvas.width, height: canvas.height, state: canvasState)
            let regions = pickerList.items.compactMap { item -> (DisplayRect, DisplayActionTag)? in
                if case .hitRegion(let r, let tag) = item, tag != .hudPanel { return (r, tag) }
                return nil
            }
            XCTAssertEqual(regions.count, 5, label)
            for (index, first) in regions.enumerated() {
                for second in regions[(index + 1)...] {
                    let tags = Set([first.1, second.1])
                    if tags == [.slotPickerSelect(2), .slotDeleteRequest(2)] {
                        let select = first.1 == .slotPickerSelect(2) ? first.0 : second.0
                        let delete = first.1 == .slotDeleteRequest(2) ? first.0 : second.0
                        XCTAssertTrue(contains(select, delete), "\(label): Delete leaves its card")
                    } else {
                        XCTAssertFalse(overlaps(first.0, second.0), "\(label): \(first.1) overlaps \(second.1)")
                    }
                }
            }

            let cards = cardRects(pickerList)
            XCTAssertEqual(cards.count, 3, label)
            for (index, card) in cards.enumerated() {
                XCTAssertEqual(ui.hitTest(x: card.x + card.width / 2, y: card.y + card.height / 2),
                               .slotPickerSelect(index + 1), "\(label): card \(index + 1)")
            }
            let close = try XCTUnwrap(regions.last { $0.1 == .slotPickerClose }, label)
            XCTAssertEqual(ui.hitTest(x: close.0.x + close.0.width / 2, y: close.0.y + close.0.height / 2),
                           .slotPickerClose, label)

            let headerText = try XCTUnwrap(texts(pickerList).first { $0.text == "Choose a slot to save" }, label)
            XCTAssertLessThanOrEqual(headerText.rect.y + headerText.rect.height, try XCTUnwrap(cards.map(\.y).min()), label)
        }
    }

    // MARK: - Layering

    func testSavePickerBlocksPauseAndHudRegionsUnderneath() throws {
        let canvas = try XCTUnwrap(HUDCanvas(destinationWidth: 480, destinationHeight: 270, designHeight: 270))
        var ui = GameUI.standard(canvas: canvas)
        let list = ui.displayList(state: state(picker: .save))
        let tags = list.items.compactMap(\.actionTag)
        XCTAssertFalse(tags.contains { $0.jsonString.hasPrefix("pause") }, "\(tags)")
        XCTAssertEqual(ui.hitTest(x: 1, y: 1), .hudPanel)
        XCTAssertEqual(tags.filter { $0 == .slotPickerClose }.count, 1)

        // The pause panel is not drawn under the picker.
        XCTAssertFalse(texts(list).contains { $0.text == "PAUSED" })
    }

    func testPauseOverlayHasNoRegionsWhilePickerOrDialogOpen() {
        let confirmation = SlotConfirmation(kind: .overwrite, slot: 1)
        for open in [state(picker: .save), state(picker: .save, confirmation: confirmation)] {
            let list = HUDLayout.pauseOverlay(width: 480, height: 270, state: open)
            XCTAssertTrue(list.items.compactMap(\.actionTag).isEmpty)
            XCTAssertTrue(texts(list).isEmpty, "the picker owns the screen")
        }
    }

    // MARK: - Save picker chrome (scrim only under the picker)

    private let fullCanvasDim = { (width: Int, height: Int) in
        DisplayItem.fillRect(rect: DisplayRect(x: 0, y: 0, width: width, height: height), color: .rgba(0, 0, 0, 160))
    }

    func testPauseOverlayWithSavePickerOpenIsExactlyOneScrimFill() {
        let confirmation = SlotConfirmation(kind: .overwrite, slot: 1)
        for open in [state(picker: .save), state(picker: .save, confirmation: confirmation)] {
            let list = HUDLayout.pauseOverlay(width: 480, height: 270, state: open)
            XCTAssertEqual(list.items, [fullCanvasDim(480, 270)])
        }
    }

    func testPauseOverlayWithPickerClosedIsUnchanged() {
        // Panel, six buttons, labels and regions are all still produced.
        let list = HUDLayout.pauseOverlay(width: 480, height: 270, state: state())
        XCTAssertEqual(list.items.first, fullCanvasDim(480, 270))
        XCTAssertEqual(list.items.compactMap(\.actionTag), Self.normalSaveQuitTags)
        XCTAssertEqual(roundRects(list).count, 7, "panel plus six buttons")
        XCTAssertTrue(texts(list).contains { $0.text == "PAUSED" })
        XCTAssertEqual(texts(list).filter { $0.text != "PAUSED" }.map(\.text),
                       ["Resume", "Settings", "Save & Quit", "Restart", "New Run", "Quit to Menu"])
    }

    func testComposedSaveScreenHasOneDimAndOnlyPickerStrokes() throws {
        for (width, height) in [(480, 270), (800, 450)] {
            let canvasState = state(width: width, height: height, picker: .save)
            // The pause layer plus the picker; the always-on HUD strokes are out of scope.
            var list = HUDLayout.pauseOverlay(width: width, height: height, state: canvasState)
            list.append(contentsOf: HUDLayout.slotPicker(width: width, height: height, state: canvasState).items)
            let label = "\(width)x\(height)"
            let dims = list.items.filter { if case .fillRect(let r, _) = $0 { return r.width == width && r.height == height } else { return false } }
            XCTAssertEqual(dims, [fullCanvasDim(width, height)], label)

            let frame = try XCTUnwrap(HUDLayout.slotPickerFrame(width: width, height: height, state: canvasState))
            let deleteRect = HUDLayout.slotDeleteButtonRect(card: frame.cards[1], height: height, minimumTouchTarget: 44)
            let allowed = frame.cards + [frame.close, deleteRect]
            for item in list.items {
                switch item {
                case .strokeRect(let r, _, _), .roundRect(let r, _, _):
                    XCTAssertTrue(allowed.contains(r), "\(label): \(item) is not a card, Delete or Close")
                default: break
                }
            }
            XCTAssertFalse(texts(list).contains { $0.text == "PAUSED" || $0.text == "Resume" }, label)
        }
    }

    func testSaveModeFitsShortAndCatalogCanvases() throws {
        let canvases: [(Int, Int)] = [(480, 270), (320, 240), (800, 450), (895, 511), (1280, 720)]
        for (width, height) in canvases {
            let canvasState = state(width: width, height: height, picker: .save)
            let list = HUDLayout.slotPicker(width: width, height: height, state: canvasState)
            let frame = try XCTUnwrap(HUDLayout.slotPickerFrame(width: width, height: height, state: canvasState))
            let label = "\(width)x\(height)"
            let header = try XCTUnwrap(texts(list).first { $0.text == "Choose a slot to save" }, label)
            let blocks = [header.rect] + frame.cards + [frame.close]
            for block in blocks {
                XCTAssertTrue(block.x >= 0 && block.y >= 0 && block.x + block.width <= width
                              && block.y + block.height <= height, "\(label): \(block) leaves the canvas")
            }
            for (index, first) in blocks.enumerated() {
                for second in blocks[(index + 1)...] {
                    XCTAssertFalse(overlaps(first, second), "\(label): \(first) overlaps \(second)")
                }
            }
            XCTAssertGreaterThanOrEqual(frame.cards[0].y - (header.rect.y + header.rect.height), 6, label)
        }
    }

    func testShortCanvasTighteningLeavesRoomyCanvasesUntouched() throws {
        // 895x511 (the UI catalog canvas at the default window): the frame before tightening existed.
        let frame = try XCTUnwrap(HUDLayout.slotPickerFrame(
            width: 895, height: 511, state: state(width: 895, height: 511, picker: .save)))
        XCTAssertEqual(frame.blockTop, 197)
        XCTAssertEqual(frame.top, 217)
        XCTAssertEqual(frame.rowHeight, 12)
        XCTAssertEqual(frame.cards, (0..<3).map {
            DisplayRect(x: 16 + 289 * $0, y: 217, width: 285, height: 68)
        })
        XCTAssertEqual(frame.close.y, 291)
        // 480x270: tightened, never grown.
        let short = try XCTUnwrap(HUDLayout.slotPickerFrame(
            width: 480, height: 270, state: state(picker: .save)))
        XCTAssertLessThan(short.rowHeight, 12)
        XCTAssertLessThanOrEqual(short.close.y + short.close.height, 270)
    }

    func testPickerUnderDialogDrawsButAddsNoRegions() {
        let confirmation = SlotConfirmation(kind: .overwrite, slot: 1)
        let list = HUDLayout.slotPicker(width: 480, height: 270,
                                        state: state(picker: .save, confirmation: confirmation))
        XCTAssertTrue(list.items.compactMap(\.actionTag).isEmpty)
        XCTAssertEqual(cardRects(list).count, 3)
        XCTAssertTrue(texts(list).contains { $0.text == "Choose a slot to save" })
    }

    func testDialogOpenLeavesOnlyDialogRegionsOnAGrid() throws {
        let canvas = try XCTUnwrap(HUDCanvas(destinationWidth: 480, destinationHeight: 270, designHeight: 270))
        var ui = GameUI.standard(canvas: canvas)
        let confirmation = SlotConfirmation(kind: .overwrite, slot: 1)
        let list = ui.displayList(state: state(picker: .save, confirmation: confirmation))
        let tags = list.items.compactMap(\.actionTag)
        XCTAssertEqual(tags, [.hudPanel, .slotOverwriteCancel, .slotOverwriteConfirm])
        XCTAssertFalse(tags.contains {
            $0.jsonString.hasPrefix("pause") || $0.jsonString.hasPrefix("slotPicker")
                || $0.jsonString.hasPrefix("slotDelete")
        })

        let allowed: Set<DisplayActionTag> = [.hudPanel, .slotOverwriteCancel, .slotOverwriteConfirm]
        var seen = Set<DisplayActionTag>()
        for y in stride(from: 0, to: canvas.height, by: 10) {
            for x in stride(from: 0, to: canvas.width, by: 10) {
                let tag = try XCTUnwrap(ui.hitTest(x: x, y: y), "(\(x), \(y)) hits nothing")
                XCTAssertTrue(allowed.contains(tag), "(\(x), \(y)) -> \(tag.jsonString)")
                seen.insert(tag)
            }
        }
        XCTAssertEqual(seen, allowed, "the grid reaches the scrim and both buttons")
    }

    func testSavePickerOpenLeavesOnlyPickerRegionsOnAGrid() throws {
        let allowed: Set<DisplayActionTag> = [
            .hudPanel, .slotPickerSelect(1), .slotPickerSelect(2), .slotPickerSelect(3), .slotPickerClose,
            .slotDeleteRequest(2),
        ]
        let names = ["design 16:9", "iPhone 16 portrait", "iPad landscape"]
        let specs = Self.canvases.filter { names.contains($0.name) }
        XCTAssertEqual(specs.count, 3)
        for spec in specs {
            var (ui, canvas) = try standardUI(spec)
            let label = "\(spec.name) \(canvas.width)x\(canvas.height)"
            let list = ui.displayList(state: state(width: canvas.width, height: canvas.height, picker: .save))
            let tags = list.items.compactMap(\.actionTag)
            XCTAssertFalse(tags.contains { $0.jsonString.hasPrefix("pause") }, "\(label): \(tags)")
            XCTAssertTrue(Set(tags).isSubset(of: allowed), "\(label): \(tags)")

            var seen = Set<DisplayActionTag>()
            for y in stride(from: 0, to: canvas.height, by: 10) {
                for x in stride(from: 0, to: canvas.width, by: 10) {
                    let tag = try XCTUnwrap(ui.hitTest(x: x, y: y), "\(label): (\(x), \(y)) hits nothing")
                    XCTAssertTrue(allowed.contains(tag), "\(label): (\(x), \(y)) -> \(tag.jsonString)")
                    seen.insert(tag)
                }
            }
            XCTAssertTrue(seen.contains(.hudPanel), "\(label): the scrim is reached")
            XCTAssertTrue(seen.contains(.slotPickerSelect(2)), "\(label): a card is reached")
        }
    }

    // MARK: - Confirmation dialog

    private func dialogRegions(_ list: DisplayList) -> [(rect: DisplayRect, tag: DisplayActionTag)] {
        list.items.compactMap { item in
            if case .hitRegion(let rect, let tag) = item { return (rect, tag) }
            return nil
        }
    }

    func testOccupiedDialogContent() throws {
        let list = HUDLayout.slotConfirmDialog(
            width: 480, height: 270,
            state: state(picker: .save, confirmation: SlotConfirmation(kind: .overwrite, slot: 1))
        )
        XCTAssertEqual(list.items.compactMap(\.actionTag), [.hudPanel, .slotOverwriteCancel, .slotOverwriteConfirm])
        let all = texts(list)
        let title = try XCTUnwrap(all.first { $0.text == "Overwrite Slot 1?" })
        XCTAssertEqual(title.color, .rgba(255, 255, 255, 255))
        let names = all.map(\.text)
        XCTAssertTrue(names.contains("Seed 12345"), "\(names)")
        XCTAssertTrue(names.contains { $0.contains("Level 3") && $0.contains("Depth 150") }, "\(names)")
        XCTAssertTrue(names.contains { $0.contains("Gold 500") && $0.contains("10:00") }, "\(names)")
        XCTAssertTrue(names.contains { $0.contains(SlotPickerStyle.dateText(Self.fixedDate)) }, "\(names)")
        XCTAssertTrue(names.contains("Cancel"))
        XCTAssertTrue(names.contains("Overwrite"))
        XCTAssertFalse(names.contains { $0.hasPrefix("HP ") }, "no preview without sidecar fields: \(names)")
    }

    func testOverwriteDialogShowsPreviewOnEveryCanvas() throws {
        let confirmation = SlotConfirmation(kind: .overwrite, slot: 1)
        for spec in Self.canvases {
            var (ui, canvas) = try standardUI(spec)
            let label = "\(spec.name) \(canvas.width)x\(canvas.height)"
            let canvasState = state(width: canvas.width, height: canvas.height, picker: .save,
                                    confirmation: confirmation,
                                    statuses: [.occupied(previewed), .corrupted, .empty])
            let list = ui.displayList(state: canvasState)
            let onCanvas = DisplayRect(x: 0, y: 0, width: canvas.width, height: canvas.height)
            for item in list.items {
                guard let itemRect = rect(of: item) else { continue }
                XCTAssertTrue(contains(onCanvas, itemRect), "\(label): \(item) leaves the canvas")
            }

            let dialog = HUDLayout.slotConfirmDialog(width: canvas.width, height: canvas.height, state: canvasState)
            XCTAssertTrue(texts(dialog).contains { $0.text == "HP 73/100  Firebolt +2" }, label)
            let panel = try XCTUnwrap(roundRects(dialog).max { $0.width * $0.height < $1.width * $1.height }, label)
            for item in texts(dialog) {
                XCTAssertTrue(contains(panel, item.rect), "\(label): \(item.text) leaves the dialog panel")
            }
            let buttons = dialogRegions(dialog).filter { $0.tag != .hudPanel }
            XCTAssertEqual(buttons.map(\.tag), [.slotOverwriteCancel, .slotOverwriteConfirm], label)
            XCTAssertFalse(overlaps(buttons[0].rect, buttons[1].rect), label)
            for button in buttons {
                XCTAssertEqual(ui.hitTest(x: button.rect.x + button.rect.width / 2,
                                          y: button.rect.y + button.rect.height / 2),
                               button.tag, label)
            }
        }

        var worstCase = occupied
        worstCase.health = 125
        worstCase.maxHealth = 125
        worstCase.wandSummary = "Gunpowder Blast +7"
        let canvas = try XCTUnwrap(HUDCanvas(destinationWidth: 1320, destinationHeight: 2868))
        XCTAssertEqual([canvas.width, canvas.height], [220, 478])
        let dialog = HUDLayout.slotConfirmDialog(
            width: canvas.width, height: canvas.height,
            state: state(width: canvas.width, height: canvas.height, picker: .save,
                         confirmation: confirmation, statuses: [.occupied(worstCase)])
        )
        XCTAssertEqual(texts(dialog).map(\.text).filter { $0.hasPrefix("HP ") }, ["HP 125/125  Gunpowder... +7"])
    }

    func testPreviewCardsFitEveryCanvasInSaveMode() throws {
        for spec in Self.canvases {
            var (ui, canvas) = try standardUI(spec)
            let label = "\(spec.name) \(canvas.width)x\(canvas.height)"
            let canvasState = state(width: canvas.width, height: canvas.height, picker: .save,
                                    statuses: [.occupied(previewed), .corrupted, .empty])
            let list = ui.displayList(state: canvasState)
            let onCanvas = DisplayRect(x: 0, y: 0, width: canvas.width, height: canvas.height)
            for item in list.items {
                guard let itemRect = rect(of: item) else { continue }
                XCTAssertTrue(contains(onCanvas, itemRect), "\(label): \(item) leaves the canvas")
            }

            let picker = HUDLayout.slotPicker(width: canvas.width, height: canvas.height, state: canvasState)
            let cards = cardRects(picker)
            XCTAssertEqual(cards.count, 3, label)
            XCTAssertEqual(Set(cards.map(\.height)).count, 1, label)

            let cardTexts = texts(picker).filter { contains(cards[0], $0.rect) }
            let preview = try XCTUnwrap(cardTexts.first { $0.text.hasPrefix("HP 73/100") }, label)
            for other in cardTexts where other.text != preview.text {
                XCTAssertFalse(overlaps(preview.rect, other.rect), "\(label): preview overlaps \(other.text)")
            }

            let regions = dialogRegions(picker)
            let delete = try XCTUnwrap(regions.first { $0.tag == .slotDeleteRequest(2) }, label).rect
            let close = try XCTUnwrap(regions.first { $0.tag == .slotPickerClose }, label).rect
            XCTAssertTrue(contains(onCanvas, delete) && contains(onCanvas, close), label)
            XCTAssertTrue(contains(cards[1], delete), "\(label): Delete leaves its card")
            let boxes = cards + [close]
            for (index, first) in boxes.enumerated() {
                XCTAssertTrue(contains(onCanvas, first), label)
                for second in boxes[(index + 1)...] {
                    XCTAssertFalse(overlaps(first, second), "\(label): cards and Close overlap")
                }
            }
            for box in [cards[0], cards[2], close] {
                XCTAssertFalse(overlaps(delete, box), "\(label): Delete overlaps")
            }
        }
    }

    func testDialogButtonsCancelLeftOverwriteRight() throws {
        let list = HUDLayout.slotConfirmDialog(
            width: 480, height: 270,
            state: state(picker: .save, confirmation: SlotConfirmation(kind: .overwrite, slot: 1))
        )
        let regions = dialogRegions(list).filter { $0.tag != .hudPanel }
        let cancel = try XCTUnwrap(regions.first { $0.tag == .slotOverwriteCancel })
        let confirm = try XCTUnwrap(regions.first { $0.tag == .slotOverwriteConfirm })
        XCTAssertLessThan(cancel.rect.x + cancel.rect.width, confirm.rect.x)
        XCTAssertEqual(cancel.rect.y, confirm.rect.y)
        let confirmFill = list.items.compactMap { item -> DisplayColor? in
            if case .roundRect(let rect, let color, _) = item, rect == confirm.rect { return color }
            return nil
        }
        XCTAssertEqual(confirmFill, [.rgba(140, 40, 40, 255)])
        let cancelFill = list.items.compactMap { item -> DisplayColor? in
            if case .roundRect(let rect, let color, _) = item, rect == cancel.rect { return color }
            return nil
        }
        XCTAssertEqual(cancelFill, [SlotPickerStyle.buttonBackground])
    }

    func testCorruptedDialogShowsBadgeWithoutMetadata() throws {
        let list = HUDLayout.slotConfirmDialog(
            width: 480, height: 270,
            state: state(picker: .save, confirmation: SlotConfirmation(kind: .overwrite, slot: 2))
        )
        let names = texts(list).map(\.text)
        XCTAssertTrue(names.contains("Overwrite Slot 2?"), "\(names)")
        XCTAssertTrue(names.contains("Corrupted"), "\(names)")
        for word in ["Seed", "Level", "Gold", "Depth", "Saved"] {
            XCTAssertFalse(names.contains { $0.contains(word) }, "corrupted dialog shows \(word): \(names)")
        }
        let badges = list.items.compactMap { item -> DisplayRect? in
            if case .fillRect(let rect, let color) = item, color == SlotPickerStyle.corruptedBadge { return rect }
            return nil
        }
        XCTAssertEqual(badges.count, 1)
        let badgeText = try XCTUnwrap(texts(list).first { $0.text == "Corrupted" })
        XCTAssertTrue(contains(try XCTUnwrap(badges.first), badgeText.rect))
    }

    func testCorruptedBadgeIsCenteredOnItsGlyphs() throws {
        let corrupted = state(picker: .save, confirmation: SlotConfirmation(kind: .overwrite, slot: 2))
        let lists = [
            ("picker", HUDLayout.slotPicker(width: 480, height: 270, state: state(picker: .save))),
            ("dialog", HUDLayout.slotConfirmDialog(width: 480, height: 270, state: corrupted)),
        ]
        for (name, list) in lists {
            let badge = try XCTUnwrap(list.items.compactMap { item -> DisplayRect? in
                if case .fillRect(let rect, let color) = item, color == SlotPickerStyle.corruptedBadge { return rect }
                return nil
            }.first, name)
            let label = try XCTUnwrap(list.items.compactMap { item -> (top: Int, rect: DisplayRect)? in
                guard case .text(let rect, let runs, let baseline) = item,
                      runs.map(\.text) == ["Corrupted"] else { return nil }
                return (rect.y + baseline - (BitmapFont.glyphHeight - 1), rect)
            }.first, name)
            let above = label.top - badge.y
            let below = badge.y + badge.height - (label.top + BitmapFont.glyphHeight)
            XCTAssertEqual(above, below, name)
            XCTAssertGreaterThan(above, 0, name)
            XCTAssertTrue(contains(badge, label.rect), name)
        }
    }

    func testEmptyOrOutOfRangeSlotDialogShowsEmpty() {
        for slot in [3, 0, 9] {
            let list = HUDLayout.slotConfirmDialog(
                width: 480, height: 270,
                state: state(picker: .save, confirmation: SlotConfirmation(kind: .overwrite, slot: slot))
            )
            XCTAssertTrue(texts(list).contains { $0.text == "Empty" }, "slot \(slot)")
            XCTAssertTrue(texts(list).contains { $0.text == "Overwrite Slot \(slot)?" }, "slot \(slot)")
        }
    }

    func testDialogDrawsNothingWithoutConfirmationOrVisiblePicker() {
        let confirmation = SlotConfirmation(kind: .overwrite, slot: 1)
        let hidden: [(String, DisplayListState)] = [
            ("no confirmation", state(picker: .save)),
            ("title screen", state(picker: .save, confirmation: confirmation, titleScreen: true)),
            ("settings open", state(picker: .save, confirmation: confirmation, settingsOpen: true)),
            ("no pause", state(picker: .save, confirmation: confirmation, pauseOpen: false)),
            ("no picker", state(confirmation: confirmation)),
        ]
        let provider = ScaledFrameProvider(scale: 1, outerPadding: 8, fontSize: 12, lineHeight: 14)
        for (name, hiddenState) in hidden {
            XCTAssertTrue(HUDLayout.slotConfirmDialog(width: 480, height: 270, state: hiddenState).items.isEmpty, name)
            var list = DisplayList(width: 480, height: 270)
            var component = SlotConfirmDialogComponent()
            component.renderScaled(into: &list, state: hiddenState, provider: provider)
            XCTAssertTrue(list.items.isEmpty, "\(name): component")
        }
        XCTAssertTrue(HUDLayout.slotConfirmDialog(
            width: 0, height: 270, state: state(picker: .save, confirmation: confirmation)).items.isEmpty)
    }

    func testDialogFitsEveryCanvasThroughStandardHUD() throws {
        for slot in 1...3 {
            for spec in Self.canvases {
                var (ui, canvas) = try standardUI(spec)
                let label = "\(spec.name) \(canvas.width)x\(canvas.height) slot \(slot)"
                let canvasState = state(width: canvas.width, height: canvas.height, picker: .save,
                                        confirmation: SlotConfirmation(kind: .overwrite, slot: slot))
                let list = ui.displayList(state: canvasState)
                for item in list.items {
                    guard let itemRect = rect(of: item) else { continue }
                    XCTAssertTrue(itemRect.x >= 0 && itemRect.y >= 0
                                  && itemRect.x + itemRect.width <= canvas.width
                                  && itemRect.y + itemRect.height <= canvas.height,
                                  "\(label): \(item) leaves the canvas")
                }

                let dialog = HUDLayout.slotConfirmDialog(width: canvas.width, height: canvas.height, state: canvasState)
                XCTAssertFalse(dialog.items.isEmpty, label)
                let buttons = dialogRegions(dialog).filter { $0.tag != .hudPanel }
                XCTAssertEqual(buttons.count, 2, label)
                XCTAssertFalse(overlaps(buttons[0].rect, buttons[1].rect), label)
                for button in buttons {
                    XCTAssertEqual(ui.hitTest(x: button.rect.x + button.rect.width / 2,
                                              y: button.rect.y + button.rect.height / 2),
                                   button.tag, label)
                }
                let panel = try XCTUnwrap(roundRects(dialog).max { $0.width * $0.height < $1.width * $1.height }, label)
                for item in dialog.items {
                    guard let itemRect = rect(of: item), case .text = item else { continue }
                    XCTAssertTrue(contains(panel, itemRect), "\(label): text \(item) leaves the dialog panel")
                }
            }
        }
    }

    func testDialogButtonHeightFollowsTouchTargetAndFallsBack() throws {
        let confirmation = SlotConfirmation(kind: .overwrite, slot: 1)
        func buttonHeights(width: Int, height: Int, minimumTouchTarget: Int) -> [Int] {
            let list = HUDLayout.slotConfirmDialog(
                width: width, height: height,
                state: state(width: width, height: height, picker: .save, confirmation: confirmation,
                             minimumTouchTarget: minimumTouchTarget)
            )
            return dialogRegions(list).filter { $0.tag != .hudPanel }.map(\.rect.height)
        }
        let lh800 = HUDLayout.lineHeight(forFontSize: HUDLayout.fontSize(forHeight: 450))
        XCTAssertEqual(buttonHeights(width: 800, height: 450, minimumTouchTarget: 44),
                       [max(44, lh800 + 8), max(44, lh800 + 8)])
        XCTAssertEqual(buttonHeights(width: 800, height: 450, minimumTouchTarget: 60), [60, 60])

        let lhShort = HUDLayout.lineHeight(forFontSize: HUDLayout.fontSize(forHeight: 100))
        XCTAssertEqual(buttonHeights(width: 480, height: 100, minimumTouchTarget: 44),
                       [lhShort + 8, lhShort + 8], "a canvas too short for touch targets uses the compact height")
    }

    // MARK: - Delete a corrupted slot

    private let deleteSlot2 = SlotConfirmation(kind: .delete, slot: 2)

    private func deleteRegionSlots(_ list: DisplayList) -> [Int] {
        list.items.compactMap { item in
            if case .hitRegion(_, .slotDeleteRequest(let slot)) = item { return slot }
            return nil
        }
    }

    func testSaveModeDeleteRegionOnlyOnCorruptedCards() throws {
        let variants: [(statuses: [SaveSlotStatus], expected: [Int])] = [
            ([.occupied(occupied), .corrupted, .empty], [2]),
            ([.corrupted, .corrupted, .corrupted], [1, 2, 3]),
            ([.corrupted, .empty, .corrupted], [1, 3]),
            ([.occupied(occupied), .empty, .empty], []),
            (SaveSlotStatus.allEmpty, []),
            ([.corrupted], [1]),
        ]
        for variant in variants {
            let list = HUDLayout.slotPicker(width: 480, height: 270,
                                            state: state(picker: .save, statuses: variant.statuses))
            XCTAssertEqual(deleteRegionSlots(list), variant.expected, "\(variant.statuses)")
        }

        let list = HUDLayout.slotPicker(width: 480, height: 270, state: state(picker: .save))
        let cards = cardRects(list)
        let delete = HUDLayout.slotDeleteButtonRect(card: cards[1], height: 270, minimumTouchTarget: 44)
        XCTAssertTrue(list.items.contains(.fillRect(rect: delete, color: SlotPickerStyle.deleteButton)))
        XCTAssertTrue(list.items.contains(.strokeRect(rect: delete, color: SlotPickerStyle.cardBorder, lineWidth: 1)))
        XCTAssertFalse(roundRects(list).contains(delete), "the button is not a roundRect, so it never counts as a card")
        let label = try XCTUnwrap(texts(list).first { $0.text == "Delete" })
        XCTAssertTrue(contains(delete, label.rect))
        XCTAssertEqual(label.color, .rgba(255, 255, 255, 255))
        let selectIndex = try XCTUnwrap(list.items.firstIndex(of: .hitRegion(rect: cards[1], actionTag: .slotPickerSelect(2))))
        let deleteIndex = try XCTUnwrap(list.items.firstIndex(of: .hitRegion(rect: delete, actionTag: .slotDeleteRequest(2))))
        XCTAssertGreaterThan(deleteIndex, selectIndex, "the Delete region is appended after the card's select region")
    }

    func testSaveModeDeleteRegionBeatsCardSelectOnEveryCanvas() throws {
        for spec in Self.canvases {
            var (ui, canvas) = try standardUI(spec)
            let label = "\(spec.name) \(canvas.width)x\(canvas.height)"
            let canvasState = state(width: canvas.width, height: canvas.height, picker: .save)
            _ = ui.displayList(state: canvasState)
            let frame = try XCTUnwrap(HUDLayout.slotPickerFrame(width: canvas.width, height: canvas.height,
                                                                state: canvasState), label)
            let card = frame.cards[1]
            let delete = HUDLayout.slotDeleteButtonRect(card: card, height: canvas.height, minimumTouchTarget: 44)
            XCTAssertTrue(contains(card, delete), label)
            XCTAssertEqual(ui.hitTest(x: delete.x + delete.width / 2, y: delete.y + delete.height / 2),
                           .slotDeleteRequest(2), label)
            XCTAssertEqual(ui.hitTest(x: card.x + card.width / 2, y: card.y + card.height / 2),
                           .slotPickerSelect(2), "\(label): the card centre still selects")
            XCTAssertEqual(ui.hitTest(x: card.x + 1, y: card.y + 1), .slotPickerSelect(2), label)
        }
    }

    func testDeleteDialogOpenLeavesOnlyDialogRegionsOnAGrid() throws {
        let canvas = try XCTUnwrap(HUDCanvas(destinationWidth: 480, destinationHeight: 270, designHeight: 270))
        var ui = GameUI.standard(canvas: canvas)
        let list = ui.displayList(state: state(picker: .save, confirmation: deleteSlot2))
        let tags = list.items.compactMap(\.actionTag)
        XCTAssertEqual(tags, [.hudPanel, .slotDeleteCancel, .slotDeleteConfirm])

        let allowed: Set<DisplayActionTag> = [.hudPanel, .slotDeleteCancel, .slotDeleteConfirm]
        var seen = Set<DisplayActionTag>()
        for y in stride(from: 0, to: canvas.height, by: 10) {
            for x in stride(from: 0, to: canvas.width, by: 10) {
                let tag = try XCTUnwrap(ui.hitTest(x: x, y: y), "(\(x), \(y)) hits nothing")
                XCTAssertTrue(allowed.contains(tag), "(\(x), \(y)) -> \(tag.jsonString)")
                seen.insert(tag)
            }
        }
        XCTAssertEqual(seen, allowed, "the grid reaches the scrim and both buttons")
    }

    func testDeleteDialogContent() throws {
        let list = HUDLayout.slotConfirmDialog(
            width: 480, height: 270, state: state(picker: .save, confirmation: deleteSlot2)
        )
        XCTAssertEqual(list.items.compactMap(\.actionTag), [.hudPanel, .slotDeleteCancel, .slotDeleteConfirm])
        let names = texts(list).map(\.text)
        XCTAssertTrue(names.contains("Delete Slot 2?"), "\(names)")
        XCTAssertTrue(names.contains("Corrupted"), "\(names)")
        XCTAssertTrue(names.contains("Cancel"), "\(names)")
        XCTAssertTrue(names.contains("Delete"), "\(names)")
        XCTAssertFalse(names.contains { $0.contains("Overwrite") }, "\(names)")

        let regions = dialogRegions(list).filter { $0.tag != .hudPanel }
        let confirm = try XCTUnwrap(regions.first { $0.tag == .slotDeleteConfirm })
        let confirmFill = list.items.compactMap { item -> DisplayColor? in
            if case .roundRect(let rect, let color, _) = item, rect == confirm.rect { return color }
            return nil
        }
        XCTAssertEqual(confirmFill, [.rgba(140, 40, 40, 255)])
    }

    func testDeleteDialogButtonClearOfCardDeleteButton() throws {
        var specs = Self.canvases
        specs.append(("design 480x270", 480, 270))
        let modes: [(name: String, picker: SlotPickerMode, titleScreen: Bool, pauseOpen: Bool)] = [
            ("load", .load, true, false),
            ("save", .save, false, true),
        ]
        var sawColumns = false
        var sawStack = false
        var sawSwap = false
        for mode in modes {
            for slot in 1...3 {
                for spec in specs {
                    let canvas = try XCTUnwrap(HUDCanvas(destinationWidth: spec.destinationWidth,
                                                         destinationHeight: spec.destinationHeight), spec.name)
                    let label = "\(mode.name) \(spec.name) \(canvas.width)x\(canvas.height) slot \(slot)"
                    let allCorrupted: [SaveSlotStatus] = [.corrupted, .corrupted, .corrupted]
                    let picker = state(width: canvas.width, height: canvas.height, picker: mode.picker,
                                       statuses: allCorrupted, titleScreen: mode.titleScreen,
                                       pauseOpen: mode.pauseOpen)
                    let asking = state(width: canvas.width, height: canvas.height, picker: mode.picker,
                                       confirmation: SlotConfirmation(kind: .delete, slot: slot),
                                       statuses: allCorrupted, titleScreen: mode.titleScreen,
                                       pauseOpen: mode.pauseOpen)
                    let pickerList = HUDLayout.slotPicker(width: canvas.width, height: canvas.height, state: picker)
                    let cardDelete = try XCTUnwrap(dialogRegions(pickerList).first { $0.tag == .slotDeleteRequest(slot) },
                                                   label)
                    let cards = cardRects(pickerList)
                    if Set(cards.map(\.y)).count == 1 { sawColumns = true } else { sawStack = true }

                    let dialog = HUDLayout.slotConfirmDialog(width: canvas.width, height: canvas.height, state: asking)
                    let buttons = dialogRegions(dialog).filter { $0.tag != .hudPanel }
                    XCTAssertEqual(buttons.count, 2, label)
                    let confirm = try XCTUnwrap(buttons.first { $0.tag == .slotDeleteConfirm }, label)
                    let cancel = try XCTUnwrap(buttons.first { $0.tag == .slotDeleteCancel }, label)
                    XCTAssertFalse(overlaps(confirm.rect, cardDelete.rect), "\(label): confirm over card Delete")
                    XCTAssertFalse(overlaps(confirm.rect, cancel.rect), label)
                    if cancel.rect.x > confirm.rect.x { sawSwap = true }
                }
            }
        }
        XCTAssertTrue(sawColumns, "no canvas exercised the side-by-side layout")
        XCTAssertTrue(sawStack, "no canvas exercised the stacked layout")
        XCTAssertTrue(sawSwap, "no canvas needed the swapped button order")
    }

    func testSlotPickerFrameMatchesDrawnPicker() throws {
        let names = ["iPhone 16 portrait", "iPad landscape"]
        var sawColumns = false
        var sawStack = false
        for mode in [SlotPickerMode.load, .save] {
            for name in names {
                let spec = try XCTUnwrap(Self.canvases.first { $0.name == name })
                let canvas = try XCTUnwrap(HUDCanvas(destinationWidth: spec.destinationWidth,
                                                     destinationHeight: spec.destinationHeight), name)
                let label = "\(mode) \(name) \(canvas.width)x\(canvas.height)"
                let pickerState = state(width: canvas.width, height: canvas.height, picker: mode,
                                        titleScreen: mode == .load, pauseOpen: mode == .save)
                let list = HUDLayout.slotPicker(width: canvas.width, height: canvas.height, state: pickerState)
                let frame = try XCTUnwrap(HUDLayout.slotPickerFrame(width: canvas.width, height: canvas.height,
                                                                    state: pickerState), label)
                XCTAssertEqual(frame.cards, cardRects(list), label)
                let closeRegion = list.items.compactMap { item -> DisplayRect? in
                    if case .hitRegion(let rect, .slotPickerClose) = item { return rect }
                    return nil
                }
                XCTAssertEqual(closeRegion, [frame.close], label)
                XCTAssertGreaterThanOrEqual(frame.top, frame.blockTop, label)
                if Set(frame.cards.map(\.y)).count == 1 { sawColumns = true } else { sawStack = true }
            }
        }
        XCTAssertTrue(sawColumns && sawStack, "needs one side-by-side and one stacked canvas")

        XCTAssertNil(HUDLayout.slotPickerFrame(width: 480, height: 270, state: state(picker: nil)))
        XCTAssertNil(HUDLayout.slotPickerFrame(width: 0, height: 270, state: state(picker: .save)))
        XCTAssertNil(HUDLayout.slotPickerFrame(width: 480, height: 0, state: state(picker: .save)))
        XCTAssertNil(HUDLayout.slotPickerFrame(width: 480, height: 270, state: state(picker: .save, pauseOpen: false)))
    }
}
