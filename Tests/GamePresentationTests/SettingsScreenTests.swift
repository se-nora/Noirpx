import XCTest
@testable import GamePresentation
import SimulationCore

// Tests for the settings screen UI (goal: settings-screen-ui).
// Covers tab bar rendering, Audio tab sliders + hit regions,
// stub tabs, action tag JSON round-trip, and gameUI wiring.
final class SettingsScreenTests: XCTestCase {

    // MARK: - Helpers

    private func baseState(settingsOpen: Bool = true,
                           settingsTab: SettingsTab = .audio,
                           masterVolume: Float = 1.0,
                           sfxVolume: Float = 1.0,
                           musicVolume: Float = 1.0,
                           isMuted: Bool = false,
                           pauseOpen: Bool = false) -> DisplayListState {
        DisplayListState(
            version: "0.44.0",
            worldKind: .cave,
            seed: 42,
            worldWidth: 256,
            worldHeight: 128,
            position: CellPosition(x: 40, y: 60),
            tick: 100,
            outcome: .playing,
            health: 2,
            maxHealth: 3,
            energy: 2,
            maxEnergy: 3,
            selectedMaterial: .sand,
            wand: Wand(slots: [Spell(blueprint: .placeholder), nil, nil, nil]),
            manaPool: ManaPool(startingMana: 80),
            showCraftingGrid: false,
            craftingAllowed: false,
            craftingGrid: CraftingGrid(),
            pauseOpen: pauseOpen,
            settingsOpen: settingsOpen,
            settingsTab: settingsTab,
            masterVolume: masterVolume,
            sfxVolume: sfxVolume,
            musicVolume: musicVolume,
            isMuted: isMuted,
            viewportWidth: 480,
            viewportHeight: 270
        )
    }

    // MARK: - Acceptance Criterion 1: settingsScreen renders tab bar + 4 tabs

    func testSettingsScreenRendersTabBarAndFourTabs() {
        let width = 480
        let height = 270
        let list = HUDLayout.settingsScreen(width: width, height: height, state: baseState())

        // Exactly one full-screen scrim fillRect
        let scrims = list.items.filter { if case .fillRect(let rect, _) = $0 { return rect.width == width && rect.height == height }; return false }
        XCTAssertEqual(scrims.count, 1, "exactly one full-screen scrim fillRect")

        // Scrim hitRegion with .settingsClose
        let scrimHitRegions = list.items.compactMap { item -> DisplayRect? in
            if case .hitRegion(let rect, let tag) = item,
               tag == .settingsClose,
               rect.width == width && rect.height == height {
                return rect
            }
            return nil
        }
        XCTAssertEqual(scrimHitRegions.count, 1, "scrim hitRegion with .settingsClose")

        // Exactly 4 tab hitRegions with correct tags
        let tabTags: [DisplayActionTag] = [
            .settingsTab(.audio), .settingsTab(.graphics),
            .settingsTab(.controls), .settingsTab(.accessibility),
        ]
        let hitRegions = list.items.compactMap { item -> DisplayActionTag? in
            if case .hitRegion(_, let tag) = item { return tag }; return nil
        }
        for tag in tabTags {
            XCTAssertTrue(hitRegions.contains(tag), "tab hit region for \(tag.jsonString) present")
        }

        // Audio tab content: Master/SFX/Music sliders + Mute toggle (using new adjust*Volume tags)
        let volumeHitRegions = hitRegions.filter { $0.isSliderDrag || $0 == .settingsToggleMute }
        let hasMaster = volumeHitRegions.contains { $0.jsonString.hasPrefix("adjustMasterVolume:") }
        let hasSfx = volumeHitRegions.contains { $0.jsonString.hasPrefix("adjustSfxVolume:") }
        let hasMusic = volumeHitRegions.contains { $0.jsonString.hasPrefix("adjustMusicVolume:") }
        let hasMute = volumeHitRegions.contains { $0 == .settingsToggleMute }
        XCTAssertTrue(hasMaster, "master slider hit region with adjustMasterVolume tag present")
        XCTAssertTrue(hasSfx, "sfx slider hit region with adjustSfxVolume tag present")
        XCTAssertTrue(hasMusic, "music slider hit region with adjustMusicVolume tag present")
        XCTAssertTrue(hasMute, "mute toggle hit region present")

        // Stub tabs present (labeled stub text lines) - tab labels exist in tab bar
        let stubLabels = ["Graphics", "Controls", "Accessibility"]
        let texts = list.items.compactMap { item -> String? in
            if case .text(_, let runs, _) = item { return runs.map { $0.text }.joined() }; return nil
        }
        for label in stubLabels {
            XCTAssertTrue(texts.contains { $0.contains(label) }, "tab label '\(label)' present")
        }
    }

