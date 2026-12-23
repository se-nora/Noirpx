import XCTest
@testable import GamePresentation
import SimulationCore

/// Pins the sanctuary's free perk choice on screen: the panel with its three
/// rows, where it goes on each screen, how the strip and the shop make room
/// for it (the shop stays as it is wherever the panel fits), and the keys and
/// clicks that take a perk.
final class SanctuaryPerkPanelTests: XCTestCase {

    // MARK: Fixtures

    private struct Screen {
        let name: String
        let canvas: HUDCanvas
        /// 44 points in canvas pixels, as the app publishes it.
        let minimumTouchTarget: Int
    }

    private struct Case {
        let label: String
        let screen: Screen
        let insets: HUDInsets
    }

    private let provider = ScaledFrameProvider(scale: 1, outerPadding: 8, fontSize: 12, lineHeight: 14)
    private let longHoverLabel = String(repeating: "Molten obsidian slag ", count: 8)

    private let open = SanctuaryPerkChoice(offers: [.fireImmunity, .glassCannon, .bloodMoney], taken: nil)
    private let taken = SanctuaryPerkChoice(offers: [.fireImmunity, .glassCannon, .bloodMoney], taken: .glassCannon)

    private let longestBlueprints = Array(RecipeRegistry.blueprintById.values
        .sorted { $0.name.count != $1.name.count ? $0.name.count > $1.name.count : $0.id < $1.id }
        .prefix(5))

    /// Five spells priced 10 to 50 and a wand for 60.
    private var fullShop: SanctuaryShopInventory {
        let spells = longestBlueprints.enumerated().map { index, blueprint in
            SanctuaryShopOffer(id: "spell:\(blueprint.id)", item: .spell(Spell(blueprint: blueprint)),
                               price: (index + 1) * 10)
        }
        return SanctuaryShopInventory(
            offers: spells + [SanctuaryShopOffer(id: "wand:0", item: .wand(Wand()), price: 60)],
            generationSeed: 42)
    }

    /// Four spells and the wand.
    private var fiveRowShop: SanctuaryShopInventory {
        var shop = fullShop
        shop.offers.remove(at: 4)
        return shop
    }

    private var oneOfferShop: SanctuaryShopInventory {
        var shop = fullShop
        shop.offers = Array(shop.offers.prefix(1))
        return shop
    }

    private var soldOutShop: SanctuaryShopInventory {
        SanctuaryShopInventory(offers: [], generationSeed: 42)
    }

    private let panelKeys: [SanctuaryPanelKey] = [.continueRun, .editWand, .assembleWand]
        + (0..<6).map { .buy(row: $0) } + (0..<3).map { .takePerk(row: $0) }

    private func canvas(_ width: Int, _ height: Int) throws -> HUDCanvas {
        try XCTUnwrap(HUDCanvas(destinationWidth: width, destinationHeight: height))
    }

    /// The screens and insets the shop's own tests cover: the macOS window and
    /// iPhone SE portrait with and without insets, and four phones in landscape.
    private func clearanceCases() throws -> [Case] {
        let window = try canvas(2686, 1534)
        let phone = try canvas(750, 1334)
        func touchTarget(_ pixelScale: Int) -> Int { Int((88.0 / Double(pixelScale)).rounded(.up)) }
        let insets = HUDInsets(top: 24, left: 10, bottom: 17, right: 6)
        var cases: [Case] = []
        for screen in [Screen(name: "macOS", canvas: window, minimumTouchTarget: touchTarget(window.pixelScale)),
                       Screen(name: "iPhone SE portrait", canvas: phone,
                              minimumTouchTarget: touchTarget(phone.pixelScale))] {
            cases.append(Case(label: "\(screen.name) plain", screen: screen, insets: .zero))
            cases.append(Case(label: "\(screen.name) insets", screen: screen, insets: insets))
        }
        let phones: [(name: String, drawable: (width: Int, height: Int), touchTarget: Int, insets: HUDInsets)] = [
            ("iPhone landscape", (852, 393), 44, HUDInsets(top: 0, left: 59, bottom: 21, right: 59)),
            ("iPhone SE landscape", (667, 375), 44, .zero),
            ("iPhone landscape 3x", (2556, 1179), 66, HUDInsets(left: 89, bottom: 32, right: 89)),
            ("iPhone mini landscape", (2340, 1080), 64, HUDInsets(left: 72, bottom: 31, right: 72)),
        ]
        for item in phones {
            let screen = Screen(name: item.name, canvas: try canvas(item.drawable.width, item.drawable.height),
                                minimumTouchTarget: item.touchTarget)
            cases.append(Case(label: item.name, screen: screen, insets: item.insets))
        }
        return cases
    }

