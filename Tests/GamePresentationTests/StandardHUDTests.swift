import XCTest
@testable import GamePresentation
import SimulationCore

/// The standard HUD tree's display list for `state` on a `width` × `height`
/// canvas (scale 1). `state` must carry that canvas as its viewport.
func standardHUDList(width: Int, height: Int, state: DisplayListState) -> DisplayList {
    guard let canvas = HUDCanvas(destinationWidth: width, destinationHeight: height, designHeight: height) else {
        preconditionFailure("empty canvas \(width)x\(height)")
    }
    precondition(state.viewportWidth == canvas.width && state.viewportHeight == canvas.height,
                 "state viewport must be the canvas")
    var ui = GameUI.standard(canvas: canvas)
    return ui.displayList(state: state)
}

/// Tests for `GameUI.standard`, the HUD tree shared by the app and the
/// headless renderers, and its in-game components.
final class StandardHUDTests: XCTestCase {
    /// The canvases the in-game components must fit: landscape design size
    /// and a portrait phone canvas.
    private let canvases = [(800, 450), (235, 511)]

    private func state(width: Int, height: Int,
                       hudVisible: Bool = true,
                       outcome: DisplayOutcome? = nil,
                       hoverLabel: String? = nil,
                       crafting: Bool = false,
                       wandEdit: Bool = false,
                       wandEditSourceSlot: Int? = nil,
                       worldMapOpen: Bool = false,
                       touchControls: Bool = false,
                       minimumTouchTarget: Int = 44,
                       safeAreaInsets: HUDInsets = .zero) -> DisplayListState {
        let wand = Wand(slots: [Spell(blueprint: .placeholder), nil, nil, nil])
        return DisplayListState(
            version: "0.0.0",
            worldKind: .cave,
            seed: 42,
            worldWidth: 1024,
            worldHeight: 512,
            position: CellPosition(x: 0, y: 0),
            tick: 10,
            outcome: outcome,
            health: 2,
            maxHealth: 3,
            energy: 90,
            maxEnergy: 180,
            flaskContents: [.water: 3],
            flaskCapacity: 10,
            selectedMaterial: .sand,
            wand: wand,
            showCraftingGrid: crafting,
            craftingAllowed: crafting,
            hudVisible: hudVisible,
            worldMap: WorldMap(worldMinX: -512, worldMinY: -256, worldWidth: 1024, worldHeight: 512, blockSize: 4),
            worldMapOpen: worldMapOpen,
            hoverLabel: hoverLabel,
            touchControls: touchControls,
            minimumTouchTarget: minimumTouchTarget,
            wandEditMode: wandEdit,
            wandEditBuffer: wandEdit ? wand.slots : [],
            wandEditSourceSlot: wandEditSourceSlot,
            viewportWidth: width,
            viewportHeight: height,
            safeAreaInsets: safeAreaInsets
        )
    }

    private func component(_ id: String, in ui: GameUI) -> any UIComponent {
        guard let found = ui.children.first(where: { $0.id == id }) else {
            preconditionFailure("no component \(id)")
        }
        return found
    }

    /// Display list of `id` alone for `state` (the component rendered by itself).
    private func items(of id: String, state: DisplayListState) -> [DisplayItem] {
        let canvas = HUDCanvas(destinationWidth: state.viewportWidth, destinationHeight: state.viewportHeight,
                               designHeight: state.viewportHeight)!
        var component = component(id, in: GameUI.standard(canvas: canvas))
        var list = DisplayList(width: state.viewportWidth, height: state.viewportHeight)
        component.renderScaled(into: &list, state: state,
                               provider: ScaledFrameProvider(scale: 1, outerPadding: 8, fontSize: 12, lineHeight: 14))
        return list.items
    }

    private func overlaps(_ a: DisplayRect, _ b: DisplayRect) -> Bool {
        a.x < b.x + b.width && b.x < a.x + a.width && a.y < b.y + b.height && b.y < a.y + a.height
    }

    private func assertInside(_ items: [DisplayItem], width: Int, height: Int, _ message: String,
                              file: StaticString = #filePath, line: UInt = #line) {
        for item in items {
            if case .clip = item { continue }
            guard let rect = item.frame else { continue }
            XCTAssertTrue(rect.x >= 0 && rect.y >= 0 && rect.x + rect.width <= width && rect.y + rect.height <= height,
                          "\(message): \(item) outside \(width)x\(height)", file: file, line: line)
        }
    }

