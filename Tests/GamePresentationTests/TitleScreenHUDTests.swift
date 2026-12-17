import XCTest
import GamePersistence
@testable import GamePresentation

final class TitleScreenHUDTests: XCTestCase {

    // MARK: - Helpers

    private static let savedSlot = SaveSlotMetadata(
        slotIndex: 1, seed: 42, level: 1, biomeName: "caverns", depthY: 0, runGold: 0,
        playTimeTicks: 0, saveDate: Date(timeIntervalSince1970: 1_765_000_000),
        formatVersion: 1, fileSize: 100
    )

    private func baseState(
        titleScreen: Bool = true,
        continueEnabled: Bool = false,
        versionString: String = "v0.69.0",
        dailyBestDepth: Int = 0
    ) -> DisplayListState {
        DisplayListState(
            version: versionString,
            worldKind: .cave,
            seed: 42,
            worldWidth: 1024,
            worldHeight: 512,
            tick: 0,
            dailyBestDepth: dailyBestDepth,
            selectedMaterial: .sand,
            titleScreen: titleScreen,
            versionString: versionString,
            saveSlotStatuses: continueEnabled ? [.occupied(Self.savedSlot), .empty, .empty] : SaveSlotStatus.allEmpty
        )
    }

    // MARK: - Acceptance: titleScreen returns correct structure

    func testTitleScreenContainsLogoVersionAndFourButtons() {
        let width = 480
        let height = 270
        let list = HUDLayout.titleScreen(width: width, height: height, state: baseState())

        // Exactly one full-screen background fillRect
        let backgrounds = list.items.compactMap { item -> DisplayRect? in
            if case .fillRect(let rect, _) = item { return rect }
            return nil
        }
        XCTAssertEqual(backgrounds.count, 1, "exactly one full-screen fillRect background")
        if let bg = backgrounds.first {
            XCTAssertEqual(bg, DisplayRect(x: 0, y: 0, width: width, height: height))
        }

        // One text item whose string is the "NOIRPX" logo
        let logoTextItems = list.items.compactMap { item -> String? in
            if case .text(_, let runs, _) = item,
               let first = runs.first,
               first.text == "NOIRPX" {
                return first.text
            }
            return nil
        }
        XCTAssertEqual(logoTextItems.count, 1, "exactly one NOIRPX logo text item")

        // One text item whose string equals state.versionString
        let versionTextItems = list.items.compactMap { item -> String? in
            if case .text(_, let runs, _) = item,
               let first = runs.first,
               first.text == "v0.69.0" {
                return first.text
            }
            return nil
        }
        XCTAssertEqual(versionTextItems.count, 1, "exactly one version text item")
    }

    func testTitleScreenEmptyWhenTitleScreenFalse() {
        let width = 480
        let height = 270
        let list = HUDLayout.titleScreen(width: width, height: height, state: baseState(titleScreen: false))
        XCTAssertTrue(list.items.isEmpty, "titleScreen with state.titleScreen == false returns empty list")
    }

    // MARK: - Acceptance: hit regions carry correct action tags at button centers

    func testHitRegionsHaveCorrectActionTagsInOrder() {
        let width = 480
        let height = 270
        let list = HUDLayout.titleScreen(width: width, height: height, state: baseState(continueEnabled: true))

        let hitRegions = list.items.compactMap { item -> (DisplayRect, DisplayActionTag)? in
            if case .hitRegion(let rect, let tag) = item { return (rect, tag) }
            return nil
        }

        let tags = hitRegions.map { $0.1 }
#if os(macOS)
        XCTAssertEqual(tags, [.titleNewRun, .titleDailyRun, .titleStreamedRun, .titleContinue, .titleSandbox, .titleSettings, .titleQuit],
                         "button hit regions: New Run, Daily Run, Streamed Run, Continue, Sandbox, Settings, Quit")
#else
        XCTAssertEqual(tags, [.titleNewRun, .titleDailyRun, .titleStreamedRun, .titleContinue, .titleSandbox, .titleSettings],
                         "button hit regions: New Run, Daily Run, Streamed Run, Continue, Sandbox, Settings")
#endif

        // Each hit region is centered horizontally and at button band height
        for (rect, tag) in hitRegions {
            XCTAssertEqual(rect.x, (width - rect.width) / 2, "\(tag) button horizontally centered")
            XCTAssertGreaterThan(rect.width, 0, "\(tag) button has positive width")
            XCTAssertGreaterThan(rect.height, 0, "\(tag) button has positive height")
        }
    }