    /// The 3x phone and the iPad in portrait, where no placement keeps the
    /// perk choice off the player or the shop, with the shop's rect.
    private func portraitCases() throws -> [(item: Case, shop: DisplayRect)] {
        [(Case(label: "3x portrait",
               screen: Screen(name: "3x portrait", canvas: try canvas(1179, 2556), minimumTouchTarget: 27),
               insets: HUDInsets(top: 36, bottom: 21)),
          DisplayRect(x: 26, y: 156, width: 182, height: 262)),
         (Case(label: "iPad portrait",
               screen: Screen(name: "iPad portrait", canvas: try canvas(2048, 2732), minimumTouchTarget: 15),
               insets: HUDInsets(top: 4, bottom: 3)),
          DisplayRect(x: 8, y: 126, width: 325, height: 254))]
    }

    private func state(_ screen: Screen,
                       shop: SanctuaryShopInventory? = nil,
                       choice: SanctuaryPerkChoice? = nil,
                       runGold: Int = 1000,
                       sanctuaryState: SanctuaryState? = nil,
                       touchControls: Bool = false,
                       safeAreaInsets: HUDInsets = .zero,
                       hoverLabel: String? = nil,
                       wand carried: Wand? = nil) -> DisplayListState {
        let wand = carried ?? Wand(slots: [Spell(blueprint: .placeholder), nil, nil, nil], activeSlotIndex: 0)
        let sanctuary = SanctuaryState.inSanctuary(SanctuaryVisit(
            level: 1, shopInventory: shop ?? fullShop, enteredAtTick: 10, perkChoice: choice ?? open))
        return DisplayListState(
            version: "0.0.0",
            worldKind: .cave,
            seed: 42,
            worldWidth: 1024,
            worldHeight: 512,
            tick: 10,
            outcome: .playing,
            health: 2,
            maxHealth: 3,
            runGold: runGold,
            flaskContents: [.water: 3],
            flaskCapacity: 10,
            selectedMaterial: .sand,
            wand: wand,
            nextWandSlot: 0,
            hoverLabel: hoverLabel,
            touchControls: touchControls,
            minimumTouchTarget: screen.minimumTouchTarget,
            sanctuaryState: sanctuaryState ?? sanctuary,
            viewportWidth: screen.canvas.width,
            viewportHeight: screen.canvas.height,
            safeAreaInsets: safeAreaInsets)
    }

    private func rowHeight(_ shown: DisplayListState) -> Int {
        TouchControlsComponent.buttonSide(state: shown, provider: provider)
    }

    // MARK: Reading a drawing

    private func hitRegions(_ items: [DisplayItem]) -> [(rect: DisplayRect, tag: DisplayActionTag)] {
        items.compactMap {
            if case .hitRegion(let rect, let tag) = $0 { return (rect, tag) }
            return nil
        }
    }

    private func texts(_ items: [DisplayItem]) -> [(text: String, rect: DisplayRect, color: DisplayColor)] {
        items.compactMap {
            if case .text(let rect, let runs, _) = $0, let run = runs.first { return (run.text, rect, run.color) }
            return nil
        }
    }

    private func isPerkTag(_ tag: DisplayActionTag) -> Bool {
        if case .takeSanctuaryPerk = tag { return true }
        return false
    }

    private func isBuyTag(_ tag: DisplayActionTag) -> Bool {
        switch tag {
        case .buySanctuaryOffer: return true
        default: return false
        }
    }

    private func overlaps(_ a: DisplayRect, _ b: DisplayRect) -> Bool {
        a.x < b.x + b.width && b.x < a.x + a.width && a.y < b.y + b.height && b.y < a.y + a.height
    }

    private func size(_ rect: DisplayRect) -> Int { rect.width * rect.height }

    /// The component `id` of a tree drawn for `shown`, rendered alone: its
    /// frame and items.
    private func alone(_ id: String, _ ui: GameUI, _ shown: DisplayListState)
        -> (frame: DisplayRect, items: [DisplayItem]) {
        var component = ui.children.first { $0.id == id }!
        var list = DisplayList(width: shown.viewportWidth, height: shown.viewportHeight)
        component.renderScaled(into: &list, state: shown, provider: provider)
        return (component.frame.rect, list.items)
    }

    private func shopFrame(_ shown: DisplayListState) -> DisplayRect {
        alone("sanctuaryPanel", GameUI.standard(canvas: canvas(of: shown)), shown).frame
    }

    private func canvas(of shown: DisplayListState) -> HUDCanvas {
        HUDCanvas(destinationWidth: shown.viewportWidth, destinationHeight: shown.viewportHeight)!
    }

    private func perkPlacement(_ shown: DisplayListState) -> SanctuaryPerkPlacement? {
        SanctuaryPerkPanelComponent.placement(state: shown, provider: provider,
                                              width: shown.viewportWidth, height: shown.viewportHeight)
    }

    private func perkPanel(_ shown: DisplayListState) -> (frame: DisplayRect, items: [DisplayItem]) {
        alone("sanctuaryPerkPanel", GameUI.standard(canvas: canvas(of: shown)), shown)
    }

    private func drawnList(_ shown: DisplayListState) -> DisplayList {
        var ui = GameUI.standard(canvas: canvas(of: shown))
        return ui.displayList(state: shown)
    }

    // MARK: Panel

