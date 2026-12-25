import XCTest
@testable import GamePresentation
import SimulationCore

/// HudBar placement on the HUD canvas: top-right, inside the safe area, labels
/// on their own row; and the view-inset → canvas-inset conversion (`HUDInsets`).
final class HudBarLayoutTests: XCTestCase {
    private let canvasWidth = 480
    private let canvasHeight = 270
    private let outerPadding = 8

    // MARK: - HudBar layout

    func testHudBarAnchorsTopRightInsideCanvasWithZeroInsets() {
        let (list, frame) = render(insets: .zero)
        XCTAssertEqual(list.width, canvasWidth)
        XCTAssertEqual(list.height, canvasHeight)
        XCTAssertEqual(frame.origin.x + frame.size.width, canvasWidth - outerPadding,
                       "cluster right edge sits outerPadding from the canvas right edge")
        XCTAssertEqual(frame.origin.y, outerPadding)
        for item in list.items {
            guard let rect = item.frame else { continue }
            XCTAssertGreaterThanOrEqual(rect.x, 0, "\(item)")
            XCTAssertGreaterThanOrEqual(rect.y, 0, "\(item)")
            XCTAssertLessThanOrEqual(rect.x + rect.width, canvasWidth, "\(item)")
            XCTAssertLessThanOrEqual(rect.y + rect.height, canvasHeight, "\(item)")
        }
    }

    func testHudBarShiftsByExactlyTheSafeAreaInsets() {
        let (baseList, baseFrame) = render(insets: .zero)
        let (insetList, insetFrame) = render(insets: HUDInsets(top: 20, right: 30))
        XCTAssertEqual(insetFrame.origin.x, baseFrame.origin.x - 30)
        XCTAssertEqual(insetFrame.origin.y, baseFrame.origin.y + 20)
        XCTAssertEqual(insetFrame.size, baseFrame.size)
        XCTAssertEqual(baseList.items.count, insetList.items.count)
        for (base, inset) in zip(baseList.items, insetList.items) {
            guard let baseRect = base.frame, let insetRect = inset.frame else { continue }
            XCTAssertEqual(insetRect.x, baseRect.x - 30, "\(inset)")
            XCTAssertEqual(insetRect.y, baseRect.y + 20, "\(inset)")
        }
    }

    func testHudBarIgnoresLeftAndBottomInsets() {
        let (_, baseFrame) = render(insets: .zero)
        let (_, insetFrame) = render(insets: HUDInsets(left: 40, bottom: 25))
        XCTAssertEqual(insetFrame, baseFrame)
    }

    func testHudBarTextIsNeverAboveCanvasNorOverAnyBar() {
        let (list, _) = render(insets: .zero)
        let texts = list.items.compactMap { item -> DisplayRect? in
            if case .text(let rect, _, _) = item { return rect }
            return nil
        }
        let bars = list.items.compactMap { item -> DisplayRect? in
            if case .strokeRect(let rect, _, _) = item, rect.height == 6 { return rect }
            return nil
        }
        XCTAssertEqual(bars.count, 4, "HP, MP, LV, FL bars")
        XCTAssertFalse(texts.isEmpty)
        for text in texts {
            XCTAssertGreaterThanOrEqual(text.y, 0, "text rect \(text) starts above the canvas")
        }
        let labels = list.items.compactMap { item -> DisplayRect? in
            if case .text(let rect, let runs, _) = item, ["HP", "MP", "LV", "FL"].contains(runs.first?.text) {
                return rect
            }
            return nil
        }
        XCTAssertEqual(labels.count, 4)
        for label in labels {
            for bar in bars {
                XCTAssertFalse(Self.intersects(label, bar), "label \(label) overlaps bar \(bar)")
            }
        }
        // Each label shares its bar's row: vertically, the bar lies within the label row.
        for (label, bar) in zip(labels, bars) {
            XCTAssertLessThan(label.x + label.width, bar.x, "label is left of its bar")
            XCTAssertGreaterThanOrEqual(bar.y, label.y)
            XCTAssertLessThanOrEqual(bar.y + bar.height, label.y + label.height)
        }
    }

