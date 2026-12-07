import XCTest
@testable import GamePresentation
import SimulationCore

/// The one-line status error (failed load or save) on the title screen and the
/// pause menu: drawn in the error colour, never moving or overlapping a button.
final class StatusErrorLayoutTests: XCTestCase {

    private let message = "Failed to load run from slot 1: damaged"

    // MARK: - Helpers

    private func state(
        titleScreen: Bool,
        statusError: String?,
        width: Int,
        height: Int
    ) -> DisplayListState {
        DisplayListState(
            version: "v0.69.0",
            worldKind: .cave,
            seed: 42,
            worldWidth: 256,
            worldHeight: 128,
            tick: 100,
            selectedMaterial: .sand,
            statusError: statusError,
            pauseOpen: !titleScreen,
            titleScreen: titleScreen,
            versionString: "v0.69.0",
            viewportWidth: width,
            viewportHeight: height
        )
    }

    private func titleList(_ error: String?, width: Int, height: Int) -> DisplayList {
        HUDLayout.titleScreen(width: width, height: height,
                              state: state(titleScreen: true, statusError: error, width: width, height: height))
    }

    private func pauseList(_ error: String?, width: Int, height: Int) -> DisplayList {
        HUDLayout.pauseOverlay(width: width, height: height,
                               state: state(titleScreen: false, statusError: error, width: width, height: height))
    }

    private func errorText(_ item: DisplayItem) -> (rect: DisplayRect, text: String)? {
        guard case let .text(rect, runs, _) = item,
              let run = runs.first, run.color == HUDPanelStyle.error else { return nil }
        return (rect, runs.map(\.text).joined())
    }

    /// Text items drawn in the error colour: rect and text.
    private func errorTexts(_ list: DisplayList) -> [(rect: DisplayRect, text: String)] {
        list.items.compactMap(errorText)
    }

    private func hitRegions(_ list: DisplayList) -> [DisplayItem] {
        list.items.filter { $0.actionTag != nil }
    }

    /// Button hit regions: everything but the full-canvas pause scrim.
    private func buttonRects(_ list: DisplayList) -> [DisplayRect] {
        list.items.compactMap { item in
            guard item.actionTag != nil, let rect = item.frame,
                  !(rect.x == 0 && rect.y == 0 && rect.width == list.width && rect.height == list.height)
            else { return nil }
            return rect
        }
    }

    /// True when the interiors intersect; rects that only touch do not overlap.
    private func overlaps(_ a: DisplayRect, _ b: DisplayRect) -> Bool {
        a.x < b.x + b.width && b.x < a.x + a.width && a.y < b.y + b.height && b.y < a.y + a.height
    }

    // MARK: - Presence

    func testTitleDrawsErrorInErrorColour() throws {
        let texts = errorTexts(titleList(message, width: 480, height: 270))
        XCTAssertEqual(texts.count, 1)
        XCTAssertEqual(texts.first?.text, message)
    }

    func testPauseDrawsErrorInErrorColour() throws {
        let texts = errorTexts(pauseList("Save failed: Hardcore runs cannot be saved", width: 800, height: 450))
        XCTAssertEqual(texts.count, 1)
        XCTAssertEqual(texts.first?.text, "Save failed: Hardcore runs cannot be saved")
    }

    func testNoErrorTextWhenNilOrEmpty() {
        for error in [nil, ""] as [String?] {
            XCTAssertTrue(errorTexts(titleList(error, width: 480, height: 270)).isEmpty)
            XCTAssertTrue(errorTexts(pauseList(error, width: 800, height: 450)).isEmpty)
        }
    }

    func testNilErrorLeavesTitleListUnchanged() {
        let withNil = titleList(nil, width: 480, height: 270)
        let withError = titleList(message, width: 480, height: 270)
        XCTAssertEqual(withError.items.count, withNil.items.count + 1)
    }

    // MARK: - Nothing else moves

    func testTitleHitRegionsIdenticalWithAndWithoutError() {
        XCTAssertEqual(hitRegions(titleList(message, width: 480, height: 270)),
                       hitRegions(titleList(nil, width: 480, height: 270)))
    }

    func testTitleItemsOtherThanErrorIdenticalWithAndWithoutError() {
        let bare = titleList(nil, width: 480, height: 270).items
        let withError = titleList(message, width: 480, height: 270).items.filter { errorText($0) == nil }
        XCTAssertEqual(withError, bare)
    }

    func testTitleHitRegionsIdenticalAtHUDCanvasSizes() throws {
        for drawableHeight in [450, 612, 900, 1224, 2000, 2880] {
            for aspect in [(16, 9), (4, 3), (21, 9)] {
                let drawableWidth = drawableHeight * aspect.0 / aspect.1
                let canvas = try XCTUnwrap(HUDCanvas(destinationWidth: drawableWidth, destinationHeight: drawableHeight))
                let label = "\(drawableWidth)x\(drawableHeight)"
                let bare = titleList(nil, width: canvas.width, height: canvas.height)
                let withError = titleList(message, width: canvas.width, height: canvas.height)
                XCTAssertEqual(hitRegions(withError), hitRegions(bare), label)

                let texts = errorTexts(withError)
                XCTAssertEqual(texts.count, 1, label)
                for entry in texts {
                    XCTAssertGreaterThanOrEqual(entry.rect.x, 0, label)
                    XCTAssertGreaterThanOrEqual(entry.rect.y, 0, label)
                    XCTAssertLessThanOrEqual(entry.rect.x + entry.rect.width, canvas.width, label)
                    XCTAssertLessThanOrEqual(entry.rect.y + entry.rect.height, canvas.height, label)
                    for button in buttonRects(withError) {
                        XCTAssertFalse(overlaps(entry.rect, button), "error overlaps a button at \(label)")
                    }
                }
            }
        }
    }