    func testOpenChoiceShowsThreeRowsWithNameEffectAndTag() throws {
        let screen = Screen(name: "macOS", canvas: try canvas(895, 511), minimumTouchTarget: 30)
        let shown = state(screen)
        let drawn = perkPanel(shown)
        let lines = texts(drawn.items).map(\.text)
        XCTAssertEqual(lines, ["Free perk",
                               "[Y] Fire Immunity", "Free", "No fire, lava or acid damage",
                               "[I] Glass Cannon", "Free", "Hits twice, take 50% more",
                               "[O] Blood Money", "Free", "Gold +50%, less max health"])
        let tags = hitRegions(drawn.items).map(\.tag)
        XCTAssertEqual(tags, [.hudPanel, .takeSanctuaryPerk(.fireImmunity), .takeSanctuaryPerk(.glassCannon),
                              .takeSanctuaryPerk(.bloodMoney)])
        for region in hitRegions(drawn.items).dropFirst() {
            XCTAssertTrue(overlaps(region.rect, drawn.frame), "\(region.tag)")
        }

        let touching = texts(perkPanel(state(screen, touchControls: true)).items).map(\.text)
        XCTAssertEqual(touching.filter { $0.hasPrefix("[") }, [], "no key hints with touch controls")
        XCTAssertTrue(touching.contains("Fire Immunity"))
    }

    func testTakenChoiceHasNoPerkTagsAndMarksTakenRow() throws {
        let screen = Screen(name: "macOS", canvas: try canvas(895, 511), minimumTouchTarget: 30)
        let shown = state(screen, choice: taken)
        let drawn = perkPanel(shown)
        XCTAssertEqual(hitRegions(drawn.items).map(\.tag), [.hudPanel])
        XCTAssertEqual(hitRegions(drawn.items).map(\.rect), [drawn.frame])
        XCTAssertFalse(hitRegions(drawn.items).contains { isPerkTag($0.tag) })

        let lines = texts(drawn.items)
        XCTAssertEqual(lines.map(\.text), ["Perk taken",
                                           "Fire Immunity", "No fire, lava or acid damage",
                                           "Glass Cannon", "Taken", "Hits twice, take 50% more",
                                           "Blood Money", "Gold +50%, less max health"])
        XCTAssertEqual(lines.first { $0.text == "Glass Cannon" }?.color, HUDPanelStyle.selected)
        XCTAssertEqual(lines.first { $0.text == "Fire Immunity" }?.color, HUDPanelStyle.dim)
        XCTAssertEqual(lines.first { $0.text == "Blood Money" }?.color, HUDPanelStyle.dim)
        let marks = drawn.items.compactMap { item -> DisplayRect? in
            if case .fillRect(let rect, let color) = item, color == HUDPanelStyle.selectedRow { return rect }
            return nil
        }
        XCTAssertEqual(marks.count, 1)
        let side = rowHeight(shown)
        XCTAssertEqual(marks.first?.height, side)
        let glass = try XCTUnwrap(lines.first { $0.text == "Glass Cannon" })
        XCTAssertLessThanOrEqual(try XCTUnwrap(marks.first).y, glass.rect.y)
    }

    func testEmptyChoiceDrawsNoPerkSection() throws {
        for item in try clearanceCases() + portraitCases().map(\.item) {
            for touch in [true, false] {
                let shown = state(item.screen, choice: .empty, touchControls: touch, safeAreaInsets: item.insets,
                                  hoverLabel: longHoverLabel)
                let name = "\(item.label) touch \(touch)"
                XCTAssertNil(perkPlacement(shown), name)
                XCTAssertEqual(perkPanel(shown).items, [], name)
                XCTAssertEqual(perkPanel(shown).frame.width * perkPanel(shown).frame.height, 0, name)

                var ui = GameUI.standard(canvas: item.screen.canvas)
                let list = ui.displayList(state: shown)
                var before: [DisplayItem] = []
                for var component in ui.children where component.id != "sanctuaryPerkPanel" {
                    var each = DisplayList(width: list.width, height: list.height)
                    component.renderScaled(into: &each, state: shown, provider: provider)
                    before += each.items
                }
                XCTAssertEqual(list.items, before, name)
                XCTAssertFalse(hitRegions(list.items).contains { isPerkTag($0.tag) }, name)
                XCTAssertTrue(hitRegions(list.items).contains { isBuyTag($0.tag) }, name)
            }
        }
    }

    func testPerkKeysMapToRowTags() throws {
        let screen = Screen(name: "macOS", canvas: try canvas(895, 511), minimumTouchTarget: 30)
        let shown = state(screen)
        XCTAssertEqual(["y", "i", "o"].compactMap { SanctuaryPanelKey(character: $0) },
                       [.takePerk(row: 0), .takePerk(row: 1), .takePerk(row: 2)])
        XCTAssertEqual((0..<3).map { SanctuaryPanelComponent.actionTag(for: .takePerk(row: $0), state: shown) },
                       [.takeSanctuaryPerk(.fireImmunity), .takeSanctuaryPerk(.glassCannon),
                        .takeSanctuaryPerk(.bloodMoney)])
        XCTAssertNil(SanctuaryPanelComponent.actionTag(for: .takePerk(row: 3), state: shown))

        let two = SanctuaryPerkChoice(offers: [.maxHealth, .goldMagnet], taken: nil)
        let fewer = state(screen, choice: two)
        XCTAssertEqual((0..<3).map { SanctuaryPanelComponent.actionTag(for: .takePerk(row: $0), state: fewer) },
                       [.takeSanctuaryPerk(.maxHealth), .takeSanctuaryPerk(.goldMagnet), nil])

        let away = state(screen, sanctuaryState: .notInSanctuary)
        for row in 0..<3 {
            XCTAssertNil(SanctuaryPanelComponent.actionTag(for: .takePerk(row: row), state: away))
        }
    }