    // MARK: - Tree

    func testStandardTreeChildIDsInDrawOrder() {
        let ui = GameUI.standard(canvas: HUDCanvas(destinationWidth: 800, destinationHeight: 450)!)
        XCTAssertEqual(ui.children.map(\.id), [
            "hudBar", "hoverLabel", "wandEditPanel", "worldMap", "touchControls",
            "titleScreen", "seedEntry", "deathSummary", "craftingPanel", "pauseOverlay", "settingsScreen",
        ])
        XCTAssertEqual(ui.scale, 1, "the canvas carries the magnification")
    }

    func testStandardTreeDoesNotDrawAMaterialPalette() {
        for (width, height) in canvases {
            let list = standardHUDList(width: width, height: height,
                                       state: state(width: width, height: height))
            let tags = list.actionTags()
            XCTAssertFalse(tags.contains(.selectErase), "no Erase swatch")
            XCTAssertFalse(tags.contains { if case .selectMaterial = $0 { return true }; return false },
                           "no material swatches")
            let texts = list.items.compactMap { item -> String? in
                if case .text(_, let runs, _) = item { return runs.map(\.text).joined() }
                return nil
            }
            XCTAssertFalse(texts.contains("Erase"))
            XCTAssertFalse(texts.contains { $0.hasPrefix("NOIRPX") || $0.hasPrefix("Seed ") || $0.hasPrefix("Tick ") },
                           "no debug panel lines: \(texts)")
        }
    }

    func testHudBarOutputUnchangedInStandardTree() {
        // The tree draws HudBar first, so its items lead the list unchanged.
        let state = state(width: 800, height: 450)
        var bar = HudBar()
        var alone = DisplayList(width: 800, height: 450)
        bar.renderScaled(into: &alone, state: state,
                         provider: ScaledFrameProvider(scale: 1, outerPadding: 8, fontSize: 12, lineHeight: 14))
        let list = standardHUDList(width: 800, height: 450, state: state)
        XCTAssertFalse(alone.items.isEmpty)
        XCTAssertEqual(Array(list.items.prefix(alone.items.count)), alone.items)
        XCTAssertEqual(list.items.count, alone.items.count, "nothing else draws for a plain in-game state")
    }

    // MARK: - Components render only under their flag and stay inside the canvas

    func testEachInGameComponentRendersOnlyUnderItsFlag() {
        for (width, height) in canvases {
            let off = state(width: width, height: height)
            for id in ["hoverLabel", "craftingPanel", "wandEditPanel", "worldMap", "touchControls"] {
                XCTAssertTrue(items(of: id, state: off).isEmpty, "\(id) draws with its flag off at \(width)x\(height)")
            }
            let cases: [(String, DisplayListState)] = [
                ("hoverLabel", state(width: width, height: height, hoverLabel: "Sand")),
                ("craftingPanel", state(width: width, height: height, crafting: true)),
                ("wandEditPanel", state(width: width, height: height, wandEdit: true)),
                ("worldMap", state(width: width, height: height, worldMapOpen: true)),
                ("touchControls", state(width: width, height: height, touchControls: true)),
            ]
            for (id, on) in cases {
                let drawn = items(of: id, state: on)
                XCTAssertFalse(drawn.isEmpty, "\(id) draws nothing with its flag on at \(width)x\(height)")
                assertInside(drawn, width: width, height: height, "\(id) at \(width)x\(height)")
                // Every in-game component hides with the HUD; the touch
                // controls keep only their HUD button (tested below).
                let hidden = state(width: width, height: height, hudVisible: false, hoverLabel: "Sand",
                                   crafting: true, wandEdit: true, worldMapOpen: true, touchControls: true)
                if id != "touchControls" {
                    XCTAssertTrue(items(of: id, state: hidden).isEmpty, "\(id) draws while the HUD is hidden")
                }
            }
        }
    }

