import XCTest
@testable import GamePresentation
import SimulationCore

// Tests for the Accessibility settings screen controls (goal: accessibility-settings-ui).
// Covers: tab renders selector/slider/toggles, hit regions return correct tags,
// JSON round-trip for new tags, slider thumb position matches state.textScale.
// Note: GameModel.handleActionTag -> SettingsStore dispatch is not unit-tested
// here because AppleHost has no SwiftPM test target; integration verified by build.
final class AccessibilitySettingsTests: XCTestCase {

    // MARK: - Helpers

    private func baseState(settingsOpen: Bool = true,
                           settingsTab: SettingsTab = .accessibility,
                           masterVolume: Float = 1.0,
                           sfxVolume: Float = 1.0,
                           musicVolume: Float = 1.0,
                           isMuted: Bool = false,
                           textScale: Float = 1.0,
                           reducedMotion: Bool = false,
                           highContrast: Bool = false,
                           colorblindMode: String = "none",
                           pauseOpen: Bool = false) -> DisplayListState {
        DisplayListState(
            version: "0.144.0",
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
            isCasting: false,
            discoveredMaterials: [.sand, .water, .fire],
            wand: Wand(slots: [Spell(blueprint: .placeholder), nil, nil, nil]),
            manaPool: ManaPool(startingMana: 80),
            showCraftingGrid: false,
            craftingAllowed: false,
            craftingGrid: CraftingGrid(),
            framesPerSecond: 59.7,
            renderedChunks: 14,
            hoveredMaterialName: "Sand",
            hudVisible: true,
            controls: .keyboard,
            overlays: DisplayOverlayVisibility(stats: false, help: false, crafting: false),
            pauseOpen: pauseOpen,
            settingsOpen: settingsOpen,
            settingsTab: settingsTab,
            masterVolume: masterVolume,
            sfxVolume: sfxVolume,
            musicVolume: musicVolume,
            isMuted: isMuted,
            textScale: textScale,
            reducedMotion: reducedMotion,
            highContrast: highContrast,
            colorblindMode: colorblindMode
        )
    }

    // MARK: - Acceptance Criterion 1: Accessibility tab renders selector + slider + toggles

    func testAccessibilityTabRendersColorblindSelector() {
        let width = 480
        let height = 270
        let state = baseState(colorblindMode: "protanopia")
        let list = HUDLayout.settingsScreen(width: width, height: height, state: state)

        // Find text runs for colorblind mode labels
        let texts = list.items.compactMap { item -> String? in
            if case .text(_, let runs, _) = item { return runs.map { $0.text }.joined() }; return nil
        }

        // All 5 mode labels should be present
        let expectedModes = ["Off", "Protanopia", "Deuteranopia", "Tritanopia", "Achromatopsia"]
        for mode in expectedModes {
            XCTAssertTrue(texts.contains { $0.contains(mode) }, "colorblind mode label '\(mode)' present")
        }
    }

    func testAccessibilityTabRendersTextScaleSlider() {
        let width = 480
        let height = 270
        let state = baseState(textScale: 1.5)
        let list = HUDLayout.settingsScreen(width: width, height: height, state: state)

        // Slider track (fillRect with dark gray background) should be present
        let tracks = list.items.filter { item in
            if case .fillRect(let rect, let color) = item {
                return color == .rgba(80, 80, 80, 255) && rect.height == 8
            }
            return false
        }
        XCTAssertGreaterThanOrEqual(tracks.count, 1, "slider track present")

        // Fill (yellow fillRect) should be present
        let fills = list.items.filter { item in
            if case .fillRect(let rect, let color) = item {
                return color == .rgba(200, 200, 50, 255)
            }
            return false
        }
        XCTAssertGreaterThanOrEqual(fills.count, 1, "slider fill present")

        // Value text (e.g., "1.50x") should be present
        let texts = list.items.compactMap { item -> String? in
            if case .text(_, let runs, _) = item { return runs.map { $0.text }.joined() }; return nil
        }
        XCTAssertTrue(texts.contains { $0.contains("1.50x") }, "text scale value text present")
    }

    func testAccessibilityTabRendersReducedMotionToggle() {
        let width = 480
        let height = 270
        let state = baseState(reducedMotion: false)
        let list = HUDLayout.settingsScreen(width: width, height: height, state: state)

        let texts = list.items.compactMap { item -> String? in
            if case .text(_, let runs, _) = item { return runs.map { $0.text }.joined() }; return nil
        }
        XCTAssertTrue(texts.contains { $0.contains("Reduced Motion") }, "reduced motion label present")
        XCTAssertTrue(texts.contains { $0.contains("Off") }, "reduced motion shows Off when false")

        let stateOn = baseState(reducedMotion: true)
        let listOn = HUDLayout.settingsScreen(width: width, height: height, state: stateOn)
        let textsOn = listOn.items.compactMap { item -> String? in
            if case .text(_, let runs, _) = item { return runs.map { $0.text }.joined() }; return nil
        }
        XCTAssertTrue(textsOn.contains { $0.contains("On") }, "reduced motion shows On when true")
    }

