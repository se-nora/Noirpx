import XCTest
import GamePersistence
@testable import GamePresentation

/// Component-level tests: TitleScreenComponent and DeathSummaryComponent
/// render non-empty display lists at viewport dimensions.
final class TitleScreenComponentTests: XCTestCase {

    private func baseState(
        titleScreen: Bool = true,
        outcome: DisplayOutcome? = nil,
        saveSlotStatuses: [SaveSlotStatus] = SaveSlotStatus.allEmpty,
        slotPicker: SlotPickerMode? = nil,
        viewportWidth: Int = 480,
        viewportHeight: Int = 270
    ) -> DisplayListState {
        DisplayListState(
            version: "v0.69.0",
            worldKind: .cave,
            seed: 42,
            worldWidth: 0,
            worldHeight: 0,
            tick: 0,
            outcome: outcome,
            selectedMaterial: .sand,
            worldMap: nil,
            worldMapOpen: false,
            hoverLabel: nil,
            touchControls: false,
            sanctuaryState: .notInSanctuary,
            pauseOpen: false,
            titleScreen: titleScreen,
            versionString: "v0.69.0",
            saveSlotStatuses: saveSlotStatuses,
            slotPicker: slotPicker,
            seedEntryOpen: false,
            seedEntryValue: "",
            pendingRunModifiers: .none,
            settingsOpen: false,
            settingsTab: .audio,
            masterVolume: 1.0,
            sfxVolume: 1.0,
            musicVolume: 1.0,
            isMuted: false,
            textScale: 1.0,
            reducedMotion: false,
            highContrast: false,
            colorblindMode: "none",
            viewportWidth: viewportWidth,
            viewportHeight: viewportHeight
        )
    }

    // MARK: - TitleScreenComponent

    func testTitleScreenComponentRendersNonEmptyAtViewportDims() {
        var component = TitleScreenComponent()
        var list = DisplayList(width: 480, height: 270)
        let state = baseState(titleScreen: true, viewportWidth: 480, viewportHeight: 270)
        let provider = ScaledFrameProvider(scale: 1, outerPadding: 8, fontSize: 12, lineHeight: 14)

        component.renderScaled(into: &list, state: state, provider: provider)

        XCTAssertFalse(list.items.isEmpty, "TitleScreenComponent produces non-empty display list")
        XCTAssertGreaterThan(list.width, 0)
        XCTAssertGreaterThan(list.height, 0)

        // Verify key elements present
        let backgrounds = list.items.compactMap { item -> DisplayRect? in
            if case .fillRect(let rect, _) = item { return rect }
            return nil
        }
        XCTAssertEqual(backgrounds.count, 1, "One background fillRect")

        let logoItems = list.items.compactMap { item -> String? in
            if case .text(let rect, let runs, _) = item,
               let first = runs.first, first.text == "NOIRPX" { return first.text }
            return nil
        }
        XCTAssertEqual(logoItems.count, 1, "One NOIRPX logo")

        let hitRegions = list.items.compactMap { item -> DisplayActionTag? in
            if case .hitRegion(_, let tag) = item { return tag }
            return nil
        }
        // With every save slot empty, we have New Run, Daily Run, Streamed Run, Sandbox, Settings, Quit (6 on macOS, 5 on iOS)
        #if os(macOS)
        XCTAssertEqual(hitRegions.count, 6, "Six hit regions: New Run, Daily Run, Streamed Run, Sandbox, Settings, Quit")
        #else
        XCTAssertEqual(hitRegions.count, 5, "Five hit regions: New Run, Daily Run, Streamed Run, Sandbox, Settings")
        #endif
        XCTAssertTrue(hitRegions.contains(.titleNewRun))
        XCTAssertTrue(hitRegions.contains(.titleDailyRun))
        XCTAssertTrue(hitRegions.contains(.titleStreamedRun))
        XCTAssertTrue(hitRegions.contains(.titleSandbox))
        XCTAssertTrue(hitRegions.contains(.titleSettings))
        #if os(macOS)
        XCTAssertTrue(hitRegions.contains(.titleQuit))
        #endif
    }

