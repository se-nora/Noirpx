import XCTest
@testable import GamePresentation
import SimulationCore

/// Pins the sanctuary panel: it is offered only while the player is playing in
/// a sanctuary with nothing open over the game, its rows and keys reach the
/// shop and the way out, and it keeps clear of the rest of the HUD.
final class SanctuaryPanelLayoutTests: XCTestCase {

    private struct Screen {
        let name: String
        let canvas: HUDCanvas
        /// 44 points in canvas pixels, as the app publishes it.
        let minimumTouchTarget: Int
    }

    /// The macOS default window (as `UICatalog.canvas()` builds it: the 1:1
    /// canvas of the window's HUD canvas) and iPhone SE portrait, both at 2x.
    private func screens() throws -> [Screen] {
        let window = try XCTUnwrap(HUDCanvas(destinationWidth: 2686, destinationHeight: 1534))
        let mac = try XCTUnwrap(HUDCanvas(destinationWidth: window.width, destinationHeight: window.height))
        let phone = try XCTUnwrap(HUDCanvas(destinationWidth: 750, destinationHeight: 1334))
        func touchTarget(_ pixelScale: Int) -> Int { Int((88.0 / Double(pixelScale)).rounded(.up)) }
        return [
            Screen(name: "macOS", canvas: mac, minimumTouchTarget: touchTarget(window.pixelScale)),
            Screen(name: "iPhone SE portrait", canvas: phone, minimumTouchTarget: touchTarget(phone.pixelScale)),
        ]
    }

    /// The five longest spell names the shop can offer.
    private let longestBlueprints = Array(RecipeRegistry.blueprintById.values
        .sorted { $0.name.count != $1.name.count ? $0.name.count > $1.name.count : $0.id < $1.id }
        .prefix(5))

    /// Five spells priced 10 to 50 and a wand for 60.
    private var fullShop: SanctuaryShopInventory {
        let spells = longestBlueprints.enumerated().map { index, blueprint in
            SanctuaryShopOffer(id: SanctuaryShopOffer.spellId(blueprintId: blueprint.id),
                               item: .spell(Spell(blueprint: blueprint)), price: (index + 1) * 10)
        }
        return SanctuaryShopInventory(
            offers: spells + [SanctuaryShopOffer(id: "wand:0", item: .wand(Wand()), price: 60)],
            generationSeed: 42)
    }

    private let fullShopTags: [DisplayActionTag] =
        (0..<6).map(DisplayActionTag.buySanctuaryOffer) + [.openWandAssembly, .enterWandEdit, .exitSanctuary]

    /// The widest shop a visit can hold (13 offers, gold 10 000 pays for all):
    /// the five longest spell names, three five-slot wands, two full flasks and
    /// the three perks with the longest titles.
    private var worstCaseShop: SanctuaryShopInventory {
        let spells = longestBlueprints.map {
            SanctuaryShopOffer(id: SanctuaryShopOffer.spellId(blueprintId: $0.id),
                               item: .spell(Spell(blueprint: $0)), price: 100)
        }
        let wands = (0..<3).map {
            SanctuaryShopOffer(id: SanctuaryShopOffer.wandId(ordinal: $0),
                               item: .wand(Wand(slots: [nil, nil, nil, nil, nil], capacity: 5)), price: 200)
        }
        let flasks = [Material.water, .blood].enumerated().map { index, material in
            SanctuaryShopOffer(id: SanctuaryShopOffer.flaskFillId(ordinal: index),
                               item: .flaskFill(FlaskFill(material: material, cells: 16)), price: 100)
        }
        let longestPerks = PerkType.allCases.filter { $0 != .craftAnywhere }
            .sorted { PerkText.name($0).count > PerkText.name($1).count }
            .prefix(3)
        let perks = longestPerks.map {
            SanctuaryShopOffer(id: SanctuaryShopOffer.perkId($0), item: .perk($0), price: 300)
        }
        return SanctuaryShopInventory(offers: spells + wands + flasks + perks, generationSeed: 42)
    }

    private let keys: [SanctuaryPanelKey] = [.continueRun, .editWand, .assembleWand] + (0..<6).map { .buy(row: $0) }

    private let longHoverLabel = String(repeating: "Molten obsidian slag ", count: 8)
    private let provider = ScaledFrameProvider(scale: 1, outerPadding: 8, fontSize: 12, lineHeight: 14)

    private func state(_ screen: Screen,
                       shop: SanctuaryShopInventory? = nil,
                       perkChoice: SanctuaryPerkChoice = .empty,
                       runGold: Int = 1000,
                       sanctuaryState: SanctuaryState? = nil,
                       outcome: DisplayOutcome = .playing,
                       titleScreen: Bool = false,
                       pauseOpen: Bool = false,
                       settingsOpen: Bool = false,
                       slotPicker: SlotPickerMode? = nil,
                       slotConfirmation: SlotConfirmation? = nil,
                       worldMapOpen: Bool = false,
                       inventoryOpen: Bool = false,
                       materialPickerOpen: Bool = false,
                       debugPanelOpen: Bool = false,
                       wandEditMode: Bool = false,
                       showCraftingGrid: Bool = false,
                       craftingAllowed: Bool = false,
                       sandboxPlayback: SandboxPlaybackDisplay? = nil,
                       touchControls: Bool = false,
                       safeAreaInsets: HUDInsets = .zero,
                       hoverLabel: String? = nil,
                       wand carried: Wand? = nil) -> DisplayListState {
        let wand = carried ?? Wand(slots: [Spell(blueprint: .placeholder), nil, nil, nil], activeSlotIndex: 0)
        let sanctuary = SanctuaryState.inSanctuary(SanctuaryVisit(
            level: 1, shopInventory: shop ?? fullShop, enteredAtTick: 10, perkChoice: perkChoice))
        return DisplayListState(
            version: "0.0.0",
            worldKind: .cave,
            seed: 42,
            worldWidth: 1024,
            worldHeight: 512,
            tick: 10,
            outcome: outcome,
            health: 2,
            maxHealth: 3,
            runGold: runGold,
            flaskContents: [.water: 3],
            flaskCapacity: 10,
            selectedMaterial: .sand,
            wand: wand,
            nextWandSlot: 0,
            showCraftingGrid: showCraftingGrid,
            craftingAllowed: craftingAllowed,
            worldMapOpen: worldMapOpen,
            inventoryOpen: inventoryOpen,
            materialPickerOpen: materialPickerOpen,
            debugPanelOpen: debugPanelOpen,
            hoverLabel: hoverLabel,
            touchControls: touchControls,
            minimumTouchTarget: screen.minimumTouchTarget,
            sanctuaryState: sanctuaryState ?? sanctuary,
            wandEditMode: wandEditMode,
            wandEditBuffer: wandEditMode ? wand.slots : [],
            pauseOpen: pauseOpen,
            titleScreen: titleScreen,
            slotPicker: slotPicker,
            slotConfirmation: slotConfirmation,
            settingsOpen: settingsOpen,
            viewportWidth: screen.canvas.width,
            viewportHeight: screen.canvas.height,
            safeAreaInsets: safeAreaInsets,
            sandboxPlayback: sandboxPlayback)
    }

    /// The panel drawn alone.
    private func panel(_ state: DisplayListState) -> (component: SanctuaryPanelComponent, items: [DisplayItem]) {
        var component = SanctuaryPanelComponent()
        var list = DisplayList(width: state.viewportWidth, height: state.viewportHeight)
        component.renderScaled(into: &list, state: state, provider: provider)
        return (component, list.items)
    }

    private func hitRegions(_ items: [DisplayItem]) -> [(rect: DisplayRect, tag: DisplayActionTag)] {
        items.compactMap {
            if case .hitRegion(let rect, let tag) = $0 { return (rect, tag) }
            return nil
        }
    }

    /// The regions only the panel emits (its backing's `.hudPanel` is shared).
    private func actionRegions(_ items: [DisplayItem]) -> [(rect: DisplayRect, tag: DisplayActionTag)] {
        hitRegions(items).filter { fullShopTags.contains($0.tag) }
    }