    func testPerkKeysInactiveAfterTake() throws {
        let macOS = Screen(name: "macOS", canvas: try canvas(895, 511), minimumTouchTarget: 30)
        var shown = [state(macOS, choice: taken), state(macOS, choice: .empty)]
        for (item, _) in try portraitCases().map({ ($0.item, $0.shop) }) {
            shown.append(state(item.screen, choice: taken, touchControls: true, safeAreaInsets: item.insets))
        }
        for afterTake in shown {
            for row in 0..<3 {
                XCTAssertNil(SanctuaryPanelComponent.actionTag(for: .takePerk(row: row), state: afterTake), "\(row)")
            }
        }
    }

    // MARK: Placement

    private struct Expected {
        let strip: Bool
        let rect: DisplayRect
    }

    /// Where the 3-offer choice goes on each screen, keyed by case label and
    /// touch controls on or off: under the strip, or in the strip's place.
    private func expectedPlacements() -> [String: Expected] {
        func below(_ x: Int, _ y: Int, _ height: Int) -> Expected {
            Expected(strip: false, rect: DisplayRect(x: x, y: y, width: 204, height: height))
        }
        func place(_ x: Int, _ y: Int, _ height: Int) -> Expected {
            Expected(strip: true, rect: DisplayRect(x: x, y: y, width: 204, height: height))
        }
        return [
            "macOS plain true": below(8, 128, 120), "macOS plain false": below(8, 114, 120),
            "macOS insets true": below(18, 152, 120), "macOS insets false": below(18, 138, 120),
            "iPhone SE portrait plain true": below(8, 152, 156),
            "iPhone SE portrait plain false": below(8, 114, 156),
            "iPhone SE portrait insets true": place(18, 142, 156),
            "iPhone SE portrait insets false": below(18, 138, 156),
            "iPhone landscape true": place(67, 118, 156), "iPhone landscape false": below(67, 114, 156),
            "iPhone SE landscape true": place(8, 118, 156), "iPhone SE landscape false": below(8, 114, 156),
            "iPhone landscape 3x true": below(97, 196, 222), "iPhone landscape 3x false": below(97, 114, 222),
            "iPhone mini landscape true": place(80, 158, 216), "iPhone mini landscape false": below(80, 114, 216),
        ]
    }

    /// The perk panel keeps off the player, the shop, the HUD bar, the strip,
    /// the touch buttons and the hover pill, inside the safe area, and its rows
    /// are as tall as the shop's.
    private func assertPerkPanelClear(_ item: Case, touch: Bool, expected: Expected, shopRect: DisplayRect? = nil,
                                      file: StaticString = #filePath, line: UInt = #line) throws {
        let name = "\(item.label) touch \(touch)"
        let shown = state(item.screen, touchControls: touch, safeAreaInsets: item.insets, hoverLabel: longHoverLabel)
        let placement = try XCTUnwrap(perkPlacement(shown), name, file: file, line: line)
        XCTAssertEqual(placement.rect, expected.rect, name, file: file, line: line)
        if expected.strip {
            XCTAssertEqual(placement, .stripPlace(expected.rect), name, file: file, line: line)
        } else {
            XCTAssertEqual(placement, .belowStrip(expected.rect), name, file: file, line: line)
        }

        var ui = GameUI.standard(canvas: item.screen.canvas)
        let list = ui.displayList(state: shown)
        let drawn = perkPanel(shown)
        XCTAssertEqual(drawn.frame, expected.rect, name, file: file, line: line)
        let width = item.screen.canvas.width
        let height = item.screen.canvas.height
        XCTAssertGreaterThanOrEqual(drawn.frame.x, item.insets.left, name, file: file, line: line)
        XCTAssertGreaterThanOrEqual(drawn.frame.y, item.insets.top, name, file: file, line: line)
        XCTAssertLessThanOrEqual(drawn.frame.x + drawn.frame.width, width - item.insets.right, name,
                                 file: file, line: line)
        XCTAssertLessThanOrEqual(drawn.frame.y + drawn.frame.height, height - item.insets.bottom, name,
                                 file: file, line: line)

        let room = SanctuaryPanelComponent.playerScreenRect(width: width, height: height)
        XCTAssertFalse(overlaps(drawn.frame, room), "\(name): covers the player", file: file, line: line)
        let shop = alone("sanctuaryPanel", ui, shown).frame
        XCTAssertFalse(overlaps(drawn.frame, shop), "\(name): covers the shop", file: file, line: line)
        if let shopRect {
            XCTAssertEqual(shop, shopRect, name, file: file, line: line)
        }
        for id in ["hudBar", "wandSlotStrip", "hoverLabel"] {
            let frame = alone(id, ui, shown).frame
            if size(frame) > 0 {
                XCTAssertFalse(overlaps(drawn.frame, frame), "\(name): covers \(id)", file: file, line: line)
            }
        }
        XCTAssertGreaterThan(size(alone("hudBar", ui, shown).frame), 0, name, file: file, line: line)
        XCTAssertGreaterThan(size(alone("hoverLabel", ui, shown).frame), 0, name, file: file, line: line)
        let strip = alone("wandSlotStrip", ui, shown).frame
        XCTAssertEqual(size(strip) == 0, expected.strip, "\(name): strip", file: file, line: line)
        let buttons = hitRegions(alone("touchControls", ui, shown).items)
        XCTAssertEqual(!buttons.isEmpty, touch, name, file: file, line: line)
        for button in buttons {
            XCTAssertFalse(overlaps(drawn.frame, button.rect), "\(name): covers \(button.tag)",
                           file: file, line: line)
        }

        let rows = hitRegions(list.items).filter { isPerkTag($0.tag) }
        XCTAssertEqual(rows.map(\.tag), open.offers.map { .takeSanctuaryPerk($0) }, name, file: file, line: line)
        let side = rowHeight(shown)
        for row in rows {
            XCTAssertEqual(row.rect.height, side, "\(name): \(row.tag)", file: file, line: line)
        }
    }