    func testHiddenHUDKeepsOnlyTheTouchHUDButtonInPlace() {
        for (width, height) in canvases {
            let shown = standardHUDList(width: width, height: height,
                                        state: state(width: width, height: height, touchControls: true))
            let hidden = standardHUDList(width: width, height: height,
                                         state: state(width: width, height: height, hudVisible: false,
                                                      hoverLabel: "Sand", crafting: true, wandEdit: true,
                                                      worldMapOpen: true, touchControls: true))
            XCTAssertEqual(hidden.actionTags(), [.toggleHUD], "only the HUD button at \(width)x\(height)")
            func hudRect(_ list: DisplayList) -> DisplayRect? {
                for item in list.items {
                    if case .hitRegion(let rect, .toggleHUD) = item { return rect }
                }
                return nil
            }
            XCTAssertNotNil(hudRect(hidden))
            XCTAssertEqual(hudRect(hidden), hudRect(shown), "the HUD button does not move when the HUD hides")
            let off = standardHUDList(width: width, height: height,
                                      state: state(width: width, height: height, hudVisible: false))
            XCTAssertTrue(off.actionTags().isEmpty, "no HUD button without touch controls")
        }
    }

    func testEndedRunHidesInGameComponentsUnderTheDeathSummary() {
        for (width, height) in canvases {
            let ended = state(width: width, height: height, outcome: .died, hoverLabel: "Sand",
                              wandEdit: true, worldMapOpen: true, touchControls: true)
            for id in ["hoverLabel", "wandEditPanel", "worldMap", "touchControls"] {
                XCTAssertTrue(items(of: id, state: ended).isEmpty,
                              "\(id) must not draw or catch clicks under the death summary at \(width)x\(height)")
            }
        }
    }

    func testCraftingPanelDrawsAboveTheDeathSummary() {
        // Crafting is allowed only once the run is over, so its panel must sit
        // above the death summary's dim and win hit tests there.
        let width = 800, height = 450
        let list = standardHUDList(width: width, height: height,
                                   state: state(width: width, height: height, outcome: .died, crafting: true))
        let tags = list.actionTags()
        guard let lastDeath = tags.lastIndex(of: .deathToTitle),
              let firstCraft = tags.firstIndex(of: .closeCrafting) else {
            return XCTFail("death summary and crafting panel both expected: \(tags)")
        }
        XCTAssertLessThan(lastDeath, firstCraft, "crafting regions come after (above) the death summary")
    }

    func testCraftingPanelNeedsCraftingAllowed() {
        let base = state(width: 800, height: 450, crafting: true)
        let notAllowed = DisplayListState(
            version: base.version, worldKind: base.worldKind, seed: base.seed,
            worldWidth: base.worldWidth, worldHeight: base.worldHeight, tick: base.tick,
            selectedMaterial: base.selectedMaterial,
            showCraftingGrid: true, craftingAllowed: false,
            viewportWidth: 800, viewportHeight: 450
        )
        XCTAssertTrue(items(of: "craftingPanel", state: notAllowed).isEmpty)
    }

    func testWorldMapNeedsAMap() {
        let base = state(width: 800, height: 450)
        let noMap = DisplayListState(
            version: base.version, worldKind: base.worldKind, seed: base.seed,
            worldWidth: base.worldWidth, worldHeight: base.worldHeight, tick: base.tick,
            selectedMaterial: base.selectedMaterial,
            worldMap: nil, worldMapOpen: true,
            viewportWidth: 800, viewportHeight: 450
        )
        XCTAssertTrue(items(of: "worldMap", state: noMap).isEmpty)
    }

    func testHoverLabelSitsAboveTouchControlsInsideSafeArea() {
        let insets = HUDInsets(top: 20, left: 10, bottom: 15, right: 10)
        for (width, height) in canvases {
            let pill = { (touch: Bool) -> DisplayRect? in
                self.items(of: "hoverLabel", state: self.state(width: width, height: height, hoverLabel: "Sand",
                                                                touchControls: touch, safeAreaInsets: insets))
                    .compactMap { if case .roundRect(let r, _, _) = $0 { return r }; return nil }.first
            }
            guard let plain = pill(false), let raised = pill(true) else { return XCTFail("no hover pill") }
            XCTAssertLessThanOrEqual(plain.y + plain.height, height - insets.bottom)
            XCTAssertEqual(plain.x + plain.width / 2, insets.left + (width - insets.left - insets.right) / 2, accuracy: 1)
            let buttons = items(of: "touchControls", state: state(width: width, height: height, touchControls: true,
                                                                  safeAreaInsets: insets))
                .compactMap { if case .hitRegion(let r, _) = $0 { return r }; return nil }
            let lowestTop = buttons.map(\.y).max()!
            XCTAssertLessThanOrEqual(raised.y + raised.height, lowestTop, "hover label clears the touch controls")
        }
    }