    private func texts(_ items: [DisplayItem]) -> [(text: String, rect: DisplayRect, color: DisplayColor)] {
        items.compactMap {
            if case .text(let rect, let runs, _) = $0, let run = runs.first { return (run.text, rect, run.color) }
            return nil
        }
    }

    /// No panel item or key in `hidden`, and clicks where the rows and buttons
    /// would be neither buy nor leave.
    private func assertHidden(_ message: String,
                              file: StaticString = #filePath, line: UInt = #line,
                              _ hidden: (Screen) -> DisplayListState) throws {
        for screen in try screens() {
            var ui = GameUI.standard(canvas: screen.canvas)
            let shown = actionRegions(ui.displayList(state: state(screen)).items)
            XCTAssertEqual(shown.map(\.tag), fullShopTags, screen.name, file: file, line: line)

            let hiddenState = hidden(screen)
            XCTAssertEqual(panel(hiddenState).items, [], "\(screen.name): \(message)", file: file, line: line)
            XCTAssertEqual(actionRegions(ui.displayList(state: hiddenState).items).map(\.tag), [],
                           "\(screen.name): \(message)", file: file, line: line)
            for region in shown {
                let hit = ui.hitTest(x: region.rect.x + region.rect.width / 2,
                                     y: region.rect.y + region.rect.height / 2)
                XCTAssertFalse(hit.map(fullShopTags.contains) ?? false,
                               "\(screen.name): \(message)", file: file, line: line)
            }
            for key in keys {
                XCTAssertNil(SanctuaryPanelComponent.actionTag(for: key, state: hiddenState),
                             "\(screen.name): \(message) \(key)", file: file, line: line)
            }
        }
    }

    func testRowsAndButtonsAreClickableWhilePlayingInTheSanctuary() throws {
        for screen in try screens() {
            var ui = GameUI.standard(canvas: screen.canvas)
            let regions = actionRegions(ui.displayList(state: state(screen)).items)
            XCTAssertEqual(regions.map(\.tag), fullShopTags, screen.name)
            for region in regions {
                XCTAssertEqual(ui.hitTest(x: region.rect.x + region.rect.width / 2,
                                          y: region.rect.y + region.rect.height / 2), region.tag, screen.name)
            }
        }
    }

    func testPanelHiddenOutsideTheSanctuary() throws {
        try assertHidden("not in sanctuary") { state($0, sanctuaryState: .notInSanctuary) }
    }

    func testPanelHiddenOnTitleScreen() throws {
        try assertHidden("title screen") { state($0, titleScreen: true) }
    }

    func testPanelHiddenAfterDeath() throws {
        try assertHidden("died") { state($0, outcome: .died) }
    }

    func testPanelHiddenDuringSandboxPlayback() throws {
        try assertHidden("sandbox playback") {
            state($0, sandboxPlayback: SandboxPlaybackDisplay(title: "Scenario"))
        }
    }

    func testPanelHiddenWhilePauseMenusAreOpen() throws {
        try assertHidden("pause") { state($0, pauseOpen: true) }
        try assertHidden("save slot picker") { state($0, pauseOpen: true, slotPicker: .save) }
        try assertHidden("slot confirmation") {
            state($0, slotConfirmation: SlotConfirmation(kind: .overwrite, slot: 1))
        }
        try assertHidden("settings") { state($0, settingsOpen: true) }
    }

    func testPanelHiddenWhilePanelsCoverTheGame() throws {
        try assertHidden("world map") { state($0, worldMapOpen: true) }
        try assertHidden("inventory") { state($0, inventoryOpen: true) }
        try assertHidden("material picker") { state($0, materialPickerOpen: true) }
    }

    func testPanelHidesForWandEditAndReturnsAfterIt() throws {
        try assertHidden("wand edit") { state($0, wandEditMode: true) }
        for screen in try screens() {
            var ui = GameUI.standard(canvas: screen.canvas)
            _ = ui.displayList(state: state(screen, wandEditMode: true))
            let list = ui.displayList(state: state(screen, wandEditMode: false))
            XCTAssertEqual(actionRegions(list.items).map(\.tag), fullShopTags, screen.name)
        }
    }

    func testPanelHiddenWhileDebugPanelOpen() throws {
        try assertHidden("debug panel") { state($0, debugPanelOpen: true) }
    }

    func testPanelHiddenWhileCraftingOpen() throws {
        try assertHidden("crafting") { state($0, showCraftingGrid: true, craftingAllowed: true) }
    }

    func testPanelStaysWhenCraftingIsNotAllowed() throws {
        for screen in try screens() {
            var ui = GameUI.standard(canvas: screen.canvas)
            let list = ui.displayList(state: state(screen, showCraftingGrid: true, craftingAllowed: false))
            XCTAssertEqual(actionRegions(list.items).map(\.tag), fullShopTags, screen.name)
        }
    }

    func testRowsListSpellsThenTheWandWithAffordability() {
        let rows = SanctuaryPanelComponent.rows(inventory: fullShop, gold: 30)
        XCTAssertEqual(rows.map(\.title), longestBlueprints.map(\.name) + ["Wand (\(Wand().capacity) slots)"])
        XCTAssertEqual(rows.map(\.price), [10, 20, 30, 40, 50, 60])
        XCTAssertEqual(rows.map(\.affordable), [true, true, true, false, false, false])
        XCTAssertEqual(rows.map(\.tag), Array(fullShopTags.prefix(6)))
        XCTAssertEqual(rows.map(\.key), (0..<6).map { .buy(row: $0) })
    }

    func testRowsPastTheBuyKeysHaveNoKey() {
        var shop = fullShop
        shop.offers += shop.offers.prefix(2)
        let rows = SanctuaryPanelComponent.rows(inventory: shop, gold: 1000)
        XCTAssertEqual(rows.count, 8)
        XCTAssertEqual(rows.map { $0.key != nil }, [true, true, true, true, true, true, false, false])
        XCTAssertEqual(rows.last?.tag, .buySanctuaryOffer(7))
    }

    func testUnaffordableRowsAreDimAndCannotBeClicked() throws {
        for screen in try screens() {
            let drawn = panel(state(screen, runGold: 30))
            XCTAssertEqual(actionRegions(drawn.items).map(\.tag),
                           [.buySanctuaryOffer(0), .buySanctuaryOffer(1), .buySanctuaryOffer(2),
                            .openWandAssembly, .enterWandEdit, .exitSanctuary], screen.name)
            let colors = Dictionary(texts(drawn.items).map { ($0.text, $0.color) }, uniquingKeysWith: { first, _ in first })
            XCTAssertEqual(colors["30 gold"], HUDPanelStyle.text, screen.name)
            XCTAssertEqual(colors["40 gold"], HUDPanelStyle.dim, screen.name)
            XCTAssertEqual(colors["60 gold"], HUDPanelStyle.dim, screen.name)
        }
    }

    func testEmptyShopSaysSoldOutAndKeepsTheButtons() throws {
        let empty = SanctuaryShopInventory(offers: [], generationSeed: 42)
        for screen in try screens() {
            let drawn = panel(state(screen, shop: empty))
            XCTAssertTrue(texts(drawn.items).contains { $0.text == "Sold out" && $0.color == HUDPanelStyle.dim },
                          screen.name)
            XCTAssertEqual(actionRegions(drawn.items).map(\.tag),
                           [.openWandAssembly, .enterWandEdit, .exitSanctuary], screen.name)
        }
    }

    func testKeyHintsAreNamedOnlyWithoutTouchControls() throws {
        for screen in try screens() {
            let keyboard = texts(panel(state(screen)).items).map(\.text)
            XCTAssertTrue(keyboard.contains("[G] \(longestBlueprints[0].name)"), screen.name)
            XCTAssertTrue(keyboard.contains("[P] Assemble Wand"), screen.name)
            XCTAssertTrue(keyboard.contains("[E] Edit Wand"), screen.name)
            XCTAssertTrue(keyboard.contains("[Return] Continue"), screen.name)
            let touch = texts(panel(state(screen, touchControls: true)).items).map(\.text)
            XCTAssertTrue(touch.contains(longestBlueprints[0].name), screen.name)
            XCTAssertTrue(touch.contains("Assemble Wand"), screen.name)
            XCTAssertTrue(touch.contains("Edit Wand"), screen.name)
            XCTAssertTrue(touch.contains("Continue"), screen.name)
        }
    }