    func testPerkPanelPlacementPerScreen() throws {
        let table = expectedPlacements()
        for item in try clearanceCases() {
            for touch in [true, false] {
                let key = "\(item.label) \(touch)"
                try assertPerkPanelClear(item, touch: touch, expected: try XCTUnwrap(table[key], key))
            }
        }
        XCTAssertEqual(table.count, try clearanceCases().count * 2)

        let narrow = Case(label: "narrow tall",
                          screen: Screen(name: "narrow tall", canvas: try canvas(235, 640), minimumTouchTarget: 30),
                          insets: .zero)
        try assertPerkPanelClear(
            narrow, touch: true,
            expected: Expected(strip: false, rect: DisplayRect(x: 8, y: 128, width: 204, height: 120)),
            shopRect: DisplayRect(x: 8, y: 352, width: 219, height: 216))

        for (item, shop) in try portraitCases().map({ ($0.item, $0.shop) }) {
            let shown = state(item.screen, touchControls: true, safeAreaInsets: item.insets,
                              hoverLabel: longHoverLabel)
            XCTAssertEqual(perkPlacement(shown), .inShop, item.label)
            XCTAssertEqual(perkPanel(shown).items, [], item.label)
            XCTAssertEqual(shopFrame(shown), shop, item.label)
        }
    }

    func testShopGeometryIndependentOfPerkChoice() throws {
        let shops = [fullShop, fiveRowShop]
        let cases = try clearanceCases() + portraitCases().map(\.item)
            + [Case(label: "narrow tall",
                    screen: Screen(name: "narrow tall", canvas: try canvas(235, 640), minimumTouchTarget: 30),
                    insets: .zero)]
        for item in cases {
            for touch in [true, false] {
                for shop in shops {
                    let perkFree = shopFrame(state(item.screen, shop: shop, choice: .empty, touchControls: touch,
                                                   safeAreaInsets: item.insets, hoverLabel: longHoverLabel))
                    for count in 1...3 {
                        let choice = SanctuaryPerkChoice(offers: Array(open.offers.prefix(count)), taken: nil)
                        let shown = state(item.screen, shop: shop, choice: choice, touchControls: touch,
                                          safeAreaInsets: item.insets, hoverLabel: longHoverLabel)
                        XCTAssertEqual(shopFrame(shown), perkFree,
                                       "\(item.label) touch \(touch) offers \(count) rows \(shop.offers.count)")
                    }
                }
            }
        }
    }

    func testInShopPageGrowsForFewOfferLines() throws {
        let lineHeight = provider.scaled(HUDPanelStyle.lineHeight)
        for (item, _) in try portraitCases().map({ ($0.item, $0.shop) }) {
            for (shopName, shop) in [("sold out", soldOutShop), ("one offer", oneOfferShop)] {
                let base = state(item.screen, shop: shop, choice: .empty, touchControls: true,
                                 safeAreaInsets: item.insets, hoverLabel: longHoverLabel)
                let side = rowHeight(base)
                let perkFreeOffersHeight = shop.offers.isEmpty ? lineHeight : side
                let perkFree = shopFrame(base)
                let top = item.insets.top + provider.outerPadding
                for count in 1...3 {
                    let name = "\(item.label) \(shopName) offers \(count)"
                    let choice = SanctuaryPerkChoice(offers: Array(open.offers.prefix(count)), taken: nil)
                    let shown = state(item.screen, shop: shop, choice: choice, touchControls: true,
                                      safeAreaInsets: item.insets, hoverLabel: longHoverLabel)
                    let page = shopFrame(shown)
                    let growth = max(0, count * side - perkFreeOffersHeight)
                    if perkPlacement(shown) == .inShop {
                        XCTAssertEqual(page.y + page.height, perkFree.y + perkFree.height, name)
                        XCTAssertEqual(page.height, perkFree.height + growth, name)
                        XCTAssertGreaterThanOrEqual(page.y, top, name)
                    } else {
                        XCTAssertEqual(page, perkFree, name)
                        XCTAssertLessThan(count, 3, name)
                    }
                    if count == 3 {
                        XCTAssertEqual(perkPlacement(shown), .inShop, name)
                        XCTAssertGreaterThan(growth, 0, name)
                    }
                }
            }
        }
    }

