import XCTest
@testable import GamePresentation
import SimulationCore

/// The player's status lines under the HudBar bars: which statuses show, their
/// text, color and packing, and what they push down.
final class HudBarStatusRowTests: XCTestCase {
    private let canvasWidth = 480
    private let canvasHeight = 270
    private let provider = ScaledFrameProvider(scale: 1, outerPadding: 8, fontSize: 12, lineHeight: 14)

    private func slots(_ effects: [(CreatureStatus, Int)]) -> StatusSlots {
        var slots = StatusSlots()
        for (status, ticks) in effects {
            slots.apply(StatusEffect(status: status, remainingTicks: ticks, source: .contact, potency: 0))
        }
        return slots
    }

    private func allStatuses(ticks: Int) -> StatusSlots {
        slots(CreatureStatus.allCases.map { ($0, ticks) })
    }

    private func state(statuses: StatusSlots, width: Int, height: Int, touchControls: Bool = false,
                       flask: [Material: Int] = [:]) -> DisplayListState {
        DisplayListState(
            version: "test",
            worldKind: .cave,
            seed: 42,
            worldWidth: 800,
            worldHeight: 450,
            tick: 100,
            outcome: .playing,
            health: 3,
            maxHealth: 3,
            energy: 5,
            maxEnergy: 10,
            flaskContents: flask,
            flaskCapacity: 20,
            selectedMaterial: .sand,
            wand: Wand(slots: [Spell(blueprint: .placeholder), nil, nil, nil], activeSlotIndex: 0),
            touchControls: touchControls,
            viewportWidth: width,
            viewportHeight: height,
            playerStatuses: statuses
        )
    }

    /// The HudBar alone on the layout tests' canvas.
    private func renderBar(_ statuses: StatusSlots, flask: [Material: Int] = [:]) -> (DisplayList, ComponentFrame) {
        var ui = GameUI(outputHeight: canvasHeight, designHeight: canvasHeight,
                        outerPadding: 8, fontSize: 12, lineHeight: 14)
        ui.addChild(HudBar())
        let list = ui.displayList(state: state(statuses: statuses, width: canvasWidth, height: canvasHeight, flask: flask))
        return (list, ui.children.first?.frame ?? ComponentFrame())
    }

    /// Text items whose runs are not a bar label, with their rects.
    private func statusTexts(_ list: DisplayList) -> [(rect: DisplayRect, runs: [DisplayTextRun])] {
        list.items.compactMap { item in
            guard case .text(let rect, let runs, _) = item,
                  !["HP", "MP", "LV", "FL"].contains(runs.first?.text) else { return nil }
            return (rect, runs)
        }
    }

    // MARK: - Empty

    func testEmptyStatusesDrawNoRowAndKeepClusterHeight() {
        let (list, frame) = renderBar(StatusSlots())
        XCTAssertTrue(statusTexts(list).isEmpty, "no status, no text besides the four labels")
        XCTAssertEqual(HudBar.statusLines(StatusSlots(), maxWidth: 96), [])
        let empty = state(statuses: StatusSlots(), width: canvasWidth, height: canvasHeight)
        XCTAssertEqual(HudBar.statusBlockHeight(state: empty, provider: provider), 0)
        XCTAssertEqual(HudBar.clusterHeight(state: empty, provider: provider), 4 * 8 + 3 * 4,
                       "four 8 px rows and three 4 px gaps, as before statuses existed")
        XCTAssertEqual(frame.size.height, 4 * 8 + 3 * 4)
    }

    // MARK: - Text