    /// The bar sits over the playable area; a hit region there would swallow
    /// world clicks and taps (it used to open the crafting grid).
    func testHudBarDoesNotRegisterHitRegions() {
        let (list, _) = render(insets: HUDInsets(top: 20, right: 30), flaskContents: [.water: 5])
        let hits = list.items.filter { if case .hitRegion = $0 { return true } else { return false } }
        XCTAssertTrue(hits.isEmpty, "HudBar must not register hit regions: \(hits)")
    }

    func testHudBarSwatchesRightAlignUnderTheBars() {
        let flask: [Material: Int] = [.water: 5, .oil: 3]
        let (list, frame) = render(insets: .zero, flaskContents: flask)
        let swatches = list.items.compactMap { item -> DisplayRect? in
            if case .strokeRect(let rect, _, _) = item, rect.height == 16 { return rect }
            return nil
        }
        XCTAssertEqual(swatches.count, 2)
        XCTAssertEqual(swatches.last.map { $0.x + $0.width }, frame.origin.x + frame.size.width)
        let barsBottom = list.items.compactMap { item -> Int? in
            if case .strokeRect(let rect, _, _) = item, rect.height == 6 { return rect.y + rect.height }
            return nil
        }.max() ?? 0
        for swatch in swatches {
            XCTAssertGreaterThan(swatch.y, barsBottom)
            XCTAssertLessThanOrEqual(swatch.y + swatch.height, frame.origin.y + frame.size.height)
        }
    }

    func testHudBarOnCanvasNarrowerThanClusterKeepsLeftEdgeOnScreen() {
        let (_, frame) = render(insets: HUDInsets(right: 30), width: 60)
        XCTAssertEqual(frame.origin.x, 0)
    }

    // MARK: - HUDInsets

    func testHUDInsetsClampNegativeValues() {
        XCTAssertEqual(HUDInsets(top: -3, left: -1, bottom: -2, right: -4), .zero)
    }

    func testCanvasInsetsZeroInsetsGiveZero() {
        let insets = HUDInsets.canvasInsets(
            top: 0, left: 0, bottom: 0, right: 0,
            drawableWidth: 960, drawableHeight: 540,
            destinationX: 0, destinationY: 0, destinationWidth: 960, destinationHeight: 540,
            canvasWidth: 480, canvasHeight: 270)
        XCTAssertEqual(insets, .zero)
    }

    func testCanvasInsetsTwoXPixelScaleHalves() {
        // macOS Retina title bar: 28 pt = 56 drawable px over a 2x canvas.
        let insets = HUDInsets.canvasInsets(
            top: 56, left: 10, bottom: 40, right: 20,
            drawableWidth: 960, drawableHeight: 540,
            destinationX: 0, destinationY: 0, destinationWidth: 960, destinationHeight: 540,
            canvasWidth: 480, canvasHeight: 270)
        XCTAssertEqual(insets, HUDInsets(top: 28, left: 5, bottom: 20, right: 10))
    }

    func testCanvasInsetsRoundUp() {
        let insets = HUDInsets.canvasInsets(
            top: 57, left: 1, bottom: 3, right: 0.5,
            drawableWidth: 960, drawableHeight: 540,
            destinationX: 0, destinationY: 0, destinationWidth: 960, destinationHeight: 540,
            canvasWidth: 480, canvasHeight: 270)
        XCTAssertEqual(insets, HUDInsets(top: 29, left: 1, bottom: 2, right: 1))
    }

    func testCanvasInsetsFullyOutsideLetterboxedRectGiveZero() {
        // Destination letterboxed 60 px from top/bottom and 40 px from the sides;
        // every inset is smaller than the letterbox.
        let insets = HUDInsets.canvasInsets(
            top: 56, left: 30, bottom: 40, right: 40,
            drawableWidth: 1040, drawableHeight: 660,
            destinationX: 40, destinationY: 60, destinationWidth: 960, destinationHeight: 540,
            canvasWidth: 480, canvasHeight: 270)
        XCTAssertEqual(insets, .zero)
    }

    func testCanvasInsetsCountOnlyTheOverlapWithTheDestination() {
        // 60 px letterbox on top/bottom; a 100 px top inset overlaps 40 px → 20 canvas px.
        let insets = HUDInsets.canvasInsets(
            top: 100, left: 0, bottom: 80, right: 0,
            drawableWidth: 960, drawableHeight: 660,
            destinationX: 0, destinationY: 60, destinationWidth: 960, destinationHeight: 540,
            canvasWidth: 480, canvasHeight: 270)
        XCTAssertEqual(insets, HUDInsets(top: 20, bottom: 10))
    }