    // MARK: - Acceptance Criterion 2: Slider/mute hit regions return correct tags at expected positions

    func testSliderHitRegionsReturnVolumeTags() {
        let width = 480
        let height = 270
        let list = HUDLayout.settingsScreen(width: width, height: height, state: baseState())

        // Volume action tags should appear as hit regions with new adjust*Volume tags
        let hitRegions = list.items.compactMap { item -> (DisplayRect, DisplayActionTag)? in
            if case .hitRegion(let rect, let tag) = item { return (rect, tag) }; return nil
        }

        // Check for new adjust*Volume tags (geometry + progress)
        let masterHit = hitRegions.first { $0.1.isSliderDrag && $0.1.jsonString.hasPrefix("adjustMasterVolume:") }
        let sfxHit = hitRegions.first { $0.1.isSliderDrag && $0.1.jsonString.hasPrefix("adjustSfxVolume:") }
        let musicHit = hitRegions.first { $0.1.isSliderDrag && $0.1.jsonString.hasPrefix("adjustMusicVolume:") }
        XCTAssertNotNil(masterHit, "master slider hit region present")
        XCTAssertNotNil(sfxHit, "sfx slider hit region present")
        XCTAssertNotNil(musicHit, "music slider hit region present")

        // Each slider hit region's hitTest returns adjusted tag with recomputed progress at center
        for (rect, tag) in [masterHit, sfxHit, musicHit].compactMap({ $0 }) {
            let cx = rect.x + rect.width / 2
            let cy = rect.y + rect.height / 2
            let hitTag = list.hitTest(x: cx, y: cy)
            XCTAssertNotNil(hitTag, "hitTest returns tag at center of \(tag.jsonString)")
            XCTAssertTrue(hitTag!.isSliderDrag, "hitTest returns slider drag tag")
            // Progress should be ~50% at center (thumb center at track center)
            if case .adjustMasterVolume(_, _, _, _, _, let progress) = hitTag! {
                XCTAssertEqual(progress, 50, "master progress at center = 50%")
            } else if case .adjustSfxVolume(_, _, _, _, _, let progress) = hitTag! {
                XCTAssertEqual(progress, 50, "sfx progress at center = 50%")
            } else if case .adjustMusicVolume(_, _, _, _, _, let progress) = hitTag! {
                XCTAssertEqual(progress, 50, "music progress at center = 50%")
            }
        }

        // Mute toggle hit region present
        let muteTag = hitRegions.first { $0.1 == .settingsToggleMute }
        XCTAssertNotNil(muteTag, "mute toggle hit region present")
    }

    // MARK: - Acceptance Criterion 3: Slider thumb x position matches state value

    func testSliderThumbPositionMatchesVolumeValue() {
        // Master at 1.0 (full right)
        let fullState = baseState(masterVolume: 1.0, sfxVolume: 0.0, musicVolume: 0.5)
        let list = HUDLayout.settingsScreen(width: 480, height: 270, state: fullState)

        // Find fill rects (volume bars) — master should be full width, sfx empty, music half
        let fillRects = list.items.compactMap { item -> DisplayRect? in
            if case .fillRect(let rect, let color) = item {
                if color == .rgba(200, 200, 50, 255) { return rect }
                return nil
            }
            return nil
        }
        XCTAssertGreaterThanOrEqual(fillRects.count, 3, "at least 3 volume fill rects")

        // Master volume fill should be wide (full track), SFX fill narrow, music mid
        let masterFill = fillRects.sorted { $0.width > $1.width }[0]
        XCTAssertGreaterThan(masterFill.width, 100, "master volume fill is wide at 1.0")
    }

    // MARK: - Acceptance Criterion 4: Graphics/Controls tabs render labeled stubs

    func testStubTabsRenderLabeledContent() {
        let width = 480
        let height = 270

        // Only Graphics and Controls are stub tabs now; Accessibility has real controls.
        let stubTabs: [SettingsTab] = [.graphics, .controls]
        for tab in stubTabs {
            let state = baseState(settingsTab: tab)
            let list = HUDLayout.settingsScreen(width: width, height: height, state: state)

            // Stub title present
            let texts = list.items.compactMap { item -> String? in
                if case .text(_, let runs, _) = item { return runs.map { $0.text }.joined() }; return nil
            }
            XCTAssertTrue(texts.contains { $0.contains(tab.label) }, "\(tab.label) tab title present")
            XCTAssertTrue(texts.contains { $0.contains("Coming soon") }, "\(tab.label) tab 'Coming soon' subtitle present")
        }
    }

    // MARK: - Acceptance Criterion 5: the standard HUD tree uses settingsScreen when settingsOpen