    func testATitleTooWideForTheScreenIsCutShortOfItsPrice() throws {
        let footprint = SpellFootprint(id: "long", cells: [
            SpellFootprintCell(offset: CellPosition(x: 0, y: 0), material: .fire, isPrimary: true)
        ])
        let blueprint = ProjectileBlueprint(id: "long", name: String(repeating: "x", count: 200),
                                            primaryMaterial: .fire, footprint: footprint)
        let long = SanctuaryShopInventory(
            offers: [SanctuaryShopOffer(id: "spell:long", item: .spell(Spell(blueprint: blueprint)), price: 5)],
            generationSeed: 42)
        for screen in try screens() {
            let drawn = texts(panel(state(screen, shop: long)).items)
            let title = try XCTUnwrap(drawn.first { $0.text.hasPrefix("[G] x") }, screen.name)
            let price = try XCTUnwrap(drawn.first { $0.text == "5 gold" }, screen.name)
            XCTAssertTrue(title.text.hasSuffix(".."), screen.name)
            XCTAssertLessThan(title.rect.x + title.rect.width, price.rect.x, screen.name)
        }
    }

    func testActionTagForEachKey() throws {
        let screen = try XCTUnwrap(screens().first)
        func tag(_ key: SanctuaryPanelKey, gold: Int, shop: SanctuaryShopInventory? = nil) -> DisplayActionTag? {
            SanctuaryPanelComponent.actionTag(for: key, state: state(screen, shop: shop, runGold: gold))
        }
        XCTAssertEqual(keys.map { tag($0, gold: 1000) },
                       [.exitSanctuary, .enterWandEdit, .openWandAssembly] + (0..<6).map(DisplayActionTag.buySanctuaryOffer))
        XCTAssertEqual(keys.map { tag($0, gold: 30) },
                       [.exitSanctuary, .enterWandEdit, .openWandAssembly, .buySanctuaryOffer(0),
                        .buySanctuaryOffer(1), .buySanctuaryOffer(2), nil, nil, nil])
        var oneSpell = fullShop
        oneSpell.offers = Array(oneSpell.offers.prefix(1))
        XCTAssertNil(tag(.buy(row: 1), gold: 1000, shop: oneSpell))
    }

    func testPanelKeysFromCharacters() {
        let characters: [Character] = ["\r", "e", "p", "g", "h", "j", "k", "l", "u"]
        XCTAssertEqual(characters.map { SanctuaryPanelKey(character: $0) }, keys)
        XCTAssertEqual(keys.map(\.label), ["Return", "E", "P", "G", "H", "J", "K", "L", "U"])
        XCTAssertEqual(["y", "i", "o"].map { SanctuaryPanelKey(character: $0) },
                       [.takePerk(row: 0), .takePerk(row: 1), .takePerk(row: 2)])
        XCTAssertEqual((0..<3).map { SanctuaryPanelKey.takePerk(row: $0).label }, ["Y", "I", "O"])
        for character in "0123456789wasd" {
            XCTAssertNil(SanctuaryPanelKey(character: character), "\(character)")
        }
    }

    func testPanelFitsTheCanvasClearOfTheRestOfTheHud() throws {
        for screen in try screens() {
            assertPanelClearOfTheHud(screen, insets: HUDInsets(top: 24, left: 10, bottom: 17, right: 6))
        }
    }

    /// One canvas pixel per point, so the 44 point touch target is 44 pixels.
    func testPanelFitsALandscapePhone() throws {
        let phones: [(name: String, width: Int, height: Int, insets: HUDInsets)] = [
            ("iPhone landscape", 852, 393, HUDInsets(top: 0, left: 59, bottom: 21, right: 59)),
            ("iPhone SE landscape", 667, 375, .zero),
        ]
        for phone in phones {
            let canvas = try XCTUnwrap(HUDCanvas(destinationWidth: phone.width, destinationHeight: phone.height))
            let screen = Screen(name: phone.name, canvas: canvas, minimumTouchTarget: 44)
            assertPanelClearOfTheHud(screen, insets: phone.insets)

            // Two columns, read down the left one first.
            let crowded = state(screen, touchControls: true, safeAreaInsets: phone.insets)
            let offers = actionRegions(panel(crowded).items).prefix(6).map(\.rect)
            XCTAssertEqual(offers.map(\.x), Array(repeating: offers[0].x, count: 3)
                           + Array(repeating: offers[3].x, count: 3), phone.name)
            XCTAssertLessThan(offers[0].x, offers[3].x, phone.name)
            XCTAssertEqual(offers.prefix(3).map(\.y), offers.suffix(3).map(\.y), phone.name)
        }
    }

    /// The canvases the app publishes on 3x phones in landscape, where a canvas
    /// pixel is smaller than a point, so the touch target is 64-66 pixels
    /// (`MetalRenderer.hudMinimumTouchTarget`) and the insets are the points'
    /// canvas pixels, rounded up.
    func testPanelFitsALandscapePhoneCanvasWithLargeTouchTargets() throws {
        let phones: [(name: String, drawable: (width: Int, height: Int), canvas: (width: Int, height: Int),
                      touchTarget: Int, insets: HUDInsets)] = [
            // 852x393 points; insets 59 left/right, 21 bottom.
            ("iPhone landscape 3x", (2556, 1179), (1278, 589), 66, HUDInsets(left: 89, bottom: 32, right: 89)),
            // 812x375 points; insets 50 left/right, 21 bottom.
            ("iPhone mini landscape", (2340, 1080), (1170, 540), 64, HUDInsets(left: 72, bottom: 31, right: 72)),
        ]
        for phone in phones {
            let canvas = try XCTUnwrap(HUDCanvas(destinationWidth: phone.drawable.width,
                                                 destinationHeight: phone.drawable.height))
            XCTAssertEqual([canvas.width, canvas.height], [phone.canvas.width, phone.canvas.height], phone.name)
            let screen = Screen(name: phone.name, canvas: canvas, minimumTouchTarget: phone.touchTarget)
            assertPanelClearOfTheHud(screen, insets: phone.insets)
        }
    }

    /// With touch controls and a long hover label: every panel rect is inside
    /// the safe area, its texts and buttons keep apart, and it covers nothing
    /// else on the HUD.
    private func assertPanelClearOfTheHud(_ screen: Screen, insets: HUDInsets) {
        var ui = GameUI.standard(canvas: screen.canvas)
        let crowded = state(screen, touchControls: true, safeAreaInsets: insets, hoverLabel: longHoverLabel)
        let list = ui.displayList(state: crowded)
        let regions = actionRegions(list.items)
        XCTAssertEqual(regions.map(\.tag), fullShopTags, screen.name)
        for region in regions {
            XCTAssertEqual(ui.hitTest(x: region.rect.x + region.rect.width / 2,
                                      y: region.rect.y + region.rect.height / 2), region.tag, screen.name)
        }

        let drawn = panel(crowded)
        let backing = drawn.component.frame.rect
        let textRects = texts(drawn.items).map(\.rect)
        for rect in regions.map(\.rect) + textRects + [backing] {
            XCTAssertGreaterThanOrEqual(rect.x, insets.left, "\(screen.name): \(rect)")
            XCTAssertGreaterThanOrEqual(rect.y, insets.top, "\(screen.name): \(rect)")
            XCTAssertLessThanOrEqual(rect.x + rect.width, screen.canvas.width - insets.right,
                                     "\(screen.name): \(rect)")
            XCTAssertLessThanOrEqual(rect.y + rect.height, screen.canvas.height - insets.bottom,
                                     "\(screen.name): \(rect)")
        }
        let side = TouchControlsComponent.buttonSide(state: crowded, provider: provider)
        for rect in regions.map(\.rect) {
            XCTAssertGreaterThanOrEqual(rect.width, side, "\(screen.name): \(rect)")
            XCTAssertGreaterThanOrEqual(rect.height, side, "\(screen.name): \(rect)")
        }
        for rects in [regions.map(\.rect), textRects] {
            for (index, rect) in rects.enumerated() {
                for other in rects.dropFirst(index + 1) {
                    XCTAssertFalse(overlaps(rect, other), "\(screen.name): \(rect) overlaps \(other)")
                }
            }
        }

        var others: [(name: String, rect: DisplayRect)] = []
        for var component in ui.children where component.id != "sanctuaryPanel" {
            var alone = DisplayList(width: list.width, height: list.height)
            component.renderScaled(into: &alone, state: crowded, provider: provider)
            others += hitRegions(alone.items).map { ("\(component.id) \($0.tag)", $0.rect) }
            if ["hudBar", "wandSlotStrip", "hoverLabel"].contains(component.id) {
                XCTAssertGreaterThan(component.frame.rect.width * component.frame.rect.height, 0,
                                     "\(screen.name): \(component.id)")
                others.append((component.id, component.frame.rect))
            }
        }
        XCTAssertTrue(others.contains { $0.name.hasPrefix("touchControls") }, screen.name)
        for other in others {
            XCTAssertFalse(overlaps(backing, other.rect),
                           "\(screen.name): panel \(backing) overlaps \(other.name) \(other.rect)")
        }
    }