    func testAccessibilityTabRendersHighContrastToggle() {
        let width = 480
        let height = 270
        let state = baseState(highContrast: false)
        let list = HUDLayout.settingsScreen(width: width, height: height, state: state)

        let texts = list.items.compactMap { item -> String? in
            if case .text(_, let runs, _) = item { return runs.map { $0.text }.joined() }; return nil
        }
        XCTAssertTrue(texts.contains { $0.contains("High Contrast") }, "high contrast label present")
        XCTAssertTrue(texts.contains { $0.contains("Off") }, "high contrast shows Off when false")

        let stateOn = baseState(highContrast: true)
        let listOn = HUDLayout.settingsScreen(width: width, height: height, state: stateOn)
        let textsOn = listOn.items.compactMap { item -> String? in
            if case .text(_, let runs, _) = item { return runs.map { $0.text }.joined() }; return nil
        }
        XCTAssertTrue(textsOn.contains { $0.contains("On") }, "high contrast shows On when true")
    }

    // MARK: - Acceptance Criterion 2: Control hit regions return expected action tags

    func testAccessibilityTabHitRegionsReturnExpectedTags() {
        let width = 480
        let height = 270
        let state = baseState()
        let list = HUDLayout.settingsScreen(width: width, height: height, state: state)

        let hitRegions = list.items.compactMap { item -> (DisplayRect, DisplayActionTag)? in
            if case .hitRegion(let rect, let tag) = item { return (rect, tag) }; return nil
        }

        // Colorblind mode buttons (5 buttons)
        let colorblindTags = hitRegions.filter { $0.1.jsonString.hasPrefix("setColorblindMode:") }
        XCTAssertEqual(colorblindTags.count, 5, "5 colorblind mode hit regions")

        // Verify each mode
        let expectedModes = ["none", "protanopia", "deuteranopia", "tritanopia", "achromatopsia"]
        for mode in expectedModes {
            let tag = DisplayActionTag.setColorblindMode(mode)
            XCTAssertTrue(colorblindTags.contains { $0.1 == tag }, "hit region for colorblind mode '\(mode)' present")
        }

        // Text scale slider hit region (5 segmented regions)
        let textScaleTags = hitRegions.filter { $0.1.jsonString.hasPrefix("setTextScale:") }
        XCTAssertEqual(textScaleTags.count, 5, "5 text scale slider segmented hit regions")

        // Verify each step tag
        let expectedSteps: [Float] = [0.75, 1.0, 1.25, 1.5, 2.0]
        for step in expectedSteps {
            let tag = DisplayActionTag.setTextScale(step)
            XCTAssertTrue(textScaleTags.contains { $0.1 == tag }, "hit region for text scale step '\(step)' present")
        }

        // Reduced motion toggle hit region
        let reducedMotionTags = hitRegions.filter { $0.1 == .setReducedMotion(true) }
        XCTAssertEqual(reducedMotionTags.count, 1, "reduced motion toggle hit region present")

        // High contrast toggle hit region
        let highContrastTags = hitRegions.filter { $0.1 == .setHighContrast(true) }
        XCTAssertEqual(highContrastTags.count, 1, "high contrast toggle hit region present")
    }

    func testHitTestReturnsCorrectTags() {
        let width = 480
        let height = 270
        let state = baseState()
        let list = HUDLayout.settingsScreen(width: width, height: height, state: state)

        // Find colorblind mode hit regions and test hitTest at their centers
        let colorblindHitRegions = list.items.compactMap { item -> (DisplayRect, DisplayActionTag)? in
            if case .hitRegion(let rect, let tag) = item,
               tag.jsonString.hasPrefix("setColorblindMode:") {
                return (rect, tag)
            }
            return nil
        }
        for (rect, tag) in colorblindHitRegions {
            let cx = rect.x + rect.width / 2
            let cy = rect.y + rect.height / 2
            let result = list.hitTest(x: cx, y: cy)
            XCTAssertEqual(result, tag, "hitTest at center of colorblind button returns \(tag.jsonString)")
        }

        // Find text scale slider segmented hit regions and test hitTest at their centers
        let textScaleHitRegions = list.items.compactMap { item -> (DisplayRect, DisplayActionTag)? in
            if case .hitRegion(let rect, let tag) = item,
               tag.jsonString.hasPrefix("setTextScale:") {
                return (rect, tag)
            }
            return nil
        }
        XCTAssertEqual(textScaleHitRegions.count, 5, "5 text scale segmented hit regions")
        for (rect, tag) in textScaleHitRegions {
            let cx = rect.x + rect.width / 2
            let cy = rect.y + rect.height / 2
            let result = list.hitTest(x: cx, y: cy)
            XCTAssertEqual(result, tag, "hitTest at center of text scale segment returns \(tag.jsonString)")
        }

        // Reduced motion toggle
        let rmHitRegion = list.items.compactMap { item -> (DisplayRect, DisplayActionTag)? in
            if case .hitRegion(let rect, let tag) = item, tag == .setReducedMotion(true) {
                return (rect, tag)
            }
            return nil
        }.first
        XCTAssertNotNil(rmHitRegion, "reduced motion hit region found")
        if let (rect, tag) = rmHitRegion {
            let cx = rect.x + rect.width / 2
            let cy = rect.y + rect.height / 2
            XCTAssertEqual(list.hitTest(x: cx, y: cy), tag)
        }

        // High contrast toggle
        let hcHitRegion = list.items.compactMap { item -> (DisplayRect, DisplayActionTag)? in
            if case .hitRegion(let rect, let tag) = item, tag == .setHighContrast(true) {
                return (rect, tag)
            }
            return nil
        }.first
        XCTAssertNotNil(hcHitRegion, "high contrast hit region found")
        if let (rect, tag) = hcHitRegion {
            let cx = rect.x + rect.width / 2
            let cy = rect.y + rect.height / 2
            XCTAssertEqual(list.hitTest(x: cx, y: cy), tag)
        }
    }