    func testWandEditSourceSlotIsOutlined() {
        let gold = DisplayColor.rgba(255, 215, 0, 255)
        func outlines(_ slot: Int?) -> Int {
            items(of: "wandEditPanel", state: state(width: 800, height: 450, wandEdit: true, wandEditSourceSlot: slot))
                .filter { if case .strokeRect(_, let color, 2) = $0 { return color == gold }; return false }.count
        }
        XCTAssertEqual(outlines(nil), 0)
        XCTAssertEqual(outlines(1), 1)
    }

    // MARK: - Touch controls

    func testTouchControlsEmitTheirTagsOnlyWithTouchControls() {
        let expected: [DisplayActionTag] = [
            .pauseGame, .toggleWorldMap, .toggleHUD,
            .touchControl(.left), .touchControl(.right),
            .cycleMaterial, .touchControl(.jump),
        ]
        for (width, height) in canvases {
            let on = standardHUDList(width: width, height: height,
                                     state: state(width: width, height: height, touchControls: true))
            XCTAssertEqual(on.actionTags(), expected, "touch control tags at \(width)x\(height)")
            for region in on.items.compactMap({ item -> HitRegion? in
                if case .hitRegion(let r, let t) = item { return HitRegion(rect: r, tag: t) }
                return nil
            }) {
                XCTAssertGreaterThanOrEqual(region.rect.width, 44, "\(region.tag) under 44 pt")
                XCTAssertGreaterThanOrEqual(region.rect.height, 44, "\(region.tag) under 44 pt")
                XCTAssertEqual(on.hitTest(x: region.rect.x + region.rect.width / 2,
                                          y: region.rect.y + region.rect.height / 2), region.tag)
            }
            let off = standardHUDList(width: width, height: height, state: state(width: width, height: height))
            XCTAssertTrue(off.actionTags().isEmpty, "no touch controls without touchControls")
        }
    }

    func testTouchControlsGrowToTheMinimumTouchTarget() {
        let regions = items(of: "touchControls",
                            state: state(width: 1278, height: 589, touchControls: true, minimumTouchTarget: 66))
            .compactMap { if case .hitRegion(let r, _) = $0 { return r }; return nil }
        XCTAssertEqual(regions.count, 7)
        XCTAssertTrue(regions.allSatisfy { $0.width == 66 && $0.height == 66 })
        let small = items(of: "touchControls",
                          state: state(width: 235, height: 511, touchControls: true, minimumTouchTarget: 27))
            .compactMap { if case .hitRegion(let r, _) = $0 { return r }; return nil }
        XCTAssertTrue(small.allSatisfy { $0.width == TouchControlsComponent.designSide })
    }

    func testTouchControlsStayClearOfTheHudBar() {
        for (width, height) in canvases {
            let insets = HUDInsets(top: 30, left: 0, bottom: 20, right: 0)
            let s = state(width: width, height: height, touchControls: true, safeAreaInsets: insets)
            var bar = HudBar()
            var list = DisplayList(width: width, height: height)
            bar.renderScaled(into: &list, state: s,
                             provider: ScaledFrameProvider(scale: 1, outerPadding: 8, fontSize: 12, lineHeight: 14))
            let buttons = items(of: "touchControls", state: s)
                .compactMap { if case .hitRegion(let r, _) = $0 { return r }; return nil }
            for button in buttons {
                XCTAssertFalse(overlaps(button, bar.frame.rect), "\(button) overlaps the HUD bar at \(width)x\(height)")
                XCTAssertGreaterThanOrEqual(button.y, insets.top)
                XCTAssertLessThanOrEqual(button.y + button.height, height - insets.bottom)
            }
            for (i, a) in buttons.enumerated() {
                for b in buttons[(i + 1)...] {
                    XCTAssertFalse(overlaps(a, b), "touch buttons overlap at \(width)x\(height)")
                }
            }
        }
    }

    // MARK: - HUD hit regions win over world input