    // MARK: Clearance of the player

    private var fiveRowShop: SanctuaryShopInventory {
        var shop = fullShop
        shop.offers.remove(at: 4)
        return shop
    }

    /// A wand whose active spell has the longest name, which makes the wand
    /// slot strip as wide as it gets.
    private var longestNameWand: Wand {
        Wand(slots: [Spell(blueprint: longestBlueprints[0]), nil, nil, nil], activeSlotIndex: 0)
    }

    private func room(_ screen: Screen) -> DisplayRect {
        SanctuaryPanelComponent.playerScreenRect(width: screen.canvas.width, height: screen.canvas.height)
    }

    /// With and without touch controls and a long hover label: the panel keeps
    /// off the player's screen rect, the wand slot strip and the HUD bar, stays
    /// inside the safe area, and every row and button keeps its tag and, with
    /// touch controls, its touch size.
    private func assertPanelClearsThePlayer(_ item: ClearanceCase, shop: SanctuaryShopInventory,
                                            tags: [DisplayActionTag], wand: Wand? = nil,
                                            file: StaticString = #filePath, line: UInt = #line) {
        for touch in [true, false] {
            let name = "\(item.screen.name) touch \(touch)"
            let shown = state(item.screen, shop: shop, touchControls: touch, safeAreaInsets: item.insets,
                              hoverLabel: longHoverLabel, wand: wand)
            var ui = GameUI.standard(canvas: item.screen.canvas)
            let list = ui.displayList(state: shown)
            let regions = actionRegions(list.items)
            XCTAssertEqual(regions.map(\.tag), tags, name, file: file, line: line)

            let backing = panel(shown).component.frame.rect
            XCTAssertFalse(overlaps(backing, room(item.screen)),
                           "\(name): panel \(backing) covers the player \(room(item.screen))", file: file, line: line)
            XCTAssertGreaterThanOrEqual(backing.x, item.insets.left, name, file: file, line: line)
            XCTAssertGreaterThanOrEqual(backing.y, item.insets.top, name, file: file, line: line)
            XCTAssertLessThanOrEqual(backing.x + backing.width, item.screen.canvas.width - item.insets.right,
                                     name, file: file, line: line)
            XCTAssertLessThanOrEqual(backing.y + backing.height, item.screen.canvas.height - item.insets.bottom,
                                     name, file: file, line: line)
            if touch {
                let side = TouchControlsComponent.buttonSide(state: shown, provider: provider)
                for rect in regions.map(\.rect) {
                    XCTAssertGreaterThanOrEqual(rect.width, side, "\(name): \(rect)", file: file, line: line)
                    XCTAssertGreaterThanOrEqual(rect.height, side, "\(name): \(rect)", file: file, line: line)
                }
            }
            for var component in ui.children where ["wandSlotStrip", "hudBar"].contains(component.id) {
                var alone = DisplayList(width: list.width, height: list.height)
                component.renderScaled(into: &alone, state: shown, provider: provider)
                XCTAssertGreaterThan(component.frame.rect.width * component.frame.rect.height, 0,
                                     "\(name): \(component.id)", file: file, line: line)
                XCTAssertFalse(overlaps(backing, component.frame.rect),
                               "\(name): panel \(backing) overlaps \(component.id) \(component.frame.rect)",
                               file: file, line: line)
            }
        }
    }

    func testPanelClearsThePlayerWithSixRows() throws {
        for item in try clearanceScreens() {
            assertPanelClearsThePlayer(item, shop: fullShop, tags: fullShopTags)
            assertPanelClearsThePlayer(item, shop: fullShop, tags: fullShopTags, wand: longestNameWand)
        }
    }

    func testPanelClearsThePlayerWithFiveRows() throws {
        let tags = fullShopTags.filter { $0 != .buySanctuaryOffer(5) }
        XCTAssertEqual(tags.count, fullShopTags.count - 1)
        for item in try clearanceScreens() {
            assertPanelClearsThePlayer(item, shop: fiveRowShop, tags: tags)
            assertPanelClearsThePlayer(item, shop: fiveRowShop, tags: tags, wand: longestNameWand)
        }
    }

    /// The sanctuary world is the room alone, so the viewport centres on it
    /// whatever the seed, level and world size: the projected room lies inside
    /// the rect the panel keeps clear.
    func testPlayerScreenRectHoldsTheSanctuaryRoom() throws {
        var sizes = try clearanceScreens().map { ($0.screen.canvas.width, $0.screen.canvas.height) }
        let tall = try XCTUnwrap(HUDCanvas(destinationWidth: 1179, destinationHeight: 2556))
        sizes += [(tall.width, tall.height), (1179, 2556), (2686, 1534)]
        for seed in [UInt64(1), 42, 9001] {
            for level in [1, 4] {
                for (worldWidth, worldHeight) in [(256, 128), (1024, 512)] {
                    let world = SanctuaryWorldGenerator(seed: seed, level: level, width: worldWidth,
                                                        height: worldHeight).generate()
                    let extents = world.extents
                    XCTAssertEqual([extents.width, extents.height],
                                   [SanctuaryWorldGenerator.roomWidth, SanctuaryWorldGenerator.roomHeight])
                    for (width, height) in sizes {
                        let name = "seed \(seed) level \(level) world \(worldWidth)x\(worldHeight) screen \(width)x\(height)"
                        let viewport = try XCTUnwrap(FixtureViewport(
                            drawableWidth: Double(width), drawableHeight: Double(height), center: world.spawn,
                            worldBounds: FixtureViewport.CellRange(x: extents.minX...extents.maxX,
                                                                   y: extents.minY...extents.maxY)), name)
                        func column(_ cellX: Int) -> Double {
                            viewport.x + Double(cellX - viewport.center.x + viewport.columns / 2) * viewport.scale
                        }
                        func row(_ cellY: Int) -> Double {
                            viewport.y + Double(viewport.center.y + viewport.rows / 2 - 1 - cellY) * viewport.scale
                        }
                        let rect = SanctuaryPanelComponent.playerScreenRect(width: width, height: height)
                        XCTAssertGreaterThanOrEqual(column(extents.minX), Double(rect.x), name)
                        XCTAssertLessThanOrEqual(column(extents.maxX + 1), Double(rect.x + rect.width), name)
                        XCTAssertGreaterThanOrEqual(row(extents.maxY), Double(rect.y), name)
                        XCTAssertLessThanOrEqual(row(extents.minY - 1), Double(rect.y + rect.height), name)
                    }
                }
            }
        }
    }