    func testFallbackScreensShowPerkPageInShop() throws {
        for (item, shopRect) in try portraitCases().map({ ($0.item, $0.shop) }) {
            let shown = state(item.screen, choice: open, touchControls: true, safeAreaInsets: item.insets,
                              hoverLabel: longHoverLabel)
            let list = drawnList(shown)
            let tags = hitRegions(list.items).map(\.tag)
            XCTAssertEqual(tags.filter(isPerkTag), open.offers.map { .takeSanctuaryPerk($0) }, item.label)
            XCTAssertEqual(tags.filter(isBuyTag), [], item.label)
            XCTAssertTrue(tags.contains(.exitSanctuary), item.label)
            XCTAssertEqual(shopFrame(shown), shopRect, item.label)
            let page = texts(alone("sanctuaryPanel", GameUI.standard(canvas: item.screen.canvas), shown).items)
            XCTAssertFalse(page.contains { $0.text.hasSuffix("..") }, "\(item.label): \(page.map(\.text))")
            XCTAssertTrue(page.contains { $0.text == "Fire Immunity" }, item.label)

            let afterTake = state(item.screen, choice: taken, touchControls: true, safeAreaInsets: item.insets,
                                  hoverLabel: longHoverLabel)
            let after = hitRegions(drawnList(afterTake).items).map(\.tag)
            XCTAssertEqual(after.filter(isPerkTag), [], item.label)
            XCTAssertEqual(after.filter(isBuyTag),
                           (0..<6).map(DisplayActionTag.buySanctuaryOffer), item.label)
            let header = texts(alone("sanctuaryPanel", GameUI.standard(canvas: item.screen.canvas), afterTake).items)
                .first?.text
            XCTAssertEqual(header, "Gold 1000, took Glass Cannon", item.label)

            let top = item.insets.top + provider.outerPadding
            for shop in [fiveRowShop, soldOutShop] {
                let crowded = state(item.screen, shop: shop, choice: open, touchControls: true,
                                    safeAreaInsets: item.insets, hoverLabel: longHoverLabel)
                XCTAssertGreaterThanOrEqual(shopFrame(crowded).y, top, "\(item.label) rows \(shop.offers.count)")
                XCTAssertEqual(hitRegions(drawnList(crowded).items).map(\.tag).filter(isPerkTag).count, 3,
                               "\(item.label) rows \(shop.offers.count)")
            }
        }
    }

    /// On the two screens that list the perks in the shop the Reroll button is
    /// dim and unclickable while they are listed, and active once one is taken;
    /// where the perk panel sits beside the shop it is active.
    func testRerollIsDimWhileTheShopListsThePerks() throws {
        func reroll(_ items: [DisplayItem]) -> (regions: [DisplayRect], colors: [DisplayColor]) {
            (hitRegions(items).filter { $0.tag == .rerollSanctuaryShop }.map(\.rect),
             texts(items).filter { $0.text == SanctuaryPanelComponent.rerollLabel }.map(\.color))
        }
        for (item, _) in try portraitCases().map({ ($0.item, $0.shop) }) {
            let page = state(item.screen, choice: open, runGold: 1000, touchControls: true,
                             safeAreaInsets: item.insets, hoverLabel: longHoverLabel)
            XCTAssertEqual(perkPlacement(page), .inShop, item.label)
            let pageDrawn = reroll(drawnList(page).items)
            XCTAssertEqual(pageDrawn.regions, [], item.label)
            XCTAssertEqual(pageDrawn.colors, [HUDPanelStyle.dim], item.label)

            let afterTake = state(item.screen, choice: taken, runGold: 1000, touchControls: true,
                                  safeAreaInsets: item.insets, hoverLabel: longHoverLabel)
            let takenDrawn = reroll(drawnList(afterTake).items)
            XCTAssertEqual(takenDrawn.regions.count, 1, item.label)
            XCTAssertEqual(takenDrawn.colors, [HUDPanelStyle.text], item.label)

            if item.screen.name == "3x portrait" {
                XCTAssertEqual(shopFrame(page), shopFrame(afterTake), item.label)
                XCTAssertEqual(hitRegions(drawnList(page).items).filter { isPerkTag($0.tag) }.map(\.rect.height),
                               [32, 32, 32], item.label)
            }
        }

        let mac = Screen(name: "macOS", canvas: try canvas(895, 511), minimumTouchTarget: 30)
        let beside = state(mac, choice: open, runGold: 1000)
        XCTAssertNotEqual(perkPlacement(beside), .inShop)
        let besideDrawn = reroll(drawnList(beside).items)
        XCTAssertEqual(besideDrawn.regions.count, 1)
        XCTAssertEqual(besideDrawn.colors, [HUDPanelStyle.text])
    }