    func testRowListsStatusesInCaseOrderWithCeilSeconds() {
        let seconds: [Int: String] = [61: "2", 60: "1", 1: "1", 120: "2", 180: "3"]
        for (remaining, expected) in seconds {
            let effect = StatusEffect(status: .wet, remainingTicks: remaining, source: .materialWater, potency: 0)
            XCTAssertEqual(HudBar.statusText(effect), "Wet \(expected)", "\(remaining) ticks")
        }
        let never = StatusEffect(status: .berserk, remainingTicks: 0, source: .spell, potency: 0)
        XCTAssertEqual(HudBar.statusText(never), "Berserk", "a status that never expires shows no seconds")

        // Applied in reverse case order; listed in case order.
        let (list, _) = renderBar(slots([(.wet, 61), (.burning, 1)]))
        let texts = statusTexts(list)
        XCTAssertEqual(texts.count, 1)
        XCTAssertEqual(texts[0].runs.map(\.text), ["Burning 1", "  ", "Wet 2"])
        XCTAssertEqual(texts[0].runs.map(\.color),
                       [HudBar.statusColor(.burning), DisplayColor.white, HudBar.statusColor(.wet)])
        XCTAssertTrue(texts[0].runs.allSatisfy(\.bold))
    }

    func testSecondsClampAt99AndClusterKeepsWidth() {
        let electrified = StatusEffect(status: .electrified, remainingTicks: Int(Int32.max),
                                       source: .contact, potency: 0)
        XCTAssertEqual(HudBar.statusText(electrified), "Electrified 99")
        let boundary = StatusEffect(status: .wet, remainingTicks: 99 * 60, source: .materialWater, potency: 0)
        XCTAssertEqual(HudBar.statusText(boundary), "Wet 99")
        XCTAssertEqual(BitmapFont.textWidth("Electrified 99"), 84)

        let (_, withNone) = renderBar(StatusSlots())
        let (_, withAll) = renderBar(allStatuses(ticks: Int(Int32.max)))
        XCTAssertEqual(withAll.size.width, withNone.size.width, "the cluster never widens for statuses")
        XCTAssertEqual(withAll.origin.x, withNone.origin.x)
    }

    // MARK: - Packing

    func testRowWrapsAtBarRowWidth() {
        let rowWidth = HudBar.rowWidth(provider: provider)
        XCTAssertEqual(rowWidth, 96, "label 12 + gap 4 + bar 80")
        let three = slots([(.burning, 180), (.wet, 120), (.stunned, 60)])
        XCTAssertEqual(HudBar.statusLines(three, maxWidth: rowWidth), [[.burning, .wet], [.stunned]],
                       "Burning 3  Wet 2 is exactly 96 px; Stunned 1 wraps")
        XCTAssertEqual(HudBar.statusLines(three, maxWidth: rowWidth - 1), [[.burning], [.wet], [.stunned]],
                       "one pixel narrower and each of the three needs its own line")
        XCTAssertEqual(HudBar.statusLines(three, maxWidth: 1_000), [[.burning, .wet, .stunned]])
        XCTAssertEqual(HudBar.statusLines(three, maxWidth: 10), [[.burning], [.wet], [.stunned]],
                       "an entry wider than the line is never split")

        let (list, frame) = renderBar(three)
        let texts = statusTexts(list)
        XCTAssertEqual(texts.map { $0.runs.map(\.text) }, [["Burning 3", "  ", "Wet 2"], ["Stunned 1"]])
        XCTAssertEqual(texts[0].rect.width, 96)
        XCTAssertEqual(texts[0].rect.x + texts[0].rect.width, frame.maxX, "lines are right-aligned at the cluster edge")
        XCTAssertEqual(texts[1].rect.x + texts[1].rect.width, frame.maxX)
        XCTAssertEqual(texts[1].rect.y - texts[0].rect.y, 4 + BitmapFont.glyphHeight)
        XCTAssertEqual(texts[0].rect.y, frame.origin.y + 4 * 8 + 3 * 4 + 4, "the first line sits under the four bar rows")
        XCTAssertEqual(frame.size.height, 4 * 8 + 3 * 4 + 2 * (4 + 8))
    }

    func testStatusRowPushesSwatchesDownByTheBlockHeight() {
        let flask: [Material: Int] = [.water: 5]
        let (plain, plainFrame) = renderBar(StatusSlots(), flask: flask)
        let (shown, shownFrame) = renderBar(slots([(.burning, 180), (.wet, 120), (.stunned, 60)]), flask: flask)
        func swatchY(_ list: DisplayList) -> Int? {
            list.items.compactMap { item -> Int? in
                if case .strokeRect(let rect, _, _) = item, rect.height == 16 { return rect.y }
                return nil
            }.first
        }
        XCTAssertEqual(shownFrame.size.height - plainFrame.size.height, 2 * 12)
        XCTAssertEqual((swatchY(shown) ?? 0) - (swatchY(plain) ?? 0), 2 * 12)
    }