    func testHitTestAtButtonCenterReturnsCorrectTag() {
        let width = 480
        let height = 270
        let list = HUDLayout.titleScreen(width: width, height: height, state: baseState())

        let hitRegions = list.items.compactMap { item -> (DisplayRect, DisplayActionTag)? in
            if case .hitRegion(let rect, let tag) = item { return (rect, tag) }
            return nil
        }

        for (rect, expectedTag) in hitRegions {
            let cx = rect.x + rect.width / 2
            let cy = rect.y + rect.height / 2
            let tag = list.hitTest(x: cx, y: cy)
            XCTAssertEqual(tag, expectedTag,
                           "hitTest at \(expectedTag) button center (\(cx),\(cy)) returns \(expectedTag)")
        }
    }

    // MARK: - Acceptance: Continue disabled when continueEnabled == false

    func testContinueDisabledWhenContinueEnabledFalse() {
        let width = 480
        let height = 270
        let disabled = baseState(continueEnabled: false)
        XCTAssertEqual(disabled.saveSlotStatuses, [.empty, .empty, .empty], "every slot empty, as after deleting the last save")
        XCTAssertFalse(disabled.continueEnabled)
        let list = HUDLayout.titleScreen(width: width, height: height, state: disabled)

        // No hit region with .titleContinue
        let continueHitRegions = list.items.compactMap { item -> (DisplayRect, DisplayActionTag)? in
            if case .hitRegion(let rect, let tag) = item, tag == .titleContinue { return (rect, tag) }
            return nil
        }
        XCTAssertTrue(continueHitRegions.isEmpty, "no hitRegion for Continue when continueEnabled == false")

        // Hit test at the Continue button (placed as in the enabled layout) returns nil
        let enabled = HUDLayout.titleScreen(width: width, height: height, state: baseState(continueEnabled: true))
        guard let continueRect = enabled.items.compactMap({ item -> DisplayRect? in
            if case .hitRegion(let rect, .titleContinue) = item { return rect }
            return nil
        }).first else { return XCTFail("no Continue in the enabled layout") }
        let centerX = continueRect.x + continueRect.width / 2
        let centerY = continueRect.y + continueRect.height / 2
        XCTAssertNil(list.hitTest(x: centerX, y: centerY),
                     "hitTest at Continue center returns nil when disabled")
    }

    func testContinueEnabledWhenContinueEnabledTrue() {
        let width = 480
        let height = 270
        let list = HUDLayout.titleScreen(width: width, height: height, state: baseState(continueEnabled: true))

        let continueHitRegions = list.items.compactMap { item -> (DisplayRect, DisplayActionTag)? in
            if case .hitRegion(let rect, let tag) = item, tag == .titleContinue { return (rect, tag) }
            return nil
        }
        XCTAssertEqual(continueHitRegions.count, 1, "one hitRegion for Continue when continueEnabled == true")
    }

    // MARK: - Acceptance: Quit button only present on macOS

#if os(macOS)
    func testQuitButtonPresentOnMacOS() {
        let width = 480
        let height = 270
        let list = HUDLayout.titleScreen(width: width, height: height, state: baseState())

        let quitHitRegions = list.items.compactMap { item -> (DisplayRect, DisplayActionTag)? in
            if case .hitRegion(let rect, let tag) = item, tag == .titleQuit { return (rect, tag) }
            return nil
        }
        XCTAssertEqual(quitHitRegions.count, 1, "Quit hit region present on macOS")
    }
#else
    func testQuitButtonAbsentOnIOS() {
        let width = 480
        let height = 270
        let list = HUDLayout.titleScreen(width: width, height: height, state: baseState())

        let quitHitRegions = list.items.compactMap { item -> (DisplayRect, DisplayActionTag)? in
            if case .hitRegion(let rect, let tag) = item, tag == .titleQuit { return (rect, tag) }
            return nil
        }
        XCTAssertTrue(quitHitRegions.isEmpty, "Quit hit region absent on iOS")
    }
#endif

    // MARK: - Acceptance: JSON round-trip of new action tags

    func testActionTagJSONRoundTrip() {
        let tags: [DisplayActionTag] = [.titleNewRun, .titleDailyRun, .titleContinue, .titleSettings, .titleQuit, .titleSeedEntry,
                                        .titleSandbox, .sandboxScenario(0), .sandboxScenario(17), .sandboxPage(0),
                                        .sandboxPage(3), .sandboxBack, .sandboxRestart, .sandboxToTitle]
        for tag in tags {
            let json = tag.jsonString
            let back = DisplayActionTag.from(json: json)
            XCTAssertEqual(back, tag, "\(tag) round-trips through JSON: \(json)")
        }
    }

