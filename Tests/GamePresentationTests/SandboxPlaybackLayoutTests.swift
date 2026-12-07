import XCTest
@testable import GamePresentation
import SimulationCore

/// The scenario playback view (`DisplayListState.sandboxPlayback` drawn by
/// `GameUI.standard`): the scenario title, Restart, and Title are on screen
/// inside the safe area, "Finished" appears only once the time box has run
/// out, and no in-run control (panels, touch controls, pause, HUD bar) draws
/// or registers a hit region.
final class SandboxPlaybackLayoutTests: XCTestCase {
    private let insets = HUDInsets(top: 28, left: 24, bottom: 0, right: 24)

    private var canvases: [HUDCanvas] {
        var drawables: [(Int, Int)] = []
        for drawableHeight in [450, 612, 900, 1224, 2000, 2880] {
            for aspect in [(16, 9), (4, 3), (21, 9)] {
                drawables.append((drawableHeight * aspect.0 / aspect.1, drawableHeight))
            }
        }
        drawables += [(1179, 2556), (2556, 1179), (750, 1334), (1334, 750)]
        return drawables.map { HUDCanvas(destinationWidth: $0.0, destinationHeight: $0.1)! }
    }

    /// Wider than the safe width of the phone portrait canvases, not of the wide ones.
    private let longTitle = "A scenario title long enough to overflow every phone portrait canvas width"

    private func state(_ playback: SandboxPlaybackDisplay, canvas: HUDCanvas,
                       insets: HUDInsets? = nil) -> DisplayListState {
        .sandboxPlayback(playback, version: "0.0.0", viewportWidth: canvas.width, viewportHeight: canvas.height,
                         safeAreaInsets: insets ?? self.insets)
    }

    private func texts(_ list: DisplayList) -> [(rect: DisplayRect, text: String)] {
        list.items.compactMap { item in
            if case .text(let rect, let runs, _) = item { return (rect, runs.map(\.text).joined()) }
            return nil
        }
    }

    private func overlaps(_ a: DisplayRect, _ b: DisplayRect) -> Bool {
        a.x < b.x + b.width && b.x < a.x + a.width && a.y < b.y + b.height && b.y < a.y + a.height
    }