    func testCanvasInsetsIgnoreFloatingPointNoiseAboveAWholePixel() {
        let insets = HUDInsets.canvasInsets(
            top: 56.0000000001, left: 0, bottom: 0, right: 0,
            drawableWidth: 960, drawableHeight: 540,
            destinationX: 0, destinationY: 0, destinationWidth: 960, destinationHeight: 540,
            canvasWidth: 480, canvasHeight: 270)
        XCTAssertEqual(insets.top, 28)
    }

    func testCanvasInsetsDegenerateGeometryGivesZero() {
        let empty = HUDInsets.canvasInsets(
            top: 56, left: 0, bottom: 0, right: 0,
            drawableWidth: 960, drawableHeight: 540,
            destinationX: 0, destinationY: 0, destinationWidth: 0, destinationHeight: 540,
            canvasWidth: 480, canvasHeight: 270)
        XCTAssertEqual(empty, .zero)
        let nonFinite = HUDInsets.canvasInsets(
            top: .nan, left: 0, bottom: 0, right: 0,
            drawableWidth: 960, drawableHeight: 540,
            destinationX: 0, destinationY: 0, destinationWidth: 960, destinationHeight: 540,
            canvasWidth: 480, canvasHeight: 270)
        XCTAssertEqual(nonFinite, .zero)
    }

    /// MP is the active wand's mana pool (current of maximum); LV is the
    /// levitation energy. Fill widths are proportional to each.
    func testMPRowShowsWandManaAndLVRowShowsLevitation() {
        let (list, _) = render(insets: .zero, manaPool: ManaPool(maximum: 200, regenerationPerTick: 1, startingMana: 50))
        let bars = list.items.compactMap { item -> DisplayRect? in
            if case .strokeRect(let rect, _, _) = item, rect.height == 6 { return rect }
            return nil
        }
        let fills = list.items.compactMap { item -> (DisplayRect, DisplayColor)? in
            if case .fillRect(let rect, let color) = item, rect.height == 6, color != DisplayColor.barBg { return (rect, color) }
            return nil
        }
        XCTAssertEqual(bars.count, 4)
        let mp = fills.first { $0.1 == DisplayColor.rgba(40, 100, 220) }
        let lv = fills.first { $0.1 == DisplayColor.rgba(150, 110, 230) }
        XCTAssertEqual(mp?.0.width, bars[1].width / 4, "MP fill is 50/200 of the bar")
        XCTAssertEqual(lv?.0.width, bars[2].width / 2, "LV fill is 5/10 of the bar")
    }

    /// The LV bar fills against the effective maximum (270 with levitation
    /// master), and energy above it clamps to a full bar.
    func testLVRowFillsAgainstTheEffectiveMaximum() {
        let lvColor = DisplayColor.rgba(150, 110, 230)
        func lvFillWidth(energy: Int, maxEnergy: Int) -> (fill: Int?, bar: Int) {
            let (list, _) = render(insets: .zero, energy: energy, maxEnergy: maxEnergy)
            let bars = list.items.compactMap { item -> DisplayRect? in
                if case .strokeRect(let rect, _, _) = item, rect.height == 6 { return rect }
                return nil
            }
            let fill = list.items.compactMap { item -> Int? in
                if case .fillRect(let rect, let color) = item, rect.height == 6, color == lvColor { return rect.width }
                return nil
            }.first
            return (fill, bars[2].width)
        }
        let half = lvFillWidth(energy: 135, maxEnergy: 270)
        XCTAssertEqual(half.bar, 80)
        XCTAssertEqual(half.fill, 40, "135 of 270 is half the bar")
        XCTAssertEqual(lvFillWidth(energy: 180, maxEnergy: 270).fill, 53, "180 of 270 is two thirds of the bar")
        XCTAssertEqual(lvFillWidth(energy: 400, maxEnergy: 270).fill, 80, "energy above the maximum clamps")
        XCTAssertEqual(lvFillWidth(energy: 180, maxEnergy: 180).fill, 80, "the base maximum is full at 180")
    }

