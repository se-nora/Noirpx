import XCTest
@testable import GamePresentation
import SimulationCore

final class PauseOverlayTests: XCTestCase {

    // MARK: - Helpers

    private func baseState(pauseOpen: Bool = true, hudVisible: Bool = true) -> DisplayListState {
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
            hudVisible: hudVisible,
            controls: .keyboard,
            overlays: DisplayOverlayVisibility(stats: false, help: false, crafting: false),
            pauseOpen: pauseOpen,
            viewportWidth: 480,
            viewportHeight: 270
        )
    }

    // MARK: - Acceptance Criterion 1: pauseOverlay returns correct structure

    func testPauseOverlayContainsScrimPanelAndSixButtons() {
        let width = 480
        let height = 270
        let list = HUDLayout.pauseOverlay(width: width, height: height, state: baseState())

        // Scrim fillRect (full screen)
        let scrims = list.items.filter { if case .fillRect = $0 { return true }; return false }
        XCTAssertEqual(scrims.count, 1, "exactly one full-screen scrim fillRect")
        if case .fillRect(let rect, _) = scrims[0] {
            XCTAssertEqual(rect, DisplayRect(x: 0, y: 0, width: width, height: height))
        }

        // Scrim hitRegion (modal consumption) — immediately after scrim fillRect
        let fullScreenHitRegions = list.items.compactMap { item -> DisplayRect? in
            if case .hitRegion(let rect, let tag) = item, tag == .pauseResume,
               rect.width == width && rect.height == height {
                return rect
            }
            return nil
        }
        XCTAssertEqual(fullScreenHitRegions.count, 1, "exactly one full-screen scrim hitRegion with .pauseResume")

        // 7 roundRects total: 1 panel + 6 button backgrounds
        let roundRects = list.items.compactMap { item -> DisplayRect? in
            if case .roundRect(let rect, _, _) = item { return rect }
            return nil
        }
        XCTAssertEqual(roundRects.count, 7, "1 panel roundRect + 6 button roundRects = 7")

        // Panel is the widest roundRect; verify centering
        let panelRect = roundRects.max { $0.width < $1.width }
        if let panel = panelRect {
            XCTAssertEqual(panel.x, (480 - panel.width) / 2, "panel horizontally centered")
        }

        // 6 button hitRegions with correct tags in order (top to bottom)
        let hitRegions = list.items.compactMap { item -> (DisplayRect, DisplayActionTag)? in
            if case .hitRegion(let rect, let tag) = item { return (rect, tag) }
            return nil
        }
        // First is scrim (full-screen), next 6 are buttons
        let buttonTags = Array(hitRegions.dropFirst().map { $0.1 })
        let expectedTags: [DisplayActionTag] = [
            .pauseResume, .pauseSettings, .pauseSaveQuit,
            .pauseRestart, .pauseNewRun, .pauseQuitMenu
        ]
        XCTAssertEqual(buttonTags, expectedTags, "6 buttons in correct order with correct tags")

        // Each button hitRegion has matching roundRect + strokeRect + text before it
        for (rect, tag) in hitRegions.dropFirst() {
            guard let itemIdx = list.items.firstIndex(where: {
                if case .hitRegion(let r, let t) = $0 { return r == rect && t == tag }
                return false
            }) else { XCTFail("hitRegion not found for \(tag.jsonString)"); continue }

            XCTAssertGreaterThanOrEqual(itemIdx, 3)
            if case .roundRect = list.items[itemIdx - 3] { } else { XCTFail("missing roundRect for \(tag.jsonString)") }
            if case .strokeRect = list.items[itemIdx - 2] { } else { XCTFail("missing strokeRect for \(tag.jsonString)") }
            if case .text = list.items[itemIdx - 1] { } else { XCTFail("missing text for \(tag.jsonString)") }
        }
    }

    // MARK: - Acceptance Criterion 2: hitTest returns correct tag at button centers

    func testHitTestAtButtonCenters() {
        let list = HUDLayout.pauseOverlay(width: 480, height: 270, state: baseState())

        let expectedTags: [DisplayActionTag] = [
            .pauseResume, .pauseSettings, .pauseSaveQuit,
            .pauseRestart, .pauseNewRun, .pauseQuitMenu
        ]
        for tag in expectedTags {
            let hitRegion = list.items.last { item in
                if case .hitRegion(_, let t) = item { return t == tag }
                return false
            }
            guard case .hitRegion(let rect, _) = hitRegion else {
                XCTFail("hitRegion for \(tag.jsonString) not found"); continue
            }
            let cx = rect.x + rect.width / 2
            let cy = rect.y + rect.height / 2
            XCTAssertEqual(list.hitTest(x: cx, y: cy), tag, "hitTest at center of \(tag.jsonString)")
        }

        // Point on scrim outside panel -> .pauseResume (modal consumption)
        let cornerTag = list.hitTest(x: 10, y: 10)
        XCTAssertEqual(cornerTag, .pauseResume, "scrim hitRegion catches taps outside panel")
    }

    // MARK: - Acceptance Criterion 3: the standard HUD tree draws the pause overlay last when pauseOpen=true

    func testGameUIAppendsPauseOverlayLastWhenOpen() {
        let list = standardHUDList(width: 480, height: 270, state: baseState(pauseOpen: true))

        // Find last hitRegion in list — should be pauseQuitMenu (last button)
        let lastHitRegion = list.items.reversed().first { $0.actionTag != nil }
        XCTAssertNotNil(lastHitRegion)
        if case .hitRegion(_, let tag) = lastHitRegion! {
            XCTAssertEqual(tag, .pauseQuitMenu, "pause overlay buttons must be topmost")
        }

        // Verify pause items form suffix of list (all pause items after last non-pause item)
        let pauseTags: Set<DisplayActionTag> = [
            .pauseResume, .pauseSettings, .pauseSaveQuit, .pauseRestart, .pauseNewRun, .pauseQuitMenu
        ]
        let nonPauseIndices = list.items.enumerated().compactMap { (i, item) -> Int? in
            if case .hitRegion(_, let tag) = item, pauseTags.contains(tag) { return nil }
            if item.actionTag != nil { return i }
            return nil
        }
        let maxNonPauseIdx = nonPauseIndices.max() ?? -1
        for i in (maxNonPauseIdx + 1)..<list.items.count {
            if let tag = list.items[i].actionTag {
                XCTAssertTrue(pauseTags.contains(tag), "items after last non-pause hitRegion must all be pause tags")
            }
        }

        // Verify scrim exists (only present when pauseOpen)
        let hasScrim = list.items.contains { if case .fillRect(let r, _) = $0 { return r.width == 480 && r.height == 270 }; return false }
        XCTAssertTrue(hasScrim, "full-screen scrim present when pauseOpen")
    }

    // MARK: - Acceptance Criterion 4: the standard HUD tree draws no pause overlay when pauseOpen=false

    func testGameUINoPauseOverlayWhenClosed() {
        let list = standardHUDList(width: 480, height: 270, state: baseState(pauseOpen: false))

        // No full-screen scrim
        let hasScrim = list.items.contains { if case .fillRect(let r, _) = $0 { return r.width == 480 && r.height == 270 }; return false }
        XCTAssertFalse(hasScrim, "no scrim when pauseOpen=false")

        // No pause action tags
        let pauseTags = list.actionTags().filter { tag in
            switch tag {
            case .pauseResume, .pauseSettings, .pauseSaveQuit, .pauseRestart, .pauseNewRun, .pauseQuitMenu: return true
            default: return false
            }
        }
        XCTAssertTrue(pauseTags.isEmpty, "no pause tags when pauseOpen=false")
    }

    // MARK: - Acceptance Criterion 5: JSON round-trip for new tags

    func testPauseActionTagJSONRoundTrip() {
        let tags: [DisplayActionTag] = [
            .pauseResume, .pauseSettings, .pauseSaveQuit,
            .pauseRestart, .pauseNewRun, .pauseQuitMenu
        ]
        for tag in tags {
            let json = tag.jsonString
            let parsed = DisplayActionTag.from(json: json)
            XCTAssertEqual(parsed, tag, "JSON round-trip for \(json)")
        }
    }

    // MARK: - Determinism: byte-identical across calls

    func testPauseOverlayDeterministic() {
        let state = baseState()
        let a = HUDLayout.pauseOverlay(width: 480, height: 270, state: state)
        let b = HUDLayout.pauseOverlay(width: 480, height: 270, state: state)
        XCTAssertEqual(a, b)
    }

    // MARK: - Touch target size at design height (450)

    func testButtonHitRegionsMeetMinimumTouchTarget() {
        let list = HUDLayout.pauseOverlay(width: 800, height: 450, state: baseState())

        let hitRegions = list.items.compactMap { item -> DisplayRect? in
            if case .hitRegion(let rect, _) = item { return rect }
            return nil
        }
        // Skip scrim (first)
        for rect in hitRegions.dropFirst() {
            XCTAssertGreaterThanOrEqual(rect.width, 44, "button width ≥ 44 at design height")
            XCTAssertGreaterThanOrEqual(rect.height, 44, "button height ≥ 44 at design height")
        }
    }

    // MARK: - All 6 buttons fully contained at test resolution (480x270)

    func testAllButtonsContainedAtTestResolution() {
        let list = HUDLayout.pauseOverlay(width: 480, height: 270, state: baseState())

        let hitRegions = list.items.compactMap { item -> DisplayRect? in
            if case .hitRegion(let rect, _) = item { return rect }
            return nil
        }
        // Skip scrim (first)
        for rect in hitRegions.dropFirst() {
            XCTAssertGreaterThanOrEqual(rect.x, 0, "button x ≥ 0")
            XCTAssertGreaterThanOrEqual(rect.y, 0, "button y ≥ 0")
            XCTAssertLessThanOrEqual(rect.x + rect.width, 480, "button right edge ≤ width")
            XCTAssertLessThanOrEqual(rect.y + rect.height, 270, "button bottom edge ≤ height")
        }
    }

    // MARK: - DisplayListState equatability with pauseOpen

    func testDisplayListStateEquatableWithPauseOpen() {
        let s1 = baseState(pauseOpen: true)
        let s2 = baseState(pauseOpen: true)
        let s3 = baseState(pauseOpen: false)
        XCTAssertEqual(s1, s2)
        XCTAssertNotEqual(s1, s3)
    }

    // MARK: - Zero-size guard

    func testPauseOverlayZeroSizeReturnsEmpty() {
        let empty = HUDLayout.pauseOverlay(width: 0, height: 270, state: baseState())
        XCTAssertTrue(empty.items.isEmpty, "width=0 returns empty list")
        let empty2 = HUDLayout.pauseOverlay(width: 480, height: 0, state: baseState())
        XCTAssertTrue(empty2.items.isEmpty, "height=0 returns empty list")
    }

    // MARK: - hudVisible=false hides the in-game HUD only; menus ignore it

    func testHiddenHUDDoesNotHidePauseOverlay() {
        let list = standardHUDList(width: 480, height: 270, state: baseState(pauseOpen: true, hudVisible: false))
        XCTAssertTrue(list.actionTags().contains(.pauseResume), "the pause overlay ignores hudVisible")
        XCTAssertFalse(list.items.contains { item in
            if case .text(_, let runs, _) = item { return runs.contains { $0.text == "HP" } }
            return false
        }, "the in-game HUD bar is hidden while hudVisible is false")
    }

    // MARK: - Modal hit-test in the standard tree: scrim wins over underlying HUD controls

    func testGameUIScrimWinsOverUnderlyingHUD() {
        // Build a state with visible HUD controls and pause overlay open.
        let list = standardHUDList(width: 480, height: 270, state: baseState(pauseOpen: true))

        // A point on the scrim outside the panel should return .pauseResume,
        // not fall through to an underlying HUD tag.
        // Panel is centered; pick a top-left corner guaranteed outside panel.
        let tag = list.hitTest(x: 10, y: 10)
        XCTAssertEqual(tag, .pauseResume, "scrim hitRegion consumes taps outside panel at gameUI level")
    }

    // MARK: - Pause overlay appended last even with other overlays open

    func testGameUIPauseTopmostOverOtherOverlays() {
        var state = baseState(pauseOpen: true)
        state = DisplayListState(
            version: state.version,
            worldKind: state.worldKind,
            seed: state.seed,
            worldWidth: state.worldWidth,
            worldHeight: state.worldHeight,
            position: state.position,
            tick: state.tick,
            outcome: state.outcome,
            health: state.health,
            maxHealth: state.maxHealth,
            energy: state.energy,
            maxEnergy: state.maxEnergy,
            selectedMaterial: state.selectedMaterial,
            isCasting: state.isCasting,
            discoveredMaterials: state.discoveredMaterials,
            wand: state.wand,
            manaPool: state.manaPool,
            showCraftingGrid: true,
            craftingAllowed: true,
            craftingGrid: state.craftingGrid,
            framesPerSecond: state.framesPerSecond,
            renderedChunks: state.renderedChunks,
            hoveredMaterialName: state.hoveredMaterialName,
            hudVisible: state.hudVisible,
            controls: state.controls,
            hoverLabel: "Sand",
            touchControls: true,
            pauseOpen: state.pauseOpen,
            viewportWidth: state.viewportWidth,
            viewportHeight: state.viewportHeight
        )
        let list = standardHUDList(width: 480, height: 270, state: state)

        // Last hitRegion should be pauseQuitMenu (pause drawn after the crafting panel and touch controls)
        let lastHitRegion = list.items.reversed().first { $0.actionTag != nil }
        XCTAssertNotNil(lastHitRegion)
        if case .hitRegion(_, let tag) = lastHitRegion! {
            XCTAssertEqual(tag, .pauseQuitMenu, "pause overlay topmost over other overlays")
        }
    }

    // MARK: - Narrow viewport: buttons stay within screen bounds

    func testButtonsFitNarrowViewport() {
        let list = HUDLayout.pauseOverlay(width: 100, height: 100, state: baseState())

        let hitRegions = list.items.compactMap { item -> DisplayRect? in
            if case .hitRegion(let rect, _) = item { return rect }
            return nil
        }
        for rect in hitRegions {
            XCTAssertGreaterThanOrEqual(rect.x, 0, "button x ≥ 0 in narrow viewport")
            XCTAssertGreaterThanOrEqual(rect.y, 0, "button y ≥ 0 in narrow viewport")
            XCTAssertLessThanOrEqual(rect.x + rect.width, 100, "button right edge ≤ width in narrow viewport")
            XCTAssertLessThanOrEqual(rect.y + rect.height, 100, "button bottom edge ≤ height in narrow viewport")
        }
    }
}