    func testPlaybackShowsTitleRestartAndTitleInsideTheSafeAreaAcrossCanvases() {
        for canvas in canvases {
            for finished in [false, true] {
                for error: String? in [nil, "castFailed(tick: 0, spell: \"firebolt\")"] {
                    for title in ["Lava meets water", longTitle] {
                        let context = "\(canvas.width)x\(canvas.height) finished \(finished) error \(error ?? "nil") \(title)"
                        let display = SandboxPlaybackDisplay(title: title, finished: finished, error: error)
                        var ui = GameUI.standard(canvas: canvas)
                        let list = ui.displayList(state: state(display, canvas: canvas))

                        let tags = list.actionTags()
                        XCTAssertEqual(tags.count, 2, context)
                        XCTAssertEqual(Set(tags), [.sandboxRestart, .sandboxToTitle], "only Restart and Title: \(context)")

                        let lines = texts(list)
                        let left = insets.left
                        let right = canvas.width - insets.right
                        for (rect, text) in lines {
                            XCTAssertTrue(rect.x >= left && rect.x + rect.width <= right && rect.y >= insets.top
                                          && rect.y + rect.height <= canvas.height - insets.bottom,
                                          "\(text) \(rect) outside the safe area: \(context)")
                        }
                        for case .hitRegion(let rect, let tag) in list.items {
                            XCTAssertTrue(rect.x >= left && rect.x + rect.width <= right && rect.y >= insets.top,
                                          "\(tag) outside the safe area: \(context)")
                            XCTAssertGreaterThanOrEqual(rect.width, 44, "\(tag) under the touch target: \(context)")
                            XCTAssertGreaterThanOrEqual(rect.height, 44, "\(tag) under the touch target: \(context)")
                            XCTAssertEqual(list.hitTest(x: rect.x + rect.width / 2, y: rect.y + rect.height / 2), tag, context)
                        }
                        let buttons = list.items.compactMap { item -> DisplayRect? in
                            if case .hitRegion(let rect, _) = item { return rect }
                            return nil
                        }

                        // The title line: the scenario title, whole or as an ellipsized prefix.
                        let shownTitles = lines.map(\.text).filter { text in
                            text == title || (text.hasSuffix("...") && title.hasPrefix(String(text.dropLast(3))))
                        }
                        XCTAssertEqual(shownTitles.count, 1, "the title once: \(context)")
                        let shownTitle = shownTitles.first ?? ""
                        if title != longTitle {
                            XCTAssertEqual(shownTitle, title, "a short title shows whole: \(context)")
                        }
                        if shownTitle.hasSuffix("...") {
                            XCTAssertGreaterThanOrEqual(shownTitle.count - 3, 6, "a readable prefix: \(context)")
                            // Title, gap, Restart, gap, Title, and the panel's side padding exceed the panel limit.
                            let limit = canvas.width > canvas.height ? canvas.width * 45 / 100 : right - left
                            let row = BitmapFont.textWidth(title) + 6 + buttons.reduce(6) { $0 + $1.width }
                                + 2 * HUDLayout.innerPadding(forHeight: canvas.height)
                            XCTAssertGreaterThan(row, limit, "ellipsized only when too wide: \(context)")
                        }

                        XCTAssertEqual(lines.filter { $0.text == "Finished" }.count, finished ? 1 : 0, context)
                        XCTAssertEqual(lines.contains { $0.text.hasPrefix("castFailed") }, error != nil, context)

                        // Title, Finished, and error lines and the two buttons are pairwise disjoint.
                        let freeLines = lines.filter { line in !buttons.contains { overlaps($0, line.rect) } }.map(\.rect)
                        let blocks = buttons + freeLines
                        for (index, a) in blocks.enumerated() {
                            for b in blocks[(index + 1)...] {
                                XCTAssertFalse(overlaps(a, b), "\(a) overlaps \(b): \(context)")
                            }
                        }
                        // Button labels sit inside their buttons.
                        for line in lines where buttons.contains(where: { overlaps($0, line.rect) }) {
                            let owner = buttons.first { overlaps($0, line.rect) }!
                            XCTAssertTrue(line.rect.x >= owner.x && line.rect.x + line.rect.width <= owner.x + owner.width,
                                          "\(line.text) clipped: \(context)")
                            XCTAssertTrue(["Restart", "Title"].contains(line.text), "\(line.text) inside a button: \(context)")
                        }
                    }
                }
            }
        }
    }

    /// Nothing but the playback panel draws: the standard tree's output is the
    /// playback component's alone (no HUD bar, panels, touch controls, pause,
    /// map, or death summary), so no hidden in-run control has a hit region.
    func testOnlyThePlaybackBarDraws() throws {
        for canvas in canvases {
            for touchTarget in [27, 44, 66] {
                let display = SandboxPlaybackDisplay(title: "Lava meets water", finished: true)
                let s = DisplayListState.sandboxPlayback(display, version: "0.0.0", viewportWidth: canvas.width,
                                                         viewportHeight: canvas.height, safeAreaInsets: insets,
                                                         minimumTouchTarget: touchTarget)
                var ui = GameUI.standard(canvas: canvas)
                let list = ui.displayList(state: s)
                var component = SandboxPlaybackComponent()
                var alone = DisplayList(width: canvas.width, height: canvas.height)
                component.renderScaled(into: &alone, state: s,
                                       provider: ScaledFrameProvider(scale: 1, outerPadding: 8, fontSize: 12, lineHeight: 14))
                XCTAssertFalse(alone.items.isEmpty)
                XCTAssertEqual(list.items, alone.items, "\(canvas.width)x\(canvas.height) touch \(touchTarget)")
                XCTAssertEqual(component.frame.rect, alone.items.first?.frame, "the frame is the panel")
            }
        }
        var bar = HudBar()
        var list = DisplayList(width: 800, height: 450)
        let s = DisplayListState.sandboxPlayback(SandboxPlaybackDisplay(title: "T"), version: "0.0.0",
                                                 viewportWidth: 800, viewportHeight: 450)
        bar.renderScaled(into: &list, state: s,
                         provider: ScaledFrameProvider(scale: 1, outerPadding: 8, fontSize: 12, lineHeight: 14))
        XCTAssertTrue(list.items.isEmpty, "no meters during playback")
        XCTAssertEqual(bar.frame, ComponentFrame())
    }