    /// Whenever the shop lists the perks in place of its offers, the Reroll
    /// button would replace offers nobody sees, so it never has a hit region
    /// there (the shop's own `renderScaled` reads the page from the provider it
    /// is given). Swept over canvases at a provider scale of 2, which
    /// `GameUI.standard` does not build for these sizes; elsewhere the control
    /// is active.
    func testRerollInertOnPerkPageAtScaleTwoProvider() throws {
        let doubled = ScaledFrameProvider(scale: 2, outerPadding: 8, fontSize: 12, lineHeight: 14)
        let sizes = stride(from: 150, through: 1500, by: 50).flatMap { width in
            stride(from: 250, through: 1500, by: 50).map { (width, $0) }
        }
        var activeCount = 0
        for (width, height) in sizes {
            let screen = Screen(name: "\(width)x\(height)", canvas: try canvas(width, height),
                                minimumTouchTarget: 30)
            for touch in [true, false] {
                let shown = state(screen, choice: open, runGold: 1000, touchControls: touch)
                let inShop = SanctuaryPerkPanelComponent.placement(
                    state: shown, provider: doubled, width: shown.viewportWidth, height: shown.viewportHeight) == .inShop
                var component = SanctuaryPanelComponent()
                var list = DisplayList(width: shown.viewportWidth, height: shown.viewportHeight)
                component.renderScaled(into: &list, state: shown, provider: doubled)
                let regions = hitRegions(list.items).filter { $0.tag == .rerollSanctuaryShop }
                let colors = texts(list.items).filter { $0.text == SanctuaryPanelComponent.rerollLabel }.map(\.color)
                let name = "\(screen.name) touch \(touch)"
                if inShop {
                    XCTAssertEqual(regions.count, 0, name)
                    XCTAssertEqual(colors, [HUDPanelStyle.dim], name)
                } else {
                    activeCount += 1
                    XCTAssertEqual(regions.count, 1, name)
                    XCTAssertEqual(colors, [HUDPanelStyle.text], name)
                }
            }
        }
        XCTAssertGreaterThan(activeCount, 0, "some canvas shows the active control beside the perk panel")
    }

    func testStripYieldsOnlyInStripPlace() throws {
        let cases = try clearanceCases()
        let landscape = try XCTUnwrap(cases.first { $0.label == "iPhone landscape" })
        let withChoice = state(landscape.screen, touchControls: true, safeAreaInsets: landscape.insets)
        let without = state(landscape.screen, choice: .empty, touchControls: true, safeAreaInsets: landscape.insets)
        XCTAssertEqual(size(alone("wandSlotStrip", GameUI.standard(canvas: landscape.screen.canvas), withChoice).frame),
                       0)
        XCTAssertGreaterThan(size(alone("wandSlotStrip", GameUI.standard(canvas: landscape.screen.canvas), without).frame),
                             0)

        let mac = try XCTUnwrap(cases.first { $0.label == "macOS plain" })
        for touch in [true, false] {
            let name = "macOS touch \(touch)"
            let ui = GameUI.standard(canvas: mac.screen.canvas)
            let withChoice = alone("wandSlotStrip", ui, state(mac.screen, touchControls: touch))
            let without = alone("wandSlotStrip", ui, state(mac.screen, choice: .empty, touchControls: touch))
            XCTAssertGreaterThan(size(withChoice.frame), 0, name)
            XCTAssertEqual(withChoice.frame, without.frame, name)
            XCTAssertEqual(withChoice.items, without.items, name)
        }
    }

    func testHiddenStripBottomEdgeIsHudEdge() throws {
        let mac = Screen(name: "macOS", canvas: try canvas(895, 511), minimumTouchTarget: 30)
        var noSlots = Wand()
        noSlots.capacity = 0
        XCTAssertEqual(noSlots.capacity, 0)
        for touch in [true, false] {
            let name = "touch \(touch)"
            let shown = state(mac, touchControls: touch, wand: noSlots)
            let edge = WandSlotStrip.edge(state: shown, provider: provider)
            XCTAssertFalse(WandSlotStrip.isDrawn(state: shown), name)
            XCTAssertEqual(WandSlotStrip.bottomEdge(state: shown, provider: provider), edge, name)
            let placement = try XCTUnwrap(perkPlacement(shown), name)
            guard case .belowStrip(let rect) = placement else { return XCTFail("\(name): \(placement)") }
            XCTAssertEqual(rect.y, edge + provider.outerPadding, name)
            let ui = GameUI.standard(canvas: mac.canvas)
            XCTAssertEqual(size(alone("wandSlotStrip", ui, shown).frame), 0, name)
        }
    }

    // MARK: Keys

