import XCTest
@testable import GamePresentation
import SimulationCore
import WorldTestSupport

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
    /// whatever the seed, level and world size: the projected room interior,
    /// where the player is, lies inside the rect the panel keeps clear. The
    /// real drawables map that rect through the HUD canvas's placement.
    func testPlayerScreenRectHoldsTheSanctuaryRoomInterior() throws {
        var sizes = try clearanceScreens().map { ($0.screen.canvas.width, $0.screen.canvas.height) }
        let tall = try XCTUnwrap(HUDCanvas(destinationWidth: 1179, destinationHeight: 2556))
        sizes += [(tall.width, tall.height), (1179, 2556), (2686, 1534)]
        var screens = sizes.map { size in
            (width: size.0, height: size.1,
             rect: SanctuaryPanelComponent.playerScreenRect(width: size.0, height: size.1))
        }
        for (width, height) in [(1620, 2160), (1290, 2796)] {
            let canvas = try XCTUnwrap(HUDCanvas(destinationWidth: width, destinationHeight: height))
            let rect = SanctuaryPanelComponent.playerScreenRect(width: canvas.width, height: canvas.height)
            screens.append((width: width, height: height, rect: DisplayRect(
                x: canvas.placement.x + rect.x * canvas.pixelScale, y: canvas.placement.y + rect.y * canvas.pixelScale,
                width: rect.width * canvas.pixelScale, height: rect.height * canvas.pixelScale)))
        }
        for seed in DailyWorld.seeds {
            for level in [1, 4] {
                for (worldWidth, worldHeight) in [(256, 128), (1024, 512)] {
                    let world = SanctuaryWorldGenerator(seed: seed, level: level, width: worldWidth,
                                                        height: worldHeight).generate()
                    let extents = world.extents
                    XCTAssertEqual([extents.width, extents.height],
                                   [SanctuaryWorldGenerator.roomWidth, SanctuaryWorldGenerator.roomHeight])
                    let interior = world.cells.filter { $0.value != .sanctuaryWall }.keys
                    let minX = try XCTUnwrap(interior.map(\.x).min()), maxX = try XCTUnwrap(interior.map(\.x).max())
                    let minY = try XCTUnwrap(interior.map(\.y).min()), maxY = try XCTUnwrap(interior.map(\.y).max())
                    for (width, height, rect) in screens {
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
                        XCTAssertGreaterThanOrEqual(column(minX), Double(rect.x), name)
                        XCTAssertLessThanOrEqual(column(maxX + 1), Double(rect.x + rect.width), name)
                        XCTAssertGreaterThanOrEqual(row(maxY), Double(rect.y), name)
                        XCTAssertLessThanOrEqual(row(minY - 1), Double(rect.y + rect.height), name)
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
        XCTAssertEqual(backing, DisplayRect(x: 26, y: 156, width: 182, height: 262))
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
        XCTAssertEqual(fiveBacking, DisplayRect(x: 26, y: 158, width: 182, height: 260))
        XCTAssertEqual(buyRegions(drawn.items).map(\.rect.height), Array(repeating: 27, count: 6))
        XCTAssertEqual(buyRegions(five.items).map(\.rect.height), Array(repeating: 32, count: 5))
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
        XCTAssertEqual(padBacking, DisplayRect(x: 8, y: 126, width: 325, height: 254))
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

    private func contains(_ outer: DisplayRect, _ inner: DisplayRect) -> Bool {
        inner.x >= outer.x && inner.y >= outer.y && inner.x + inner.width <= outer.x + outer.width
            && inner.y + inner.height <= outer.y + outer.height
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
                let rerolls = rerollRegions(drawn.items)
                XCTAssertEqual(rerolls.count, 1, name)
                for region in rerolls { assertInside(region, "reroll") }

                var ui = GameUI.standard(canvas: item.screen.canvas)
                _ = ui.displayList(state: shown)
                for region in regions {
                    XCTAssertEqual(ui.hitTest(x: region.rect.x + region.rect.width / 2,
                                              y: region.rect.y + region.rect.height / 2), region.tag, name)
                }
                for region in rerolls {
                    XCTAssertEqual(ui.hitTest(x: region.x + region.width / 2, y: region.y + region.height / 2),
                                   .rerollSanctuaryShop, name)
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

        /// The case without its shop size.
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

    /// The shop of `item`, its visit at `rerollIndex`.
    private func rerollState(_ item: RerollCase, rerollIndex: Int = 0, runGold: Int = 1000,
                             perkChoice: SanctuaryPerkChoice = .empty) -> DisplayListState {
        let visit = SanctuaryVisit(level: 1, shopInventory: item.rows == 6 ? fullShop : fiveRowShop,
                                   enteredAtTick: 10, perkChoice: perkChoice, rerollIndex: rerollIndex)
        return state(item.item.screen, runGold: runGold, sanctuaryState: .inSanctuary(visit),
                     touchControls: item.touch, safeAreaInsets: item.item.insets, hoverLabel: longHoverLabel)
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

    /// Every screen draws one reroll; only the two portrait fallback screens
    /// cover the player.
    func testRerollIsShownOnEveryScreen() throws {
        for item in try rerollCases() {
            let drawn = panel(rerollState(item))
            XCTAssertEqual(rerollText(drawn.items).map(\.text), [rerollLabel], item.name)
            XCTAssertEqual(rerollRegions(drawn.items).count, 1, item.name)
            if !["3x portrait", "iPad portrait"].contains(item.item.screen.name) {
                XCTAssertFalse(overlaps(drawn.component.frame.rect, room(item.item.screen)), item.name)
            }
        }
    }

    /// The panels of the screens whose header row has no room for the reroll,
    /// with six offers.
    func testCompactShopKeepsItsRects() throws {
        let pins: [String: DisplayRect] = [
            "iPhone SE landscape touch true": DisplayRect(x: 358, y: 85, width: 301, height: 206),
            "iPhone SE landscape touch false": DisplayRect(x: 358, y: 87, width: 301, height: 256),
            "iPhone landscape (insets) touch true": DisplayRect(x: 460, y: 82, width: 325, height: 206),
            "iPhone mini landscape (insets) touch true": DisplayRect(x: 732, y: 119, width: 358, height: 286),
            "iPhone SE portrait touch true": DisplayRect(x: 8, y: 377, width: 358, height: 206),
            "iPhone SE portrait (insets) touch true": DisplayRect(x: 19, y: 360, width: 341, height: 206),
        ]
        var checked = 0
        for item in try rerollCases() where item.rows == 6 {
            guard let pin = pins[item.key] else { continue }
            XCTAssertEqual(panel(rerollState(item)).component.frame.rect, pin, item.name)
            checked += 1
        }
        XCTAssertEqual(checked, pins.count)
    }

    /// The reroll is a touch button's size on every screen, and neither it nor
    /// the panel crowds another control.
    func testRerollKeepsItsSizeAndClearsEveryControl() throws {
        for item in try rerollCases() {
            let shown = rerollState(item)
            let drawn = panel(shown)
            let backing = drawn.component.frame.rect
            let reroll = try XCTUnwrap(rerollRegions(drawn.items).first, item.name)
            let side = TouchControlsComponent.buttonSide(state: shown, provider: provider)
            XCTAssertGreaterThanOrEqual(reroll.width, side, item.name)
            XCTAssertGreaterThanOrEqual(reroll.height, side, item.name)

            let insets = item.item.insets
            let canvas = item.item.screen.canvas
            let safe = DisplayRect(x: insets.left, y: insets.top,
                                   width: canvas.width - insets.left - insets.right,
                                   height: canvas.height - insets.top - insets.bottom)
            for outer in [backing, safe] {
                XCTAssertTrue(contains(outer, reroll), "\(item.name): \(reroll) outside \(outer)")
            }
            for region in hitRegions(drawn.items) where region.tag != .hudPanel && region.tag != .rerollSanctuaryShop {
                XCTAssertFalse(overlaps(reroll, region.rect), "\(item.name): covers \(region.tag)")
            }
            let label = try XCTUnwrap(rerollText(drawn.items).first, item.name)
            XCTAssertTrue(contains(reroll, label.rect), "\(item.name): label \(label.rect)")

            var ui = GameUI.standard(canvas: canvas)
            var strip = try XCTUnwrap(ui.children.first { $0.id == "wandSlotStrip" })
            var stripList = DisplayList(width: shown.viewportWidth, height: shown.viewportHeight)
            strip.renderScaled(into: &stripList, state: shown, provider: provider)
            let stripFrame = strip.frame.rect
            if stripFrame.width > 0 && stripFrame.height > 0 {
                XCTAssertFalse(overlaps(backing, stripFrame), "\(item.name): covers the wand strip")
            }
            if item.touch {
                let all = hitRegions(ui.displayList(state: shown).items)
                for tag in [DisplayActionTag.pauseGame, .toggleWorldMap] {
                    let button = try XCTUnwrap(all.first { $0.tag == tag }, "\(item.name) \(tag)")
                    XCTAssertFalse(overlaps(backing, button.rect), "\(item.name): covers \(tag)")
                }
            }
            for region in buyRegions(drawn.items) {
                XCTAssertGreaterThanOrEqual(region.rect.height, item.item.screen.minimumTouchTarget,
                                            "\(item.name): \(region.tag)")
            }
        }
    }

    /// Offer rows are a touch button tall except where the taller panel would
    /// cover the wand slot strip and 44 pt rows clear it.
    func testShortOfferRowsOnlyWhereTheStripNeedsThem() throws {
        for item in try rerollCases() {
            let shown = rerollState(item)
            let side = TouchControlsComponent.buttonSide(state: shown, provider: provider)
            let short = item.item.screen.name == "3x portrait" && item.rows == 6
            XCTAssertEqual(buyRegions(panel(shown).items).map(\.rect.height),
                           Array(repeating: short ? 27 : side, count: item.rows), item.name)
        }

        // 13 offers: an iPad in portrait clears the strip with 44 pt rows; a 3x
        // phone does not, so its rows keep the button's size.
        let portraits = try portraitScreens()
        for (portrait, height) in [(portraits[1], 15), (portraits[0], 32)] {
            for touch in [true, false] {
                let name = "\(portrait.screen.name) touch \(touch)"
                let shown = state(portrait.screen, shop: worstCaseShop, perkChoice: takenChoice, runGold: 10_000,
                                  touchControls: touch, safeAreaInsets: portrait.insets)
                let drawn = panel(shown)
                XCTAssertEqual(buyRegions(drawn.items).map(\.rect.height), Array(repeating: height, count: 13), name)
                if height == 15 {
                    let stripBottom = WandSlotStrip.bottomEdge(state: shown, provider: provider)
                    XCTAssertGreaterThanOrEqual(drawn.component.frame.rect.y, stripBottom, name)
                    if touch {
                        XCTAssertEqual(drawn.component.frame.rect.y, 213, name)
                    }
                }
            }
        }
    }

    func testRerollButtonEnabledWhenUnusedAndAffordable() throws {
        var checked = 0
        for item in try rerollCases() {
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
        for item in try rerollCases() {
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
        for item in try rerollCases() {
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
        for item in try rerollCases() {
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

    func testShopRectsWhereTheHeaderHoldsTheReroll() throws {
        let pins: [String: DisplayRect] = [
            "macOS touch true": DisplayRect(x: 635, y: 165, width: 252, height: 274),
            "macOS touch false": DisplayRect(x: 533, y: 205, width: 354, height: 274),
            "iPad landscape (insets) touch true": DisplayRect(x: 423, y: 163, width: 252, height: 274),
            "iPad landscape (insets) touch false": DisplayRect(x: 445, y: 165, width: 230, height: 312),
            "iPhone mini landscape (insets) touch false": DisplayRect(x: 736, y: 139, width: 354, height: 338),
        ]
        var checked = 0
        for item in try rerollCases() where item.rows == 6 {
            guard let pin = pins[item.key] else { continue }
            XCTAssertEqual(panel(rerollState(item)).component.frame.rect, pin, item.name)
            checked += 1
        }
        XCTAssertEqual(checked, pins.count)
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

    /// A fresh shop on an iPhone SE in portrait takes a second column rather
    /// than cover the touch rows at the top and the wand slot strip.
    func testSmallPortraitPhoneShopLeavesTheTopControlsReachable() throws {
        let phone = try XCTUnwrap(screens().last)
        XCTAssertEqual([phone.canvas.width, phone.canvas.height], [375, 667])
        // The most offers that clear the strip in one column, by insets.
        let cases = [(insets: HUDInsets.zero, oneColumn: 8),
                     (insets: HUDInsets(top: 24, left: 10, bottom: 17, right: 6), oneColumn: 7)]
        for (insets, oneColumn) in cases {
            for count in 7...13 {
                let name = "\(count) offers, top inset \(insets.top)"
                var shop = worstCaseShop
                shop.offers = Array(shop.offers.prefix(count))
                // No perk choice: its panel can take the strip's place.
                let shown = state(phone, shop: shop, perkChoice: .empty, runGold: 10_000,
                                  touchControls: true, safeAreaInsets: insets)
                let drawn = panel(shown)
                let backing = drawn.component.frame.rect
                XCTAssertGreaterThanOrEqual(backing.y, WandSlotStrip.bottomEdge(state: shown, provider: provider), name)

                var ui = GameUI.standard(canvas: phone.canvas)
                let regions = hitRegions(ui.displayList(state: shown).items)
                let strip = try XCTUnwrap(ui.children.first { $0.id == "wandSlotStrip" }).frame.rect
                XCTAssertGreaterThan(strip.width * strip.height, 0, name)
                XCTAssertFalse(overlaps(backing, strip), name)
                for tag in [DisplayActionTag.pauseGame, .toggleWorldMap, .toggleInventory, .toggleMaterialPicker] {
                    let button = try XCTUnwrap(regions.first { $0.tag == tag }, "\(name): \(tag)").rect
                    XCTAssertFalse(overlaps(backing, button), "\(name): covers \(tag)")
                    XCTAssertEqual(ui.hitTest(x: button.x + button.width / 2, y: button.y + button.height / 2),
                                   tag, name)
                }

                let offers = buyRegions(drawn.items)
                XCTAssertEqual(offers.map(\.tag), (0..<count).map(DisplayActionTag.buySanctuaryOffer), name)
                XCTAssertEqual(Set(offers.map(\.rect.x)).count, count <= oneColumn ? 1 : 2, name)
                XCTAssertEqual(Set(offers.map(\.rect.height)), [44], name)
                XCTAssertEqual(rerollRegions(drawn.items).count, 1, name)
            }
        }
    }

    /// The first `count` offers of the widest shop on `item`, without a perk
    /// choice, whose panel could take the strip's place.
    private func shopState(_ item: ClearanceCase, count: Int, touch: Bool) -> DisplayListState {
        var shop = worstCaseShop
        shop.offers = Array(shop.offers.prefix(count))
        return state(item.screen, shop: shop, perkChoice: .empty, runGold: 10_000, touchControls: touch,
                     safeAreaInsets: item.insets)
    }

    /// A portrait device by its drawable, with its touch target and insets in canvas pixels.
    private func portraitDevice(_ name: String, _ width: Int, _ height: Int, target: Int, top: Int,
                                bottom: Int) throws -> ClearanceCase {
        let canvas = try XCTUnwrap(HUDCanvas(destinationWidth: width, destinationHeight: height))
        return ClearanceCase(screen: Screen(name: name, canvas: canvas, minimumTouchTarget: target),
                             insets: HUDInsets(top: top, bottom: bottom))
    }

    /// Portrait shops that clear the player only because the reroll joins a
    /// button row, or the offer rows and the reroll's own row shrink to the
    /// 44 pt touch target (iPad mini).
    func testRerollDoesNotPushThePanelOverThePlayerInPortrait() throws {
        let cases: [(item: ClearanceCase, counts: ClosedRange<Int>, touch: Bool)] = [
            (try portraitDevice("iPad mini", 1488, 2266, target: 18, top: 10, bottom: 8), 3...4, true),
            (try portraitDevice("iPhone XS Max", 1242, 2688, target: 27, top: 27, bottom: 21), 5...6, false),
            (try portraitDevice("iPad 9", 1620, 2160, target: 22, top: 10, bottom: 0), 9...10, false),
            (try portraitDevice("iPhone X", 1125, 2436, target: 27, top: 27, bottom: 21), 1...2, false),
            (try portraitDevice("iPhone Pro Max", 1290, 2796, target: 22, top: 30, bottom: 17), 1...2, false),
        ]
        XCTAssertEqual([cases[0].item.screen.canvas.width, cases[0].item.screen.canvas.height], [297, 453])
        for (item, counts, touch) in cases {
            for count in counts {
                let name = "\(item.screen.name), \(count) offers"
                let shown = shopState(item, count: count, touch: touch)
                let drawn = panel(shown)
                XCTAssertFalse(overlaps(drawn.component.frame.rect, room(item.screen)), name)
                let offers = buyRegions(drawn.items)
                XCTAssertEqual(offers.map(\.tag), (0..<count).map(DisplayActionTag.buySanctuaryOffer), name)
                for offer in offers {
                    XCTAssertGreaterThanOrEqual(offer.rect.height, item.screen.minimumTouchTarget, name)
                }
                let side = TouchControlsComponent.buttonSide(state: shown, provider: provider)
                let reroll = try XCTUnwrap(rerollRegions(drawn.items).first, name)
                XCTAssertGreaterThanOrEqual(reroll.width, side, name)
                XCTAssertEqual(reroll.height, touch ? item.screen.minimumTouchTarget : side, name)
                XCTAssertTrue(contains(drawn.component.frame.rect, reroll), name)
                for tag in [DisplayActionTag.openWandAssembly, .enterWandEdit, .exitSanctuary] {
                    let button = try XCTUnwrap(hitRegions(drawn.items).first { $0.tag == tag }, "\(name): \(tag)")
                    XCTAssertEqual(button.rect.height, side, "\(name): \(tag)")
                }
            }
        }
    }

    /// Window sizes of no known device where the panel covers the player only
    /// because of the reroll's own row: rows already as low as the touch target
    /// cannot win its height back. A window 70 px taller clears the player.
    func testRerollRowStillCoversThePlayerInTheseWindowSizes() throws {
        let windows: [(width: Int, height: Int, target: Int, count: Int, touch: Bool)] = [
            (290, 650, 44, 6, true), (600, 386, 44, 6, true), (290, 430, 22, 3, true),
            (200, 750, 44, 6, false), (400, 540, 44, 6, false), (800, 334, 44, 6, false), (200, 586, 22, 6, false),
        ]
        for window in windows {
            for (height, covers) in [(window.height, true), (window.height + 70, false)] {
                let name = "\(window.width)x\(height) target \(window.target) touch \(window.touch)"
                let canvas = try XCTUnwrap(HUDCanvas(destinationWidth: window.width, destinationHeight: height), name)
                XCTAssertEqual([canvas.width, canvas.height], [window.width, height], name)
                let screen = Screen(name: name, canvas: canvas, minimumTouchTarget: window.target)
                let shown = shopState(ClearanceCase(screen: screen, insets: .zero), count: window.count,
                                      touch: window.touch)
                XCTAssertEqual(overlaps(panel(shown).component.frame.rect, room(screen)), covers, name)
            }
        }
    }

    /// The one known phone where the reroll's row costs the strip: its 44 pt
    /// target is the touch button's height, so no row can shrink, and three
    /// columns leave no readable titles.
    func testEightPlusPortraitShopCoversTheStripOnlyWithElevenOrTwelveOffers() throws {
        let phone = try portraitDevice("iPhone 8 Plus", 1080, 1920, target: 33, top: 15, bottom: 0)
        for (count, covers) in [(9, false), (10, false), (11, true), (12, true)] {
            let name = "\(count) offers"
            let shown = shopState(phone, count: count, touch: true)
            let drawn = panel(shown)
            let strip = try XCTUnwrap(WandSlotStrip.reservedFrame(state: shown, provider: provider,
                                                                  width: shown.viewportWidth), name)
            XCTAssertEqual(overlaps(drawn.component.frame.rect, strip), covers, name)
            XCTAssertEqual(buyRegions(drawn.items).count, count, name)
            XCTAssertEqual(rerollRegions(drawn.items).count, 1, name)
        }
    }

    /// On a 3x phone in landscape the three-column panel starts right of the
    /// strip and the touch buttons, so it takes no further columns although it
    /// reaches above them.
    func testPanelBesideTheTopLeftControlsKeepsItsColumns() throws {
        let phone = try XCTUnwrap(clearanceScreens().first { $0.screen.name == "iPhone landscape 3x" })
        for count in [11, 13] {
            let name = "\(count) offers"
            let shown = shopState(phone, count: count, touch: true)
            let drawn = panel(shown)
            let backing = drawn.component.frame.rect
            XCTAssertEqual(Set(buyRegions(drawn.items).map(\.rect.x)).count, 3, name)
            XCTAssertLessThan(backing.y, WandSlotStrip.bottomEdge(state: shown, provider: provider), name)

            var ui = GameUI.standard(canvas: phone.screen.canvas)
            let regions = hitRegions(ui.displayList(state: shown).items)
            let strip = try XCTUnwrap(ui.children.first { $0.id == "wandSlotStrip" }).frame.rect
            XCTAssertGreaterThan(strip.width * strip.height, 0, name)
            XCTAssertFalse(overlaps(backing, strip), name)
            for tag in (TouchControlsComponent.topLeft + TouchControlsComponent.topLeftSecondRow).map(\.tag) {
                let button = try XCTUnwrap(regions.first { $0.tag == tag }, "\(name): \(tag)").rect
                XCTAssertFalse(overlaps(backing, button), "\(name): covers \(tag)")
            }
        }
    }

    /// Two flask fills differ only at the end of their titles; no column count
    /// taken to clear the strip cuts them to the same text.
    func testLandscapePhoneShopKeepsDifferentTitlesApart() throws {
        let landscapes = try clearanceScreens().filter {
            ["iPhone landscape", "iPhone SE landscape"].contains($0.screen.name)
        }
        XCTAssertEqual(landscapes.count, 2)
        for item in landscapes {
            for touch in [true, false] {
                let name = "\(item.screen.name) touch \(touch)"
                let shown = shopState(item, count: 13, touch: touch)
                let items = panel(shown).items
                let drawn = try buyRegions(items).map { region in
                    try XCTUnwrap(texts(items).first { contains(region.rect, $0.rect) }, name).text
                }
                let titles = SanctuaryPanelComponent.rows(inventory: worstCaseShop, gold: 10_000).map(\.title)
                XCTAssertEqual(drawn.count, titles.count, name)
                for first in titles.indices {
                    for second in titles.indices where first < second && titles[first] != titles[second] {
                        XCTAssertNotEqual(drawn[first], drawn[second], "\(name): \(titles[first]), \(titles[second])")
                    }
                }
            }
        }
    }

    /// The frame the shop keeps clear of is the strip's own at the start of a
    /// cooldown, and holds the narrower one after it.
    func testReservedStripFrameHoldsTheStripThroughACooldown() throws {
        let phone = try XCTUnwrap(clearanceScreens().first { $0.screen.name == "iPhone landscape 3x" })
        var spell = Spell(blueprint: try XCTUnwrap(
            RecipeRegistry.blueprintById.values.filter { $0.cooldownTicks > 0 }.min { $0.id < $1.id }))
        var frames: [DisplayRect] = []
        for ticks in [spell.blueprint.cooldownTicks, 0] {
            spell.cooldownRemaining = ticks
            let shown = state(phone.screen, touchControls: true, safeAreaInsets: phone.insets,
                              wand: Wand(slots: [spell, nil, nil, nil], activeSlotIndex: 0))
            var strip = WandSlotStrip()
            var list = DisplayList(width: shown.viewportWidth, height: shown.viewportHeight)
            strip.renderScaled(into: &list, state: shown, provider: provider)
            let reserved = try XCTUnwrap(WandSlotStrip.reservedFrame(state: shown, provider: provider,
                                                                     width: shown.viewportWidth))
            XCTAssertTrue(contains(reserved, strip.frame.rect), "\(ticks) ticks")
            if ticks > 0 { XCTAssertEqual(reserved, strip.frame.rect) }
            frames.append(reserved)
        }
        XCTAssertEqual(frames[0], frames[1])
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
