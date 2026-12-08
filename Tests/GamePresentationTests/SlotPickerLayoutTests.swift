import XCTest
import GamePersistence
@testable import GamePresentation
import SimulationCore

/// The slot picker: three cards (occupied, corrupted, empty) and Close, drawn
/// over the title header and fitting every HUD canvas the app produces.
final class SlotPickerLayoutTests: XCTestCase {

    /// HUD canvas sizes (`HUDCanvas`) of the destinations the app runs in, as
    /// in `SeedEntryFitTests`.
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

    private var worstCase: SaveSlotMetadata {
        var metadata = occupied
        metadata.health = 125
        metadata.maxHealth = 125
        metadata.wandSummary = "Gunpowder Blast +7"
        return metadata
    }

    private func state(
        titleScreen: Bool = true,
        statuses: [SaveSlotStatus]? = nil,
        picker: SlotPickerMode? = .load,
        confirmation: SlotConfirmation? = nil,
        statusError: String? = nil,
        width: Int = 480,
        height: Int = 270
    ) -> DisplayListState {
        DisplayListState(
            version: "v0", worldKind: .cave, seed: 42, worldWidth: 1024, worldHeight: 512,
            tick: 0, selectedMaterial: .sand, statusError: statusError,
            titleScreen: titleScreen, versionString: "v0",
            saveSlotStatuses: statuses ?? [.occupied(occupied), .corrupted, .empty],
            slotPicker: picker, slotConfirmation: confirmation,
            viewportWidth: width, viewportHeight: height
        )
    }