    // MARK: - Acceptance Criterion 3: JSON round-trip for new tags

    func testAccessibilityActionTagJSONRoundTrip() {
        let tags: [DisplayActionTag] = [
            .setTextScale(0.75),
            .setTextScale(1.0),
            .setTextScale(1.25),
            .setTextScale(1.5),
            .setTextScale(2.0),
            .setReducedMotion(false),
            .setReducedMotion(true),
            .setHighContrast(false),
            .setHighContrast(true),
            .setColorblindMode("none"),
            .setColorblindMode("protanopia"),
            .setColorblindMode("deuteranopia"),
            .setColorblindMode("tritanopia"),
            .setColorblindMode("achromatopsia"),
        ]
        for tag in tags {
            let json = tag.jsonString
            let parsed = DisplayActionTag.from(json: json)
            XCTAssertEqual(parsed, tag, "JSON round-trip for \(json)")
        }
    }

    // MARK: - Acceptance Criterion 4: Slider thumb position matches state.textScale

    func testTextScaleThumbPositionMatchesValue() {
        // Text scale 0.75 (min) -> thumb near left
        let stateMin = baseState(textScale: 0.75)
        let listMin = HUDLayout.settingsScreen(width: 480, height: 270, state: stateMin)

        // Text scale 2.0 (max) -> thumb near right
        let stateMax = baseState(textScale: 2.0)
        let listMax = HUDLayout.settingsScreen(width: 480, height: 270, state: stateMax)

        // Find thumb rects (roundRect with light gray fill, size 24x24)
        let thumbsMin = listMin.items.compactMap { item -> DisplayRect? in
            if case .roundRect(let rect, let color, let radius) = item,
               color == .rgba(240, 240, 240, 255), radius == 4,
               rect.width == 24, rect.height == 24 {
                return rect
            }
            return nil
        }
        let thumbsMax = listMax.items.compactMap { item -> DisplayRect? in
            if case .roundRect(let rect, let color, let radius) = item,
               color == .rgba(240, 240, 240, 255), radius == 4,
               rect.width == 24, rect.height == 24 {
                return rect
            }
            return nil
        }

        XCTAssertEqual(thumbsMin.count, 1, "min state has one thumb")
        XCTAssertEqual(thumbsMax.count, 1, "max state has one thumb")

        let thumbMinX = thumbsMin[0].x
        let thumbMaxX = thumbsMax[0].x

        // Max thumb should be to the right of min thumb
        XCTAssertGreaterThan(thumbMaxX, thumbMinX, "thumb moves right as textScale increases")

        // Mid value (1.0) should be between
        let stateMid = baseState(textScale: 1.0)
        let listMid = HUDLayout.settingsScreen(width: 480, height: 270, state: stateMid)
        let thumbsMid = listMid.items.compactMap { item -> DisplayRect? in
            if case .roundRect(let rect, let color, let radius) = item,
               color == .rgba(240, 240, 240, 255), radius == 4,
               rect.width == 24, rect.height == 24 {
                return rect
            }
            return nil
        }
        XCTAssertEqual(thumbsMid.count, 1, "mid state has one thumb")
        let thumbMidX = thumbsMid[0].x
        XCTAssertGreaterThan(thumbMidX, thumbMinX, "mid thumb right of min")
        XCTAssertLessThan(thumbMidX, thumbMaxX, "mid thumb left of max")
    }

    // MARK: - Determinism

    func testAccessibilityTabDeterministic() {
        let state = baseState()
        let a = HUDLayout.settingsScreen(width: 480, height: 270, state: state)
        let b = HUDLayout.settingsScreen(width: 480, height: 270, state: state)
        XCTAssertEqual(a, b)
    }

    // MARK: - Zero-size guard

    func testAccessibilityTabZeroSizeReturnsEmpty() {
        let state = baseState()
        let empty = HUDLayout.settingsScreen(width: 0, height: 270, state: state)
        XCTAssertTrue(empty.items.isEmpty, "width=0 returns empty list")
        let empty2 = HUDLayout.settingsScreen(width: 480, height: 0, state: state)
        XCTAssertTrue(empty2.items.isEmpty, "height=0 returns empty list")
    }
}