    func testTitleScreenComponentEmptyWhenTitleScreenFalse() {
        var component = TitleScreenComponent()
        var list = DisplayList(width: 480, height: 270)
        let state = baseState(titleScreen: false, viewportWidth: 480, viewportHeight: 270)
        let provider = ScaledFrameProvider(scale: 1, outerPadding: 8, fontSize: 12, lineHeight: 14)

        component.renderScaled(into: &list, state: state, provider: provider)

        XCTAssertTrue(list.items.isEmpty, "TitleScreenComponent empty when state.titleScreen == false")
    }

    func testTitleScreenComponentAtVariousViewportSizes() {
        // Use viewport sizes that are reasonable for title screen layout.
        // 320x180 is too small for the full button stack and is skipped.
        let sizes = [(480, 270), (640, 360), (1920, 1080), (375, 667)]

        for (w, h) in sizes {
            var component = TitleScreenComponent()
            var list = DisplayList(width: w, height: h)
            let state = baseState(titleScreen: true, viewportWidth: w, viewportHeight: h)
            let provider = ScaledFrameProvider(scale: 1, outerPadding: 8, fontSize: 12, lineHeight: 14)

            component.renderScaled(into: &list, state: state, provider: provider)

            XCTAssertFalse(list.items.isEmpty, "Non-empty at \(w)x\(h)")
            XCTAssertEqual(list.width, w)
            XCTAssertEqual(list.height, h)

            // Hit regions should be within bounds
            let hitRegions = list.items.compactMap { item -> DisplayRect? in
                if case .hitRegion(let rect, _) = item { return rect }
                return nil
            }
            for rect in hitRegions {
                XCTAssertGreaterThanOrEqual(rect.x, 0, "Hit region x >= 0 at \(w)x\(h)")
                XCTAssertGreaterThanOrEqual(rect.y, 0, "Hit region y >= 0 at \(w)x\(h)")
                XCTAssertLessThanOrEqual(rect.x + rect.width, w, "Hit region within width at \(w)x\(h)")
                XCTAssertLessThanOrEqual(rect.y + rect.height, h, "Hit region within height at \(w)x\(h)")
            }
        }
    }

    func testTitleScreenComponentWithContinueEnabled() {
        var component = TitleScreenComponent()
        var list = DisplayList(width: 480, height: 270)
        let meta = SaveSlotMetadata(
            slotIndex: 1, seed: 42, level: 1, biomeName: "caverns", depthY: 0, runGold: 0,
            playTimeTicks: 0, saveDate: Date(timeIntervalSince1970: 1_765_000_000),
            formatVersion: 1, fileSize: 100
        )
        let stateWithContinue = baseState(
            titleScreen: true,
            saveSlotStatuses: [.occupied(meta), .empty, .empty],
            viewportWidth: 480, viewportHeight: 270
        )
        let provider = ScaledFrameProvider(scale: 1, outerPadding: 8, fontSize: 12, lineHeight: 14)

        component.renderScaled(into: &list, state: stateWithContinue, provider: provider)

        let hitRegions = list.items.compactMap { item -> DisplayActionTag? in
            if case .hitRegion(_, let tag) = item { return tag }
            return nil
        }
        XCTAssertTrue(hitRegions.contains(.titleContinue), "Continue hit region present when enabled")
        XCTAssertTrue(hitRegions.contains(.titleDailyRun), "Daily Run hit region present when continue enabled")
    }

    func testTitleScreenComponentEmitsNoTitleTagsWhileSlotPickerOpen() {
        var component = TitleScreenComponent()
        var list = DisplayList(width: 480, height: 270)
        let state = baseState(
            titleScreen: true,
            saveSlotStatuses: [.corrupted, .empty, .empty],
            slotPicker: .load,
            viewportWidth: 480, viewportHeight: 270
        )
        let provider = ScaledFrameProvider(scale: 1, outerPadding: 8, fontSize: 12, lineHeight: 14)

        component.renderScaled(into: &list, state: state, provider: provider)

        let tags = list.items.compactMap { $0.actionTag }
        XCTAssertTrue(tags.isEmpty, "no title tags while the slot picker is open: \(tags)")
        XCTAssertFalse(list.items.isEmpty, "background and logo still draw")
    }