    /// No hidden in-run control has a hit region during playback: every
    /// standard child other than the playback panel draws nothing for the
    /// playback state, and the two components whose own guards are the only
    /// thing hiding them (HUD bar, wand strip) are checked against a state that
    /// would otherwise show them.
    func testNoStandardComponentOtherThanPlaybackDrawsDuringPlayback() {
        let provider = ScaledFrameProvider(scale: 1, outerPadding: 8, fontSize: 12, lineHeight: 14)
        for canvas in canvases {
            let s = state(SandboxPlaybackDisplay(title: "T", finished: true), canvas: canvas)
            for child in GameUI.standard(canvas: canvas).children where !(child is SandboxPlaybackComponent) {
                var copy = child
                var list = DisplayList(width: canvas.width, height: canvas.height)
                copy.renderScaled(into: &list, state: s, provider: provider)
                XCTAssertTrue(list.items.isEmpty, "\(child.id) draws during playback: \(canvas.width)x\(canvas.height)")
            }
        }

        let wand = Wand(slots: [Spell(blueprint: .placeholder), nil, Spell(blueprint: .placeholder), nil],
                        activeSlotIndex: 1)
        func inRunState(sandboxPlayback: SandboxPlaybackDisplay?) -> DisplayListState {
            DisplayListState(version: "0.0.0", worldKind: .cave, seed: 42, worldWidth: 1024, worldHeight: 512,
                             position: CellPosition(x: 0, y: 0), tick: 10, outcome: .playing, health: 2, maxHealth: 3,
                             energy: 90, maxEnergy: 180, selectedMaterial: .sand, wand: wand, nextWandSlot: 0,
                             viewportWidth: 800, viewportHeight: 450, safeAreaInsets: .zero,
                             sandboxPlayback: sandboxPlayback)
        }
        func draws<C: UIComponent>(_ component: C, _ state: DisplayListState) -> Bool {
            var copy = component
            var list = DisplayList(width: 800, height: 450)
            copy.renderScaled(into: &list, state: state, provider: provider)
            return !list.items.isEmpty
        }
        let playing = inRunState(sandboxPlayback: SandboxPlaybackDisplay(title: "T"))
        let normal = inRunState(sandboxPlayback: nil)
        XCTAssertFalse(draws(WandSlotStrip(), playing), "no wand strip during playback")
        XCTAssertFalse(draws(HudBar(), playing), "no HUD bar during playback")
        XCTAssertTrue(draws(WandSlotStrip(), normal), "the same state shows the wand strip outside playback")
        XCTAssertTrue(draws(HudBar(), normal), "the same state shows the HUD bar outside playback")
    }