    func testBuyKeysInactiveWhileShopShowsPerkPage() throws {
        let buyKeys: [Character] = ["g", "h", "j", "k", "l", "u"]
        func tag(_ character: Character, _ shown: DisplayListState) throws -> DisplayActionTag? {
            SanctuaryPanelComponent.actionTag(for: try XCTUnwrap(SanctuaryPanelKey(character: character)),
                                              state: shown)
        }
        let offerTags = (0..<6).map(DisplayActionTag.buySanctuaryOffer)
        for (item, _) in try portraitCases().map({ ($0.item, $0.shop) }) {
            let shown = state(item.screen, choice: open, touchControls: true, safeAreaInsets: item.insets,
                              hoverLabel: longHoverLabel)
            XCTAssertEqual(try buyKeys.map { try tag($0, shown) }, Array(repeating: nil, count: 6), item.label)
            XCTAssertEqual(try ["y", "i", "o"].map { try tag($0, shown) },
                           open.offers.map { .takeSanctuaryPerk($0) }, item.label)
            XCTAssertEqual(try ["\r", "e", "p"].map { try tag($0, shown) },
                           [.exitSanctuary, .enterWandEdit, .openWandAssembly], item.label)

            let after = state(item.screen, choice: taken, touchControls: true, safeAreaInsets: item.insets,
                              hoverLabel: longHoverLabel)
            XCTAssertEqual(try buyKeys.map { try tag($0, after) }, offerTags, item.label)
        }

        let mac = Screen(name: "macOS", canvas: try canvas(895, 511), minimumTouchTarget: 30)
        let shown = state(mac)
        XCTAssertEqual(try buyKeys.map { try tag($0, shown) }, offerTags)
        XCTAssertEqual(try ["y", "i", "o"].map { try tag($0, shown) }, open.offers.map { .takeSanctuaryPerk($0) })
    }

    /// A key does what the drawn row beside its hint does: the tags the keys
    /// give are those of the hit regions on screen.
    func testPerkKeysMatchDrawnHitRegions() throws {
        let cases = try clearanceCases() + portraitCases().map(\.item)
        for item in cases {
            for touch in [true, false] {
                for gold in [1000, 25] {
                    let shown = state(item.screen, runGold: gold, touchControls: touch,
                                      safeAreaInsets: item.insets, hoverLabel: longHoverLabel)
                    let name = "\(item.label) touch \(touch) gold \(gold)"
                    let drawn = Set(hitRegions(drawnList(shown).items).map(\.tag).filter { isPerkTag($0) || isBuyTag($0) })
                    let keyed = Set(panelKeys.compactMap { SanctuaryPanelComponent.actionTag(for: $0, state: shown) }
                        .filter { isPerkTag($0) || isBuyTag($0) })
                    XCTAssertEqual(keyed, drawn, name)
                    XCTAssertTrue(drawn.contains(.takeSanctuaryPerk(.fireImmunity)), name)
                }
            }
        }
    }

    // MARK: Words and tags

    func testPerkTextCoversEveryPerk() {
        for perk in PerkType.allCases {
            let name = PerkText.name(perk)
            let effect = PerkText.effect(perk)
            XCTAssertFalse(name.isEmpty, "\(perk)")
            XCTAssertFalse(effect.isEmpty, "\(perk)")
            XCTAssertLessThanOrEqual(name.count, PerkText.maximumNameGlyphs, "\(perk)")
            XCTAssertLessThanOrEqual(effect.count, PerkText.maximumEffectGlyphs, "\(perk)")
            XCTAssertEqual(BitmapFont.normalize(name), name, "\(perk)")
            XCTAssertEqual(BitmapFont.normalize(effect), effect, "\(perk)")
        }
        XCTAssertEqual(PerkText.maximumNameGlyphs, 18)
        XCTAssertEqual(PerkText.maximumEffectGlyphs, 28)
        XCTAssertEqual(Set(PerkType.allCases.map(PerkText.name)).count, PerkType.allCases.count)
        XCTAssertTrue(PerkText.effect(.glassCannon).contains("take 50% more"))
        XCTAssertTrue(PerkText.effect(.bloodMoney).contains("less max health"))
    }

    func testTakeSanctuaryPerkTagJsonRoundTrip() {
        for perk in PerkType.allCases {
            let tag = DisplayActionTag.takeSanctuaryPerk(perk)
            XCTAssertEqual(tag.jsonString, "takeSanctuaryPerk:\(perk.description)")
            XCTAssertEqual(DisplayActionTag.from(json: tag.jsonString), tag, "\(perk)")
        }
        XCTAssertNil(DisplayActionTag.from(json: "takeSanctuaryPerk:noSuchPerk"))
        XCTAssertNil(DisplayActionTag.from(json: "takeSanctuaryPerk:"))
    }

    func testTakeSanctuaryPerkAccessibility() {
        for perk in PerkType.allCases {
            let tag = DisplayActionTag.takeSanctuaryPerk(perk)
            XCTAssertEqual(HUDAccessibility.label(for: tag), "Take perk \(PerkText.name(perk))")
            XCTAssertEqual(HUDAccessibility.hint(for: tag), PerkText.effect(perk))
        }
    }
}