    private func texts(_ list: DisplayList) -> [(rect: DisplayRect, text: String)] {
        list.items.compactMap { item in
            if case .text(let rect, let runs, _) = item { return (rect, runs.map(\.text).joined()) }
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

    // MARK: - Content

    func testThreeCardsWithOccupiedCorruptedAndEmptyContent() throws {
        let list = HUDLayout.slotPicker(width: 480, height: 270, state: state())
        let cards = cardRects(list)
        XCTAssertEqual(cards.count, 3, "exactly three card backgrounds")
        let allTexts = texts(list)
        for n in 1...3 {
            XCTAssertEqual(allTexts.filter { $0.text == "Slot \(n)" }.count, 1, "Slot \(n)")
        }
        func cardTexts(_ card: DisplayRect) -> [String] {
            allTexts.filter { contains(card, $0.rect) }.map(\.text)
        }

        let first = cardTexts(cards[0])
        XCTAssertTrue(first.contains("Seed 12345"), "\(first)")
        XCTAssertTrue(first.contains { $0.contains("Level 3") && $0.contains("caverns") && $0.contains("Depth 150") }, "\(first)")
        XCTAssertTrue(first.contains { $0.contains("Gold 500") && $0.contains("10:00") }, "\(first)")
        XCTAssertTrue(first.contains(SlotPickerStyle.dateText(Self.fixedDate)), "\(first)")

        let second = cardTexts(cards[1])
        XCTAssertTrue(second.contains("Corrupted"))
        for word in ["Seed", "Level", "Gold", "Depth"] {
            XCTAssertFalse(second.contains { $0.contains(word) }, "corrupted card shows \(word): \(second)")
        }
        let badge = list.items.compactMap { item -> DisplayRect? in
            if case .fillRect(let rect, let color) = item, color == SlotPickerStyle.corruptedBadge { return rect }
            return nil
        }
        XCTAssertEqual(badge.count, 1)
        let corruptedText = try XCTUnwrap(allTexts.first { $0.text == "Corrupted" })
        XCTAssertTrue(contains(try XCTUnwrap(badge.first), corruptedText.rect))
        XCTAssertTrue(contains(cards[1], try XCTUnwrap(badge.first)))

        let third = cardTexts(cards[2])
        XCTAssertTrue(third.contains("Empty"), "\(third)")
        XCTAssertFalse(third.contains { $0.contains("Seed") || $0.contains("Corrupted") })
    }

    func testHitRegionsAreOccupiedCardAndClose() {
        let list = HUDLayout.slotPicker(width: 480, height: 270, state: state())
        let tags = list.items.compactMap(\.actionTag)
        XCTAssertEqual(tags, [.slotPickerSelect(1), .slotDeleteRequest(2), .slotPickerClose])
    }

    func testShortStatusArrayPadsWithEmptyCards() {
        let list = HUDLayout.slotPicker(width: 480, height: 270, state: state(statuses: [.occupied(occupied)]))
        XCTAssertEqual(cardRects(list).count, 3)
        XCTAssertEqual(texts(list).filter { $0.text == "Empty" }.count, 2)
    }

    func testDateTextFormatsGregorianComponentsInGivenTimeZone() throws {
        let utc = try XCTUnwrap(TimeZone(identifier: "UTC"))
        XCTAssertEqual(SlotPickerStyle.dateText(Self.fixedDate, timeZone: utc), "2025-12-06 05:46")
        XCTAssertEqual(SlotPickerStyle.dateText(Date(timeIntervalSince1970: 0), timeZone: utc), "1970-01-01 00:00")
    }

    // MARK: - Not drawn unless title + picker

    func testNothingDrawnWhenPickerIsNil() {
        let nilPicker = state(picker: nil)
        XCTAssertTrue(HUDLayout.slotPicker(width: 480, height: 270, state: nilPicker).items.isEmpty)
        var list = DisplayList(width: 480, height: 270)
        var component = SlotPickerComponent()
        component.renderScaled(into: &list, state: nilPicker,
                               provider: ScaledFrameProvider(scale: 1, outerPadding: 8, fontSize: 12, lineHeight: 14))
        XCTAssertTrue(list.items.isEmpty)
    }

    func testPickerNotDrawnOffTitle() throws {
        let offTitle = state(titleScreen: false, picker: .load)
        var list = DisplayList(width: 480, height: 270)
        var component = SlotPickerComponent()
        component.renderScaled(into: &list, state: offTitle,
                               provider: ScaledFrameProvider(scale: 1, outerPadding: 8, fontSize: 12, lineHeight: 14))
        XCTAssertTrue(list.items.isEmpty)

        let canvas = try XCTUnwrap(HUDCanvas(destinationWidth: 480, destinationHeight: 270, designHeight: 270))
        var ui = GameUI.standard(canvas: canvas)
        let standard = ui.displayList(state: offTitle)
        XCTAssertFalse(texts(standard).contains { $0.text == "Slot 1" })
        XCTAssertFalse(standard.items.contains { item in
            guard let tag = item.actionTag else { return false }
            return tag.jsonString.hasPrefix("slotPicker") || tag.jsonString.hasPrefix("slotDelete")
        })
    }

    // MARK: - Fit on every canvas

    func testPickerFitsEveryCanvasThroughStandardHUD() throws {
        var sawColumns = false
        var sawStack = false
        let message = "Failed to load run from slot 1: damaged"
        for spec in Self.canvases {
            let canvas = try XCTUnwrap(HUDCanvas(destinationWidth: spec.destinationWidth,
                                                 destinationHeight: spec.destinationHeight), spec.name)
            let label = "\(spec.name) \(canvas.width)x\(canvas.height)"
            let canvasState = state(statusError: message, width: canvas.width, height: canvas.height)
            var ui = GameUI.standard(canvas: canvas)
            let list = ui.displayList(state: canvasState)

            // Every rect lies inside the canvas.
            for item in list.items {
                guard let itemRect = rect(of: item) else { continue }
                XCTAssertTrue(itemRect.x >= 0 && itemRect.y >= 0
                              && itemRect.x + itemRect.width <= canvas.width
                              && itemRect.y + itemRect.height <= canvas.height,
                              "\(label): \(item) leaves the canvas")
            }

            // No title region is live behind the picker.
            let tags = list.items.compactMap(\.actionTag)
            XCTAssertFalse(tags.contains { $0.jsonString.hasPrefix("title") }, "\(label): \(tags)")
            XCTAssertEqual(tags, [.slotPickerSelect(1), .slotDeleteRequest(2), .slotPickerClose], label)

            // Hit regions do not overlap.
            let regions = list.items.compactMap { item -> DisplayRect? in
                if case .hitRegion(let r, _) = item { return r }
                return nil
            }
            for (index, first) in regions.enumerated() {
                for second in regions[(index + 1)...] {
                    XCTAssertFalse(overlaps(first, second), "\(label): hit regions overlap")
                }
            }

            // Picker sits below the title's status-error line.
            let errorLine = try XCTUnwrap(texts(list).first { $0.text.hasPrefix("Failed") }, label)
            let pickerList = HUDLayout.slotPicker(width: canvas.width, height: canvas.height, state: canvasState)
            XCTAssertFalse(pickerList.items.isEmpty, label)
            for item in pickerList.items {
                guard let itemRect = rect(of: item) else { continue }
                XCTAssertGreaterThanOrEqual(itemRect.y, errorLine.rect.y + errorLine.rect.height,
                                            "\(label): \(item) overlaps the error line")
            }

            let cards = cardRects(pickerList)
            XCTAssertEqual(cards.count, 3, label)
            if Set(cards.map(\.y)).count == 1 { sawColumns = true } else { sawStack = true }
            for (index, card) in cards.enumerated() {
                for other in cards[(index + 1)...] {
                    XCTAssertFalse(overlaps(card, other), "\(label): cards overlap")
                }
            }
        }
        XCTAssertTrue(sawColumns, "no canvas exercised the side-by-side layout")
        XCTAssertTrue(sawStack, "no canvas exercised the stacked layout")
    }

    func testCardTextFitsInsideItsCardOnNarrowestCanvas() throws {
        let canvas = try XCTUnwrap(HUDCanvas(destinationWidth: 1179, destinationHeight: 2556))
        let longMeta = SaveSlotMetadata(
            slotIndex: 1, seed: UInt64.max, level: 999, biomeName: "a very long biome name", depthY: 123456,
            runGold: 999_999_999, playTimeTicks: 60 * 60 * 99 * 60, saveDate: Self.fixedDate,
            formatVersion: 1, fileSize: 100, health: 125, maxHealth: 125, wandSummary: "Gunpowder Blast +7"
        )
        let list = HUDLayout.slotPicker(
            width: canvas.width, height: canvas.height,
            state: state(statuses: [.occupied(longMeta), .corrupted, .empty], width: canvas.width, height: canvas.height)
        )
        let cards = cardRects(list)
        XCTAssertEqual(cards.count, 3)
        let firstCardTexts = texts(list).filter { cards[0].y <= $0.rect.y && $0.rect.y < cards[0].y + cards[0].height }
        XCTAssertEqual(firstCardTexts.count, 6, "six text items on the occupied card")
        for item in firstCardTexts {
            XCTAssertTrue(contains(cards[0], item.rect), "\(item.text) leaves its card")
        }
        XCTAssertTrue(firstCardTexts.contains { $0.text.hasPrefix("HP 125/125") }, "\(firstCardTexts.map(\.text))")
    }

    // MARK: - Preview line

    func testWorstCasePreviewOnNarrowCanvases() throws {
        XCTAssertLessThanOrEqual(
            RecipeRegistry.blueprintById.values.map(\.name.count).max() ?? 0, 15,
            "the worst case below assumes no spell name is longer than \"Gunpowder Blast\""
        )
        let cases: [(destinationWidth: Int, destinationHeight: Int, expected: String)] = [
            (1320, 2868, "HP 125/125  Gunpowder Blast +7"),
            (600, 450, "HP 125/125  Gunpowder B... +7"),
        ]
        for item in cases {
            let canvas = try XCTUnwrap(HUDCanvas(destinationWidth: item.destinationWidth,
                                                 destinationHeight: item.destinationHeight))
            let label = "\(canvas.width)x\(canvas.height)"
            let list = HUDLayout.slotPicker(
                width: canvas.width, height: canvas.height,
                state: state(statuses: [.occupied(worstCase)], width: canvas.width, height: canvas.height)
            )
            let line = try XCTUnwrap(texts(list).first { $0.text.hasPrefix("HP ") }, label)
            XCTAssertEqual(line.text, item.expected, label)
            XCTAssertTrue(contains(try XCTUnwrap(cardRects(list).first, label), line.rect), label)
        }
    }

    func testPreviewLineFitting() {
        func line(health: Int? = 125, wand: String? = "Gunpowder Blast +7", chars: Int) -> String? {
            var metadata = occupied
            metadata.health = health
            metadata.maxHealth = health
            metadata.wandSummary = wand
            return SlotPickerStyle.previewLine(metadata, maxWidth: chars * BitmapFont.glyphWidth)
        }
        XCTAssertEqual(line(chars: 30), "HP 125/125  Gunpowder Blast +7")
        XCTAssertEqual(line(chars: 29), "HP 125/125  Gunpowder B... +7")
        XCTAssertEqual(line(chars: 28), "HP 125/125  Gunpowder... +7", "no space before the dots")
        XCTAssertEqual(line(wand: "No spells", chars: 18), "HP 125/125  No...")
        XCTAssertEqual(line(chars: 19), "HP 125/125  G... +7")
        XCTAssertEqual(line(chars: 18), "HP 125/125", "too little room for a name")
        XCTAssertEqual(line(chars: 9), "", "HP is never cut")
        XCTAssertEqual(line(health: nil, chars: 30), "Gunpowder Blast +7")
        XCTAssertEqual(line(health: nil, chars: 10), "Gunp... +7")
        XCTAssertEqual(line(wand: nil, chars: 30), "HP 125/125")
        XCTAssertNil(line(health: nil, wand: nil, chars: 30))
    }

    func testLegacySidecarCardDrawsNoPreview() throws {
        let sidecar = """
            {"slotIndex":1,"seed":"7","level":2,"biomeName":"caves","depthY":7,"runGold":30,\
            "playTimeTicks":600,"saveDate":"2025-12-06T05:46:40Z","formatVersion":4,"fileSize":27}
            """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let legacy = try decoder.decode(SaveSlotMetadata.self, from: Data(sidecar.utf8))

        func firstCard(_ metadata: SaveSlotMetadata) throws -> (card: DisplayRect, texts: [String]) {
            let list = HUDLayout.slotPicker(
                width: 800, height: 450,
                state: state(statuses: [.occupied(metadata)], width: 800, height: 450)
            )
            let card = try XCTUnwrap(cardRects(list).first)
            return (card, texts(list).filter { contains(card, $0.rect) }.map(\.text))
        }
        let old = try firstCard(legacy)
        XCTAssertEqual(old.texts.count, 5, "\(old.texts)")
        XCTAssertFalse(old.texts.contains { $0.hasPrefix("HP ") }, "\(old.texts)")
        XCTAssertEqual(old.card.height, try firstCard(previewed).card.height)
    }

    func testPreviewCardsFitEveryCanvasInLoadMode() throws {
        for spec in Self.canvases {
            let canvas = try XCTUnwrap(HUDCanvas(destinationWidth: spec.destinationWidth,
                                                 destinationHeight: spec.destinationHeight), spec.name)
            let label = "\(spec.name) \(canvas.width)x\(canvas.height)"
            let canvasState = state(
                statuses: [.occupied(previewed), .corrupted, .empty],
                statusError: "Failed to load run from slot 1: damaged",
                width: canvas.width, height: canvas.height
            )
            var ui = GameUI.standard(canvas: canvas)
            let list = ui.displayList(state: canvasState)
            let onCanvas = DisplayRect(x: 0, y: 0, width: canvas.width, height: canvas.height)
            for item in list.items {
                guard let itemRect = rect(of: item) else { continue }
                XCTAssertTrue(contains(onCanvas, itemRect), "\(label): \(item) leaves the canvas")
            }

            let header = HUDLayout.titleHeader(width: canvas.width, height: canvas.height)
            let frame = try XCTUnwrap(HUDLayout.slotPickerFrame(width: canvas.width, height: canvas.height,
                                                                state: canvasState), label)
            XCTAssertGreaterThanOrEqual(frame.top, header.contentTop, label)
            let errorLine = try XCTUnwrap(texts(list).first { $0.text.hasPrefix("Failed") }, label)
            let picker = HUDLayout.slotPicker(width: canvas.width, height: canvas.height, state: canvasState)
            for item in picker.items {
                guard let itemRect = rect(of: item) else { continue }
                XCTAssertGreaterThanOrEqual(itemRect.y, errorLine.rect.y + errorLine.rect.height,
                                            "\(label): \(item) overlaps the error line")
            }
            let logo = try XCTUnwrap(texts(list).first { $0.text == "NOIRPX" }, label)
            let version = try XCTUnwrap(texts(list).first { $0.text == "v0" }, label)

            let cards = cardRects(picker)
            XCTAssertEqual(cards.count, 3, label)
            for card in cards {
                XCTAssertTrue(contains(onCanvas, card), label)
                XCTAssertFalse(overlaps(header.logoRect, card), "\(label): logo")
                XCTAssertFalse(overlaps(logo.rect, card), "\(label): logo text")
                XCTAssertFalse(overlaps(version.rect, card), "\(label): version")
            }

            let cardTexts = texts(picker).filter { contains(cards[0], $0.rect) }
            let preview = try XCTUnwrap(cardTexts.first { $0.text.hasPrefix("HP 73/100") }, label)
            for other in cardTexts where other.text != preview.text {
                XCTAssertFalse(overlaps(preview.rect, other.rect), "\(label): preview overlaps \(other.text)")
            }

            let regions = picker.items.compactMap { item -> (rect: DisplayRect, tag: DisplayActionTag)? in
                if case .hitRegion(let r, let tag) = item { return (r, tag) }
                return nil
            }
            let delete = try XCTUnwrap(regions.first { $0.tag == .slotDeleteRequest(2) }, label).rect
            let close = try XCTUnwrap(regions.first { $0.tag == .slotPickerClose }, label).rect
            XCTAssertTrue(contains(onCanvas, delete) && contains(onCanvas, close), label)
            XCTAssertTrue(contains(cards[1], delete), "\(label): Delete leaves its card")
            let boxes = cards + [close]
            for (index, first) in boxes.enumerated() {
                for second in boxes[(index + 1)...] {
                    XCTAssertFalse(overlaps(first, second), "\(label): cards and Close overlap")
                }
            }
            for box in [cards[0], cards[2], close] {
                XCTAssertFalse(overlaps(delete, box), "\(label): Delete overlaps")
            }
        }
    }

    // MARK: - Delete button

    func testDeleteRegionOnlyOnCorruptedCards() {
        func deleteSlots(_ statuses: [SaveSlotStatus]) -> [Int] {
            HUDLayout.slotPicker(width: 480, height: 270, state: state(statuses: statuses)).items.compactMap { item in
                if case .hitRegion(_, .slotDeleteRequest(let slot)) = item { return slot }
                return nil
            }
        }
        XCTAssertEqual(deleteSlots([.occupied(occupied), .corrupted, .empty]), [2])
        XCTAssertEqual(deleteSlots([.corrupted, .corrupted, .corrupted]), [1, 2, 3])
        XCTAssertEqual(deleteSlots([.occupied(occupied), .empty, .empty]), [])
        XCTAssertEqual(deleteSlots(SaveSlotStatus.allEmpty), [])
        XCTAssertEqual(deleteSlots([.corrupted]), [1], "a short status array pads with empty cards")
    }

    func testDeleteRegionInsideCardClearOfCloseOnEveryCanvas() throws {
        var sawColumns = false
        var sawStack = false
        for spec in Self.canvases {
            let canvas = try XCTUnwrap(HUDCanvas(destinationWidth: spec.destinationWidth,
                                                 destinationHeight: spec.destinationHeight), spec.name)
            let label = "\(spec.name) \(canvas.width)x\(canvas.height)"
            let canvasState = state(width: canvas.width, height: canvas.height)
            var ui = GameUI.standard(canvas: canvas)
            _ = ui.displayList(state: canvasState)
            let pickerList = HUDLayout.slotPicker(width: canvas.width, height: canvas.height, state: canvasState)
            let cards = cardRects(pickerList)
            XCTAssertEqual(cards.count, 3, label)
            if Set(cards.map(\.y)).count == 1 { sawColumns = true } else { sawStack = true }

            let delete = try XCTUnwrap(pickerList.items.compactMap { item -> DisplayRect? in
                if case .hitRegion(let rect, .slotDeleteRequest(2)) = item { return rect }
                return nil
            }.first, label)
            let close = try XCTUnwrap(pickerList.items.compactMap { item -> DisplayRect? in
                if case .hitRegion(let rect, .slotPickerClose) = item { return rect }
                return nil
            }.first, label)
            XCTAssertTrue(contains(cards[1], delete), "\(label): Delete leaves its card")
            XCTAssertFalse(overlaps(delete, close), "\(label): Delete overlaps Close")
            XCTAssertGreaterThanOrEqual(delete.width, 44, label)
            XCTAssertGreaterThanOrEqual(delete.height, 44, label)
            XCTAssertEqual(ui.hitTest(x: delete.x + delete.width / 2, y: delete.y + delete.height / 2),
                           .slotDeleteRequest(2), label)
        }
        XCTAssertTrue(sawColumns, "no canvas exercised the side-by-side layout")
        XCTAssertTrue(sawStack, "no canvas exercised the stacked layout")
    }

    func testDeleteDialogOverLoadPickerLeavesOnlyDialogRegions() throws {
        let canvas = try XCTUnwrap(HUDCanvas(destinationWidth: 480, destinationHeight: 270, designHeight: 270))
        var ui = GameUI.standard(canvas: canvas)
        let confirming = state(confirmation: SlotConfirmation(kind: .delete, slot: 2))
        let list = ui.displayList(state: confirming)
        let tags = list.items.compactMap(\.actionTag)
        XCTAssertEqual(tags, [.hudPanel, .slotDeleteCancel, .slotDeleteConfirm])

        let pickerOnly = HUDLayout.slotPicker(width: 480, height: 270, state: confirming)
        XCTAssertTrue(pickerOnly.items.compactMap(\.actionTag).isEmpty, "the picker underneath adds no regions")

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
}