    /// 235x640 with a 30 pixel touch target: no placement keeps a strict
    /// column, but the panel fits below the room on two columns of cut titles.
    func testPanelTakesTheRelaxedColumnMinimumBelowTheRoom() throws {
        let canvas = try XCTUnwrap(HUDCanvas(destinationWidth: 235, destinationHeight: 640))
        let screen = Screen(name: "narrow tall", canvas: canvas, minimumTouchTarget: 30)
        let shown = state(screen, touchControls: true, hoverLabel: longHoverLabel)
        let drawn = panel(shown)
        let backing = drawn.component.frame.rect
        XCTAssertGreaterThanOrEqual(backing.y, room(screen).y + room(screen).height)
        XCTAssertEqual(backing, DisplayRect(x: 8, y: 352, width: 219, height: 216))
        XCTAssertEqual(backing.y + backing.height,
                       SanctuaryPanelComponent.bottomEdge(height: canvas.height, state: shown, provider: provider))

        let offers = actionRegions(drawn.items).prefix(6).map(\.rect)
        XCTAssertEqual(Set(offers.map(\.x)).count, 2)
        XCTAssertEqual(offers.map(\.width), Array(repeating: offers[0].width, count: 6))

        let side = TouchControlsComponent.buttonSide(state: shown, provider: provider)
        let gap = 2 * provider.scaled(HUDPanelStyle.innerPadding)
        let rows = SanctuaryPanelComponent.rows(inventory: fullShop, gold: shown.runGold)
        let offerWidth = rows.map { BitmapFont.textWidth($0.title) + gap + BitmapFont.textWidth("\($0.price) gold") }.max()!
        let priceWidth = rows.map { BitmapFont.textWidth("\($0.price) gold") }.max()!
        func minimumColumn(_ glyphs: Int) -> Int {
            max(side, min(offerWidth, priceWidth + gap + glyphs * BitmapFont.glyphWidth))
        }
        XCTAssertLessThan(offers[0].width, minimumColumn(SanctuaryPanelComponent.readableTitleGlyphs))
        XCTAssertGreaterThanOrEqual(offers[0].width, minimumColumn(SanctuaryPanelComponent.minimumTitleGlyphs))
        XCTAssertTrue(texts(drawn.items).contains { $0.text.hasSuffix("..") })
    }

    /// 700x640 is wider than tall, so the panel goes beside the room while the
    /// safe area leaves the width for it, and below the room once a right
    /// inset takes that width.
    func testPanelDropsBelowTheRoomWhenNothingFitsBesideIt() throws {
        let canvas = try XCTUnwrap(HUDCanvas(destinationWidth: 700, destinationHeight: 640))
        let screen = Screen(name: "wide short", canvas: canvas, minimumTouchTarget: 44)
        let rect = room(screen)
        for touch in [true, false] {
            let name = "touch \(touch)"
            let beside = panel(state(screen, touchControls: touch, hoverLabel: longHoverLabel)).component.frame.rect
            XCTAssertGreaterThanOrEqual(beside.x, rect.x + rect.width, name)

            let insets = HUDInsets(right: 250)
            let below = panel(state(screen, touchControls: touch, safeAreaInsets: insets,
                                    hoverLabel: longHoverLabel)).component.frame.rect
            XCTAssertGreaterThanOrEqual(below.y, rect.y + rect.height, name)
            XCTAssertLessThan(below.x, rect.x + rect.width, name)
            XCTAssertLessThanOrEqual(below.x + below.width, canvas.width - insets.right, name)
        }
    }

    /// A 3x phone in portrait and an iPad in portrait have no room for the
    /// panel beside, below or over the room, so the panel keeps its
    /// bottom-centre layout and covers it.
    func testPanelFallsBackWhereNothingClearsThePlayer() throws {
        let portraits = try portraitScreens()
        let screen = portraits[0].screen
        let canvas = screen.canvas
        let insets = portraits[0].insets
        let shown = state(screen, touchControls: true, safeAreaInsets: insets, hoverLabel: longHoverLabel)

        // The arithmetic that leaves no placement: three buttons do not fit one
        // row, so the smallest panel (three lines of offers, two rows of
        // buttons) is taller than the space below the room.
        let side = TouchControlsComponent.buttonSide(state: shown, provider: provider)
        let padding = provider.scaled(provider.outerPadding)
        let inner = provider.scaled(HUDPanelStyle.innerPadding)
        let lineHeight = provider.scaled(HUDPanelStyle.lineHeight)
        let oneRow = ["Assemble Wand", "Edit Wand", "Continue"]
            .map { max(side, BitmapFont.textWidth($0) + 2 * padding) }.reduce(0, +) + 2 * inner
        XCTAssertGreaterThan(oneRow, canvas.width - 2 * padding - 2 * inner)
        let bottom = SanctuaryPanelComponent.bottomEdge(height: canvas.height, state: shown, provider: provider)
        let below = bottom - room(screen).y - room(screen).height
        let smallest = inner + lineHeight + 3 * side + 2 * (inner + side) + inner
        XCTAssertLessThan(below, smallest)

        let drawn = panel(shown)
        let backing = drawn.component.frame.rect
        XCTAssertEqual(backing, DisplayRect(x: 26, y: 126, width: 182, height: 292))
        XCTAssertEqual(backing.y + backing.height, bottom)
        XCTAssertEqual(backing.x, (canvas.width - backing.width) / 2)
        XCTAssertTrue(overlaps(backing, room(screen)))
        XCTAssertGreaterThanOrEqual(backing.y, insets.top)
        let regions = actionRegions(drawn.items)
        XCTAssertEqual(regions.map(\.tag), fullShopTags)
        XCTAssertEqual(Set(regions.prefix(6).map(\.rect.x)).count, 1)

        let five = panel(state(screen, shop: fiveRowShop, touchControls: true, safeAreaInsets: insets,
                               hoverLabel: longHoverLabel))
        let fiveBacking = five.component.frame.rect
        XCTAssertEqual(fiveBacking.y + fiveBacking.height, bottom)
        XCTAssertEqual(fiveBacking.height, backing.height - side)
        XCTAssertTrue(overlaps(fiveBacking, room(screen)))

        // An iPad in portrait (2048x2732 drawable, a 341x455 canvas at 6x) has
        // the width but not the height below the room, so it falls back too.
        let pad = portraits[1].screen
        let padCanvas = pad.canvas
        XCTAssertEqual([padCanvas.width, padCanvas.height], [341, 455])
        let padInsets = portraits[1].insets
        let padShown = state(pad, touchControls: true, safeAreaInsets: padInsets, hoverLabel: longHoverLabel)
        let padDrawn = panel(padShown)
        let padBacking = padDrawn.component.frame.rect
        XCTAssertEqual(padBacking, DisplayRect(x: 44, y: 126, width: 252, height: 254))
        XCTAssertEqual(padBacking.y + padBacking.height,
                       SanctuaryPanelComponent.bottomEdge(height: padCanvas.height, state: padShown,
                                                          provider: provider))
        XCTAssertEqual(padBacking.x, (padCanvas.width - padBacking.width) / 2)
        XCTAssertTrue(overlaps(padBacking, room(pad)))
        XCTAssertEqual(actionRegions(padDrawn.items).map(\.tag), fullShopTags)
    }

    private struct ClearanceCase {
        let screen: Screen
        let insets: HUDInsets
    }

    private func clearanceScreens() throws -> [ClearanceCase] {
        var cases: [ClearanceCase] = []
        for screen in try screens() {
            cases.append(ClearanceCase(screen: screen, insets: .zero))
            cases.append(ClearanceCase(screen: screen, insets: HUDInsets(top: 24, left: 10, bottom: 17, right: 6)))
        }
        let phones: [(name: String, drawable: (width: Int, height: Int), touchTarget: Int, insets: HUDInsets)] = [
            ("iPhone landscape", (852, 393), 44, HUDInsets(top: 0, left: 59, bottom: 21, right: 59)),
            ("iPhone SE landscape", (667, 375), 44, .zero),
            ("iPhone landscape 3x", (2556, 1179), 66, HUDInsets(left: 89, bottom: 32, right: 89)),
            ("iPhone mini landscape", (2340, 1080), 64, HUDInsets(left: 72, bottom: 31, right: 72)),
        ]
        for phone in phones {
            let canvas = try XCTUnwrap(HUDCanvas(destinationWidth: phone.drawable.width,
                                                 destinationHeight: phone.drawable.height))
            cases.append(ClearanceCase(
                screen: Screen(name: phone.name, canvas: canvas, minimumTouchTarget: phone.touchTarget),
                insets: phone.insets))
        }
        return cases
    }