    func testTitleErrorRectInsideCanvasAndClearOfButtons() throws {
        let list = titleList(message, width: 480, height: 270)
        let entry = try XCTUnwrap(errorTexts(list).first)
        XCTAssertGreaterThanOrEqual(entry.rect.x, 0)
        XCTAssertLessThanOrEqual(entry.rect.x + entry.rect.width, 480)
        XCTAssertLessThanOrEqual(entry.rect.y + entry.rect.height, 270)
        XCTAssertEqual(entry.rect.x + entry.rect.width / 2, 240, accuracy: 1, "centered")
        XCTAssertFalse(buttonRects(list).isEmpty)
        for button in buttonRects(list) {
            XCTAssertFalse(overlaps(entry.rect, button))
        }
    }

    func testPauseHitRegionsIdenticalWithAndWithoutError() {
        for (width, height) in [(800, 450), (480, 270), (100, 100)] {
            let bare = pauseList(nil, width: width, height: height)
            let withError = pauseList("Save failed: disk full", width: width, height: height)
            XCTAssertEqual(hitRegions(withError), hitRegions(bare), "\(width)x\(height)")
        }
    }

    func testPauseItemsOtherThanErrorIdenticalWithAndWithoutError() {
        let bare = pauseList(nil, width: 800, height: 450).items
        let withError = pauseList("Save failed: disk full", width: 800, height: 450).items.filter { errorText($0) == nil }
        XCTAssertEqual(withError, bare)
    }

    func testPauseErrorRectInsideCanvasAndClearOfButtons() throws {
        for (width, height) in [(800, 450), (480, 270), (100, 100)] {
            let list = pauseList("Save failed: disk full", width: width, height: height)
            for entry in errorTexts(list) {
                XCTAssertGreaterThanOrEqual(entry.rect.x, 0, "\(width)x\(height)")
                XCTAssertGreaterThanOrEqual(entry.rect.y, 0, "\(width)x\(height)")
                XCTAssertLessThanOrEqual(entry.rect.x + entry.rect.width, width, "\(width)x\(height)")
                XCTAssertLessThanOrEqual(entry.rect.y + entry.rect.height, height, "\(width)x\(height)")
                for button in buttonRects(list) {
                    XCTAssertFalse(overlaps(entry.rect, button), "\(width)x\(height)")
                }
            }
        }
        XCTAssertEqual(errorTexts(pauseList("Save failed: disk full", width: 800, height: 450)).count, 1)
    }

    func testPauseErrorSitsRightOfPausedTitle() throws {
        let list = pauseList("Save failed: disk full", width: 800, height: 450)
        let entry = try XCTUnwrap(errorTexts(list).first)
        let title = try XCTUnwrap(list.items.compactMap { item -> DisplayRect? in
            if case let .text(rect, runs, _) = item, runs.first?.text == "PAUSED" { return rect }
            return nil
        }.first)
        XCTAssertEqual(entry.rect.y, title.y)
        XCTAssertGreaterThanOrEqual(entry.rect.x, title.x + BitmapFont.textWidth("PAUSED"))
        XCTAssertLessThanOrEqual(entry.rect.x + entry.rect.width, title.x + title.width)
    }

    // MARK: - Truncation

    func testLongErrorTruncatedWithEllipsis() throws {
        let long = String(repeating: "very long failure text ", count: 20)
        let title = try XCTUnwrap(errorTexts(titleList(long, width: 480, height: 270)).first)
        XCTAssertTrue(title.text.hasSuffix("..."))
        XCTAssertLessThan(title.text.count, long.count)
        XCTAssertLessThanOrEqual(BitmapFont.textWidth(title.text), 480)
        XCTAssertLessThanOrEqual(title.rect.width, 480)

        let pause = try XCTUnwrap(errorTexts(pauseList(long, width: 800, height: 450)).first)
        XCTAssertTrue(pause.text.hasSuffix("..."))
        XCTAssertLessThanOrEqual(pause.rect.x + pause.rect.width, 800)
    }

    func testTinyCanvasSkipsErrorInsteadOfOverflowing() {
        let list = pauseList(message, width: 100, height: 100)
        for entry in errorTexts(list) {
            XCTAssertLessThanOrEqual(entry.rect.x + entry.rect.width, 100)
        }
        XCTAssertTrue(errorTexts(titleList(message, width: 20, height: 100)).isEmpty)
    }

    func testFittedLine() {
        XCTAssertEqual(HUDLayout.fittedLine("abc", maxWidth: 18), "abc")
        XCTAssertEqual(HUDLayout.fittedLine("abcdefgh", maxWidth: 30), "ab...")
        XCTAssertEqual(HUDLayout.fittedLine("abcdefgh", maxWidth: 24), "a...")
        XCTAssertEqual(HUDLayout.fittedLine("abcdefgh", maxWidth: 23), "", "three characters cannot hold an ellipsis plus text")
        XCTAssertEqual(HUDLayout.fittedLine("abcdefgh", maxWidth: 0), "")
        XCTAssertEqual(HUDLayout.fittedLine("abcdefgh", maxWidth: -5), "")
        XCTAssertEqual(HUDLayout.fittedLine("a \u{2014} b", maxWidth: 100), "a - b", "normalized to the bitmap font")
    }
}