    // MARK: - Exit readout

    func testExitReadoutDrawsUnderTheClusterInsideTheSafeArea() throws {
        let insets = HUDInsets(top: 30, right: 24)
        let (list, frame) = render(insets: insets, cellsToExit: 12)
        let isExit: (DisplayItem) -> Bool = {
            if case .text(_, let runs, _) = $0 { return runs.map(\.text) == ["Exit 12"] }
            return false
        }
        let exit = try XCTUnwrap(list.items.first(where: isExit)?.frame)
        XCTAssertGreaterThanOrEqual(exit.x, 0)
        XCTAssertGreaterThanOrEqual(exit.y, insets.top)
        XCTAssertLessThanOrEqual(exit.x + exit.width, canvasWidth - insets.right)
        for rect in list.items.filter({ !isExit($0) }).compactMap(\.frame) {
            XCTAssertLessThanOrEqual(rect.y + rect.height, exit.y, "\(rect) reaches the exit line")
        }
        XCTAssertEqual(exit.y + exit.height, frame.rect.y + frame.rect.height, "the frame covers the line")
    }

    func testNoExitReadoutWithoutAnExit() {
        let (list, frame) = render(insets: .zero)
        XCTAssertFalse(texts(list).contains { $0.hasPrefix("Exit") })
        let (_, withExit) = render(insets: .zero, cellsToExit: 0)
        XCTAssertGreaterThan(withExit.rect.height, frame.rect.height)
    }

    func testNoExitReadoutDuringSandboxPlayback() {
        let (list, _) = render(insets: .zero, cellsToExit: 12,
                               sandboxPlayback: SandboxPlaybackDisplay(title: "Scenario"))
        XCTAssertEqual(list.items, [])
    }

    func testWandSlotStripMakesRoomForTheExitReadout() {
        let provider = ScaledFrameProvider(scale: 1, outerPadding: outerPadding, fontSize: 12, lineHeight: 14)
        func frames(cellsToExit: Int?) -> (bar: DisplayRect, strip: DisplayRect) {
            let state = DisplayListState(
                version: "test", worldKind: .cave, seed: 42, worldWidth: 800, worldHeight: 450, tick: 100,
                cellsToExit: cellsToExit, outcome: .playing, selectedMaterial: .sand,
                wand: Wand(), viewportWidth: canvasWidth, viewportHeight: canvasHeight)
            var list = DisplayList(width: canvasWidth, height: canvasHeight)
            var bar = HudBar()
            bar.renderScaled(into: &list, state: state, provider: provider)
            var strip = WandSlotStrip()
            strip.renderScaled(into: &list, state: state, provider: provider)
            return (bar.frame.rect, strip.frame.rect)
        }
        let without = frames(cellsToExit: nil)
        let with = frames(cellsToExit: 12)
        XCTAssertGreaterThan(with.strip.height, 0)
        XCTAssertGreaterThanOrEqual(with.strip.y, with.bar.y + with.bar.height, "strip covers the exit line")
        XCTAssertEqual(with.strip.y - without.strip.y, with.bar.height - without.bar.height)
        XCTAssertGreaterThan(with.strip.y, without.strip.y)
    }

    func testClusterHeightMatchesTheRenderedFrame() {
        let streamed = streamedState(worldKind: .streamed, depth: 120, tick: 1)
        func caveState(flaskContents: [Material: Int], cellsToExit: Int?) -> DisplayListState {
            DisplayListState(
                version: "test", worldKind: .cave, seed: 42, worldWidth: 800, worldHeight: 450, tick: 100,
                cellsToExit: cellsToExit, outcome: .playing, health: 3, maxHealth: 3, energy: 5, maxEnergy: 10,
                flaskContents: flaskContents, flaskCapacity: 20, selectedMaterial: .sand,
                viewportWidth: canvasWidth, viewportHeight: canvasHeight)
        }
        let cases: [(name: String, state: DisplayListState)] = [
            ("empty flask", caveState(flaskContents: [:], cellsToExit: nil)),
            ("non-empty flask", caveState(flaskContents: [.water: 5, .oil: 3], cellsToExit: nil)),
            ("cellsToExit 12", caveState(flaskContents: [.water: 5], cellsToExit: 12)),
            ("streamed", streamed),
        ]
        for scale in 1...2 {
            let provider = ScaledFrameProvider(scale: Float(scale), outerPadding: outerPadding, fontSize: 12, lineHeight: 14)
            for (name, state) in cases {
                var list = DisplayList(width: canvasWidth * scale, height: canvasHeight * scale)
                var bar = HudBar()
                bar.renderScaled(into: &list, state: state, provider: provider)
                XCTAssertGreaterThan(bar.frame.rect.height, 0, "\(name) at scale \(scale)")
                XCTAssertEqual(HudBar.clusterHeight(state: state, provider: provider), bar.frame.rect.height,
                               "\(name) at scale \(scale)")
            }
        }
    }

