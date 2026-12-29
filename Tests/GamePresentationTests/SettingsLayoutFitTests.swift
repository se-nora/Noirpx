import XCTest
import SimulationCore
@testable import GamePresentation

/// The Settings panel stays inside the safe area, and every tab button and
/// control stays inside the panel, on every tab and canvas shape.
final class SettingsLayoutFitTests: XCTestCase {

    private struct Canvas {
        let name: String
        let width: Int
        let height: Int
        var insets = HUDInsets.zero
    }

    private let canvases: [Canvas] = [
        // 1343x767 pt window at scale 2, as headless capture renders it
        Canvas(name: "mac default", width: 895, height: 511),
        Canvas(name: "mac title bar", width: 895, height: 511, insets: HUDInsets(top: 22, left: 0, bottom: 0, right: 0)),
        Canvas(name: "phone portrait", width: 235, height: 511, insets: HUDInsets(top: 36, left: 0, bottom: 21, right: 0)),
        Canvas(name: "large phone portrait", width: 220, height: 478, insets: HUDInsets(top: 31, left: 0, bottom: 17, right: 0)),
        Canvas(name: "small phone portrait", width: 375, height: 667, insets: HUDInsets(top: 20, left: 0, bottom: 0, right: 0)),
        Canvas(name: "phone landscape", width: 852, height: 393, insets: HUDInsets(top: 0, left: 59, bottom: 21, right: 59)),
        Canvas(name: "short", width: 480, height: 270),
    ]

    private func state(_ tab: SettingsTab, textScale: Float = 1, insets: HUDInsets = .zero) -> DisplayListState {
        DisplayListState(
            version: "0.44.0", worldKind: .cave, seed: 42, worldWidth: 256, worldHeight: 128,
            position: CellPosition(x: 40, y: 60), tick: 100, outcome: .playing,
            health: 2, maxHealth: 3, energy: 2, maxEnergy: 3, selectedMaterial: .sand,
            wand: Wand(slots: [Spell(blueprint: .placeholder), nil, nil, nil]),
            manaPool: ManaPool(startingMana: 80), showCraftingGrid: false,
            craftingAllowed: false, craftingGrid: CraftingGrid(),
            settingsOpen: true, settingsTab: tab, textScale: textScale,
            viewportWidth: 480, viewportHeight: 270, safeAreaInsets: insets
        )
    }

    private func contains(_ outer: DisplayRect, _ inner: DisplayRect) -> Bool {
        inner.x >= outer.x && inner.y >= outer.y
            && inner.x + inner.width <= outer.x + outer.width
            && inner.y + inner.height <= outer.y + outer.height
    }

    private func rect(of item: DisplayItem) -> DisplayRect? {
        switch item {
        case .fillRect(let rect, _): return rect
        case .roundRect(let rect, _, _): return rect
        case .strokeRect(let rect, _, _): return rect
        case .text(let rect, _, _): return rect
        case .hitRegion(let rect, _): return rect
        default: return nil
        }
    }

    func testEveryRectStaysInsidePanelAndPanelInsideSafeArea() {
        for canvas in canvases {
            for tab in SettingsTab.allCases {
                for textScale: Float in [0.75, 1, 2] {
                    let label = "\(canvas.name), \(tab.label), text scale \(textScale)"
                    let list = HUDLayout.settingsScreen(width: canvas.width, height: canvas.height,
                                                        state: state(tab, textScale: textScale, insets: canvas.insets))
                    // Items 0 and 1 are the full-canvas scrim and its hit region; 2 is panel .hudPanel hitRegion; 3 is the panel visual.
                    guard list.items.count > 4, let panel = rect(of: list.items[3]) else {
                        XCTFail("no panel: \(label)")
                        continue
                    }
                    let safe = DisplayRect(x: canvas.insets.left, y: canvas.insets.top,
                                           width: canvas.width - canvas.insets.left - canvas.insets.right,
                                           height: canvas.height - canvas.insets.top - canvas.insets.bottom)
                    XCTAssertTrue(contains(safe, panel), "panel \(panel) outside safe area: \(label)")
                    for item in list.items.dropFirst(3) {
                        guard let inner = rect(of: item) else {
                            XCTFail("unchecked item \(item): \(label)")
                            continue
                        }
                        XCTAssertTrue(contains(panel, inner), "\(item) outside panel \(panel): \(label)")
                    }
                }
            }
        }
    }