    func testHUDHitRegionsWinOverWorldInput() {
        // The host dispatches a press to the HUD when GameUI.hitTest returns a
        // tag and only otherwise paints / aims the world.
        let canvas = HUDCanvas(destinationWidth: 800, destinationHeight: 450)!
        var ui = GameUI.standard(canvas: canvas)
        _ = ui.displayList(state: state(width: 800, height: 450, crafting: true, touchControls: true))
        let crafting = ui.hitRegistry.allRegions.first { $0.tag == .craftingSlot(4) }!.rect
        XCTAssertEqual(ui.hitTest(x: crafting.x + crafting.width / 2, y: crafting.y + crafting.height / 2), .craftingSlot(4))
        let jump = ui.hitRegistry.allRegions.first { $0.tag == .touchControl(.jump) }!.rect
        XCTAssertEqual(ui.hitTest(x: jump.x + 1, y: jump.y + 1), .touchControl(.jump))
        // Outside every panel and button: no tag, so the world gets the press.
        XCTAssertNil(ui.hitTest(x: 400, y: 20))

        // The HUD bar and hover label are display-only.
        _ = ui.displayList(state: state(width: 800, height: 450, hoverLabel: "Sand"))
        XCTAssertEqual(ui.hitRegistry.count, 0)

        // The open map takes every press (a click closes it).
        _ = ui.displayList(state: state(width: 800, height: 450, worldMapOpen: true))
        XCTAssertEqual(ui.hitTest(x: 400, y: 225), .toggleWorldMap)
        XCTAssertEqual(ui.hitTest(x: 0, y: 449), .toggleWorldMap)
    }

    func testScreensDrawOverTheInGameHUD() {
        // The death summary is drawn after the touch controls: its buttons win.
        let list = standardHUDList(width: 800, height: 450,
                                   state: state(width: 800, height: 450, outcome: .died, touchControls: true))
        let tags = list.actionTags()
        XCTAssertEqual(Array(tags.suffix(2)), [.deathToTitle, .titleNewRun])
    }

    func testReleaseActionCompletesOnlyWandSlotDrags() {
        XCTAssertEqual(DisplayActionTag.releaseAction(pressed: .wandDropTarget(0), released: .wandDropTarget(2)),
                       .wandDropTarget(2))
        XCTAssertEqual(DisplayActionTag.releaseAction(pressed: .wandSlot(1), released: .wandDropTarget(0)),
                       .wandDropTarget(0))
        XCTAssertNil(DisplayActionTag.releaseAction(pressed: .wandDropTarget(1), released: .wandDropTarget(1)),
                     "dropping on the source slot does nothing")
        XCTAssertNil(DisplayActionTag.releaseAction(pressed: .wandDropTarget(1), released: nil))
        XCTAssertNil(DisplayActionTag.releaseAction(pressed: .craftingSlot(0), released: .craftingSlot(1)),
                     "other HUD presses act on press only")
        XCTAssertNil(DisplayActionTag.releaseAction(pressed: .cycleMaterial, released: .wandDropTarget(0)))
    }

    func testInGameActionTagJSONRoundTrip() {
        let tags: [DisplayActionTag] = [.toggleWorldMap, .toggleHUD, .cycleMaterial, .pauseGame]
            + GameplayControl.allCases.map { .touchControl($0) }
        for tag in tags {
            XCTAssertEqual(DisplayActionTag.from(json: tag.jsonString), tag, tag.jsonString)
            XCTAssertFalse(HUDAccessibility.label(for: tag).isEmpty)
        }
    }

    // MARK: - Headless composite

    func testHeadlessCompositeScalesTheCanvasIntoItsPlacement() {
        // 1600×900 → pixel scale 2, canvas 800×450 covering the whole frame.
        let canvas = HUDCanvas(destinationWidth: 1600, destinationHeight: 900)!
        XCTAssertEqual(canvas.pixelScale, 2)
        let s = state(width: canvas.width, height: canvas.height)
        var frame = [UInt8](repeating: 0, count: 1600 * 900 * 4)
        let list = HeadlessHUD.composite(state: s, canvas: canvas, onto: &frame, width: 1600, height: 900)
        let overlay = DisplayListRaster.overlay(list)
        // Every frame pixel equals its canvas pixel blended over black.
        for (x, y) in [(1500, 30), (1300, 20), (10, 10), (1599, 899)] {
            let source = ((y / 2) * canvas.width + x / 2) * 4
            let alpha = Int(overlay[source + 3])
            let destination = (y * 1600 + x) * 4
            for channel in 0..<3 {
                XCTAssertEqual(Int(frame[destination + channel]), (Int(overlay[source + channel]) * alpha + 127) / 255,
                               "pixel (\(x),\(y)) channel \(channel)")
            }
        }
        // The HUD bar drew something top-right.
        XCTAssertTrue(stride(from: 0, to: 60 * 1600 * 4, by: 4).contains { frame[$0] > 0 })
    }
}