    /// The panel is an opaque fill in the top-left corner of the safe area that
    /// ends the inner padding (at most 10 px) past its rows on every side, takes
    /// at most 45% of a landscape canvas's width, and is one control row tall
    /// on landscape canvases for a short title, not finished, with no error.
    func testPanelHugsItsRowsInTheTopLeftCornerOfTheSafeArea() {
        let cases: [(finished: Bool, error: String?)] = [(false, nil), (true, nil), (true, "boom")]
        for canvas in canvases {
            for insets in [HUDInsets.zero, self.insets] {
                for (finished, error) in cases {
                    for title in ["Lava meets water", "Crawler and scuttler at two lava trenches", longTitle] {
                        let context = "\(canvas.width)x\(canvas.height) insets \(insets) finished \(finished) "
                            + "error \(error ?? "nil") \(title)"
                        let list = HUDLayout.sandboxPlayback(
                            width: canvas.width, height: canvas.height,
                            state: state(SandboxPlaybackDisplay(title: title, finished: finished, error: error),
                                         canvas: canvas, insets: insets))
                        guard case .fillRect(let panel, let color)? = list.items.first else {
                            XCTFail("no panel: \(context)")
                            continue
                        }
                        XCTAssertEqual(color.a, 255, "the panel is opaque: \(context)")

                        let padding = HUDLayout.innerPadding(forHeight: canvas.height)
                        XCTAssertLessThanOrEqual(padding, 10)
                        let content = list.items.dropFirst().compactMap(\.frame)
                        let minX = content.map(\.x).min() ?? 0
                        let minY = content.map(\.y).min() ?? 0
                        let maxX = content.map { $0.x + $0.width }.max() ?? 0
                        let maxY = content.map { $0.y + $0.height }.max() ?? 0
                        XCTAssertEqual(panel.x, minX - padding, "left edge: \(context)")
                        XCTAssertEqual(panel.y, minY - padding, "top edge: \(context)")
                        XCTAssertEqual(panel.x + panel.width, maxX + padding, "right edge: \(context)")
                        XCTAssertEqual(panel.y + panel.height, maxY + padding, "bottom edge: \(context)")

                        XCTAssertGreaterThanOrEqual(panel.x, insets.left, "inside the safe area: \(context)")
                        XCTAssertGreaterThanOrEqual(panel.y, insets.top, "inside the safe area: \(context)")
                        XCTAssertLessThanOrEqual(panel.x + panel.width, canvas.width - insets.right,
                                                 "inside the safe area: \(context)")

                        guard canvas.width > canvas.height else { continue }
                        XCTAssertLessThanOrEqual(panel.width, canvas.width * 45 / 100, "width share: \(context)")
                        let restart = list.items.compactMap { item -> DisplayRect? in
                            if case .hitRegion(let rect, .sandboxRestart) = item { return rect }
                            return nil
                        }.first
                        if title == "Lava meets water", !finished, error == nil, let restart {
                            XCTAssertEqual(panel.height, restart.height + 2 * padding, "one row: \(context)")
                        }
                    }
                }
            }
        }
    }

    func testFinishedMovesBelowTheButtonsWhenTheRowIsTooNarrow() throws {
        // 235 px wide (phone portrait) with 40 px side insets: the title "T",
        // Restart, Title, and Finished do not fit one row.
        let canvas = try XCTUnwrap(HUDCanvas(destinationWidth: 1179, destinationHeight: 2556))
        let list = HUDLayout.sandboxPlayback(width: canvas.width, height: canvas.height,
                                             state: state(SandboxPlaybackDisplay(title: "T", finished: true), canvas: canvas,
                                                          insets: HUDInsets(top: 28, left: 40, bottom: 0, right: 40)))
        let finished = try XCTUnwrap(texts(list).first { $0.text == "Finished" })
        let titleLine = try XCTUnwrap(texts(list).first { $0.text == "T" })
        let restart = try XCTUnwrap(list.items.compactMap { item -> DisplayRect? in
            if case .hitRegion(let rect, .sandboxRestart) = item { return rect }
            return nil
        }.first)
        XCTAssertGreaterThanOrEqual(finished.rect.y, restart.y + restart.height)
        XCTAssertEqual(finished.rect.x, titleLine.rect.x, "Finished starts the next row")

        let wide = HUDLayout.sandboxPlayback(width: 800, height: 450,
                                             state: .sandboxPlayback(SandboxPlaybackDisplay(title: "T", finished: true),
                                                                     version: "0", viewportWidth: 800, viewportHeight: 450))
        let inline = try XCTUnwrap(texts(wide).first { $0.text == "Finished" })
        let title = try XCTUnwrap(wide.items.compactMap { item -> DisplayRect? in
            if case .hitRegion(let rect, .sandboxToTitle) = item { return rect }
            return nil
        }.first)
        XCTAssertEqual(inline.rect.y, title.y, "Finished follows the buttons on a wide canvas")
        XCTAssertGreaterThan(inline.rect.x, title.x + title.width)
    }

