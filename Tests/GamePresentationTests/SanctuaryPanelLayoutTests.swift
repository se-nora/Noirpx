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
            SanctuaryShopOffer(id: "spell:\(blueprint.id)", spell: Spell(blueprint: blueprint),
                               wand: nil, price: (index + 1) * 10)
        }
        return SanctuaryShopInventory(
            spellOffers: spells,
            wandOffer: SanctuaryShopOffer(id: "wand:0", spell: nil, wand: Wand(), price: 60),
            generationSeed: 42)
    }

    private let fullShopTags: [DisplayActionTag] = [
        .buySanctuarySpell(0), .buySanctuarySpell(1), .buySanctuarySpell(2), .buySanctuarySpell(3),
        .buySanctuarySpell(4), .buySanctuaryWand, .openWandAssembly, .enterWandEdit, .exitSanctuary,
    ]

    private let keys: [SanctuaryPanelKey] = [.continueRun, .editWand, .assembleWand] + (0..<6).map { .buy(row: $0) }

    private let longHoverLabel = String(repeating: "Molten obsidian slag ", count: 8)
    private let provider = ScaledFrameProvider(scale: 1, outerPadding: 8, fontSize: 12, lineHeight: 14)

    private func state(_ screen: Screen,
                       shop: SanctuaryShopInventory? = nil,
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
                       hoverLabel: String? = nil) -> DisplayListState {
        let wand = Wand(slots: [Spell(blueprint: .placeholder), nil, nil, nil], activeSlotIndex: 0)
        let sanctuary = SanctuaryState.inSanctuary(level: 1, shopInventory: shop ?? fullShop, enteredAtTick: 10)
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
        shop.spellOffers += shop.spellOffers.prefix(2)
        let rows = SanctuaryPanelComponent.rows(inventory: shop, gold: 1000)
        XCTAssertEqual(rows.count, 8)
        XCTAssertEqual(rows.map { $0.key != nil }, [true, true, true, true, true, true, false, false])
        XCTAssertEqual(rows.last?.tag, .buySanctuaryWand)
    }

    func testUnaffordableRowsAreDimAndCannotBeClicked() throws {
        for screen in try screens() {
            let drawn = panel(state(screen, runGold: 30))
            XCTAssertEqual(actionRegions(drawn.items).map(\.tag),
                           [.buySanctuarySpell(0), .buySanctuarySpell(1), .buySanctuarySpell(2),
                            .openWandAssembly, .enterWandEdit, .exitSanctuary], screen.name)
            let colors = Dictionary(texts(drawn.items).map { ($0.text, $0.color) }, uniquingKeysWith: { first, _ in first })
            XCTAssertEqual(colors["30 gold"], HUDPanelStyle.text, screen.name)
            XCTAssertEqual(colors["40 gold"], HUDPanelStyle.dim, screen.name)
            XCTAssertEqual(colors["60 gold"], HUDPanelStyle.dim, screen.name)
        }
    }

    func testEmptyShopSaysSoldOutAndKeepsTheButtons() throws {
        let empty = SanctuaryShopInventory(spellOffers: [], wandOffer: nil, generationSeed: 42)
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
        let long = SanctuaryShopInventory(
            spellOffers: [SanctuaryShopOffer(id: String(repeating: "x", count: 200), spell: nil, wand: nil, price: 5)],
            wandOffer: nil, generationSeed: 42)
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
                       [.exitSanctuary, .enterWandEdit, .openWandAssembly, .buySanctuarySpell(0),
                        .buySanctuarySpell(1), .buySanctuarySpell(2), .buySanctuarySpell(3),
                        .buySanctuarySpell(4), .buySanctuaryWand])
        XCTAssertEqual(keys.map { tag($0, gold: 30) },
                       [.exitSanctuary, .enterWandEdit, .openWandAssembly, .buySanctuarySpell(0),
                        .buySanctuarySpell(1), .buySanctuarySpell(2), nil, nil, nil])
        var oneSpell = fullShop
        oneSpell.spellOffers = Array(oneSpell.spellOffers.prefix(1))
        oneSpell.wandOffer = nil
        XCTAssertNil(tag(.buy(row: 1), gold: 1000, shop: oneSpell))
    }

    func testPanelKeysFromCharacters() {
        let characters: [Character] = ["\r", "e", "p", "g", "h", "j", "k", "l", "u"]
        XCTAssertEqual(characters.map { SanctuaryPanelKey(character: $0) }, keys)
        XCTAssertEqual(keys.map(\.label), ["Return", "E", "P", "G", "H", "J", "K", "L", "U"])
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

    private func overlaps(_ a: DisplayRect, _ b: DisplayRect) -> Bool {
        a.x < b.x + b.width && b.x < a.x + a.width && a.y < b.y + b.height && b.y < a.y + a.height
    }
}
