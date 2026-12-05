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
        XCTAssertEqual(bars.count, 3, "HP, MP, FL bars")
        XCTAssertFalse(texts.isEmpty)
        for text in texts {
            XCTAssertGreaterThanOrEqual(text.y, 0, "text rect \(text) starts above the canvas")
        }
        let labels = list.items.compactMap { item -> DisplayRect? in
            if case .text(let rect, let runs, _) = item, ["HP", "MP", "FL"].contains(runs.first?.text) {
                return rect
            }
            return nil
        }
        XCTAssertEqual(labels.count, 3)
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

    func testHudBarHitRegionsCoverLabelsAndStayInsideFrame() {
        let (list, frame) = render(insets: HUDInsets(top: 20, right: 30))
        let hits = list.items.compactMap { item -> DisplayRect? in
            if case .hitRegion(let rect, let tag) = item, tag == .toggleCrafting { return rect }
            return nil
        }
        let labels = list.items.compactMap { item -> DisplayRect? in
            if case .text(let rect, let runs, _) = item, ["HP", "MP", "FL"].contains(runs.first?.text) {
                return rect
            }
            return nil
        }
        XCTAssertEqual(hits.count, 3)
        for (hit, label) in zip(hits, labels) {
            XCTAssertLessThanOrEqual(hit.x, label.x)
            XCTAssertGreaterThanOrEqual(hit.x + hit.width, label.x + label.width)
            XCTAssertGreaterThanOrEqual(hit.x, frame.origin.x)
            XCTAssertGreaterThanOrEqual(hit.y, frame.origin.y)
            XCTAssertLessThanOrEqual(hit.x + hit.width, frame.origin.x + frame.size.width)
            XCTAssertLessThanOrEqual(hit.y + hit.height, frame.origin.y + frame.size.height)
        }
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

    // MARK: - Helpers

    private func render(insets: HUDInsets,
                        flaskContents: [Material: Int] = [.water: 20],
                        width: Int? = nil) -> (DisplayList, ComponentFrame) {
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
            outcome: .playing,
            health: 3,
            maxHealth: 3,
            energy: 5,
            maxEnergy: 10,
            flaskContents: flaskContents,
            flaskCapacity: 20,
            selectedMaterial: .sand,
            isCasting: false,
            viewportWidth: width ?? canvasWidth,
            viewportHeight: canvasHeight,
            safeAreaInsets: insets
        )
        let list = ui.displayList(state: state)
        let frame = ui.children.first?.frame ?? ComponentFrame(origin: .zero, size: .zero)
        return (list, frame)
    }

    private static func intersects(_ a: DisplayRect, _ b: DisplayRect) -> Bool {
        a.x < b.x + b.width && b.x < a.x + a.width && a.y < b.y + b.height && b.y < a.y + a.height
    }
}