    /// The title sits left of Restart on the button row when the row leaves it
    /// room, and on its own row above the buttons on a narrow phone portrait
    /// canvas.
    func testTitleSharesTheButtonRowUnlessTheCanvasIsTooNarrow() throws {
        func layout(_ canvas: HUDCanvas) -> (title: DisplayRect, restart: DisplayRect)? {
            let list = HUDLayout.sandboxPlayback(width: canvas.width, height: canvas.height,
                                                 state: state(SandboxPlaybackDisplay(title: "Lava meets water"),
                                                              canvas: canvas))
            guard let title = texts(list).first(where: { $0.text == "Lava meets water" })?.rect,
                  let restart = list.items.compactMap({ item -> DisplayRect? in
                      if case .hitRegion(let rect, .sandboxRestart) = item { return rect }
                      return nil
                  }).first else { return nil }
            return (title, restart)
        }
        let wide = try XCTUnwrap(layout(XCTUnwrap(HUDCanvas(destinationWidth: 2556, destinationHeight: 1456))))
        XCTAssertEqual(wide.title.y, wide.restart.y, "one row on a landscape canvas")
        XCTAssertLessThan(wide.title.x + wide.title.width, wide.restart.x)

        let narrow = try XCTUnwrap(layout(XCTUnwrap(HUDCanvas(destinationWidth: 1179, destinationHeight: 2556))))
        XCTAssertLessThanOrEqual(narrow.title.y + narrow.title.height, narrow.restart.y, "title row above the buttons")
        XCTAssertEqual(narrow.title.x, narrow.restart.x)
    }

    func testPlaybackStateKeepsEveryInRunFieldAtItsDefault() {
        let s = DisplayListState.sandboxPlayback(SandboxPlaybackDisplay(title: "T"), version: "1.2.3",
                                                 viewportWidth: 800, viewportHeight: 450,
                                                 safeAreaInsets: insets, minimumTouchTarget: 50, textScale: 1.5,
                                                 reducedMotion: true, highContrast: true, colorblindMode: "tritanopia")
        XCTAssertEqual(s.sandboxPlayback, SandboxPlaybackDisplay(title: "T"))
        XCTAssertNil(s.sandboxList)
        XCTAssertFalse(s.touchControls || s.worldMapOpen || s.inventoryOpen || s.materialPickerOpen || s.debugPanelOpen)
        XCTAssertFalse(s.pauseOpen || s.settingsOpen || s.titleScreen || s.seedEntryOpen || s.showCraftingGrid
                       || s.wandEditMode)
        XCTAssertNil(s.outcome)
        XCTAssertNil(s.hoverLabel)
        XCTAssertNil(s.health)
        XCTAssertEqual(s.minimumTouchTarget, 50)
        XCTAssertEqual(s.safeAreaInsets, insets)
        XCTAssertEqual(s.textScale, 1.5)
        XCTAssertTrue(s.reducedMotion && s.highContrast)
        XCTAssertEqual(s.colorblindMode, "tritanopia")
        XCTAssertEqual(HUDLayout.sandboxPlayback(width: 800, height: 450, state: .empty).items, [],
                       "no playback panel outside playback")
    }
}