    func testHitRegionsMatchDrawnButtonsAndDoNotOverlap() {
        for canvas in canvases {
            for tab in SettingsTab.allCases {
                let list = HUDLayout.settingsScreen(width: canvas.width, height: canvas.height,
                                                    state: state(tab, insets: canvas.insets))
                var drawn: [DisplayRect] = []
                var regions: [(DisplayRect, DisplayActionTag)] = []
                for item in list.items.dropFirst(2) {
                    if case .roundRect(let rect, _, _) = item { drawn.append(rect) }
                    if case .hitRegion(let rect, let tag) = item {
                        // Skip .hudPanel hitRegion (panel absorption) — it intentionally overlaps
                        // all content hitRegions (tabs, sliders, close button) and wins via
                        // reverse-order hitTest only for empty panel space. It is not a button.
                        if tag != .hudPanel {
                            regions.append((rect, tag))
                        }
                    }
                }
                for other in SettingsTab.allCases {
                    let tabRegion = regions.first { $0.1 == .settingsTab(other) }
                    XCTAssertNotNil(tabRegion, "\(canvas.name): no hit region for \(other.label)")
                    if let tabRegion {
                        XCTAssertTrue(drawn.contains(tabRegion.0), "\(canvas.name): \(other.label) hit region is not its button")
                        XCTAssertGreaterThanOrEqual(tabRegion.0.width, BitmapFont.textWidth(other.label),
                                                    "\(canvas.name): \(other.label) label wider than its tab")
                    }
                }
                for (index, region) in regions.enumerated() {
                    XCTAssertTrue(region.0.width > 0 && region.0.height > 0, "\(canvas.name): empty \(region.1)")
                    for later in regions.dropFirst(index + 1) {
                        let a = region.0, b = later.0
                        let overlaps = a.x < b.x + b.width && b.x < a.x + a.width
                            && a.y < b.y + b.height && b.y < a.y + a.height
                        XCTAssertFalse(overlaps, "\(canvas.name), \(tab.label): \(region.1) overlaps \(later.1)")
                    }
                }
            }
        }
    }

    func testTabLabelsAreVerticallyCentered() {
        let list = HUDLayout.settingsScreen(width: 895, height: 511, state: state(.audio))
        for tab in SettingsTab.allCases {
            let label = list.items.compactMap { item -> (DisplayRect, Int)? in
                if case .text(let rect, let runs, let baseline) = item, runs.first?.text == tab.label { return (rect, baseline) }
                return nil
            }.first
            let button = list.items.compactMap { item -> DisplayRect? in
                if case .hitRegion(let rect, let tag) = item, tag == .settingsTab(tab) { return rect }
                return nil
            }.first
            XCTAssertEqual(label?.0.y, button?.y)
            XCTAssertEqual(label?.1, button.map { BitmapFont.centeredBaseline(inHeight: $0.height) })
        }
    }

    func testSoundEffectsCreditShowsOnEveryTabClearOfItsContent() {
        let credit = "Sound effects powered by Stability AI"
        for canvas in canvases {
            for tab in SettingsTab.allCases {
                let label = "\(canvas.name), \(tab.label)"
                let list = HUDLayout.settingsScreen(width: canvas.width, height: canvas.height,
                                                    state: state(tab, insets: canvas.insets))
                guard list.items.count > 4, let panel = rect(of: list.items[3]) else {
                    XCTFail("no panel: \(label)")
                    continue
                }
                var lines: [(text: String, rect: DisplayRect)] = []
                var content: [DisplayRect] = []
                // Items 0-1: scrim fill + hitRegion. 2: panel hitRegion (absorption).
                // 3: panel roundRect. 4: panel strokeRect (border). Content starts at 5.
                for item in list.items.dropFirst(5) {
                    if case .text(let rect, let runs, _) = item, let text = runs.first?.text,
                       text.contains(" "), credit.contains(text) {
                        lines.append((text, rect))
                    } else if let other = rect(of: item) {
                        content.append(other)
                    }
                }
                XCTAssertEqual(lines.map(\.text).joined(separator: " "), credit, label)
                for line in lines {
                    XCTAssertTrue(contains(panel, line.rect), "\(line.text) outside panel \(panel): \(label)")
                    XCTAssertGreaterThanOrEqual(line.rect.width, BitmapFont.textWidth(line.text), label)
                    for other in content {
                        let overlaps = line.rect.x < other.x + other.width && other.x < line.rect.x + line.rect.width
                            && line.rect.y < other.y + other.height && other.y < line.rect.y + line.rect.height
                        XCTAssertFalse(overlaps, "\(line.text) overlaps \(other): \(label)")
                    }
                }
            }
        }
    }