    func testGameUIUsesSettingsScreenWhenOpen() {
        let list = standardHUDList(width: 480, height: 270, state: baseState(settingsOpen: true))

        // Has scrim (settings close hit region)
        let scrimHitRegions = list.items.compactMap { item -> DisplayRect? in
            if case .hitRegion(let rect, let tag) = item,
               tag == .settingsClose,
               rect.width == 480 && rect.height == 270 {
                return rect
            }
            return nil
        }
        XCTAssertEqual(scrimHitRegions.count, 1, "settings scrim present when settingsOpen")

        // No pause overlay tags
        let pauseTags = list.actionTags().filter { tag in
            switch tag {
            case .pauseResume, .pauseSettings, .pauseSaveQuit, .pauseRestart, .pauseNewRun, .pauseQuitMenu: return true
            default: return false
            }
        }
        XCTAssertTrue(pauseTags.isEmpty, "no pause tags when settingsOpen")
    }

    func testGameUIUsesPauseOverlayWhenSettingsClosed() {
        let list = standardHUDList(width: 480, height: 270, state: baseState(settingsOpen: false, pauseOpen: true))

        // Has pause settings tag (pause overlay Settings button)
        let tags = list.actionTags()
        XCTAssertTrue(tags.contains(.pauseSettings), "pause settings button present when settingsOpen=false")
    }

    // MARK: - Acceptance Criterion 6: DisplayActionTag JSON round-trip for new tags

    func testSettingsActionTagJSONRoundTrip() {
        let tags: [DisplayActionTag] = [
            .settingsTab(.audio), .settingsTab(.graphics), .settingsTab(.controls), .settingsTab(.accessibility),
            .settingsToggleMute, .settingsClose,
        ]
        for tag in tags {
            let json = tag.jsonString
            let parsed = DisplayActionTag.from(json: json)
            XCTAssertEqual(parsed, tag, "JSON round-trip for \(json)")
        }
    }

    // MARK: - Determinism

    func testSettingsScreenDeterministic() {
        let state = baseState()
        let a = HUDLayout.settingsScreen(width: 480, height: 270, state: state)
        let b = HUDLayout.settingsScreen(width: 480, height: 270, state: state)
        XCTAssertEqual(a, b)
    }

    // MARK: - Zero-size guard

    func testSettingsScreenZeroSizeReturnsEmpty() {
        let empty = HUDLayout.settingsScreen(width: 0, height: 270, state: baseState())
        XCTAssertTrue(empty.items.isEmpty, "width=0 returns empty list")
        let empty2 = HUDLayout.settingsScreen(width: 480, height: 0, state: baseState())
        XCTAssertTrue(empty2.items.isEmpty, "height=0 returns empty list")
    }

    // MARK: - Slider drag tag JSON round-trip

    func testSliderDragTagsJSONRoundTrip() {
        // Test that new adjust*Volume tags round-trip through jsonString / from(json:)
        let master = DisplayActionTag.adjustMasterVolume(trackX: 100, trackY: 200, trackW: 300, trackH: 8, thumbSize: 24, progress: 50)
        let sfx = DisplayActionTag.adjustSfxVolume(trackX: 100, trackY: 250, trackW: 300, trackH: 8, thumbSize: 24, progress: 75)
        let music = DisplayActionTag.adjustMusicVolume(trackX: 100, trackY: 300, trackW: 300, trackH: 8, thumbSize: 24, progress: 25)

        let masterJSON = master.jsonString
        let sfxJSON = sfx.jsonString
        let musicJSON = music.jsonString

        XCTAssertEqual(masterJSON, "adjustMasterVolume:100,200,300,8,24,50")
        XCTAssertEqual(sfxJSON, "adjustSfxVolume:100,250,300,8,24,75")
        XCTAssertEqual(musicJSON, "adjustMusicVolume:100,300,300,8,24,25")

        // Parse back
        let parsedMaster = DisplayActionTag.from(json: masterJSON)
        let parsedSfx = DisplayActionTag.from(json: sfxJSON)
        let parsedMusic = DisplayActionTag.from(json: musicJSON)

        XCTAssertEqual(parsedMaster, master)
        XCTAssertEqual(parsedSfx, sfx)
        XCTAssertEqual(parsedMusic, music)

        // Invalid JSON returns nil
        XCTAssertNil(DisplayActionTag.from(json: "adjustMasterVolume:100,200,300,8")) // missing fields
        XCTAssertNil(DisplayActionTag.from(json: "adjustMasterVolume:abc,200,300,8,24,50")) // non-int
        XCTAssertNil(DisplayActionTag.from(json: "invalid:100,200,300,8,24,50")) // unknown prefix
    }
}