    /// A 3x phone and an iPad in portrait, where no placement clears the player.
    private func portraitScreens() throws -> [ClearanceCase] {
        let tall = try XCTUnwrap(HUDCanvas(destinationWidth: 1179, destinationHeight: 2556))
        let pad = try XCTUnwrap(HUDCanvas(destinationWidth: 2048, destinationHeight: 2732))
        return [
            ClearanceCase(screen: Screen(name: "3x portrait", canvas: tall, minimumTouchTarget: 27),
                          insets: HUDInsets(top: 36, bottom: 21)),
            ClearanceCase(screen: Screen(name: "iPad portrait", canvas: pad, minimumTouchTarget: 15),
                          insets: HUDInsets(top: 4, bottom: 3)),
        ]
    }

    private func overlaps(_ a: DisplayRect, _ b: DisplayRect) -> Bool {
        a.x < b.x + b.width && b.x < a.x + a.width && a.y < b.y + b.height && b.y < a.y + a.height
    }

    // MARK: The widest shop

    /// A choice already taken, so the shop's offers are the only thing drawn.
    private let takenChoice = SanctuaryPerkChoice(offers: [.maxHealth], taken: .maxHealth)

    private func buyRegions(_ items: [DisplayItem]) -> [(rect: DisplayRect, tag: DisplayActionTag)] {
        hitRegions(items).filter {
            if case .buySanctuaryOffer = $0.tag { return true }
            return false
        }
    }

    func testRowsGroupedByKindWithKindTitles() {
        let rows = SanctuaryPanelComponent.rows(inventory: worstCaseShop, gold: 10_000)
        XCTAssertEqual(rows.map(\.tag), (0..<13).map(DisplayActionTag.buySanctuaryOffer))
        let kinds = worstCaseShop.offers.map(\.kind)
        XCTAssertEqual(kinds, kinds.sorted())
        XCTAssertEqual(Set(worstCaseShop.offers.map(\.kind)).count, 4)
        for (row, offer) in zip(rows, worstCaseShop.offers) {
            switch offer.item {
            case .spell(let spell): XCTAssertEqual(row.title, spell.blueprint.name)
            case .wand: XCTAssertEqual(row.title, "Wand (5 slots)")
            case .flaskFill(let fill): XCTAssertEqual(row.title, "Flask: 16 \(fill.material.materialName)")
            case .perk(let perk): XCTAssertEqual(row.title, "Perk: \(PerkText.name(perk))")
            }
            XCTAssertEqual(row.price, offer.price)
        }
        XCTAssertEqual(rows.map { $0.key != nil }, (0..<13).map { $0 < 6 })
    }

    func testFullShopStaysInsideSafeArea() throws {
        // Columns the 13 offers take, by screen name: touch controls on, then off.
        let columns: [String: (touch: Int, keyboard: Int)] = [
            "iPhone landscape": (4, 3), "iPhone SE landscape": (4, 3),
            "iPhone landscape 3x": (3, 3), "iPhone mini landscape": (4, 3),
            "iPhone SE portrait": (2, 2), "3x portrait": (2, 2), "iPad portrait": (2, 2),
        ]
        for item in try clearanceScreens() + portraitScreens() {
            for touch in [true, false] {
                let name = "\(item.screen.name) touch \(touch)"
                let shown = state(item.screen, shop: worstCaseShop, perkChoice: takenChoice, runGold: 10_000,
                                  touchControls: touch, safeAreaInsets: item.insets)
                let drawn = panel(shown)
                let safe = DisplayRect(x: item.insets.left, y: item.insets.top,
                                       width: item.screen.canvas.width - item.insets.left - item.insets.right,
                                       height: item.screen.canvas.height - item.insets.top - item.insets.bottom)
                func assertInside(_ rect: DisplayRect, _ what: String) {
                    XCTAssertGreaterThanOrEqual(rect.x, safe.x, "\(name): \(what) \(rect)")
                    XCTAssertGreaterThanOrEqual(rect.y, safe.y, "\(name): \(what) \(rect)")
                    XCTAssertLessThanOrEqual(rect.x + rect.width, safe.x + safe.width, "\(name): \(what) \(rect)")
                    XCTAssertLessThanOrEqual(rect.y + rect.height, safe.y + safe.height, "\(name): \(what) \(rect)")
                }
                assertInside(drawn.component.frame.rect, "backing")
                for text in texts(drawn.items) { assertInside(text.rect, "text \(text.text)") }

                let regions = buyRegions(drawn.items)
                XCTAssertEqual(regions.map(\.tag), (0..<13).map(DisplayActionTag.buySanctuaryOffer), name)
                for region in regions { assertInside(region.rect, "region \(region.tag)") }

                var ui = GameUI.standard(canvas: item.screen.canvas)
                _ = ui.displayList(state: shown)
                for region in regions {
                    XCTAssertEqual(ui.hitTest(x: region.rect.x + region.rect.width / 2,
                                              y: region.rect.y + region.rect.height / 2), region.tag, name)
                }

                let count = Set(regions.map(\.rect.x)).count
                if let expected = columns[item.screen.name] {
                    XCTAssertEqual(count, touch ? expected.touch : expected.keyboard, name)
                } else {
                    XCTAssertLessThanOrEqual(count, 2, name)
                }
            }
        }
    }

    func testFullShopOffersDrawnBesidePerkChoiceOnMacWindow() throws {
        let mac = try XCTUnwrap(screens().first)
        let open = SanctuaryPerkChoice(offers: [.fireImmunity, .glassCannon, .bloodMoney], taken: nil)
        let shown = state(mac, shop: worstCaseShop, perkChoice: open, runGold: 10_000)
        let placement = SanctuaryPerkPanelComponent.placement(
            state: shown, provider: provider, width: shown.viewportWidth, height: shown.viewportHeight)
        guard case .belowStrip = placement else {
            return XCTFail("the mac window has room below the strip: \(String(describing: placement))")
        }
        XCTAssertEqual(buyRegions(panel(shown).items).map(\.tag), (0..<13).map(DisplayActionTag.buySanctuaryOffer))
    }

    // MARK: Reroll button

    private let rerollLabel = SanctuaryPanelComponent.rerollLabel

    /// One screen, shop size and touch mode, with the long hover label the
    /// clearance tests use.
    private struct RerollCase {
        let item: ClearanceCase
        let rows: Int
        let touch: Bool

        /// The case without its shop size: the reroll's presence does not
        /// depend on five or six rows.
        var key: String {
            "\(item.screen.name)\(item.insets == .zero ? "" : " (insets)") touch \(touch)"
        }
        var name: String { "\(key), \(rows) rows" }
    }

    /// Every clearance screen, both portrait screens where nothing clears the
    /// player, and iPad landscape, with five and six rows, with and without
    /// touch controls.
    private func rerollCases() throws -> [RerollCase] {
        let padCanvas = try XCTUnwrap(HUDCanvas(destinationWidth: 2732, destinationHeight: 2048))
        let padLandscape = ClearanceCase(screen: Screen(name: "iPad landscape", canvas: padCanvas,
                                                        minimumTouchTarget: 15),
                                         insets: HUDInsets(top: 4, bottom: 3))
        let items = try clearanceScreens() + portraitScreens() + [padLandscape]
        return items.flatMap { item in
            [5, 6].flatMap { rows in [true, false].map { RerollCase(item: item, rows: rows, touch: $0) } }
        }
    }