    /// Phones by window and safe-area sizes in points, mapped as the app maps them at scale 2.
    private func phoneCanvases() throws -> [Canvas] {
        let phones = [(width: 440, height: 956, top: 62, bottom: 34),
                      (width: 375, height: 667, top: 20, bottom: 0)]
        return try phones.map { phone in
            let canvas = try XCTUnwrap(HUDCanvas(destinationWidth: phone.width * 2, destinationHeight: phone.height * 2))
            let insets = HUDInsets(top: phone.top * 2 / canvas.pixelScale, left: 0,
                                   bottom: phone.bottom * 2 / canvas.pixelScale, right: 0)
            return Canvas(name: "\(phone.width)x\(phone.height)", width: canvas.width, height: canvas.height, insets: insets)
        }
    }

    func testEveryCanvasAndTabHasOneScrimAndOneCloseElement() throws {
        var allCanvases = canvases + (try phoneCanvases())
        for (width, height) in [(480, 270), (480, 800), (1200, 800)] {
            for insets in [HUDInsets.zero, HUDInsets(top: 20, left: 10, bottom: 20, right: 10)] {
                allCanvases.append(Canvas(name: "\(width)x\(height), top inset \(insets.top)",
                                          width: width, height: height, insets: insets))
            }
        }
        for canvas in allCanvases {
            for tab in SettingsTab.allCases {
                let label = "\(canvas.name), \(tab.label)"
                let displayState = state(tab, insets: canvas.insets)
                let list = HUDLayout.settingsScreen(width: canvas.width, height: canvas.height, state: displayState)
                let regions = list.items.compactMap { item -> HitRegion? in
                    if case .hitRegion(let rect, let tag) = item { return HitRegion(rect: rect, tag: tag) }
                    return nil
                }
                let full = DisplayRect(x: 0, y: 0, width: canvas.width, height: canvas.height)
                XCTAssertEqual(regions.filter { $0.tag == .settingsScrim }.map(\.rect), [full], label)

                let closeRects = regions.filter { $0.tag == .settingsClose }.map(\.rect)
                XCTAssertEqual(closeRects.count, 1, label)
                let button = try XCTUnwrap(closeRects.first, label)
                XCTAssertTrue(list.items.contains { item in
                    if case .roundRect(let rect, _, _) = item { return rect == button }
                    return false
                }, "Close button is not drawn: \(label)")
                XCTAssertTrue(list.items.contains { item in
                    if case .text(let rect, let runs, _) = item { return runs.first?.text == "Close" && contains(button, rect) }
                    return false
                }, "no Close text in the button: \(label)")

                let specs = HUDAccessibility.elementSpecs(for: regions, state: displayState)
                XCTAssertEqual(specs.filter { $0.label == "Close Settings" }.map(\.rect), [button], label)
                XCTAssertFalse(specs.contains { $0.rect == full }, "element for the scrim: \(label)")
                XCTAssertFalse(specs.contains { $0.label == "Panel" }, "element for the panel: \(label)")
                XCTAssertEqual(list.hitTest(x: 0, y: 0), .settingsScrim, label)
            }
        }
    }

