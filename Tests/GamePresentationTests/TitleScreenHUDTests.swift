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
        versionString: String = "v0.69.0"
    ) -> DisplayListState {
        DisplayListState(
            version: versionString,
            worldKind: .cave,
            seed: 42,
            worldWidth: 1024,
            worldHeight: 512,
            tick: 0,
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
            if case .text(let rect, let runs, _) = item,
               let first = runs.first,
               first.text == "NOIRPX" {
                return first.text
            }
            return nil
        }
        XCTAssertEqual(logoTextItems.count, 1, "exactly one NOIRPX logo text item")

        // One text item whose string equals state.versionString
        let versionTextItems = list.items.compactMap { item -> String? in
            if case .text(let rect, let runs, _) = item,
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

    // MARK: - BitmapFont scale path

    func testBitmapFontTextWidthScales() {
        XCTAssertEqual(BitmapFont.textWidth("NOIRPX"), 36, "textWidth unscaled")
        XCTAssertEqual(BitmapFont.textWidth("NOIRPX", scale: 3), 108, "textWidth scaled by 3")
        XCTAssertEqual(BitmapFont.textWidth("NOIRPX", scale: 1), 36, "textWidth scale 1 == unscaled")
    }
}