    /// The cases whose panel has no placement that clears the player once its
    /// header row holds the 44 px reroll: they keep the pre-goal panel, without
    /// a reroll.
    private let rerollAbsent: Set<String> = [
        "iPhone SE portrait touch true",
        "iPhone SE portrait (insets) touch true", "iPhone SE portrait (insets) touch false",
        "iPhone landscape (insets) touch true", "iPhone landscape (insets) touch false",
        "iPhone SE landscape touch true", "iPhone SE landscape touch false",
        "iPhone mini landscape (insets) touch true",
        "3x portrait (insets) touch true", "3x portrait (insets) touch false",
        "iPad portrait (insets) touch true", "iPad portrait (insets) touch false",
    ]

    /// The shop of `item`, its visit at `rerollIndex`.
    private func rerollState(_ item: RerollCase, rerollIndex: Int = 0, runGold: Int = 1000,
                             perkChoice: SanctuaryPerkChoice = .empty) -> DisplayListState {
        let visit = SanctuaryVisit(level: 1, shopInventory: item.rows == 6 ? fullShop : fiveRowShop,
                                   enteredAtTick: 10, perkChoice: perkChoice, rerollIndex: rerollIndex)
        return state(item.item.screen, runGold: runGold, sanctuaryState: .inSanctuary(visit),
                     touchControls: item.touch, safeAreaInsets: item.item.insets, hoverLabel: longHoverLabel)
    }

    private func shopLayout(_ shown: DisplayListState, showsReroll: Bool) throws
        -> (layout: SanctuaryPanelComponent.Layout, clearsPlayer: Bool) {
        try XCTUnwrap(SanctuaryPanelComponent.shopLayout(
            state: shown, provider: provider, width: shown.viewportWidth, height: shown.viewportHeight,
            showsReroll: showsReroll))
    }

    private func rerollRegions(_ items: [DisplayItem]) -> [DisplayRect] {
        hitRegions(items).filter { $0.tag == .rerollSanctuaryShop }.map(\.rect)
    }

    private func rerollText(_ items: [DisplayItem]) -> [(text: String, rect: DisplayRect, color: DisplayColor)] {
        texts(items).filter { $0.text.contains("Reroll") }
    }

    private func shopTags(_ item: RerollCase) -> [DisplayActionTag] {
        item.rows == 6 ? fullShopTags : fullShopTags.filter { $0 != .buySanctuaryOffer(5) }
    }

    private func strokeCount(_ items: [DisplayItem]) -> Int {
        items.filter { if case .strokeRect = $0 { return true } else { return false } }.count
    }

    /// The reroll is on the shop exactly where the panel with its 44 px header
    /// row still finds a placement that clears the player.
    func testRerollIsShownExactlyWhereItsPanelClearsThePlayer() throws {
        var present = 0, absent = 0
        for item in try rerollCases() {
            let shown = rerollState(item)
            let drawn = panel(shown)
            let isShown = !rerollText(drawn.items).isEmpty
            XCTAssertEqual(isShown, try shopLayout(shown, showsReroll: true).clearsPlayer, item.name)
            XCTAssertEqual(isShown, !rerollAbsent.contains(item.key), item.name)
            XCTAssertEqual(rerollRegions(drawn.items).count, isShown ? 1 : 0, item.name)
            if isShown {
                present += 1
                XCTAssertFalse(overlaps(drawn.component.frame.rect, room(item.item.screen)), item.name)
            } else {
                absent += 1
            }
        }
        XCTAssertGreaterThan(present, 0)
        XCTAssertGreaterThan(absent, 0)
        let cases = try rerollCases()
        for name in ["macOS", "iPad landscape"] {
            XCTAssertTrue(cases.filter { $0.item.screen.name == name }.allSatisfy { !rerollAbsent.contains($0.key) }, name)
        }
        for name in ["iPhone SE landscape", "iPhone landscape"] {
            XCTAssertTrue(cases.filter { $0.item.screen.name == name }.allSatisfy { rerollAbsent.contains($0.key) }, name)
        }
    }

    /// Where the reroll is absent the shop is the one without a reroll row.
    func testWhereRerollIsAbsentThePanelIsTheShopWithoutIt() throws {
        for item in try rerollCases() where rerollAbsent.contains(item.key) {
            let shown = rerollState(item)
            let drawn = panel(shown)
            let plain = try shopLayout(shown, showsReroll: false).layout
            XCTAssertFalse(plain.showsReroll, item.name)
            XCTAssertEqual(plain.headerHeight, plain.lineHeight, item.name)
            XCTAssertEqual(drawn.component.frame.rect, plain.panel, item.name)
            XCTAssertEqual(strokeCount(drawn.items), 4, "\(item.name): backing border plus three buttons")
            XCTAssertEqual(actionRegions(drawn.items).map(\.tag), shopTags(item), item.name)
            XCTAssertEqual(hitRegions(drawn.items).filter { $0.tag == .hudPanel }.map(\.rect), [plain.panel], item.name)
            for region in actionRegions(drawn.items) {
                XCTAssertGreaterThanOrEqual(region.rect.y, plain.panel.y + plain.inner + plain.lineHeight, item.name)
            }
        }

        // The pre-goal rects of the phone SE in landscape with six rows.
        let landscape = try XCTUnwrap(try rerollCases().first {
            $0.item.screen.name == "iPhone SE landscape" && $0.rows == 6 && $0.touch
        })
        XCTAssertEqual(panel(rerollState(landscape)).component.frame.rect,
                       DisplayRect(x: 358, y: 85, width: 301, height: 206))
        let keyed = try XCTUnwrap(try rerollCases().first {
            $0.item.screen.name == "iPhone SE landscape" && $0.rows == 6 && !$0.touch
        })
        XCTAssertEqual(panel(rerollState(keyed)).component.frame.rect,
                       DisplayRect(x: 358, y: 87, width: 301, height: 256))
    }

    /// Where the reroll is absent nothing answers to it: no text, no region, no
    /// accessibility element, and a tap where its row would be hits the panel.
    func testWhereRerollIsAbsentNothingAnswersToIt() throws {
        for item in try rerollCases() where rerollAbsent.contains(item.key) {
            for (rerollIndex, gold) in [(0, 1000), (1, 1000), (0, 0)] {
                let shown = rerollState(item, rerollIndex: rerollIndex, runGold: gold)
                var ui = GameUI.standard(canvas: item.item.screen.canvas)
                let list = ui.displayList(state: shown)
                let name = "\(item.name) rerollIndex \(rerollIndex) gold \(gold)"
                XCTAssertEqual(rerollText(list.items).count, 0, name)
                XCTAssertEqual(rerollRegions(list.items), [], name)
                let regions = hitRegions(list.items).map { HitRegion(rect: $0.rect, tag: $0.tag) }
                let specs = HUDAccessibility.elementSpecs(for: regions, state: shown)
                XCTAssertFalse(specs.contains { $0.label == "Reroll shop" }, name)

                let backing = panel(shown).component.frame.rect
                let wherever = ui.hitTest(x: backing.x + backing.width - 2 * HUDPanelStyle.innerPadding,
                                          y: backing.y + HUDPanelStyle.innerPadding + HUDPanelStyle.lineHeight / 2)
                XCTAssertEqual(wherever, .hudPanel, name)
            }
        }
    }

    func testRerollButtonEnabledWhenUnusedAndAffordable() throws {
        var checked = 0
        for item in try rerollCases() where !rerollAbsent.contains(item.key) {
            for gold in [SanctuaryVisit.rerollPrice, 1000] {
                var ui = GameUI.standard(canvas: item.item.screen.canvas)
                let shown = rerollState(item, runGold: gold)
                let drawn = panel(shown)
                let name = "\(item.name) gold \(gold)"
                let label = rerollText(drawn.items)
                XCTAssertEqual(label.map(\.text), [rerollLabel], name)
                XCTAssertEqual(label.map(\.color), [HUDPanelStyle.text], name)
                XCTAssertEqual(rerollRegions(drawn.items).count, 1, name)
                let region = try XCTUnwrap(rerollRegions(ui.displayList(state: shown).items).first, name)
                XCTAssertEqual(ui.hitTest(x: region.x + region.width / 2, y: region.y + region.height / 2),
                               .rerollSanctuaryShop, name)
                XCTAssertGreaterThanOrEqual(region.height, TouchControlsComponent.buttonSide(state: shown, provider: provider))
                XCTAssertTrue(SanctuaryPanelComponent.rerollAvailable(
                    SanctuaryVisit(level: 1, shopInventory: fullShop, enteredAtTick: 10, perkChoice: .empty),
                    gold: gold))
                checked += 1
            }
        }
        XCTAssertGreaterThan(checked, 0)
    }