    func testPhoneTabLabelsClearTheirBordersAndContentClearsTheCredit() throws {
        let credit = "Sound effects powered by Stability AI"
        for phone in try phoneCanvases() {
            for tab in SettingsTab.allCases {
                for textScale: Float in [0.75, 1, 2] {
                    let label = "\(phone.name), \(tab.label), text scale \(textScale)"
                    let list = HUDLayout.settingsScreen(width: phone.width, height: phone.height,
                                                        state: state(tab, textScale: textScale, insets: phone.insets))
                    for other in SettingsTab.allCases {
                        let button = try XCTUnwrap(list.items.compactMap { item -> DisplayRect? in
                            if case .hitRegion(let rect, let tag) = item, tag == .settingsTab(other) { return rect }
                            return nil
                        }.first, label)
                        let border = try XCTUnwrap(list.items.compactMap { item -> Int? in
                            if case .strokeRect(let rect, _, let lineWidth) = item, rect == button { return lineWidth }
                            return nil
                        }.first, label)
                        // The tab bar precedes the content, so the first match is the tab.
                        let text = try XCTUnwrap(list.items.compactMap { item -> DisplayRect? in
                            if case .text(let rect, let runs, _) = item, runs.first?.text == other.label { return rect }
                            return nil
                        }.first, label)
                        XCTAssertGreaterThan(text.x, button.x + border, "\(other.label) on left border: \(label)")
                        XCTAssertLessThan(text.x + text.width, button.x + button.width - border,
                                          "\(other.label) on right border: \(label)")
                    }

                    var creditTops: [Int] = []
                    var contentBottoms: [Int] = []
                    // Items 0-1: scrim fill + hitRegion. 2: panel hitRegion (absorption).
                    // 3: panel roundRect. 4: panel strokeRect (border). Content starts at 5.
                    for item in list.items.dropFirst(5) {
                        if case .text(let rect, let runs, _) = item, let text = runs.first?.text,
                           text.contains(" "), credit.contains(text) {
                            creditTops.append(rect.y)
                        } else if let other = rect(of: item) {
                            contentBottoms.append(other.y + other.height)
                        }
                    }
                    let creditTop = try XCTUnwrap(creditTops.min(), label)
                    XCTAssertLessThanOrEqual(try XCTUnwrap(contentBottoms.max(), label), creditTop, label)
                }
            }
        }
    }

    func testAudioSliderTracksShareOneX() {
        for canvas in canvases {
            let list = HUDLayout.settingsScreen(width: canvas.width, height: canvas.height,
                                                state: state(.audio, insets: canvas.insets))
            let trackXs = list.items.compactMap { item -> Int? in
                if case .fillRect(let rect, let color) = item, color == .rgba(80, 80, 80, 255) { return rect.x }
                return nil
            }
            XCTAssertEqual(trackXs.count, 3, canvas.name)
            XCTAssertEqual(Set(trackXs).count, 1, canvas.name)
        }
    }

    // MARK: - Regression: compact layout slider thumbs do not overlap

    func testCompactLayoutSliderThumbsDoNotOverlap() {
        // "short" (480x270) forces compact metrics: panel height 270 is too small for roomy rows
        let canvas = canvases.first { $0.name == "short" }!
        let list = HUDLayout.settingsScreen(width: canvas.width, height: canvas.height,
                                            state: state(.audio, insets: canvas.insets))

        // Slider thumbs are drawn as roundRect with color .rgba(240, 240, 240, 255)
        // and are 24x24 px. Find all of them on the Audio tab.
        let thumbs = list.items.compactMap { item -> DisplayRect? in
            if case .roundRect(let rect, let color, let radius) = item,
               color == .rgba(240, 240, 240, 255),
               radius == 4,
               rect.width == 24, rect.height == 24 {
                return rect
            }
            return nil
        }
        XCTAssertEqual(thumbs.count, 3, "three slider thumbs on Audio tab for \(canvas.name)")

        // Verify compact branch is active: for height 270, lh = 14, compact rowHeight = max(24, 14+8) = 24,
        // rowGap = 4. Thumb centers are separated by rowHeight + rowGap = 28.
        // Roomy would give rowHeight = 34, rowGap = 12, center gap = 46.
        let centersY = thumbs.map { $0.y + 12 }.sorted()
        for k in 1..<centersY.count {
            let gap = centersY[k] - centersY[k - 1]
            XCTAssertEqual(gap, 28, "compact branch not active: vertical gap \(gap) != 28 (expected compact rowHeight 24 + rowGap 4) on \(canvas.name)")
        }

        // No two thumbs may overlap (compact metrics must leave enough vertical space)
        for i in 0..<thumbs.count {
            for j in (i + 1)..<thumbs.count {
                let a = thumbs[i], b = thumbs[j]
                let overlaps = a.x < b.x + b.width && b.x < a.x + a.width
                    && a.y < b.y + b.height && b.y < a.y + a.height
                XCTAssertFalse(overlaps, "compact layout: thumb \(i) \(a) overlaps thumb \(j) \(b) on \(canvas.name)")
            }
        }
    }
}