    // MARK: - Labels and colors

    func testLabelsAndColorsCoverEveryStatus() {
        let labels = CreatureStatus.allCases.map(HudBar.statusLabel)
        XCTAssertEqual(labels, ["Burning", "Wet", "Frozen", "Poisoned", "Electrified", "Stunned", "Berserk"])
        let colors = CreatureStatus.allCases.map(HudBar.statusColor)
        XCTAssertEqual(Set(colors.map { "\($0.r),\($0.g),\($0.b),\($0.a)" }).count, CreatureStatus.allCases.count,
                       "every status has its own color")
        XCTAssertFalse(colors.contains(DisplayColor.white), "the separators are the only white")
        XCTAssertEqual(HudBar.statusColor(.burning), DisplayColor.rgba(240, 120, 40))
        XCTAssertEqual(HudBar.statusColor(.wet), DisplayColor.rgba(80, 150, 240))
        XCTAssertEqual(HudBar.statusColor(.frozen), DisplayColor.rgba(170, 220, 255))
    }

    // MARK: - Placement

    func testStatusRowPushesWandStripDownWithoutOverlap() throws {
        let canvas = try XCTUnwrap(HUDCanvas(destinationWidth: 390, destinationHeight: 844))
        let everything = allStatuses(ticks: 600)

        func frames(_ statuses: StatusSlots, touchControls: Bool)
            -> (bar: ComponentFrame, strip: ComponentFrame, touchRegions: [DisplayRect]) {
            var ui = GameUI.standard(canvas: canvas)
            let list = ui.displayList(state: state(statuses: statuses, width: canvas.width, height: canvas.height,
                                                    touchControls: touchControls))
            func frame(_ id: String) -> ComponentFrame {
                ui.children.first { $0.id == id }?.frame ?? ComponentFrame()
            }
            let regions = list.items.compactMap { item -> DisplayRect? in
                if case .hitRegion(let rect, .touchControl) = item { return rect }
                return nil
            }
            return (frame("hudBar"), frame("wandSlotStrip"), regions)
        }
        func intersects(_ a: ComponentFrame, _ b: ComponentFrame) -> Bool {
            a.origin.x < b.maxX && b.origin.x < a.maxX && a.origin.y < b.maxY && b.origin.y < a.maxY
        }

        let shownState = state(statuses: everything, width: canvas.width, height: canvas.height)
        let blockHeight = HudBar.statusBlockHeight(
            state: shownState,
            provider: ScaledFrameProvider(scale: Float(canvas.pixelScale), outerPadding: 8, fontSize: 12, lineHeight: 14))
        XCTAssertGreaterThan(blockHeight, 0)

        let plain = frames(StatusSlots(), touchControls: false)
        let shown = frames(everything, touchControls: false)
        XCTAssertGreaterThan(plain.strip.size.height, 0, "the strip draws")
        XCTAssertEqual(shown.strip.origin.y - plain.strip.origin.y, blockHeight,
                       "the wand strip moves down by exactly the status block height")
        XCTAssertEqual(shown.bar.size.height - plain.bar.size.height, blockHeight)
        XCTAssertFalse(intersects(shown.bar, shown.strip))

        let touch = frames(everything, touchControls: true)
        XCTAssertFalse(intersects(touch.bar, touch.strip), "bar \(touch.bar) overlaps strip \(touch.strip)")
        XCTAssertFalse(touch.touchRegions.isEmpty)
        for region in touch.touchRegions {
            let regionFrame = ComponentFrame(origin: ComponentPoint(x: region.x, y: region.y),
                                             size: ComponentSize(width: region.width, height: region.height))
            XCTAssertFalse(intersects(touch.bar, regionFrame), "bar overlaps touch control \(region)")
            XCTAssertFalse(intersects(touch.strip, regionFrame), "strip overlaps touch control \(region)")
        }
    }
}