    func testRerollButtonDimAndUnclickableWhenUsed() throws {
        var checked = 0
        for item in try rerollCases() where !rerollAbsent.contains(item.key) {
            var ui = GameUI.standard(canvas: item.item.screen.canvas)
            let shown = rerollState(item, rerollIndex: 1)
            let drawn = panel(shown)
            XCTAssertEqual(rerollText(drawn.items).map(\.text), [rerollLabel], item.name)
            XCTAssertEqual(rerollText(drawn.items).map(\.color), [HUDPanelStyle.dim], item.name)
            XCTAssertEqual(rerollRegions(drawn.items), [], item.name)
            XCTAssertEqual(rerollRegions(ui.displayList(state: shown).items), [], item.name)
            XCTAssertEqual(actionRegions(drawn.items).map(\.tag), shopTags(item), "\(item.name): the others stay")
            XCTAssertFalse(SanctuaryPanelComponent.rerollAvailable(
                SanctuaryVisit(level: 1, shopInventory: fullShop, enteredAtTick: 10, perkChoice: .empty,
                               rerollIndex: 1), gold: 1000))
            checked += 1
        }
        XCTAssertGreaterThan(checked, 0)
    }

    func testRerollButtonDimAndUnclickableWithNineGold() throws {
        var checked = 0
        for item in try rerollCases() where !rerollAbsent.contains(item.key) {
            var ui = GameUI.standard(canvas: item.item.screen.canvas)
            let shown = rerollState(item, runGold: SanctuaryVisit.rerollPrice - 1)
            let drawn = panel(shown)
            XCTAssertEqual(rerollText(drawn.items).map(\.text), [rerollLabel], item.name)
            XCTAssertEqual(rerollText(drawn.items).map(\.color), [HUDPanelStyle.dim], item.name)
            XCTAssertEqual(rerollRegions(drawn.items), [], item.name)
            XCTAssertEqual(rerollRegions(ui.displayList(state: shown).items), [], item.name)
            XCTAssertFalse(SanctuaryPanelComponent.rerollAvailable(
                SanctuaryVisit(level: 1, shopInventory: fullShop, enteredAtTick: 10, perkChoice: .empty),
                gold: SanctuaryVisit.rerollPrice - 1))
            checked += 1
        }
        XCTAssertGreaterThan(checked, 0)
    }

    func testRerollTagStringRoundTrip() {
        XCTAssertEqual(DisplayActionTag.rerollSanctuaryShop.jsonString, "rerollSanctuaryShop")
        XCTAssertEqual(DisplayActionTag.from(json: "rerollSanctuaryShop"), .rerollSanctuaryShop)
        XCTAssertNil(DisplayActionTag.from(json: "rerollSanctuaryShop:1"))
    }

    /// Dim or lit, the reroll takes the same frame and the same borders.
    func testRerollStateDoesNotChangeShopGeometry() throws {
        for item in try rerollCases() where !rerollAbsent.contains(item.key) {
            func geometry(_ shown: DisplayListState) -> (frame: DisplayRect, strokes: [DisplayRect]) {
                let drawn = panel(shown)
                let strokes = drawn.items.compactMap { drawnItem -> DisplayRect? in
                    if case .strokeRect(let rect, _, _) = drawnItem { return rect }
                    return nil
                }
                return (drawn.component.frame.rect, strokes)
            }
            let enabled = geometry(rerollState(item))
            let used = geometry(rerollState(item, rerollIndex: 1))
            let broke = geometry(rerollState(item, runGold: 0))
            XCTAssertEqual(used.frame, enabled.frame, item.name)
            XCTAssertEqual(used.strokes, enabled.strokes, item.name)
            XCTAssertEqual(broke.frame, enabled.frame, item.name)
            XCTAssertEqual(broke.strokes, enabled.strokes, item.name)
            XCTAssertEqual(enabled.strokes.count, 5, "\(item.name): backing border plus the reroll and three buttons")
        }
    }

    func testBuyTagStringRoundTripAndBadSuffix() {
        for index in [0, 5, 12] {
            let tag = DisplayActionTag.buySanctuaryOffer(index)
            XCTAssertEqual(tag.jsonString, "buySanctuaryOffer:\(index)")
            XCTAssertEqual(DisplayActionTag.from(json: tag.jsonString), tag)
        }
        XCTAssertNil(DisplayActionTag.from(json: "buySanctuaryOffer:x"))
        XCTAssertNil(DisplayActionTag.from(json: "buySanctuaryOffer:"))
        XCTAssertNil(DisplayActionTag.from(json: "buySanctuaryOffer:1:2"))
        XCTAssertNil(DisplayActionTag.from(json: "buySanctuaryOffer"))
        XCTAssertEqual(DisplayActionTag.from(json: "buySanctuaryOffer:-1"), .buySanctuaryOffer(-1),
                       "a negative index parses; only GameModel ignores it")
    }

    /// The four-column fallback of a landscape phone may cover the HUD bar, but
    /// not the pause and map buttons in the corner.
    func testFourColumnShopLeavesPauseAndMapReachable() throws {
        let landscapes = try clearanceScreens().filter {
            ["iPhone landscape", "iPhone SE landscape", "iPhone mini landscape"].contains($0.screen.name)
        }
        XCTAssertEqual(landscapes.count, 3)
        for item in landscapes {
            let shown = state(item.screen, shop: worstCaseShop, perkChoice: takenChoice, runGold: 10_000,
                              touchControls: true, safeAreaInsets: item.insets)
            var ui = GameUI.standard(canvas: item.screen.canvas)
            let list = ui.displayList(state: shown)
            for tag in [DisplayActionTag.pauseGame, .toggleWorldMap] {
                let region = try XCTUnwrap(hitRegions(list.items).first { $0.tag == tag },
                                           "\(item.screen.name): \(tag)")
                XCTAssertEqual(ui.hitTest(x: region.rect.x + region.rect.width / 2,
                                          y: region.rect.y + region.rect.height / 2), tag, item.screen.name)
            }
        }
    }

    /// A canvas too short for any column count: the offers take one line of
    /// columns and the panel stops at the safe top rather than leaving the canvas.
    func testShopThatFitsNoColumnCountStaysOnScreen() throws {
        let canvas = try XCTUnwrap(HUDCanvas(destinationWidth: 480, destinationHeight: 200))
        let screen = Screen(name: "short", canvas: canvas, minimumTouchTarget: 44)
        let shown = state(screen, shop: worstCaseShop, perkChoice: takenChoice, runGold: 10_000, touchControls: true)
        let drawn = panel(shown)
        let regions = buyRegions(drawn.items)
        XCTAssertEqual(regions.count, 13)
        XCTAssertEqual(Set(regions.map(\.rect.x)).count, 13)
        XCTAssertEqual(drawn.component.frame.rect.y, 0)
        var ui = GameUI.standard(canvas: canvas)
        _ = ui.displayList(state: shown)
        for region in regions {
            XCTAssertGreaterThanOrEqual(region.rect.x, 0)
            XCTAssertGreaterThanOrEqual(region.rect.y, 0)
            XCTAssertLessThanOrEqual(region.rect.x + region.rect.width, canvas.width)
            XCTAssertLessThanOrEqual(region.rect.y + region.rect.height, canvas.height)
            XCTAssertEqual(ui.hitTest(x: region.rect.x + region.rect.width / 2,
                                      y: region.rect.y + region.rect.height / 2), region.tag)
        }
    }
}