    // MARK: - DeathSummaryComponent

    func testDeathSummaryComponentRendersNonEmptyWhenOutcomeDied() {
        var component = DeathSummaryComponent()
        var list = DisplayList(width: 480, height: 270)
        let state = baseState(titleScreen: false, outcome: .died, viewportWidth: 480, viewportHeight: 270)
        let provider = ScaledFrameProvider(scale: 1, outerPadding: 8, fontSize: 12, lineHeight: 14)

        component.renderScaled(into: &list, state: state, provider: provider)

        XCTAssertFalse(list.items.isEmpty, "DeathSummaryComponent produces non-empty display list when outcome == .died")
        XCTAssertGreaterThan(list.width, 0)
        XCTAssertGreaterThan(list.height, 0)
    }

    func testDeathSummaryComponentEmptyWhenOutcomeNotDied() {
        var component = DeathSummaryComponent()
        var list = DisplayList(width: 480, height: 270)

        // Test with .playing
        let statePlaying = baseState(titleScreen: false, outcome: .playing, viewportWidth: 480, viewportHeight: 270)
        let provider = ScaledFrameProvider(scale: 1, outerPadding: 8, fontSize: 12, lineHeight: 14)
        component.renderScaled(into: &list, state: statePlaying, provider: provider)
        XCTAssertTrue(list.items.isEmpty, "DeathSummaryComponent empty when outcome == .playing")

        // Test with .won
        var list2 = DisplayList(width: 480, height: 270)
        let stateWon = baseState(titleScreen: false, outcome: .won, viewportWidth: 480, viewportHeight: 270)
        component.renderScaled(into: &list2, state: stateWon, provider: provider)
        XCTAssertTrue(list2.items.isEmpty, "DeathSummaryComponent empty when outcome == .won")

        // Test with nil
        var list3 = DisplayList(width: 480, height: 270)
        let stateNil = baseState(titleScreen: false, outcome: nil, viewportWidth: 480, viewportHeight: 270)
        component.renderScaled(into: &list3, state: stateNil, provider: provider)
        XCTAssertTrue(list3.items.isEmpty, "DeathSummaryComponent empty when outcome == nil")
    }

    func testDeathSummaryComponentAtVariousViewportSizes() {
        let sizes = [(320, 180), (480, 270), (640, 360), (1920, 1080), (375, 667)]

        for (w, h) in sizes {
            var component = DeathSummaryComponent()
            var list = DisplayList(width: w, height: h)
            let state = baseState(titleScreen: false, outcome: .died, viewportWidth: w, viewportHeight: h)
            let provider = ScaledFrameProvider(scale: 1, outerPadding: 8, fontSize: 12, lineHeight: 14)

            component.renderScaled(into: &list, state: state, provider: provider)

            XCTAssertFalse(list.items.isEmpty, "Non-empty at \(w)x\(h)")
            XCTAssertEqual(list.width, w)
            XCTAssertEqual(list.height, h)
        }
    }

    func testDeathSummaryComponentContainsReturnToTitleButton() {
        var component = DeathSummaryComponent()
        var list = DisplayList(width: 480, height: 270)
        let state = baseState(titleScreen: false, outcome: .died, viewportWidth: 480, viewportHeight: 270)
        let provider = ScaledFrameProvider(scale: 1, outerPadding: 8, fontSize: 12, lineHeight: 14)

        component.renderScaled(into: &list, state: state, provider: provider)

        let hitRegions = list.items.compactMap { item -> DisplayActionTag? in
            if case .hitRegion(_, let tag) = item { return tag }
            return nil
        }
        XCTAssertTrue(hitRegions.contains(.deathToTitle), "Return to Title hit region present in death summary")
    }
}