    // MARK: - Depth readout

    /// Over a scripted descent the readout is `Depth <-1 - y>` on every tick
    /// and rises with the descent.
    func testStreamedStateShowsDepthReadout() {
        var previous: Int?
        for tick in 0..<120 {
            let y = -72 - tick * 9
            let depth = StreamedWorldMap.depth(forWorldY: y)
            XCTAssertEqual(depth, -1 - y)
            let list = renderStreamed(worldKind: .streamed, depth: depth, tick: UInt64(tick))
            let readouts = texts(list).filter { $0.hasPrefix("Depth") }
            XCTAssertEqual(readouts, ["Depth \(-1 - y)"], "tick \(tick)")
            if let previous { XCTAssertGreaterThan(depth, previous) }
            previous = depth
        }
        XCTAssertEqual(StreamedWorldMap.depth(forWorldY: -1), 0, "the world's top row reads 0")
        XCTAssertEqual(HudBar.depthLabel(600), "Depth 600")
    }

    /// The streamed readout ends in the run's gold, also at 0; a cave run shows
    /// no such line however much it carries.
    func testStreamedReadoutEndsWithTheGoldLine() {
        for gold in [0, 137] {
            let state = streamedState(worldKind: .streamed, depth: 120, tick: 1, runGold: gold)
            XCTAssertEqual(HudBar.readoutLines(state: state), ["Depth 120", "Gold \(gold)"])
            let list = renderStreamed(worldKind: .streamed, depth: 120, tick: 1, runGold: gold)
            XCTAssertEqual(texts(list).filter { $0.hasPrefix("Gold") }, ["Gold \(gold)"])
        }
        for worldKind in [DisplayWorldKind.cave, .beacon] {
            let list = renderStreamed(worldKind: worldKind, depth: 120, tick: 1, runGold: 137)
            XCTAssertFalse(texts(list).contains { $0.hasPrefix("Gold") }, "\(worldKind)")
        }
    }

    func testWandStripClearsDepthReadout() {
        let provider = ScaledFrameProvider(scale: 1, outerPadding: outerPadding, fontSize: 12, lineHeight: 14)
        func frames(depth: Int?) -> (bar: DisplayRect, strip: DisplayRect) {
            let state = streamedState(worldKind: .streamed, depth: depth, tick: 100)
            var list = DisplayList(width: canvasWidth, height: canvasHeight)
            var bar = HudBar()
            bar.renderScaled(into: &list, state: state, provider: provider)
            var strip = WandSlotStrip()
            strip.renderScaled(into: &list, state: state, provider: provider)
            return (bar.frame.rect, strip.frame.rect)
        }
        let without = frames(depth: nil)
        let with = frames(depth: 32_767)
        XCTAssertGreaterThan(with.strip.height, 0)
        XCTAssertGreaterThanOrEqual(with.strip.y, with.bar.y + with.bar.height, "strip clears the depth line")
        XCTAssertEqual(with.strip.y - without.strip.y, with.bar.height - without.bar.height)
        XCTAssertGreaterThan(with.strip.y, without.strip.y)
    }

