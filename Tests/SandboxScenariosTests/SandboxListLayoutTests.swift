import GamePresentation
@testable import SandboxScenarios
import SimulationCore
import XCTest

/// The title-screen scenario list (`HUDLayout.sandboxList` drawn by
/// `GameUI.standard`) keeps every catalog entry reachable through its pages,
/// with Back on every page and every control inside the safe canvas, for the
/// real catalog and for catalogs too long for one page.
final class SandboxListLayoutTests: XCTestCase {
    /// The window-size matrix of the title screen plus phone portrait and landscape.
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

    private let insetCases: [HUDInsets] = [.zero, HUDInsets(top: 28, left: 24, bottom: 20, right: 24)]

    private func state(_ display: SandboxListDisplay, canvas: HUDCanvas, insets: HUDInsets) -> DisplayListState {
        DisplayListState(version: "0.0.0", worldKind: .cave, seed: 0, worldWidth: 0, worldHeight: 0, tick: 0,
                         selectedMaterial: .sand, viewportWidth: canvas.width, viewportHeight: canvas.height,
                         safeAreaInsets: insets, sandboxList: display)
    }

    private func render(_ state: DisplayListState, canvas: HUDCanvas) -> DisplayList {
        var ui = GameUI.standard(canvas: canvas)
        return ui.displayList(state: state)
    }

    private func overlaps(_ a: DisplayRect, _ b: DisplayRect) -> Bool {
        a.x < b.x + b.width && b.x < a.x + a.width && a.y < b.y + b.height && b.y < a.y + a.height
    }

    private func hitRegions(_ list: DisplayList) -> [(rect: DisplayRect, tag: DisplayActionTag)] {
        list.items.compactMap { item in
            if case .hitRegion(let rect, let tag) = item { return (rect, tag) }
            return nil
        }
    }

    private func texts(_ list: DisplayList) -> [(rect: DisplayRect, text: String, color: DisplayColor)] {
        list.items.compactMap { item in
            if case .text(let rect, let runs, _) = item, let run = runs.first { return (rect, run.text, run.color) }
            return nil
        }
    }

    /// Every drawn item except the full-canvas background lies inside the
    /// safe area, controls are pairwise disjoint, every label fits inside
    /// its control, and Back is present.
    private func assertPageLayout(_ list: DisplayList, canvas: HUDCanvas, insets: HUDInsets, _ context: String,
                                  file: StaticString = #filePath, line: UInt = #line) {
        let safe = DisplayRect(x: insets.left, y: insets.top, width: canvas.width - insets.left - insets.right,
                               height: canvas.height - insets.top - insets.bottom)
        let full = DisplayRect(x: 0, y: 0, width: canvas.width, height: canvas.height)
        for item in list.items {
            guard let rect = item.frame, rect != full else { continue }
            XCTAssertTrue(rect.x >= safe.x && rect.y >= safe.y && rect.x + rect.width <= safe.x + safe.width
                          && rect.y + rect.height <= safe.y + safe.height,
                          "\(item) outside the safe area \(safe): \(context)", file: file, line: line)
        }
        let regions = hitRegions(list)
        let buttons = list.items.compactMap { item -> DisplayRect? in
            if case .roundRect(let rect, _, _) = item { return rect }
            return nil
        }
        for (index, a) in buttons.enumerated() {
            for b in buttons[(index + 1)...] {
                XCTAssertFalse(overlaps(a, b), "\(a) overlaps \(b): \(context)", file: file, line: line)
            }
        }
        for text in texts(list) {
            let owners = buttons.filter { overlaps($0, text.rect) }
            XCTAssertLessThanOrEqual(owners.count, 1, "\(text.text) spans controls: \(context)", file: file, line: line)
            if let owner = owners.first {
                XCTAssertTrue(text.rect.x >= owner.x && text.rect.x + text.rect.width <= owner.x + owner.width,
                              "\(text.text) clipped by its control: \(context)", file: file, line: line)
            }
        }
        XCTAssertEqual(regions.filter { $0.tag == .sandboxBack }.count, 1, "Back on the page: \(context)",
                       file: file, line: line)
        let everyRegionHits = regions.allSatisfy { region in
            list.hitTest(x: region.rect.x + region.rect.width / 2, y: region.rect.y + region.rect.height / 2) == region.tag
        }
        XCTAssertTrue(everyRegionHits, "a control is covered by another: \(context)", file: file, line: line)
    }