    func testSandboxActionTagJSONStrings() {
        XCTAssertEqual(DisplayActionTag.titleSandbox.jsonString, "titleSandbox")
        XCTAssertEqual(DisplayActionTag.sandboxScenario(2).jsonString, "sandboxScenario:2")
        XCTAssertEqual(DisplayActionTag.sandboxPage(1).jsonString, "sandboxPage:1")
        XCTAssertEqual(DisplayActionTag.sandboxBack.jsonString, "sandboxBack")
        XCTAssertEqual(DisplayActionTag.sandboxRestart.jsonString, "sandboxRestart")
        XCTAssertEqual(DisplayActionTag.sandboxToTitle.jsonString, "sandboxToTitle")
        XCTAssertNil(DisplayActionTag.from(json: "sandboxScenario:x"), "a malformed index is rejected, not defaulted")
        XCTAssertNil(DisplayActionTag.from(json: "sandboxPage:"), "a missing page is rejected, not defaulted")
    }

    // MARK: - Daily best depth

    /// 480x270 (compact), 480x450 (design height) and the HUD canvas the UI
    /// catalog renders (2686x1534 destination).
    private static let dailyBestSizes: [(width: Int, height: Int)] = {
        let canvas = HUDCanvas(destinationWidth: 2686, destinationHeight: 1534)!
        return [(480, 270), (480, 450), (canvas.width, canvas.height)]
    }()

    private func titleItems(width: Int, height: Int, dailyBestDepth: Int) -> [DisplayItem] {
        HUDLayout.titleScreen(width: width, height: height, state: baseState(dailyBestDepth: dailyBestDepth)).items
    }

    private func firstRunText(_ item: DisplayItem) -> String? {
        if case let .text(_, runs, _) = item { return runs.first?.text }
        return nil
    }

    private func hitRect(_ items: [DisplayItem], _ tag: DisplayActionTag) -> DisplayRect? {
        items.compactMap { item -> DisplayRect? in
            if case let .hitRegion(rect, actionTag) = item, actionTag == tag { return rect }
            return nil
        }.first
    }

    private func intersects(_ a: DisplayRect, _ b: DisplayRect) -> Bool {
        a.x < b.x + b.width && b.x < a.x + a.width && a.y < b.y + b.height && b.y < a.y + a.height
    }

    private func contains(_ outer: DisplayRect, _ inner: DisplayRect) -> Bool {
        inner.x >= outer.x && inner.y >= outer.y
            && inner.x + inner.width <= outer.x + outer.width
            && inner.y + inner.height <= outer.y + outer.height
    }

    func testDailyBestShownInsideDailyRunButtonWhenPositive() throws {
        for (width, height) in Self.dailyBestSizes {
            let context = "\(width)x\(height)"
            let items = titleItems(width: width, height: height, dailyBestDepth: 1234)
            let dailyBestIndices = items.indices.filter { firstRunText(items[$0]) == "Daily best: 1234" }
            XCTAssertEqual(dailyBestIndices.count, 1, "exactly one daily best item at \(context)")
            let dailyBestIndex = try XCTUnwrap(dailyBestIndices.first)
            let dailyBestRect = try XCTUnwrap(items[dailyBestIndex].frame)
            let buttonRect = try XCTUnwrap(hitRect(items, .titleDailyRun))

            XCTAssertTrue(contains(buttonRect, dailyBestRect), "inside the Daily Run button at \(context)")
            let canvas = DisplayRect(x: 0, y: 0, width: width, height: height)
            for item in items {
                if case .clip = item { continue }
                if let frame = item.frame {
                    XCTAssertTrue(contains(canvas, frame), "\(item) inside the canvas at \(context)")
                }
            }
            for index in items.indices where index != dailyBestIndex {
                guard case let .text(rect, _, _) = items[index] else { continue }
                XCTAssertFalse(intersects(dailyBestRect, rect), "daily best overlaps \(items[index]) at \(context)")
            }
            let labels = items.compactMap { item -> DisplayRect? in
                firstRunText(item) == "Daily Run" ? item.frame : nil
            }
            XCTAssertEqual(labels.count, 1, "one Daily Run label at \(context)")
            if let label = labels.first {
                XCTAssertFalse(intersects(dailyBestRect, label), "label and daily best are disjoint at \(context)")
                XCTAssertTrue(contains(buttonRect, label), "label inside its button at \(context)")
            }
            for item in items {
                guard case let .roundRect(rect, _, _) = item, rect != buttonRect else { continue }
                XCTAssertFalse(intersects(dailyBestRect, rect), "daily best overlaps button \(rect) at \(context)")
            }
        }
    }

