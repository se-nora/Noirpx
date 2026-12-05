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
                       inventory: Bool = false,
                       picker: Bool = false,
                       debug: Bool = false,
                       outcome: DisplayOutcome? = nil,
                       hoverLabel: String? = nil,
                       crafting: Bool = false,
                       wandEdit: Bool = false,
                       wandEditSourceSlot: Int? = nil,
                       worldMapOpen: Bool = false,
                       touchControls: Bool = false,
                       minimumTouchTarget: Int = 44,
                       safeAreaInsets: HUDInsets = .zero) -> DisplayListState {
        let wand = Wand(slots: [Spell(blueprint: .placeholder), nil, Spell(blueprint: .placeholder), nil],
                        activeSlotIndex: 1)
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
            brushRadius: 3,
            discoveredMaterials: [.sand, .water, .lava],
            wand: wand,
            nextWandSlot: 1,
            showCraftingGrid: crafting,
            craftingAllowed: crafting,
            worldMap: WorldMap(worldMinX: -512, worldMinY: -256, worldWidth: 1024, worldHeight: 512, blockSize: 4),
            framesPerSecond: 59.84,
            renderedChunks: 12,
            worldMapOpen: worldMapOpen,
            inventoryOpen: inventory,
            materialPickerOpen: picker,
            debugPanelOpen: debug,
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
            "hudBar", "hoverLabel", "inventoryPanel", "materialPicker", "debugPanel",
            "wandEditPanel", "worldMap", "touchControls",
            "titleScreen", "seedEntry", "deathSummary", "craftingPanel", "pauseOverlay", "settingsScreen",
        ])
        XCTAssertEqual(ui.scale, 1, "the canvas carries the magnification")
    }

    func testClosedPanelsDrawNoPaletteOrDebugLines() {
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
            for id in ["hoverLabel", "inventoryPanel", "materialPicker", "debugPanel",
                       "craftingPanel", "wandEditPanel", "worldMap", "touchControls"] {
                XCTAssertTrue(items(of: id, state: off).isEmpty, "\(id) draws with its flag off at \(width)x\(height)")
            }
            let cases: [(String, DisplayListState)] = [
                ("hoverLabel", state(width: width, height: height, hoverLabel: "Sand")),
                ("inventoryPanel", state(width: width, height: height, inventory: true)),
                ("materialPicker", state(width: width, height: height, picker: true)),
                ("debugPanel", state(width: width, height: height, debug: true)),
                ("craftingPanel", state(width: width, height: height, crafting: true)),
                ("wandEditPanel", state(width: width, height: height, wandEdit: true)),
                ("worldMap", state(width: width, height: height, worldMapOpen: true)),
                ("touchControls", state(width: width, height: height, touchControls: true)),
            ]
            for (id, on) in cases {
                let drawn = items(of: id, state: on)
                XCTAssertFalse(drawn.isEmpty, "\(id) draws nothing with its flag on at \(width)x\(height)")
                assertInside(drawn, width: width, height: height, "\(id) at \(width)x\(height)")
            }
        }
    }

    func testHudBarDrawsWhateverPanelsAreOpen() {
        // HudBar's output does not depend on any panel flag.
        for (width, height) in canvases {
            let closed = items(of: "hudBar", state: state(width: width, height: height))
            XCTAssertFalse(closed.isEmpty)
            for open in [state(width: width, height: height, inventory: true),
                         state(width: width, height: height, picker: true),
                         state(width: width, height: height, debug: true),
                         state(width: width, height: height, inventory: true, picker: true, debug: true,
                               worldMapOpen: true, touchControls: true)] {
                XCTAssertEqual(items(of: "hudBar", state: open), closed, "HudBar changed with a panel open at \(width)x\(height)")
                let list = standardHUDList(width: width, height: height, state: open)
                XCTAssertEqual(Array(list.items.prefix(closed.count)), closed, "HudBar leads the tree")
            }
        }
    }

    func testEachPanelDrawsIndependently() {
        // Opening one panel draws exactly that panel's items, never another's.
        let width = 800, height = 450
        let ids = ["inventoryPanel", "materialPicker", "debugPanel"]
        let flags: [(Bool, Bool, Bool)] = [(true, false, false), (false, true, false), (false, false, true)]
        for (index, flag) in flags.enumerated() {
            let s = state(width: width, height: height, inventory: flag.0, picker: flag.1, debug: flag.2)
            for (other, id) in ids.enumerated() {
                XCTAssertEqual(items(of: id, state: s).isEmpty, other != index, "\(id) with \(ids[index]) open")
            }
        }
    }

    func testEndedRunHidesInGameComponentsUnderTheDeathSummary() {
        for (width, height) in canvases {
            let ended = state(width: width, height: height, inventory: true, picker: true, debug: true,
                              outcome: .died, hoverLabel: "Sand",
                              wandEdit: true, worldMapOpen: true, touchControls: true)
            for id in ["hoverLabel", "inventoryPanel", "materialPicker", "debugPanel",
                       "wandEditPanel", "worldMap", "touchControls"] {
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
            XCTAssertEqual(plain.x, insets.left + 8, "bottom-left at \(width)x\(height)")
            XCTAssertEqual(plain.y + plain.height, height - insets.bottom - 8, "bottom-left at \(width)x\(height)")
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

    // MARK: - Panels

    private func texts(_ items: [DisplayItem]) -> [String] {
        items.compactMap { item -> String? in
            if case .text(_, let runs, _) = item { return runs.map(\.text).joined() }
            return nil
        }
    }

    private func panelRect(_ items: [DisplayItem]) -> DisplayRect? {
        items.compactMap { if case .roundRect(let r, _, _) = $0 { return r }; return nil }.first
    }

    func testInventoryListsWandSlotsWithNextAndSelectedSlot() {
        let drawn = items(of: "inventoryPanel", state: state(width: 800, height: 450, inventory: true))
        let lines = texts(drawn)
        XCTAssertTrue(lines.contains { $0.hasPrefix("WAND 1") }, "\(lines)")
        XCTAssertTrue(lines.contains(" 1 Test 1mp"), "slot 1 holds the spell and its mana cost: \(lines)")
        // Next slot index 1 is empty, so the next occupied slot (3) fires next.
        XCTAssertTrue(lines.contains(">3 Test 1mp"), "slot 3 fires next: \(lines)")
        XCTAssertTrue(lines.contains(" 2 -"), "empty slot 2 is dashed: \(lines)")
        XCTAssertTrue(lines.contains(" 4 -"), "empty slot 4 is dashed: \(lines)")
        XCTAssertTrue(lines.contains { $0.hasPrefix("WAND 1") && $0.hasSuffix("Mana 255") },
                      "the wand line carries its mana cap: \(lines)")
        XCTAssertFalse(lines.contains("MANA"), "current mana lives in the HudBar, not the inventory: \(lines)")
        // The selected slot (index 1) has a highlighted row behind it.
        XCTAssertEqual(drawn.filter { if case .fillRect(_, HUDPanelStyle.selectedRow) = $0 { return true }; return false }.count, 1)
        XCTAssertFalse(drawn.contains { $0.actionTag != nil }, "the inventory is display-only")
    }

    func testInventorySitsTopLeftBelowTheTouchButtons() {
        let insets = HUDInsets(top: 20, left: 10, bottom: 15, right: 10)
        for (width, height) in canvases {
            guard let plain = panelRect(items(of: "inventoryPanel",
                                              state: state(width: width, height: height, inventory: true,
                                                           safeAreaInsets: insets))) else { return XCTFail("no inventory") }
            XCTAssertEqual(plain.x, insets.left + 8)
            XCTAssertEqual(plain.y, insets.top + 8)
            let touch = state(width: width, height: height, inventory: true, touchControls: true, safeAreaInsets: insets)
            guard let raised = panelRect(items(of: "inventoryPanel", state: touch)) else { return XCTFail("no inventory") }
            let buttons = items(of: "touchControls", state: touch)
                .compactMap { if case .hitRegion(let r, _) = $0 { return r }; return nil }
            for button in buttons {
                XCTAssertFalse(overlaps(raised, button), "inventory overlaps \(button) at \(width)x\(height)")
            }
        }
    }

    func testMaterialPickerSwatchesSelectTheirMaterial() {
        let width = 800, height = 450
        let s = state(width: width, height: height, picker: true)
        let drawn = items(of: "materialPicker", state: s)
        let tags = drawn.compactMap(\.actionTag)
        XCTAssertEqual(tags, [.hudPanel, .selectErase, .selectMaterial(.sand), .selectMaterial(.water), .selectMaterial(.lava)],
                       "the panel background, then Erase and the discovered materials in drawable order")
        let lines = texts(drawn)
        for material in [Material.sand, .water, .lava] {
            let key = MaterialBrush.shortcutCharacter(for: material).map(String.init) ?? " "
            XCTAssertTrue(lines.contains("\(key) \(MaterialBrush.title(for: material))"), "\(material) label: \(lines)")
        }
        XCTAssertTrue(lines.contains { $0.contains("brush 3") }, "brush radius shown: \(lines)")
        // A click on a swatch hits its tag in the full tree, never the world.
        let list = standardHUDList(width: width, height: height, state: s)
        for case .hitRegion(let rect, let tag) in drawn where tag != .hudPanel {
            XCTAssertEqual(list.hitTest(x: rect.x + rect.width / 2, y: rect.y + rect.height / 2), tag)
        }
        // The selected material is outlined.
        XCTAssertEqual(drawn.filter { if case .strokeRect(_, HUDPanelStyle.selected, _) = $0 { return true }; return false }.count, 1)
    }

    /// Clicks on the picker outside a swatch (header, padding, empty grid
    /// slots) land on the panel background, which does nothing, so they never
    /// reach the world and paint under the panel.
    func testMaterialPickerBackgroundDoesNotPassClicksToTheWorld() {
        let width = 800, height = 450
        let s = state(width: width, height: height, picker: true)
        guard let panel = panelRect(items(of: "materialPicker", state: s)) else { return XCTFail("no picker") }
        let list = standardHUDList(width: width, height: height, state: s)
        let header = (x: panel.x + 8, y: panel.y + 8)
        let padding = (x: panel.x + panel.width - 2, y: panel.y + panel.height - 2)
        for point in [header, padding] {
            XCTAssertEqual(list.hitTest(x: point.x, y: point.y), .hudPanel, "\(point) inside the picker panel")
        }
        let regions = list.items.compactMap { item -> HitRegion? in
            if case .hitRegion(let rect, let tag) = item { return HitRegion(rect: rect, tag: tag) }
            return nil
        }
        let specs = HUDAccessibility.elementSpecs(for: regions, state: s)
        XCTAssertEqual(specs.count, regions.count - 1, "a panel background is not an accessibility control")
    }

    func testMaterialPickerReservesNoRoomForTheHoverLabel() {
        let insets = HUDInsets(top: 20, left: 10, bottom: 15, right: 10)
        for (width, height) in canvases {
            for touch in [false, true] {
                let s = state(width: width, height: height, picker: true, hoverLabel: "Sand",
                              touchControls: touch, safeAreaInsets: insets)
                guard let picker = panelRect(items(of: "materialPicker", state: s)),
                      let pill = panelRect(items(of: "hoverLabel", state: s)) else { return XCTFail("picker and pill") }
                // The hover label sits bottom-left and pushes nothing up: the
                // picker's bottom edge is the same with and without a label.
                let unlabeled = state(width: width, height: height, picker: true,
                                      touchControls: touch, safeAreaInsets: insets)
                guard let alone = panelRect(items(of: "materialPicker", state: unlabeled)) else { return XCTFail("picker") }
                XCTAssertEqual(picker.y + picker.height, alone.y + alone.height, "the label does not push the picker up")
                XCTAssertEqual(pill.x, insets.left + 8, "hover label bottom-left")
                XCTAssertGreaterThanOrEqual(picker.x, insets.left)
                XCTAssertLessThanOrEqual(picker.x + picker.width, width - insets.right)
            }
        }
    }

    func testDebugPanelIsBottomRightInsideTheSafeAreaAndDisplayOnly() {
        let insets = HUDInsets(top: 20, left: 10, bottom: 15, right: 12)
        for (width, height) in canvases {
            let drawn = items(of: "debugPanel", state: state(width: width, height: height, debug: true, safeAreaInsets: insets))
            guard let panel = panelRect(drawn) else { return XCTFail("no debug panel") }
            XCTAssertEqual(panel.x + panel.width, width - insets.right - 8, "right-anchored at \(width)x\(height)")
            XCTAssertEqual(panel.y + panel.height, height - insets.bottom - 8, "bottom-anchored at \(width)x\(height)")
            XCTAssertFalse(drawn.contains { $0.actionTag != nil }, "the debug panel is display-only")
            let lines = texts(drawn)
            for prefix in ["NOIRPX v0.0.0", "CAVE RUN", "Seed 42", "Size 1024x512", "Pos (0, 0)", "Tick 10", "Gold 0",
                           "FPS: 59.8  Chunks: 12"] {
                XCTAssertTrue(lines.contains { $0.hasPrefix(prefix) }, "\(prefix) missing: \(lines)")
            }
            // Above the bottom touch buttons when they are shown.
            let touch = state(width: width, height: height, debug: true, touchControls: true, safeAreaInsets: insets)
            guard let raised = panelRect(items(of: "debugPanel", state: touch)) else { return XCTFail("no debug panel") }
            for case .hitRegion(let button, _) in items(of: "touchControls", state: touch) {
                XCTAssertFalse(overlaps(raised, button), "debug panel overlaps \(button) at \(width)x\(height)")
            }
        }
    }

    func testDebugPanelShowsTheErrorAndFormatsFPS() {
        let base = state(width: 800, height: 450, debug: true)
        let failing = DisplayListState(
            version: base.version, worldKind: base.worldKind, seed: base.seed,
            worldWidth: base.worldWidth, worldHeight: base.worldHeight, tick: base.tick,
            selectedMaterial: base.selectedMaterial, errorMessage: "Initialization failed",
            debugPanelOpen: true, viewportWidth: 800, viewportHeight: 450)
        let drawn = items(of: "debugPanel", state: failing)
        XCTAssertTrue(drawn.contains { item in
            if case .text(_, let runs, _) = item {
                return runs.contains { $0.text == "Initialization failed" && $0.color == HUDPanelStyle.error }
            }
            return false
        })
        XCTAssertTrue(texts(drawn).contains("FPS: --  Chunks: --"), "unmeasured FPS and chunks")
        XCTAssertEqual(DebugPanelComponent.formatFPS(59.84), "59.8")
        XCTAssertEqual(DebugPanelComponent.formatFPS(120.7), "120")
        XCTAssertEqual(DebugPanelComponent.formatFPS(1500), "999+")
    }

    // MARK: - Touch controls

    func testTouchControlsEmitTheirTagsOnlyWithTouchControls() {
        let expected: [DisplayActionTag] = [
            .pauseGame, .toggleWorldMap, .toggleInventory, .toggleMaterialPicker,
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
        XCTAssertEqual(regions.count, 8)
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
        let tags: [DisplayActionTag] = [.toggleWorldMap, .toggleInventory, .toggleMaterialPicker,
                                        .toggleDebugPanel, .cycleMaterial, .pauseGame]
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