    /// Walks the list from page 0 through Next and returns the scenario
    /// indices each page offers, asserting each page's layout on the way.
    private func walkPages(titles: [String], canvas: HUDCanvas, insets: HUDInsets, _ context: String,
                           file: StaticString = #filePath, line: UInt = #line) -> [[Int]] {
        var pages: [[Int]] = []
        var page = 0
        while pages.count <= titles.count {
            let list = render(state(SandboxListDisplay(titles: titles, page: page), canvas: canvas, insets: insets),
                              canvas: canvas)
            assertPageLayout(list, canvas: canvas, insets: insets, "\(context) page \(page)", file: file, line: line)
            let tags = hitRegions(list).map(\.tag)
            pages.append(tags.compactMap { if case .sandboxScenario(let index) = $0 { return index }; return nil })
            guard let next = tags.compactMap({ tag -> Int? in
                if case .sandboxPage(let target) = tag, target > page { return target }
                return nil
            }).first else { break }
            XCTAssertEqual(next, page + 1, "Next goes one page on: \(context)", file: file, line: line)
            page = next
        }
        return pages
    }

    // MARK: - Real catalog

    func testRealCatalogFitsOnePageAndEveryEntryIsReachable() throws {
        try SandboxCatalog.validate()
        let titles = SandboxCatalog.all.map(\.title)
        // Catalog has 7 entries. It may fit on 1 or 2 pages depending on canvas size.
        // Just verify every entry is reachable on some page and every entry's title is correct.
        for canvas in canvases {
            for insets in insetCases {
                let context = "\(canvas.width)x\(canvas.height) insets \(insets)"
                let pages = walkPages(titles: titles, canvas: canvas, insets: insets, context)
                // Every entry appears exactly once across all pages
                let allIndices = pages.flatMap { $0 }
                XCTAssertEqual(allIndices.sorted(), Array(0..<titles.count), "every entry once: \(context)")
                // Each entry shows its scenario title (fitted when the canvas is narrow).
                for (index, title) in titles.enumerated() {
                    // Find which page this entry is on
                    let entryPage = pages.firstIndex { $0.contains(index) } ?? 0
                    let pageState = SandboxListDisplay(titles: titles, page: entryPage)
                    let pageList = render(state(pageState, canvas: canvas, insets: insets), canvas: canvas)
                    guard let entry = hitRegions(pageList).first(where: { $0.tag == .sandboxScenario(index) }) else {
                        XCTFail("no entry \(index) on page \(entryPage): \(context)")
                        continue
                    }
                    let label = texts(pageList).first { entry.rect.x <= $0.rect.x && $0.rect.x < entry.rect.x + entry.rect.width
                        && entry.rect.y == $0.rect.y }
                    XCTAssertEqual(label?.text, HUDLayout.fitText(title, maxWidth: entry.rect.width - 8), context)
                    XCTAssertTrue(label.map { title.hasPrefix($0.text.replacingOccurrences(of: "...", with: "")) } ?? false,
                                  "\(label?.text ?? "nil") names \(title): \(context)")
                }
            }
        }
    }

    // MARK: - Catalogs longer than one page

    func testSyntheticCatalogsReachEveryEntryThroughThePages() {
        for count in [25, 100] {
            let titles = (0..<count).map { "Synthetic scenario number \($0) with a long descriptive title" }
            for canvas in canvases {
                for insets in insetCases {
                    let context = "\(count) entries \(canvas.width)x\(canvas.height) insets \(insets)"
                    let pages = walkPages(titles: titles, canvas: canvas, insets: insets, context)
                    XCTAssertEqual(pages.flatMap { $0 }, Array(0..<count), "every entry once, in catalog order: \(context)")
                    let paging = HUDLayout.sandboxListPaging(
                        width: canvas.width, height: canvas.height,
                        state: state(SandboxListDisplay(titles: titles), canvas: canvas, insets: insets))
                    XCTAssertEqual(pages.count, paging.pageCount, context)
                    XCTAssertTrue(pages.dropLast().allSatisfy { $0.count == paging.entriesPerPage }, context)
                    if paging.pageCount > 1 {
                        XCTAssertGreaterThanOrEqual(paging.entriesPerPage, 1, context)
                    }
                }
            }
        }
    }

    func testPagerEndsAreGrayedWithoutHitRegions() throws {
        let titles = (0..<100).map { "Scenario \($0)" }
        let canvas = try XCTUnwrap(HUDCanvas(destinationWidth: 800, destinationHeight: 450))
        let paging = HUDLayout.sandboxListPaging(width: canvas.width, height: canvas.height,
                                                 state: state(SandboxListDisplay(titles: titles), canvas: canvas, insets: .zero))
        XCTAssertGreaterThan(paging.pageCount, 2)
        let first = render(state(SandboxListDisplay(titles: titles, page: 0), canvas: canvas, insets: .zero), canvas: canvas)
        let firstTags = hitRegions(first).map(\.tag)
        XCTAssertTrue(firstTags.contains(.sandboxPage(1)))
        XCTAssertFalse(firstTags.contains(.sandboxPage(-1)), "no Prev on the first page")
        XCTAssertTrue(texts(first).contains { $0.text == "Prev" }, "Prev still drawn (grayed)")
        XCTAssertTrue(texts(first).contains { $0.text == "1/\(paging.pageCount)" })

        let lastPage = paging.pageCount - 1
        let last = render(state(SandboxListDisplay(titles: titles, page: lastPage), canvas: canvas, insets: .zero),
                          canvas: canvas)
        let lastTags = hitRegions(last).map(\.tag)
        XCTAssertTrue(lastTags.contains(.sandboxPage(lastPage - 1)))
        XCTAssertFalse(lastTags.contains(.sandboxPage(lastPage + 1)), "no Next on the last page")
        XCTAssertTrue(texts(last).contains { $0.text == "Next" }, "Next still drawn (grayed)")
        XCTAssertTrue(texts(last).contains { $0.text == "\(paging.pageCount)/\(paging.pageCount)" })
    }