    func testDailyBestKeepsEveryButtonRectAndHitRegion() {
        func buttonItems(_ items: [DisplayItem]) -> [DisplayItem] {
            items.filter {
                switch $0 {
                case .roundRect, .strokeRect, .hitRegion: return true
                default: return false
                }
            }
        }
        func isDailyItem(_ item: DisplayItem) -> Bool {
            let text = firstRunText(item)
            return text == "Daily Run" || text?.hasPrefix("Daily best") == true
        }
        for (width, height) in Self.dailyBestSizes {
            let context = "\(width)x\(height)"
            let zero = titleItems(width: width, height: height, dailyBestDepth: 0)
            let shown = titleItems(width: width, height: height, dailyBestDepth: 1234)
            XCTAssertEqual(buttonItems(shown), buttonItems(zero), "buttons and hit regions unchanged at \(context)")
            XCTAssertEqual(shown.count, zero.count + 1, "one item added at \(context)")
            XCTAssertEqual(shown.filter { !isDailyItem($0) }, zero.filter { !isDailyItem($0) },
                           "only the Daily Run label and the added item differ at \(context)")
        }
    }

    func testNoDailyBestAtZero() {
        for (width, height) in Self.dailyBestSizes {
            let context = "\(width)x\(height)"
            let items = titleItems(width: width, height: height, dailyBestDepth: 0)
            XCTAssertFalse(items.contains { firstRunText($0)?.hasPrefix("Daily best") == true },
                           "no daily best text at \(context)")
            let defaultItems = HUDLayout.titleScreen(width: width, height: height, state: baseState()).items
            XCTAssertEqual(items, defaultItems, "same items as the default state at \(context)")
            let buttonRect = hitRect(items, .titleDailyRun)
            let label = items.first { firstRunText($0) == "Daily Run" }?.frame
            XCTAssertNotNil(buttonRect, "Daily Run hit region at \(context)")
            if let buttonRect, let label {
                XCTAssertEqual(label.x, buttonRect.x + (buttonRect.width - BitmapFont.textWidth("Daily Run")) / 2,
                               "Daily Run label stays centered at \(context)")
            }
        }
    }

    func testDailyBestOmittedWhenTooWide() {
        let wide = titleItems(width: 480, height: 270, dailyBestDepth: 0)
        XCTAssertEqual(titleItems(width: 480, height: 270, dailyBestDepth: Int.max), wide,
                       "Int.max is omitted at 480 wide")
        XCTAssertTrue(
            titleItems(width: 480, height: 270, dailyBestDepth: 999_999_999_999_999)
                .contains { firstRunText($0) == "Daily best: 999999999999999" },
            "15 digits fit at 480 wide")

        let narrow = titleItems(width: 320, height: 270, dailyBestDepth: 0)
        XCTAssertTrue(
            titleItems(width: 320, height: 270, dailyBestDepth: 99_999)
                .contains { firstRunText($0) == "Daily best: 99999" },
            "99999 fits at 320 wide")
        XCTAssertEqual(titleItems(width: 320, height: 270, dailyBestDepth: 100_000), narrow,
                       "100000 is omitted at 320 wide")
    }

    func testNegativeDailyBestHidden() {
        for (width, height) in Self.dailyBestSizes {
            XCTAssertEqual(titleItems(width: width, height: height, dailyBestDepth: -1),
                           titleItems(width: width, height: height, dailyBestDepth: 0),
                           "a negative depth shows nothing at \(width)x\(height)")
        }
    }

    // MARK: - BitmapFont scale path

    func testBitmapFontTextWidthScales() {
        XCTAssertEqual(BitmapFont.textWidth("NOIRPX"), 36, "textWidth unscaled")
        XCTAssertEqual(BitmapFont.textWidth("NOIRPX", scale: 3), 108, "textWidth scaled by 3")
        XCTAssertEqual(BitmapFont.textWidth("NOIRPX", scale: 1), 36, "textWidth scale 1 == unscaled")
    }
}