    func testCaveStateShowsNoDepthReadout() {
        for worldKind in [DisplayWorldKind.cave, .beacon] {
            let list = renderStreamed(worldKind: worldKind, depth: 120, tick: 1)
            let withoutDepth = renderStreamed(worldKind: worldKind, depth: nil, tick: 1)
            XCTAssertFalse(texts(list).contains { $0.hasPrefix("Depth") }, "\(worldKind)")
            XCTAssertEqual(HudBar.readoutLines(state: streamedState(worldKind: worldKind, depth: 120, tick: 1)),
                           [], "\(worldKind)")
            XCTAssertEqual(list.items, withoutDepth.items, "\(worldKind): same cluster as no readout")
        }
        let exitFirst = DisplayListState(
            version: "test", worldKind: .streamed, seed: 42, worldWidth: 800, worldHeight: 450, tick: 1,
            depth: 120, cellsToExit: 5, outcome: .playing, selectedMaterial: .sand)
        XCTAssertEqual(HudBar.readoutLines(state: exitFirst), ["Exit 5"], "an exit readout wins")
    }

    func testStreamedReadoutFitsEveryBandAndSanctuary() throws {
        let destinations: [(width: Int, height: Int, topInset: Int, rightInset: Int)] = [
            (1280, 720, 0, 0), (1179, 2556, 59, 0), (2556, 1179, 0, 0), (2556, 1179, 0, 59),
        ]
        let places = StreamedWorldGenerator.bandNames.map { (name: $0, inSanctuary: false) }
            + [(name: "Sanctuary", inSanctuary: true)]
        XCTAssertEqual(places.count, 9)
        for destination in destinations {
            let canvas = try XCTUnwrap(HUDCanvas(destinationWidth: destination.width,
                                                 destinationHeight: destination.height))
            let insets = HUDInsets(top: destination.topInset, right: destination.rightInset)
            let provider = ScaledFrameProvider(scale: 1, outerPadding: outerPadding, fontSize: 12, lineHeight: 14)
            for place in places {
                let state = DisplayListState(
                    version: "test", worldKind: .streamed, seed: 42, worldWidth: 16_384, worldHeight: 32_768,
                    tick: 1, depth: 32_767,
                    biomeName: place.inSanctuary ? StreamedWorldGenerator.bandNames[0] : place.name,
                    inStreamedSanctuary: place.inSanctuary, outcome: .playing, health: 3, maxHealth: 3,
                    energy: 5, maxEnergy: 10, runGold: Int.max, flaskContents: [.water: 20], flaskCapacity: 20,
                    selectedMaterial: .sand, wand: Wand(), viewportWidth: canvas.width,
                    viewportHeight: canvas.height, safeAreaInsets: insets)
                let context = "\(place.name) on \(destination)"
                let lines = [place.name, "Depth 32767", "Gold \(Int.max)"]
                XCTAssertEqual(HudBar.readoutLines(state: state), lines, context)

                var list = DisplayList(width: canvas.width, height: canvas.height)
                var bar = HudBar()
                bar.renderScaled(into: &list, state: state, provider: provider)
                let bars = list.items.compactMap { item -> DisplayRect? in
                    if case .strokeRect(let rect, _, _) = item, rect.height == 6 { return rect }
                    return nil
                }
                XCTAssertEqual(bars.count, 4, context)
                let readouts = list.items.compactMap { item -> DisplayRect? in
                    if case .text(let rect, let runs, _) = item, lines.contains(runs.map(\.text).joined()) {
                        return rect
                    }
                    return nil
                }
                XCTAssertEqual(readouts.count, 3, context)
                for rect in readouts {
                    XCTAssertGreaterThanOrEqual(rect.x, 0, context)
                    XCTAssertGreaterThanOrEqual(rect.y, insets.top, context)
                    XCTAssertLessThanOrEqual(rect.x + rect.width, canvas.width - insets.right, context)
                    XCTAssertLessThanOrEqual(rect.y + rect.height, canvas.height, context)
                    XCTAssertFalse(bars.contains { Self.intersects($0, rect) }, context)
                }
                var strip = WandSlotStrip()
                strip.renderScaled(into: &list, state: state, provider: provider)
                XCTAssertGreaterThan(strip.frame.rect.height, 0, context)
                let lastLineBottom = try XCTUnwrap(readouts.map { $0.y + $0.height }.max(), context)
                XCTAssertGreaterThanOrEqual(strip.frame.rect.y, lastLineBottom, context)
            }
        }
    }