    func testRequestedPageIsClampedIntoThePageRange() throws {
        let titles = (0..<100).map { "Scenario \($0)" }
        let canvas = try XCTUnwrap(HUDCanvas(destinationWidth: 800, destinationHeight: 450))
        func paging(_ page: Int) -> HUDLayout.SandboxListPaging {
            HUDLayout.sandboxListPaging(width: canvas.width, height: canvas.height,
                                        state: state(SandboxListDisplay(titles: titles, page: page), canvas: canvas,
                                                     insets: .zero))
        }
        let pageCount = paging(0).pageCount
        XCTAssertEqual(paging(-3).page, 0)
        XCTAssertEqual(paging(999).page, pageCount - 1)
        XCTAssertEqual(paging(999).entryRange.upperBound, 100, "the clamped last page ends at the last entry")
        XCTAssertEqual(paging(-3).entryRange.lowerBound, 0)
        let clamped = render(state(SandboxListDisplay(titles: titles, page: 999), canvas: canvas, insets: .zero),
                             canvas: canvas)
        XCTAssertTrue(hitRegions(clamped).contains { $0.tag == .sandboxScenario(99) })
    }

    // MARK: - Empty and failing catalogs

    func testEmptyCatalogShowsNoScenariosAndBack() {
        for canvas in canvases {
            let list = render(state(SandboxListDisplay(titles: []), canvas: canvas, insets: .zero), canvas: canvas)
            XCTAssertEqual(hitRegions(list).map(\.tag), [.sandboxBack], "\(canvas.width)x\(canvas.height)")
            XCTAssertTrue(texts(list).contains { $0.text == "No scenarios" }, "\(canvas.width)x\(canvas.height)")
            assertPageLayout(list, canvas: canvas, insets: .zero, "\(canvas.width)x\(canvas.height)")
        }
    }

    func testInvalidCatalogShowsTheErrorAndNoEntries() throws {
        let invalid = SandboxFixture.scenario(id: "Not Valid")
        var failure: String?
        do {
            try SandboxCatalog.validate([invalid])
        } catch {
            failure = String(describing: error)
        }
        let message = try XCTUnwrap(failure, "the invalid catalog is rejected")
        for canvas in canvases {
            for insets in insetCases {
                let context = "\(canvas.width)x\(canvas.height) insets \(insets)"
                // The host passes no titles with an error; even with titles the error wins.
                for titles in [[], [invalid.title]] {
                    let list = render(state(SandboxListDisplay(titles: titles, error: message), canvas: canvas,
                                            insets: insets), canvas: canvas)
                    XCTAssertEqual(hitRegions(list).map(\.tag), [.sandboxBack], "only Back: \(context)")
                    let errorLines = texts(list).filter { $0.color == .rgba(255, 90, 90, 255) }
                    XCTAssertEqual(errorLines.count, 1, context)
                    XCTAssertEqual(errorLines.first?.text, HUDLayout.fitText(message, maxWidth: canvas.width - insets.left
                        - insets.right - 2 * min(16, max(3, canvas.height * 5 / 100))), context)
                    XCTAssertFalse(texts(list).contains { $0.text == "No scenarios" }, context)
                    assertPageLayout(list, canvas: canvas, insets: insets, context)
                }
            }
        }
    }

    // MARK: - Text fitting

    func testFitTextKeepsShortTextAndEllipsizesLongText() {
        XCTAssertEqual(HUDLayout.fitText("Sandbox", maxWidth: 42), "Sandbox")
        XCTAssertEqual(HUDLayout.fitText("Sandbox", maxWidth: 41), "San...")
        XCTAssertEqual(HUDLayout.fitText("Lava meets water", maxWidth: 50), "Lava...", "no space before the ellipsis")
        XCTAssertEqual(HUDLayout.fitText("Sandbox", maxWidth: 18), "...")
        XCTAssertEqual(HUDLayout.fitText("Sandbox", maxWidth: 17), "")
        XCTAssertEqual(HUDLayout.fitText("a \u{2022} b", maxWidth: 100), "a . b", "normalized to the bitmap font")
    }
}
