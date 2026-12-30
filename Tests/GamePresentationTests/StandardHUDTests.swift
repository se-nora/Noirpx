import WorldTestSupport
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
                       pause: Bool = false,
                       worldMapOpen: Bool = false,
                       touchControls: Bool = false,
                       minimumTouchTarget: Int = 44,
                       safeAreaInsets: HUDInsets = .zero,
                       worldKind: DisplayWorldKind = .cave,
                       depth: Int? = nil,
                       biomeName: String? = nil,
                       errorMessage: String? = nil,
                       titleScreen: Bool = false,
                       settingsOpen: Bool = false,
                       sandboxPlayback: SandboxPlaybackDisplay? = nil,
                       bossBar: BossBarState? = nil,
                       flaskContents: [Material: Int] = [.water: 3],
                       playerStatuses: StatusSlots = StatusSlots()) -> DisplayListState {
        let wand = Wand(slots: [Spell(blueprint: .placeholder), nil, Spell(blueprint: .placeholder), nil],
                        activeSlotIndex: 1)
        return DisplayListState(
            version: "0.0.0",
            worldKind: worldKind,
            seed: 42,
            worldWidth: 1024,
            worldHeight: 512,
            position: CellPosition(x: 0, y: 0),
            tick: 10,
            depth: depth,
            biomeName: biomeName,
            outcome: outcome,
            health: 2,
            maxHealth: 3,
            energy: 90,
            maxEnergy: 180,
            flaskContents: flaskContents,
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
            errorMessage: errorMessage,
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
            pauseOpen: pause,
            titleScreen: titleScreen,
            settingsOpen: settingsOpen,
            viewportWidth: width,
            viewportHeight: height,
            safeAreaInsets: safeAreaInsets,
            sandboxPlayback: sandboxPlayback,
            playerStatuses: playerStatuses,
            bossBar: bossBar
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
        let canvas = HUDCanvas(destinationWidth: 800, destinationHeight: 450, designHeight: 450)!
        let ui = GameUI.standard(canvas: canvas)
        let ids = ui.children.map { $0.id }
        // Order is intentional: in-game HUD first (HudBar, WandSlotStrip, bossBar, hoverLabel, then
        // panels: inventory, materialPicker, debugPanel, wandEditPanel, worldMap, touchControls,
        // sanctuaryPanel, sanctuaryPerkPanel, wandAssemblyPanel, hostErrorBanner), then the sandboxPlayback panel, then screen overlays (titleScreen,
        // seedEntry, sandboxList, deathSummary, craftingPanel), then modals (pauseOverlay, the
        // slotPicker over it with its slotConfirmDialog, settingsScreen).
        XCTAssertEqual(ids, ["hudBar", "wandSlotStrip", "bossBar", "hoverLabel", "inventoryPanel",
                             "materialPicker", "debugPanel", "wandEditPanel", "worldMap",
                             "touchControls", "sanctuaryPanel", "sanctuaryPerkPanel", "wandAssemblyPanel",
                             "hostErrorBanner", "sandboxPlayback", "titleScreen",
                             "seedEntry", "sandboxList", "deathSummary", "craftingPanel",
                             "pauseOverlay", "slotPicker", "slotConfirmDialog",
                             "settingsScreen"])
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
        XCTAssertEqual(tags, [.hudPanel, .selectErase, .selectExplosion,
                              .selectMaterial(.sand), .selectMaterial(.water), .selectMaterial(.lava)],
                       "the panel background, then Erase, Explosion and the discovered materials in drawable order")
        let lines = texts(drawn)
        for material in [Material.sand, .water, .lava] {
            let key = MaterialBrush.shortcutCharacter(for: material).map(String.init) ?? " "
            XCTAssertTrue(lines.contains("\(key) \(MaterialBrush.title(for: material))"), "\(material) label: \(lines)")
        }
        XCTAssertTrue(lines.contains { $0.contains("Sand r3") }, "brush and radius shown: \(lines)")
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

    func testDebugPanelOmitsTheErrorAndFormatsFPS() {
        let base = state(width: 800, height: 450, debug: true)
        let failing = DisplayListState(
            version: base.version, worldKind: base.worldKind, seed: base.seed,
            worldWidth: base.worldWidth, worldHeight: base.worldHeight, tick: base.tick,
            selectedMaterial: base.selectedMaterial, errorMessage: "Initialization failed",
            debugPanelOpen: true, viewportWidth: 800, viewportHeight: 450)
        let drawn = items(of: "debugPanel", state: failing)
        XCTAssertFalse(texts(drawn).contains("Initialization failed"), "the banner draws the host error")
        XCTAssertTrue(texts(drawn).contains("FPS: --  Chunks: --"), "unmeasured FPS and chunks")
        XCTAssertEqual(DebugPanelComponent.formatFPS(59.84), "59.8")
        XCTAssertEqual(DebugPanelComponent.formatFPS(120.7), "120")
        XCTAssertEqual(DebugPanelComponent.formatFPS(1500), "999+")
    }

    // MARK: - Host error banner

    private let shortError = "Next level failed. Start a new run."
    private let longError = "Metal frame failed: " + String(repeating: "x", count: 180)

    /// Landscape, a phone with touch controls and insets, and a portrait
    /// canvas with and without touch controls.
    private let bannerCanvases: [(width: Int, height: Int, touch: Bool, insets: HUDInsets)] = [
        (800, 450, false, .zero),
        (852, 393, true, HUDInsets(left: 59, bottom: 21, right: 59)),
        (235, 511, true, .zero),
        (235, 511, false, .zero),
    ]

    private func errorRuns(_ items: [DisplayItem]) -> [String] {
        items.flatMap { item -> [String] in
            guard case .text(_, let runs, _) = item else { return [] }
            return runs.filter { $0.color == HUDPanelStyle.error }.map(\.text)
        }
    }

    /// The frame `id` alone draws on `state`; nil when it draws nothing.
    private func frame(of id: String, state: DisplayListState) -> DisplayRect? {
        let canvas = HUDCanvas(destinationWidth: state.viewportWidth, destinationHeight: state.viewportHeight,
                               designHeight: state.viewportHeight)!
        var component = component(id, in: GameUI.standard(canvas: canvas))
        var list = DisplayList(width: state.viewportWidth, height: state.viewportHeight)
        component.renderScaled(into: &list, state: state, provider: .standard)
        let frame = component.frame
        guard frame.size.width > 0, frame.size.height > 0 else { return nil }
        return DisplayRect(x: frame.origin.x, y: frame.origin.y, width: frame.size.width, height: frame.size.height)
    }

    /// The banner for every canvas, message length and readout width: readable,
    /// inside the safe area and clear of the HUD bar, wand strip, touch buttons
    /// and, when `bossBar` is set, the boss bar.
    private func assertBannerClearOfTheHUD(bossBar: BossBarState?,
                                           flaskContents: [Material: Int] = [.water: 3],
                                           playerStatuses: StatusSlots = StatusSlots()) {
        let readouts: [(worldKind: DisplayWorldKind, depth: Int?, biomeName: String?)] = [
            (.cave, nil, nil),
            (.streamed, 2399, String(repeating: "B", count: 32)),
        ]
        for canvas in bannerCanvases {
            for message in [shortError, longError] {
                for readout in readouts {
                    let s = state(width: canvas.width, height: canvas.height, outcome: .playing,
                                  touchControls: canvas.touch, safeAreaInsets: canvas.insets,
                                  worldKind: readout.worldKind, depth: readout.depth,
                                  biomeName: readout.biomeName, errorMessage: message, bossBar: bossBar,
                                  flaskContents: flaskContents, playerStatuses: playerStatuses)
                    let label = "\(canvas.width)x\(canvas.height) touch \(canvas.touch) "
                        + "\(message.count) chars \(readout.worldKind)"
                    XCTAssertFalse(s.debugPanelOpen)
                    let runs = errorRuns(standardHUDList(width: canvas.width, height: canvas.height, state: s).items)
                    XCTAssertEqual(runs.count, 1, label)
                    let text = runs.first ?? ""
                    if text != message {
                        XCTAssertTrue(text.hasSuffix("..."), "\(label): \(text)")
                        XCTAssertGreaterThanOrEqual(text.count - 3, 4, "\(label): \(text)")
                        XCTAssertTrue(message.hasPrefix(String(text.dropLast(3))), "\(label): \(text)")
                    }

                    guard let banner = frame(of: "hostErrorBanner", state: s) else {
                        XCTFail("no banner: \(label)")
                        continue
                    }
                    XCTAssertGreaterThanOrEqual(banner.x, canvas.insets.left, label)
                    XCTAssertGreaterThanOrEqual(banner.y, canvas.insets.top, label)
                    XCTAssertLessThanOrEqual(banner.x + banner.width, canvas.width - canvas.insets.right, label)
                    XCTAssertLessThanOrEqual(banner.y + banner.height, canvas.height - canvas.insets.bottom, label)

                    var others: [DisplayRect] = []
                    for id in ["hudBar", "wandSlotStrip"] + (bossBar == nil ? [] : ["bossBar"]) {
                        if let rect = frame(of: id, state: s) {
                            others.append(rect)
                        } else {
                            XCTFail("\(id) draws nothing: \(label)")
                        }
                    }
                    let buttons = items(of: "touchControls", state: s)
                        .compactMap { if case .hitRegion(let r, _) = $0 { return r }; return nil }
                    XCTAssertEqual(buttons.isEmpty, !canvas.touch, label)
                    for other in others + buttons {
                        XCTAssertFalse(overlaps(banner, other), "\(label): \(banner) overlaps \(other)")
                    }
                }
            }
        }
    }

    func testHostErrorBannerIsReadableAndClearOfTheHUD() {
        assertBannerClearOfTheHUD(bossBar: nil)
    }

    func testHostErrorBannerIsClearOfTheBossBar() {
        assertBannerClearOfTheHUD(bossBar: BossBarState(name: "Boss", health: 180, maxHealth: 300))
    }

    /// Every status line and a row of liquid swatches make the HUD bar cluster
    /// taller and wider, which pushes the wand strip down.
    func testHostErrorBannerIsClearOfATallHUDCluster() {
        var statuses = StatusSlots()
        for status in CreatureStatus.allCases {
            statuses.apply(StatusEffect(status: status, remainingTicks: 600, source: .contact, potency: 0))
        }
        let liquids: [Material: Int] = [.water: 1, .oil: 1, .acid: 1, .lava: 1, .blood: 1, .slime: 1,
                                        .magicLiquid: 1, .pitch: 1]
        let plain = state(width: 800, height: 450, outcome: .playing)
        let tall = state(width: 800, height: 450, outcome: .playing,
                         flaskContents: liquids, playerStatuses: statuses)
        XCTAssertGreaterThan(frame(of: "hudBar", state: tall)?.height ?? 0,
                             frame(of: "hudBar", state: plain)?.height ?? .max)
        for bossBar in [nil, BossBarState(name: "Boss", health: 180, maxHealth: 300)] {
            assertBannerClearOfTheHUD(bossBar: bossBar, flaskContents: liquids, playerStatuses: statuses)
        }
    }

    func testHostErrorBannerPlacement() {
        func banner(_ width: Int, _ height: Int, touch: Bool, bossBar: BossBarState? = nil) -> DisplayRect? {
            frame(of: "hostErrorBanner",
                  state: state(width: width, height: height, outcome: .playing, touchControls: touch,
                               errorMessage: shortError, bossBar: bossBar))
        }
        let boss = BossBarState(name: "Boss", health: 180, maxHealth: 300)
        // Top centre in the gap on the landscape canvas, below the wand strip
        // on the portrait one.
        XCTAssertEqual(banner(800, 450, touch: false), DisplayRect(x: 289, y: 8, width: 222, height: 24))
        XCTAssertEqual(banner(235, 511, touch: true), DisplayRect(x: 6, y: 152, width: 222, height: 24))
        // Below the boss bar, which ends at 24 and 168.
        XCTAssertEqual(banner(800, 450, touch: false, bossBar: boss)?.y, 32)
        let portraitBoss = state(width: 235, height: 511, outcome: .playing, touchControls: true, bossBar: boss)
        XCTAssertEqual(frame(of: "bossBar", state: portraitBoss)?.y, 152)
        XCTAssertEqual(banner(235, 511, touch: true, bossBar: boss)?.y, 176)
    }

    func testHostErrorBannerIsAbsentWithoutAnErrorOrAnInGameHUD() {
        let width = 800, height = 450
        let absent: [(name: String, state: DisplayListState)] = [
            ("no message", state(width: width, height: height, outcome: .playing)),
            ("empty message", state(width: width, height: height, outcome: .playing, errorMessage: "")),
            ("run ended", state(width: width, height: height, outcome: .died, errorMessage: shortError)),
            ("title", state(width: width, height: height, errorMessage: shortError, titleScreen: true)),
            ("settings", state(width: width, height: height, outcome: .playing, pause: true,
                               errorMessage: shortError, settingsOpen: true)),
            ("sandbox playback", state(width: width, height: height, errorMessage: shortError,
                                       sandboxPlayback: SandboxPlaybackDisplay(title: "Scenario"))),
        ]
        for (name, s) in absent {
            XCTAssertEqual(items(of: "hostErrorBanner", state: s), [], name)
            XCTAssertNil(frame(of: "hostErrorBanner", state: s), name)
        }
        let shown = items(of: "hostErrorBanner",
                          state: state(width: width, height: height, outcome: .playing, errorMessage: shortError))
        XCTAssertEqual(errorRuns(shown), [shortError])
        XCTAssertTrue(shown.allSatisfy { $0.actionTag == nil }, "taps pass through the banner")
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
        let tags: [DisplayActionTag] = [.toggleWorldMap, .toggleWorldMapView, .toggleInventory,
                                        .toggleMaterialPicker, .toggleDebugPanel, .cycleMaterial, .pauseGame]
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

    func testHeadlessPauseCompositeDimsTheFrameAndKeepsTheTitleWhite() throws {
        // Over (255,68,51): the 160 scrim alone leaves 95/255 of the frame,
        // (255*95+127)/255 = 95, 25, 19. The 220 panel over the scrim makes
        // overlay alpha 220 + (160*35+127)/255 = 242, leaving 13/255: 13, 3, 3.
        let canvas = try XCTUnwrap(HUDCanvas(destinationWidth: 800, destinationHeight: 450))
        XCTAssertEqual(canvas.pixelScale, 1)
        let paused = standardHUDList(width: canvas.width, height: canvas.height,
                                     state: state(width: canvas.width, height: canvas.height, pause: true))
        let titleItem = try XCTUnwrap(paused.items.first { item in
            if case .text(_, let runs, _) = item { return runs.map(\.text) == ["PAUSED"] }
            return false
        })
        guard case .text(let titleRect, _, _) = titleItem else { return XCTFail("PAUSED is not a text item") }

        // Nothing of the unpaused HUD lies under the title or the backdrop probe.
        let backdropProbe = (x: 4, y: canvas.height - 4)
        let unpaused = DisplayListRaster.overlay(standardHUDList(
            width: canvas.width, height: canvas.height, state: state(width: canvas.width, height: canvas.height)))
        for y in titleRect.y..<titleRect.y + titleRect.height {
            for x in titleRect.x..<titleRect.x + titleRect.width {
                XCTAssertEqual(unpaused[(y * canvas.width + x) * 4 + 3], 0, "unpaused HUD at (\(x),\(y))")
            }
        }
        XCTAssertEqual(unpaused[(backdropProbe.y * canvas.width + backdropProbe.x) * 4 + 3], 0)

        var titleOnly = DisplayList(width: canvas.width, height: canvas.height)
        titleOnly.append(titleItem)
        let glyphs = DisplayListRaster.overlay(titleOnly)

        var frame = [UInt8](repeating: 0, count: canvas.width * canvas.height * 4)
        for offset in stride(from: 0, to: frame.count, by: 4) {
            frame[offset] = 255; frame[offset + 1] = 68; frame[offset + 2] = 51; frame[offset + 3] = 255
        }
        HeadlessHUD.composite(state: state(width: canvas.width, height: canvas.height, pause: true),
                              canvas: canvas, onto: &frame, width: canvas.width, height: canvas.height)
        func rgb(_ x: Int, _ y: Int) -> [UInt8] {
            let offset = (y * canvas.width + x) * 4
            return Array(frame[offset..<offset + 3])
        }
        var glyphPixels = 0
        for y in titleRect.y..<titleRect.y + titleRect.height {
            for x in titleRect.x..<titleRect.x + titleRect.width {
                let isGlyph = glyphs[(y * canvas.width + x) * 4 + 3] != 0
                if isGlyph { glyphPixels += 1 }
                XCTAssertEqual(rgb(x, y), isGlyph ? [255, 255, 255] : [13, 3, 3], "title pixel (\(x),\(y))")
            }
        }
        XCTAssertGreaterThan(glyphPixels, 0, "the title lit no pixel inside its rect")
        XCTAssertEqual(rgb(backdropProbe.x, backdropProbe.y), [95, 25, 19])
    }

    // MARK: - WandSlotStrip

    func testWandSlotStripRendersSlotsInOrder() {
        let s = state(width: 800, height: 450, outcome: .playing)
        let items = items(of: "wandSlotStrip", state: s)
        // Should have 4 slots with cells, borders, fills, and name column
        // Cell backgrounds use black with alpha 180; active highlight uses selectedRow (different color)
        let cellBackgrounds = items.compactMap { item -> DisplayRect? in
            if case .fillRect(let rect, let color) = item,
               color == DisplayColor.rgba(0, 0, 0, 180) { return rect }
            return nil
        }
        XCTAssertGreaterThanOrEqual(cellBackgrounds.count, 4, "at least one cell background per slot")
        // Frame origin X should be safeLeft (0 at scale 1, zero insets)
        let canvas = HUDCanvas(destinationWidth: 800, destinationHeight: 450, designHeight: 450)!
        var strip = component("wandSlotStrip", in: GameUI.standard(canvas: canvas))
        var list = DisplayList(width: 800, height: 450)
        strip.renderScaled(into: &list, state: s, provider: ScaledFrameProvider(scale: 1, outerPadding: 8, fontSize: 12, lineHeight: 14))
        XCTAssertEqual(strip.frame.origin.x, 0, "strip frame starts at safeLeft")
        // Cells should be left-to-right matching wand.slots order
        let cellXs = cellBackgrounds.filter { $0.width == 18 && $0.height == 18 }.map { $0.x }.sorted()
        XCTAssertEqual(cellXs.count, 4)
        for i in 1..<cellXs.count {
            XCTAssertGreaterThan(cellXs[i], cellXs[i-1], "cells ordered left to right")
        }
    }

    /// Crafting opens during play, so the panel and the strip are on screen together.
    func testCraftingPanelClearsTheWandSlotStrip() {
        let states = [
            state(width: 800, height: 450, outcome: .playing, crafting: true),
            state(width: 893, height: 511, outcome: .playing, crafting: true),
            state(width: 844, height: 390, outcome: .playing, crafting: true, touchControls: true,
                  safeAreaInsets: HUDInsets(top: 0, left: 47, bottom: 21, right: 47)),
            state(width: 390, height: 844, outcome: .playing, crafting: true, touchControls: true,
                  safeAreaInsets: HUDInsets(top: 47, left: 0, bottom: 34, right: 0)),
        ]
        for s in states {
            let strip = items(of: "wandSlotStrip", state: s).compactMap(\.frame)
            let panel = items(of: "craftingPanel", state: s).compactMap(\.frame)
            XCTAssertFalse(strip.isEmpty)
            XCTAssertFalse(panel.isEmpty)
            XCTAssertFalse(strip.contains { a in panel.contains { overlaps(a, $0) } },
                           "\(s.viewportWidth)x\(s.viewportHeight)")
        }
    }

    func testWandSlotStripShowsNextSlotMarker() {
        let s = state(width: 800, height: 450, outcome: .playing)
        // wand has slots [0: spell, 1: nil, 2: spell, 3: nil], activeSlotIndex: 1, nextWandSlot: 1
        // firingSlot from 1 -> first occupied at/after 1 wrapping = slot 2
        let items = items(of: "wandSlotStrip", state: s)
        let texts = items.compactMap { item -> (String, DisplayRect)? in
            if case .text(let rect, let runs, _) = item {
                return (runs.map(\.text).joined(), rect)
            }
            return nil
        }
        // Next-slot marker ">" should appear in slot 2's cell area
        let nextMarkers = texts.filter { $0.0.contains(">") }
        XCTAssertEqual(nextMarkers.count, 1, "exactly one next-slot marker")
        // The marker should be in cyan (HUDPanelStyle.next)
        let nextTextItems = items.compactMap { item -> (DisplayTextRun, DisplayRect)? in
            if case .text(let rect, let runs, _) = item {
                for run in runs where run.text.contains(">") {
                    return (run, rect)
                }
            }
            return nil
        }
        XCTAssertEqual(nextTextItems.count, 1)
        XCTAssertEqual(nextTextItems[0].0.color, HUDPanelStyle.next, "next marker uses HUDPanelStyle.next color")
    }

    func testWandSlotStripShowsSpellNamesAndCooldowns() {
        // Create a state with a spell that has cooldown and mana cost
        var wand = Wand(slots: [Spell(blueprint: .placeholder), nil, Spell(blueprint: .placeholder), nil],
                        activeSlotIndex: 0)
        // Modify cooldown on first spell
        wand.slots[0]?.cooldownRemaining = 3
        let s = DisplayListState(
            version: "0.0.0", worldKind: .cave, seed: 42,
            worldWidth: 1024, worldHeight: 512, position: CellPosition(x: 0, y: 0), tick: 10,
            outcome: .playing, health: 2, maxHealth: 3, energy: 90, maxEnergy: 180,
            flaskContents: [.water: 3], flaskCapacity: 10, selectedMaterial: .sand,
            brushRadius: 3, discoveredMaterials: [.sand, .water, .lava],
            wand: wand, nextWandSlot: 0,
            viewportWidth: 800, viewportHeight: 450, safeAreaInsets: .zero
        )
        let items = items(of: "wandSlotStrip", state: s)
        let texts = items.compactMap { item -> String? in
            if case .text(_, let runs, _) = item { return runs.map(\.text).joined() }
            return nil
        }
        let joined = texts.joined(separator: " ")
        XCTAssertTrue(joined.contains("Test"), "spell name appears")
        XCTAssertTrue(joined.contains("1mp"), "mana cost appears")
        XCTAssertTrue(joined.contains("cd3"), "cooldown appears")
        // Cooldown text should be in HUDPanelStyle.selected (orange)
        // Mana cost text should be in HUDPanelStyle.next (cyan)
        let cooldownRuns = items.compactMap { item -> DisplayTextRun? in
            if case .text(_, let runs, _) = item {
                for run in runs where run.text.contains("cd") { return run }
            }
            return nil
        }
        XCTAssertTrue(cooldownRuns.contains { $0.color == HUDPanelStyle.selected }, "cooldown uses selected color")
        let manaRuns = items.compactMap { item -> DisplayTextRun? in
            if case .text(_, let runs, _) = item {
                for run in runs where run.text.contains("mp") { return run }
            }
            return nil
        }
        XCTAssertTrue(manaRuns.contains { $0.color == HUDPanelStyle.next }, "mana cost uses next color")
    }

    /// A state holding `perks`, with `wand` active and `secondary` as the second wand.
    private func perkState(perks: Set<PerkType>, wand: Wand, secondary: Wand? = nil,
                           inventory: Bool = false) -> DisplayListState {
        DisplayListState(
            version: "0.0.0", worldKind: .cave, seed: 42,
            worldWidth: 1024, worldHeight: 512, position: CellPosition(x: 0, y: 0), tick: 10,
            outcome: .playing, health: 2, maxHealth: 3, energy: 90, maxEnergy: 180,
            flaskContents: [.water: 3], flaskCapacity: 10, activePerks: perks, selectedMaterial: .sand,
            brushRadius: 3, discoveredMaterials: [.sand, .water, .lava],
            wand: wand, nextWandSlot: 0, secondaryWand: secondary,
            inventoryOpen: inventory, viewportWidth: 800, viewportHeight: 450, safeAreaInsets: .zero
        )
    }

    /// Spell efficiency takes a quarter off each cost, rounded up (15 mp becomes
    /// 12, 25 becomes 19), on the wand slot strip and on both wands of the
    /// inventory; a free spell shows no cost; no perk keeps the base cost.
    func testManaCostTextShowsTheEffectiveCost() throws {
        let boil = try XCTUnwrap(RecipeRegistry.blueprintById["blood_boil"])
        let doubleCast = try XCTUnwrap(RecipeRegistry.blueprintById["double_cast"])
        XCTAssertEqual(boil.manaCost, 15)
        XCTAssertEqual(doubleCast.manaCost, 0)
        let wand = Wand(slots: [Spell(blueprint: boil), Spell(blueprint: doubleCast)], activeSlotIndex: 0, capacity: 2)
        let secondary = Wand(slots: [nil, Spell(blueprint: boil)], activeSlotIndex: 1, capacity: 2)

        func costTexts(_ perks: Set<PerkType>, _ id: String, selectedSlot: Int = 0) -> [String] {
            var shown = wand
            shown.activeSlotIndex = selectedSlot
            let state = perkState(perks: perks, wand: shown, secondary: secondary)
            return items(of: id, state: state).flatMap { item -> [String] in
                guard case .text(_, let runs, _) = item else { return [] }
                return runs.map(\.text).filter { $0.hasSuffix("mp") }
            }
        }

        XCTAssertEqual(costTexts([.spellEfficiency], "wandSlotStrip"), [" 12mp"])
        XCTAssertEqual(costTexts([], "wandSlotStrip"), [" 15mp"], "no perk keeps the base cost")
        XCTAssertEqual(costTexts([.spellEfficiency], "wandSlotStrip", selectedSlot: 1), [], "a free spell shows no cost")
        XCTAssertEqual(costTexts([.quickHands], "wandSlotStrip"), [" 15mp"], "only spell efficiency changes the cost")

        let inventory = texts(items(of: "inventoryPanel", state: perkState(perks: [.spellEfficiency], wand: wand,
                                                                          secondary: secondary, inventory: true)))
        XCTAssertTrue(inventory.contains(">1 Blood Boil 12mp"), "wand 1 shows the effective cost: \(inventory)")
        XCTAssertTrue(inventory.contains(" 2 Double Cast"), "a free spell shows no cost: \(inventory)")
        XCTAssertTrue(inventory.contains(" 2 Blood Boil 12mp"), "wand 2 shows the effective cost: \(inventory)")
        XCTAssertFalse(inventory.contains { $0.contains("15mp") }, "\(inventory)")
        let plain = texts(items(of: "inventoryPanel", state: perkState(perks: [], wand: wand, secondary: secondary,
                                                                   inventory: true)))
        XCTAssertTrue(plain.contains(">1 Blood Boil 15mp"), "\(plain)")
        XCTAssertTrue(plain.contains(" 2 Blood Boil 15mp"), "\(plain)")
    }

    /// The inventory's two wand header rows for wands with these recharges,
    /// cast delays 4 and 7.
    private func inventoryHeaders(perks: Set<PerkType>, recharge: Int, secondaryRecharge: Int) -> [String] {
        let wand = Wand(slots: [nil, nil], capacity: 2, castDelayTicks: 4, rechargeTimeTicks: recharge)
        let secondary = Wand(slots: [nil, nil], capacity: 2, castDelayTicks: 7, rechargeTimeTicks: secondaryRecharge)
        let state = perkState(perks: perks, wand: wand, secondary: secondary, inventory: true)
        return texts(items(of: "inventoryPanel", state: state)).filter { $0.hasPrefix("WAND ") }
    }

    /// Quick hands takes a quarter off each wand's recharge, rounded up (22
    /// becomes 17, 20 becomes 15); cast delay is unchanged.
    func testInventoryHeadersShowTheEffectiveRecharge() {
        XCTAssertEqual(inventoryHeaders(perks: [.quickHands], recharge: 22, secondaryRecharge: 20),
                       ["WAND 1  Cap 2  Delay 4  Recharge 17  Mana 255",
                        "WAND 2  Cap 2  Delay 7  Recharge 15  Mana 255"])
        XCTAssertEqual(inventoryHeaders(perks: [.quickHands], recharge: 3, secondaryRecharge: 0),
                       ["WAND 1  Cap 2  Delay 4  Recharge 3  Mana 255",
                        "WAND 2  Cap 2  Delay 7  Recharge 0  Mana 255"])
    }

    func testInventoryHeadersKeepTheBaseRechargeWithoutQuickHands() {
        let base = ["WAND 1  Cap 2  Delay 4  Recharge 22  Mana 255",
                    "WAND 2  Cap 2  Delay 7  Recharge 20  Mana 255"]
        XCTAssertEqual(inventoryHeaders(perks: [], recharge: 22, secondaryRecharge: 20), base)
        XCTAssertEqual(inventoryHeaders(perks: [.spellEfficiency], recharge: 22, secondaryRecharge: 20), base)
    }

    /// After the perk is picked, the panel's number is the one the live wand
    /// recharges for.
    func testInventoryRechargeMatchesTheLiveWandAfterThePick() throws {
        var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        XCTAssertTrue(run.selectPerk(.quickHands))
        let wand = run.wands[0]
        var controller = WandController(
            wand: wand,
            manaPool: ManaPool(maximum: wand.manaMax, regenerationPerTick: wand.manaRegenPerTick,
                               startingMana: wand.manaMax),
            seed: run.seed,
            wandIndex: 0
        )
        controller.perkValues = run.wandPerkValues
        XCTAssertEqual(controller.tryStartCast(), .started)
        var recharge: Int?
        for _ in 0..<200 where recharge == nil {
            _ = controller.tick()
            if case .recharging(let remaining) = controller.castState { recharge = remaining }
        }
        let live = try XCTUnwrap(recharge, "the cast sequence never reached recharge")

        let state = perkState(perks: run.activePerks, wand: wand, secondary: run.wands[1], inventory: true)
        let header = try XCTUnwrap(texts(items(of: "inventoryPanel", state: state)).first { $0.hasPrefix("WAND 1 ") })
        let words = header.split(separator: " ")
        let label = try XCTUnwrap(words.firstIndex(of: "Recharge"), header)
        let shown = try XCTUnwrap(Int(words[label + 1]), header)
        XCTAssertEqual(shown, live, header)
        XCTAssertNotEqual(shown, wand.rechargeTimeTicks, header)
    }

    func testWandSlotStripEmptySlotsDashed() {
        let s = state(width: 800, height: 450, outcome: .playing)
        let items = items(of: "wandSlotStrip", state: s)
        // The selected slot (1) is empty: the name column shows "-" in dim color
        let dashTexts = items.compactMap { item -> (String, DisplayColor)? in
            if case .text(_, let runs, _) = item {
                for run in runs where run.text == "-" {
                    return (run.text, run.color)
                }
            }
            return nil
        }
        XCTAssertEqual(dashTexts.count, 1, "the selected empty slot shows one dash")
        XCTAssertTrue(dashTexts.allSatisfy { $0.1 == HUDPanelStyle.dim }, "dash uses dim color")
    }

    func testWandSlotStripNamesOnlyTheSelectedSlot() {
        let wand = Wand(slots: [Spell(blueprint: .placeholder), Spell(blueprint: .placeholder), nil, nil],
                        activeSlotIndex: 1)
        let s = DisplayListState(version: "0.0.0", worldKind: .cave, seed: 42, worldWidth: 1024, worldHeight: 512, position: CellPosition(x: 0, y: 0), tick: 10, outcome: .playing, health: 2, maxHealth: 3, energy: 90, maxEnergy: 180, flaskContents: [.water: 3], flaskCapacity: 10, selectedMaterial: .sand, brushRadius: 3, discoveredMaterials: [.sand], wand: wand, nextWandSlot: 0, viewportWidth: 800, viewportHeight: 450, safeAreaInsets: .zero)
        let names = items(of: "wandSlotStrip", state: s).compactMap { item -> String? in
            guard case .text(_, let runs, _) = item, !runs.contains(where: { $0.text == ">" }) else { return nil }
            return runs.map(\.text).joined()
        }
        XCTAssertEqual(names.count, 1, "names never draw on top of each other")
    }

    func testWandSlotStripActiveSlotHighlighted() {
        let s = state(width: 800, height: 450, outcome: .playing) // activeSlotIndex = 1
        let items = items(of: "wandSlotStrip", state: s)
        let highlightFills = items.filter { item in
            if case .fillRect(_, let color) = item { return color == HUDPanelStyle.selectedRow }
            return false
        }
        XCTAssertEqual(highlightFills.count, 1, "active slot has selectedRow highlight fill")
    }

    func testWandSlotStripStaysInsideCanvas() {
        for (width, height) in canvases {
            let s = state(width: width, height: height, outcome: .playing)
            let items = items(of: "wandSlotStrip", state: s)
            assertInside(items, width: width, height: height, "wandSlotStrip at \(width)x\(height)")
        }
    }

    func testWandSlotStripCapsNameWidthOnNarrowCanvas() {
        // 8 slots with long names on narrow canvas
        var slots: [Spell?] = []
        for _ in 0..<8 { slots.append(Spell(blueprint: .placeholder)) }
        let wand = Wand(slots: slots, capacity: 8)
        let s = DisplayListState(
            version: "0.0.0", worldKind: .cave, seed: 42,
            worldWidth: 1024, worldHeight: 512, position: CellPosition(x: 0, y: 0), tick: 10,
            outcome: .playing, health: 2, maxHealth: 3, energy: 90, maxEnergy: 180,
            flaskContents: [.water: 3], flaskCapacity: 10, selectedMaterial: .sand,
            brushRadius: 3, discoveredMaterials: [.sand, .water, .lava],
            wand: wand, nextWandSlot: 0,
            viewportWidth: 235, viewportHeight: 511, safeAreaInsets: .zero
        )
        let items = items(of: "wandSlotStrip", state: s)
        assertInside(items, width: 235, height: 511, "wandSlotStrip narrow canvas")
        // Frame should not exceed canvas width
        let canvas = HUDCanvas(destinationWidth: 235, destinationHeight: 511, designHeight: 511)!
        var strip = component("wandSlotStrip", in: GameUI.standard(canvas: canvas))
        var list = DisplayList(width: 235, height: 511)
        strip.renderScaled(into: &list, state: s, provider: ScaledFrameProvider(scale: 1, outerPadding: 8, fontSize: 12, lineHeight: 14))
        XCTAssertLessThanOrEqual(strip.frame.origin.x + strip.frame.size.width, 235, "frame stays within canvas")
    }

    func testWandSlotStripSitsBelowHudBar() {
        let s = state(width: 800, height: 450, outcome: .playing)
        let canvas = HUDCanvas(destinationWidth: 800, destinationHeight: 450, designHeight: 450)!
        var bar = HudBar()
        var barList = DisplayList(width: 800, height: 450)
        bar.renderScaled(into: &barList, state: s, provider: ScaledFrameProvider(scale: 1, outerPadding: 8, fontSize: 12, lineHeight: 14))
        var strip = component("wandSlotStrip", in: GameUI.standard(canvas: canvas))
        var stripList = DisplayList(width: 800, height: 450)
        strip.renderScaled(into: &stripList, state: s, provider: ScaledFrameProvider(scale: 1, outerPadding: 8, fontSize: 12, lineHeight: 14))
        let sBarGap = 8 // logical
        let expectedY = bar.frame.origin.y + bar.frame.size.height + sBarGap
        XCTAssertEqual(strip.frame.origin.y, expectedY, "strip sits below HudBar with gap")
    }

    func testWandSlotStripHiddenWhenRunEnded() {
        let s = state(width: 800, height: 450, outcome: .died)
        let items = items(of: "wandSlotStrip", state: s)
        XCTAssertTrue(items.isEmpty, "wandSlotStrip draws nothing when run ended")
    }

    func testWandSlotStripHiddenWhileAWandPanelIsOpen() {
        let inventory = state(width: 800, height: 450, inventory: true, outcome: .playing)
        XCTAssertTrue(items(of: "wandSlotStrip", state: inventory).isEmpty)
        let wandEdit = state(width: 800, height: 450, outcome: .playing, wandEdit: true)
        XCTAssertTrue(items(of: "wandSlotStrip", state: wandEdit).isEmpty)
    }

    func testWandSlotStripVisibleInHeadlessComposite() {
        let s = state(width: 800, height: 450, outcome: .playing)
        let canvas = HUDCanvas(destinationWidth: 800, destinationHeight: 450, designHeight: 450)!
        var ui = GameUI.standard(canvas: canvas)
        let list = ui.displayList(state: s)
        guard let strip = ui.children.first(where: { $0.id == "wandSlotStrip" }) else {
            return XCTFail("wandSlotStrip not in tree")
        }
        // Rasterize and check non-zero alpha in strip's frame
        let frame = [UInt8](repeating: 0, count: 800 * 450 * 4)
        let overlay = DisplayListRaster.overlay(list)
        let stripFrame = strip.frame.rect
        var hasContent = false
        for y in stripFrame.y..<stripFrame.y + stripFrame.height {
            for x in stripFrame.x..<stripFrame.x + stripFrame.width {
                let idx = (y * 800 + x) * 4 + 3
                if idx < frame.count && overlay[idx] > 0 {
                    hasContent = true
                    break
                }
            }
            if hasContent { break }
        }
        XCTAssertTrue(hasContent, "wandSlotStrip renders visible pixels in composite")
    }

    func testWandSlotStripUpdatesWhenWandEdited() {
        let wand1 = Wand(slots: [Spell(blueprint: .placeholder), nil, nil, nil], activeSlotIndex: 0)
        let wand2 = Wand(slots: [nil, Spell(blueprint: .placeholder), nil, nil], activeSlotIndex: 1)
        let s1 = DisplayListState(version: "0.0.0", worldKind: .cave, seed: 42, worldWidth: 1024, worldHeight: 512, position: CellPosition(x: 0, y: 0), tick: 10, outcome: .playing, health: 2, maxHealth: 3, energy: 90, maxEnergy: 180, flaskContents: [.water: 3], flaskCapacity: 10, selectedMaterial: .sand, brushRadius: 3, discoveredMaterials: [.sand, .water, .lava], wand: wand1, nextWandSlot: 0, viewportWidth: 800, viewportHeight: 450, safeAreaInsets: .zero)
        let s2 = DisplayListState(version: "0.0.0", worldKind: .cave, seed: 42, worldWidth: 1024, worldHeight: 512, position: CellPosition(x: 0, y: 0), tick: 10, outcome: .playing, health: 2, maxHealth: 3, energy: 90, maxEnergy: 180, flaskContents: [.water: 3], flaskCapacity: 10, selectedMaterial: .sand, brushRadius: 3, discoveredMaterials: [.sand, .water, .lava], wand: wand2, nextWandSlot: 0, viewportWidth: 800, viewportHeight: 450, safeAreaInsets: .zero)
        let items1 = items(of: "wandSlotStrip", state: s1)
        let items2 = items(of: "wandSlotStrip", state: s2)
        XCTAssertNotEqual(items1.map { "\($0)" }.joined(), items2.map { "\($0)" }.joined(), "different wands produce different display lists")
    }

    func testWandSlotStripUpdatesWhenSlotCycles() {
        let wand = Wand(slots: [Spell(blueprint: .placeholder), nil, Spell(blueprint: .placeholder), nil], activeSlotIndex: 0)
        let s1 = DisplayListState(version: "0.0.0", worldKind: .cave, seed: 42, worldWidth: 1024, worldHeight: 512, position: CellPosition(x: 0, y: 0), tick: 10, outcome: .playing, health: 2, maxHealth: 3, energy: 90, maxEnergy: 180, flaskContents: [.water: 3], flaskCapacity: 10, selectedMaterial: .sand, brushRadius: 3, discoveredMaterials: [.sand, .water, .lava], wand: wand, nextWandSlot: 0, viewportWidth: 800, viewportHeight: 450, safeAreaInsets: .zero)
        let s2 = DisplayListState(version: "0.0.0", worldKind: .cave, seed: 42, worldWidth: 1024, worldHeight: 512, position: CellPosition(x: 0, y: 0), tick: 10, outcome: .playing, health: 2, maxHealth: 3, energy: 90, maxEnergy: 180, flaskContents: [.water: 3], flaskCapacity: 10, selectedMaterial: .sand, brushRadius: 3, discoveredMaterials: [.sand, .water, .lava], wand: wand, nextWandSlot: 2, viewportWidth: 800, viewportHeight: 450, safeAreaInsets: .zero)
        let items1 = items(of: "wandSlotStrip", state: s1)
        let items2 = items(of: "wandSlotStrip", state: s2)
        // Next-slot marker should move: find the ">" text item and check its X position
        let marker1X = items1.compactMap { item -> Int? in
            if case .text(let rect, let runs, _) = item,
               runs.contains(where: { $0.text == ">" }) { return rect.x }
            return nil
        }.first
        let marker2X = items2.compactMap { item -> Int? in
            if case .text(let rect, let runs, _) = item,
               runs.contains(where: { $0.text == ">" }) { return rect.x }
            return nil
        }.first
        XCTAssertNotNil(marker1X, "marker exists for nextWandSlot=0")
        XCTAssertNotNil(marker2X, "marker exists for nextWandSlot=2")
        XCTAssertNotEqual(marker1X, marker2X, "next-slot marker X position moves when nextWandSlot changes")
    }

    func testWandSlotStripNoHitRegions() {
        let s = state(width: 800, height: 450, outcome: .playing)
        let items = items(of: "wandSlotStrip", state: s)
        let hitRegions = items.filter { $0.actionTag != nil }
        XCTAssertTrue(hitRegions.isEmpty, "wandSlotStrip has no hit regions")
    }

    func testWandSlotStripCapacity1() {
        // With a spell, name column is shown: cell + 2*hPad + labelGap + nameWidth
        let wand = Wand(slots: [Spell(blueprint: .placeholder)], capacity: 1)
        let s = DisplayListState(version: "0.0.0", worldKind: .cave, seed: 42, worldWidth: 1024, worldHeight: 512, position: CellPosition(x: 0, y: 0), tick: 10, outcome: .playing, health: 2, maxHealth: 3, energy: 90, maxEnergy: 180, flaskContents: [.water: 3], flaskCapacity: 10, selectedMaterial: .sand, brushRadius: 3, discoveredMaterials: [.sand, .water, .lava], wand: wand, nextWandSlot: 0, viewportWidth: 800, viewportHeight: 450, safeAreaInsets: .zero)
        let items = items(of: "wandSlotStrip", state: s)
        XCTAssertFalse(items.isEmpty, "capacity 1 renders")
        let canvas = HUDCanvas(destinationWidth: 800, destinationHeight: 450, designHeight: 450)!
        var strip = component("wandSlotStrip", in: GameUI.standard(canvas: canvas))
        var list = DisplayList(width: 800, height: 450)
        strip.renderScaled(into: &list, state: s, provider: ScaledFrameProvider(scale: 1, outerPadding: 8, fontSize: 12, lineHeight: 14))
        // cellSize(18) + 2*hPad(12) + labelGap(6) + nameWidth("Placeholder")
        XCTAssertGreaterThan(strip.frame.size.width, 18 + 12, "frame includes cell and padding")
        XCTAssertLessThanOrEqual(strip.frame.size.width, 800, "fits in canvas")
    }

    func testWandSlotStripCapacity8() {
        var slots: [Spell?] = []
        for _ in 0..<8 { slots.append(Spell(blueprint: .placeholder)) }
        let wand = Wand(slots: slots, capacity: 8)
        let s = DisplayListState(version: "0.0.0", worldKind: .cave, seed: 42, worldWidth: 1024, worldHeight: 512, position: CellPosition(x: 0, y: 0), tick: 10, outcome: .playing, health: 2, maxHealth: 3, energy: 90, maxEnergy: 180, flaskContents: [.water: 3], flaskCapacity: 10, selectedMaterial: .sand, brushRadius: 3, discoveredMaterials: [.sand, .water, .lava], wand: wand, nextWandSlot: 0, viewportWidth: 800, viewportHeight: 450, safeAreaInsets: .zero)
        let items = items(of: "wandSlotStrip", state: s)
        XCTAssertFalse(items.isEmpty, "capacity 8 renders")
        let canvas = HUDCanvas(destinationWidth: 800, destinationHeight: 450, designHeight: 450)!
        var strip = component("wandSlotStrip", in: GameUI.standard(canvas: canvas))
        var list = DisplayList(width: 800, height: 450)
        strip.renderScaled(into: &list, state: s, provider: ScaledFrameProvider(scale: 1, outerPadding: 8, fontSize: 12, lineHeight: 14))
        // 8 cells * 18 + 7 gaps * 2 + 2*hPad (12) + labelGap (6) + nameWidth (~12)
        XCTAssertLessThanOrEqual(strip.frame.size.width, 800, "capacity 8 fits in canvas")
    }

    func testWandSlotStripWithSecondaryWandIgnored() {
        let wand = Wand(slots: [Spell(blueprint: .placeholder), nil, nil, nil], activeSlotIndex: 0)
        let secondary = Wand(slots: [nil, Spell(blueprint: .placeholder), nil, nil], activeSlotIndex: 1)
        let s = DisplayListState(version: "0.0.0", worldKind: .cave, seed: 42, worldWidth: 1024, worldHeight: 512, position: CellPosition(x: 0, y: 0), tick: 10, outcome: .playing, health: 2, maxHealth: 3, energy: 90, maxEnergy: 180, flaskContents: [.water: 3], flaskCapacity: 10, selectedMaterial: .sand, brushRadius: 3, discoveredMaterials: [.sand, .water, .lava], wand: wand, nextWandSlot: 0, secondaryWand: secondary, viewportWidth: 800, viewportHeight: 450, safeAreaInsets: .zero)
        let items = items(of: "wandSlotStrip", state: s)
        let texts = items.compactMap { item -> String? in
            if case .text(_, let runs, _) = item { return runs.map(\.text).joined() }
            return nil
        }
        let joined = texts.joined(separator: " ")
        // Should only show primary wand's spell (slot 0), not secondary
        XCTAssertTrue(joined.contains("Test"), "primary wand spell shown")
        // The secondary wand has spell in slot 1, but strip only shows primary
    }

    func testWandSlotStripSafeAreaInsets() {
        let insets = HUDInsets(top: 20, left: 10, bottom: 15, right: 10)
        let s = state(width: 800, height: 450, outcome: .playing, safeAreaInsets: insets)
        let canvas = HUDCanvas(destinationWidth: 800, destinationHeight: 450, designHeight: 450)!
        var strip = component("wandSlotStrip", in: GameUI.standard(canvas: canvas))
        var list = DisplayList(width: 800, height: 450)
        strip.renderScaled(into: &list, state: s, provider: ScaledFrameProvider(scale: 1, outerPadding: 8, fontSize: 12, lineHeight: 14))
        XCTAssertEqual(strip.frame.origin.x, 10, "strip respects left safe inset")
    }

    func testWandSlotStripTouchControlsNoOverlap() {
        let insets = HUDInsets(top: 20, left: 0, bottom: 20, right: 0)
        let s = state(width: 800, height: 450, outcome: .playing, touchControls: true, safeAreaInsets: insets)
        let stripItems = items(of: "wandSlotStrip", state: s)
        let touchItems = items(of: "touchControls", state: s)
        let stripRects = stripItems.compactMap { item -> DisplayRect? in
            if case .fillRect(let rect, _) = item { return rect }
            if case .strokeRect(let rect, _, _) = item { return rect }
            if case .text(let rect, _, _) = item { return rect }
            if case .roundRect(let rect, _, _) = item { return rect }
            return nil
        }
        let touchRects = touchItems.compactMap { item -> DisplayRect? in
            if case .hitRegion(let rect, _) = item { return rect }
            return nil
        }
        for sRect in stripRects {
            for tRect in touchRects {
                XCTAssertFalse(overlaps(sRect, tRect), "wandSlotStrip overlaps touchControls at \(sRect) vs \(tRect)")
            }
        }
    }

}