    func testCaveDisplayListIgnoresSanctuaryFlag() {
        for cellsToExit in [Int?.none, 5] {
            let lists = [false, true].map { inSanctuary -> [DisplayItem] in
                let state = DisplayListState(
                    version: "test", worldKind: .cave, seed: 42, worldWidth: 800, worldHeight: 450, tick: 1,
                    cellsToExit: cellsToExit, level: 2, biomeName: "Dirt Caves",
                    inStreamedSanctuary: inSanctuary, outcome: .playing, health: 3, maxHealth: 3,
                    selectedMaterial: .sand, wand: Wand(), viewportWidth: canvasWidth,
                    viewportHeight: canvasHeight)
                var ui = GameUI(outputHeight: canvasHeight, designHeight: canvasHeight,
                                outerPadding: outerPadding, fontSize: 12, lineHeight: 14)
                ui.addChild(HudBar())
                ui.addChild(WandSlotStrip())
                return ui.displayList(state: state).items
            }
            XCTAssertFalse(lists[0].isEmpty)
            XCTAssertEqual(lists[0], lists[1], "cellsToExit \(String(describing: cellsToExit))")
        }
    }

    private func streamedState(worldKind: DisplayWorldKind, depth: Int?, tick: UInt64,
                               runGold: Int = 0) -> DisplayListState {
        DisplayListState(
            version: "test", worldKind: worldKind, seed: 42, worldWidth: 16_384, worldHeight: 32_768,
            position: depth.map { CellPosition(x: 8_192, y: -1 - $0) }, tick: tick, depth: depth,
            outcome: .playing, health: 3, maxHealth: 3, energy: 5, maxEnergy: 10, runGold: runGold,
            flaskContents: [.water: 20], flaskCapacity: 20, selectedMaterial: .sand,
            wand: Wand(), viewportWidth: canvasWidth, viewportHeight: canvasHeight)
    }

    private func renderStreamed(worldKind: DisplayWorldKind, depth: Int?, tick: UInt64,
                                runGold: Int = 0) -> DisplayList {
        var ui = GameUI(outputHeight: canvasHeight, designHeight: canvasHeight,
                        outerPadding: outerPadding, fontSize: 12, lineHeight: 14)
        ui.addChild(HudBar())
        return ui.displayList(state: streamedState(worldKind: worldKind, depth: depth, tick: tick,
                                                   runGold: runGold))
    }

    private func texts(_ list: DisplayList) -> [String] {
        list.items.flatMap { item -> [String] in
            if case .text(_, let runs, _) = item { return runs.map(\.text) }
            return []
        }
    }

    // MARK: - Helpers

    private func render(insets: HUDInsets,
                        flaskContents: [Material: Int] = [.water: 20],
                        manaPool: ManaPool = ManaPool(),
                        energy: Int = 5,
                        maxEnergy: Int = 10,
                        width: Int? = nil,
                        cellsToExit: Int? = nil,
                        sandboxPlayback: SandboxPlaybackDisplay? = nil) -> (DisplayList, ComponentFrame) {
        var ui = GameUI(outputHeight: canvasHeight, designHeight: canvasHeight,
                        outerPadding: outerPadding, fontSize: 12, lineHeight: 14)
        ui.addChild(HudBar())
        let state = DisplayListState(
            version: "test",
            worldKind: .cave,
            seed: 42,
            worldWidth: 800,
            worldHeight: 450,
            tick: 100,
            cellsToExit: cellsToExit,
            outcome: .playing,
            health: 3,
            maxHealth: 3,
            energy: energy,
            maxEnergy: maxEnergy,
            flaskContents: flaskContents,
            flaskCapacity: 20,
            selectedMaterial: .sand,
            manaPool: manaPool,
            viewportWidth: width ?? canvasWidth,
            viewportHeight: canvasHeight,
            safeAreaInsets: insets,
            sandboxPlayback: sandboxPlayback
        )
        let list = ui.displayList(state: state)
        let frame = ui.children.first?.frame ?? ComponentFrame(origin: .zero, size: .zero)
        return (list, frame)
    }

    private static func intersects(_ a: DisplayRect, _ b: DisplayRect) -> Bool {
        a.x < b.x + b.width && b.x < a.x + a.width && a.y < b.y + b.height && b.y < a.y + a.height
    }
}
