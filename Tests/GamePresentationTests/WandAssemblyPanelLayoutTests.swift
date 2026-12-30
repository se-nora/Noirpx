import WorldTestSupport
import XCTest
@testable import GamePresentation
@testable import SimulationCore

/// Pins the wand assembly panel: it takes the sanctuary panel's place, shows the
/// wand Assemble would make from the chosen parts, offers Assemble only when
/// that wand can be made, and keeps clear of the rest of the HUD.
final class WandAssemblyPanelLayoutTests: XCTestCase {

    private struct Screen {
        let name: String
        let canvas: HUDCanvas
        /// The smallest side of a touch target, in canvas pixels.
        let minimumTouchTarget: Int
        let insets: HUDInsets
        let twoColumns: Bool
        /// The panel's height; nil where only the column count is pinned.
        let height: Int?
    }

    /// The macOS default window and iPhone SE portrait at 2x, two landscape
    /// phones at one canvas pixel per point, and the canvases the app publishes
    /// on 3x phones in landscape, where the touch target is 64-66 pixels.
    private func screens() throws -> [Screen] {
        func canvas(_ width: Int, _ height: Int) throws -> HUDCanvas {
            try XCTUnwrap(HUDCanvas(destinationWidth: width, destinationHeight: height))
        }
        let window = try canvas(2686, 1534)
        return [
            Screen(name: "macOS", canvas: try canvas(window.width, window.height),
                   minimumTouchTarget: Int((88.0 / Double(window.pixelScale)).rounded(.up)),
                   insets: HUDInsets(top: 24, left: 10, bottom: 17, right: 6), twoColumns: true, height: nil),
            Screen(name: "iPhone SE portrait", canvas: try canvas(750, 1334), minimumTouchTarget: 44,
                   insets: .zero, twoColumns: false, height: 314),
            Screen(name: "iPhone landscape", canvas: try canvas(852, 393), minimumTouchTarget: 44,
                   insets: HUDInsets(top: 0, left: 59, bottom: 21, right: 59), twoColumns: true, height: 206),
            Screen(name: "iPhone SE landscape", canvas: try canvas(667, 375), minimumTouchTarget: 44,
                   insets: .zero, twoColumns: true, height: 206),
            Screen(name: "iPhone landscape 3x", canvas: try canvas(2556, 1179), minimumTouchTarget: 66,
                   insets: HUDInsets(left: 89, bottom: 32, right: 89), twoColumns: true, height: 294),
            Screen(name: "iPhone mini landscape 3x", canvas: try canvas(2340, 1080), minimumTouchTarget: 64,
                   insets: HUDInsets(left: 72, bottom: 31, right: 72), twoColumns: true, height: 286),
        ]
    }

    private let longHoverLabel = String(repeating: "Molten obsidian slag ", count: 8)
    private let provider = ScaledFrameProvider(scale: 1, outerPadding: 8, fontSize: 12, lineHeight: 14)

    /// Eight parts of each type, tiers 0 to 2.
    private let fullParts: [WandPart] = WandPartType.allCases.flatMap { type in
        (0..<8).map { WandPart(partType: type, tier: $0 % 3, partId: "\(type)-\($0)") }
    }

    private func wand(spells: Int) -> Wand {
        Wand(slots: Array(repeating: Spell(blueprint: .placeholder), count: spells),
             activeSlotIndex: 0, capacity: spells)
    }

    private func assembly(carried: [WandPart], selection: [WandPartType: String] = [:],
                          spells: Int = 1) -> WandAssemblyDisplay {
        WandAssemblyDisplay(carried: carried, selection: selection, currentWand: wand(spells: spells),
                            baseSeed: 42, fasterManaRegen: false)
    }

    private func state(_ screen: Screen,
                       _ assembly: WandAssemblyDisplay?,
                       sanctuaryState: SanctuaryState? = nil,
                       pauseOpen: Bool = false,
                       settingsOpen: Bool = false,
                       worldMapOpen: Bool = false,
                       wandEditMode: Bool = false,
                       touchControls: Bool = true,
                       hoverLabel: String? = nil,
                       activePerks: Set<PerkType> = [],
                       wand: Wand? = nil,
                       inventoryOpen: Bool = false) -> DisplayListState {
        let wand = wand ?? self.wand(spells: 1)
        let shop = SanctuaryShopInventory(offers: [], generationSeed: 42)
        return DisplayListState(
            version: "0.0.0",
            worldKind: .cave,
            seed: 42,
            worldWidth: 1024,
            worldHeight: 512,
            tick: 10,
            health: 2,
            maxHealth: 3,
            runGold: 100,
            flaskContents: [.water: 3],
            flaskCapacity: 10,
            activePerks: activePerks,
            selectedMaterial: .sand,
            wand: wand,
            nextWandSlot: 0,
            worldMapOpen: worldMapOpen,
            inventoryOpen: inventoryOpen,
            hoverLabel: hoverLabel,
            touchControls: touchControls,
            minimumTouchTarget: screen.minimumTouchTarget,
            sanctuaryState: sanctuaryState ?? .inSanctuary(SanctuaryVisit(
                level: 1, shopInventory: shop, enteredAtTick: 10, perkChoice: .empty)),
            wandEditMode: wandEditMode,
            wandEditBuffer: wandEditMode ? wand.slots : [],
            wandAssembly: assembly,
            pauseOpen: pauseOpen,
            settingsOpen: settingsOpen,
            viewportWidth: screen.canvas.width,
            viewportHeight: screen.canvas.height,
            safeAreaInsets: screen.insets)
    }

    /// The panel drawn alone.
    private func panel(_ state: DisplayListState) -> (component: WandAssemblyPanelComponent, items: [DisplayItem]) {
        var component = WandAssemblyPanelComponent()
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

    /// The selectors and buttons; the backing's `.hudPanel` region is not one.
    private func actionRegions(_ items: [DisplayItem]) -> [(rect: DisplayRect, tag: DisplayActionTag)] {
        hitRegions(items).filter { $0.tag != .hudPanel }
    }

    private func texts(_ items: [DisplayItem]) -> [(text: String, rect: DisplayRect, color: DisplayColor)] {
        items.compactMap {
            if case .text(let rect, let runs, _) = $0, let run = runs.first { return (run.text, rect, run.color) }
            return nil
        }
    }

    /// The Now and New values on the stat table's row for `name`.
    private func statRow(_ name: String, in items: [DisplayItem]) throws -> [String] {
        let drawn = texts(items)
        let label = try XCTUnwrap(drawn.first { $0.text == name }, name)
        return drawn.filter { $0.rect.y == label.rect.y && $0.rect.x > label.rect.x }.map(\.text)
    }

    private func overlaps(_ a: DisplayRect, _ b: DisplayRect) -> Bool {
        a.x < b.x + b.width && b.x < a.x + a.width && a.y < b.y + b.height && b.y < a.y + a.height
    }

    /// Every panel rect is inside the safe area, its texts and targets keep
    /// apart, each target is large enough and receives its own click, and the
    /// panel covers nothing else on the HUD.
    private func assertPanelClearOfTheHud(_ screen: Screen, _ assembly: WandAssemblyDisplay,
                                          tags: [DisplayActionTag],
                                          file: StaticString = #filePath, line: UInt = #line) {
        var ui = GameUI.standard(canvas: screen.canvas)
        let crowded = state(screen, assembly, hoverLabel: longHoverLabel)
        let regions = actionRegions(panel(crowded).items)
        let list = ui.displayList(state: crowded)
        XCTAssertEqual(regions.map(\.tag), tags, screen.name, file: file, line: line)
        for region in regions {
            XCTAssertEqual(ui.hitTest(x: region.rect.x + region.rect.width / 2,
                                      y: region.rect.y + region.rect.height / 2), region.tag,
                           screen.name, file: file, line: line)
            XCTAssertGreaterThanOrEqual(region.rect.width, screen.minimumTouchTarget,
                                        "\(screen.name): \(region.tag)", file: file, line: line)
            XCTAssertGreaterThanOrEqual(region.rect.height, screen.minimumTouchTarget,
                                        "\(screen.name): \(region.tag)", file: file, line: line)
        }

        let drawn = panel(crowded)
        let backing = drawn.component.frame.rect
        let textRects = texts(drawn.items).map(\.rect)
        for rect in regions.map(\.rect) + textRects + [backing] {
            let message = "\(screen.name): \(rect)"
            XCTAssertGreaterThanOrEqual(rect.x, screen.insets.left, message, file: file, line: line)
            XCTAssertGreaterThanOrEqual(rect.y, screen.insets.top, message, file: file, line: line)
            XCTAssertLessThanOrEqual(rect.x + rect.width, screen.canvas.width - screen.insets.right,
                                     message, file: file, line: line)
            XCTAssertLessThanOrEqual(rect.y + rect.height, screen.canvas.height - screen.insets.bottom,
                                     message, file: file, line: line)
        }
        for rects in [regions.map(\.rect), textRects] {
            for (index, rect) in rects.enumerated() {
                for other in rects.dropFirst(index + 1) {
                    XCTAssertFalse(overlaps(rect, other), "\(screen.name): \(rect) overlaps \(other)",
                                   file: file, line: line)
                }
            }
        }

        var others: [(name: String, rect: DisplayRect)] = []
        for var component in ui.children where component.id != "wandAssemblyPanel" {
            var alone = DisplayList(width: list.width, height: list.height)
            component.renderScaled(into: &alone, state: crowded, provider: provider)
            others += hitRegions(alone.items).map { ("\(component.id) \($0.tag)", $0.rect) }
            if ["hudBar", "wandSlotStrip", "hoverLabel"].contains(component.id) {
                others.append((component.id, component.frame.rect))
            }
        }
        XCTAssertTrue(others.contains { $0.name.hasPrefix("touchControls") }, screen.name, file: file, line: line)
        for other in others {
            XCTAssertFalse(overlaps(backing, other.rect),
                           "\(screen.name): panel \(backing) overlaps \(other.name) \(other.rect)",
                           file: file, line: line)
        }
    }

    private let allTags: [DisplayActionTag] = [
        .cycleWandAssemblyPart(.core), .cycleWandAssemblyPart(.grip), .cycleWandAssemblyPart(.emitter),
    ]

    func testPanelWithNoPartsFitsEveryScreenAndOffersOnlyCancel() throws {
        for screen in try screens() {
            assertPanelClearOfTheHud(screen, assembly(carried: []), tags: [.cancelWandAssembly])
        }
    }

    func testPanelWithAFullBagFitsEveryScreen() throws {
        for screen in try screens() {
            assertPanelClearOfTheHud(screen, assembly(carried: fullParts),
                                     tags: allTags + [.confirmWandAssembly, .cancelWandAssembly])
        }
    }

    func testPanelFitsALandscapePhoneCanvasWithLargeTouchTargets() throws {
        for screen in try screens() where screen.minimumTouchTarget > 44 {
            assertPanelClearOfTheHud(screen, assembly(carried: fullParts),
                                     tags: allTags + [.confirmWandAssembly, .cancelWandAssembly])
            assertPanelClearOfTheHud(screen, assembly(carried: fullParts, spells: 8),
                                     tags: allTags + [.cancelWandAssembly])
        }
    }

    func testTwoColumnsOnlyWhenTheyFitTheSafeWidth() throws {
        for screen in try screens() {
            let drawn = panel(state(screen, assembly(carried: fullParts)))
            let selector = try XCTUnwrap(actionRegions(drawn.items).first, screen.name).rect
            let header = try XCTUnwrap(texts(drawn.items).first { $0.text == "Stat" }, screen.name).rect
            XCTAssertEqual(header.x >= selector.x + selector.width, screen.twoColumns, screen.name)
            if let height = screen.height {
                XCTAssertEqual(drawn.component.frame.rect.height, height, screen.name)
            }
        }
    }

    func testCyclingAPartNeverMovesASelector() throws {
        for screen in try screens() {
            let before = actionRegions(panel(state(screen, assembly(carried: fullParts))).items)
            let selection = WandAssembly.cycled([:], type: .core, carried: fullParts)
            let after = actionRegions(panel(state(screen, assembly(carried: fullParts, selection: selection))).items)
            XCTAssertEqual(after.map(\.rect), before.map(\.rect), screen.name)
        }
    }

    func testSelectorsNameTierAndPlace() throws {
        let screen = try XCTUnwrap(screens().first)
        let shown = state(screen, assembly(carried: fullParts))
        let drawn = texts(panel(shown).items).map(\.text)
        XCTAssertTrue(drawn.contains("Core  Tier 3  (3/8)"), "\(drawn)")
        XCTAssertEqual(HUDAccessibility.value(for: .cycleWandAssemblyPart(.core), state: shown), "Tier 3, 3 of 8")
    }

    func testMissingTypeIsNamedAndAssembleNotClickable() throws {
        let carried = fullParts.filter { $0.partType != .grip }
        for screen in try screens() {
            let shown = state(screen, assembly(carried: carried))
            let drawn = panel(shown)
            XCTAssertEqual(actionRegions(drawn.items).map(\.tag),
                           [.cycleWandAssemblyPart(.core), .cycleWandAssemblyPart(.emitter), .cancelWandAssembly],
                           screen.name)
            let colors = Dictionary(texts(drawn.items).map { ($0.text, $0.color) },
                                    uniquingKeysWith: { first, _ in first })
            XCTAssertEqual(colors["Grip  none carried"], HUDPanelStyle.dim, screen.name)
            XCTAssertEqual(colors["Missing: grip"], HUDPanelStyle.error, screen.name)
            XCTAssertEqual(colors["Assemble"], HUDPanelStyle.dim, screen.name)
            XCTAssertEqual(try statRow("Capacity", in: drawn.items), ["1", "-"], screen.name)
            XCTAssertEqual(HUDAccessibility.value(for: .cycleWandAssemblyPart(.grip), state: shown),
                           "None carried", screen.name)
        }
        XCTAssertEqual(assembly(carried: []).preview, .missing([.core, .grip, .emitter]))
    }

    func testSpellOverflowSaysHowManyToRemoveAndAssembleNotClickable() throws {
        let overflowing = assembly(carried: fullParts, spells: 8)
        guard case .refused(.spellOverflow(let spells, let capacity)) = overflowing.preview else {
            return XCTFail("\(overflowing.preview)")
        }
        XCTAssertEqual(spells, 8)
        for screen in try screens() {
            assertPanelClearOfTheHud(screen, overflowing, tags: allTags + [.cancelWandAssembly])
            let drawn = texts(panel(state(screen, overflowing)).items).map(\.text)
            XCTAssertTrue(drawn.contains("Too many spells: remove \(8 - capacity) in Edit Wand"), screen.name)
        }
    }

    func testPreviewEqualsPlannedWand() throws {
        var first = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        XCTAssertTrue(first.selectPerk(.fasterManaRegen))
        XCTAssertTrue(first.requestLevelComplete())
        var run = try XCTUnwrap(first.nextLevel(unlockedSpellIds: []))
        run.testSetCarriedParts(fullParts)

        let selection = WandAssembly.cycled([:], type: .emitter, carried: run.carriedParts)
        let display = WandAssemblyDisplay(carried: run.carriedParts, selection: selection,
                                          currentWand: run.wands[0], baseSeed: run.seed, fasterManaRegen: true)
        guard case .ready(let plan) = display.preview else { return XCTFail("\(display.preview)") }

        let screen = try XCTUnwrap(screens().first)
        let items = panel(state(screen, display)).items
        XCTAssertEqual(try statRow("Capacity", in: items),
                       ["\(display.currentWand.capacity)", "\(plan.wand.capacity)"])
        XCTAssertEqual(try statRow("Mana regen", in: items),
                       ["\(display.currentWand.manaRegenPerTick)", "\(plan.wand.manaRegenPerTick)"])

        let ids = display.selection
        XCTAssertEqual(run.assembleWand(coreId: try XCTUnwrap(ids[.core]), gripId: try XCTUnwrap(ids[.grip]),
                                        emitterId: try XCTUnwrap(ids[.emitter])), .assembled)
        XCTAssertEqual(run.wands[0], plan.wand)
    }

    func testEveryStatRowShowsItsOwnCurrentAndPreviewedValue() throws {
        // A different current value per row, so no row can pass with another's.
        let current = Wand(slots: Array(repeating: nil, count: 8), activeSlotIndex: 0, capacity: 8,
                           castDelayTicks: 101, rechargeTimeTicks: 102, manaMax: 103,
                           manaRegenPerTick: 104, spreadDegrees: 105)
        let display = WandAssemblyDisplay(carried: fullParts, selection: [:], currentWand: current,
                                          baseSeed: 42, fasterManaRegen: false)
        guard case .ready(let plan) = display.preview else { return XCTFail("\(display.preview)") }
        let items = panel(state(try XCTUnwrap(screens().first), display)).items

        XCTAssertEqual(try statRow("Capacity", in: items), ["8", "\(plan.wand.capacity)"])
        XCTAssertEqual(try statRow("Cast delay", in: items), ["101", "\(plan.wand.castDelayTicks)"])
        XCTAssertEqual(try statRow("Recharge", in: items), ["102", "\(plan.wand.rechargeTimeTicks)"])
        XCTAssertEqual(try statRow("Mana max", in: items), ["103", "\(plan.wand.manaMax)"])
        XCTAssertEqual(try statRow("Mana regen", in: items), ["104", "\(plan.wand.manaRegenPerTick)"])
        XCTAssertEqual(try statRow("Spread", in: items), ["105", "\(plan.wand.spreadDegrees)"])
    }

    /// A wand with no spells and the given base recharge.
    private func wand(recharge: Int) -> Wand {
        Wand(slots: Array(repeating: nil, count: 4), activeSlotIndex: 0, capacity: 4,
             rechargeTimeTicks: recharge)
    }

    /// The number following `marker` in the first drawn text that has it.
    private func number(after marker: String, in items: [DisplayItem]) throws -> Int {
        let line = try XCTUnwrap(items.compactMap { item -> String? in
            guard case .text(_, let runs, _) = item else { return nil }
            let text = runs.map(\.text).joined()
            return text.contains(marker) ? text : nil
        }.first, marker)
        let tail = try XCTUnwrap(line.components(separatedBy: marker).last, line)
        return try XCTUnwrap(Int(tail.prefix { $0.isNumber }), line)
    }

    func testRechargeRowShowsTheEffectiveValueWithQuickHands() throws {
        let screen = try XCTUnwrap(screens().first)
        // 102 / 4 rounds down.
        for (base, shown) in [(102, 77), (20, 15)] {
            let display = WandAssemblyDisplay(carried: fullParts, selection: [:], currentWand: wand(recharge: base),
                                              baseSeed: 42, fasterManaRegen: false)
            guard case .ready(let plan) = display.preview else { return XCTFail("\(display.preview)") }
            let planned = plan.wand.rechargeTimeTicks
            let items = panel(state(screen, display, activePerks: [.quickHands])).items
            XCTAssertEqual(try statRow("Recharge", in: items), ["\(shown)", "\(planned - planned / 4)"])
        }
    }

    func testNewRechargeReadsDashWhenNotReadyWithQuickHands() throws {
        let screen = try XCTUnwrap(screens().first)
        let display = WandAssemblyDisplay(carried: [], selection: [:], currentWand: wand(recharge: 102),
                                          baseSeed: 42, fasterManaRegen: false)
        let items = panel(state(screen, display, activePerks: [.quickHands])).items
        XCTAssertEqual(try statRow("Recharge", in: items), ["77", "-"])
    }

    func testStatTableIsUnchangedWithoutQuickHands() throws {
        let screen = try XCTUnwrap(screens().first)
        let display = WandAssemblyDisplay(carried: fullParts, selection: [:], currentWand: wand(recharge: 102),
                                          baseSeed: 42, fasterManaRegen: false)
        guard case .ready(let plan) = display.preview else { return XCTFail("\(display.preview)") }
        let plain = panel(state(screen, display)).items
        XCTAssertEqual(try statRow("Recharge", in: plain), ["102", "\(plan.wand.rechargeTimeTicks)"])
        XCTAssertEqual(panel(state(screen, display, activePerks: [.spellEfficiency])).items, plain)
    }

    func testInventoryAssemblyAndEditPanelsShowTheSameRecharge() throws {
        let screen = try XCTUnwrap(screens().first)
        let shared = wand(recharge: 22)
        let perks: Set<PerkType> = [.quickHands]

        let open = state(screen, nil, activePerks: perks, wand: shared, inventoryOpen: true)
        var inventory = InventoryPanelComponent()
        var list = DisplayList(width: open.viewportWidth, height: open.viewportHeight)
        inventory.renderScaled(into: &list, state: open, provider: provider)

        let display = WandAssemblyDisplay(carried: fullParts, selection: [:], currentWand: shared,
                                          baseSeed: 42, fasterManaRegen: false)
        let assemblyItems = panel(state(screen, display, activePerks: perks, wand: shared)).items

        let editing = state(screen, nil, wandEditMode: true, activePerks: perks, wand: shared)
        let edit = WandEditLayout.wandEditPanel(width: editing.viewportWidth, height: editing.viewportHeight,
                                                state: editing)

        XCTAssertEqual(try number(after: "Recharge ", in: list.items), 17)
        XCTAssertEqual(try statRow("Recharge", in: assemblyItems).first, "17")
        XCTAssertEqual(try number(after: "RC:", in: edit.items), 17)
    }

    func testAssembledWandKeepsBaseRechargeAndTheLiveWandWaitsTheShownOne() throws {
        var first = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        XCTAssertTrue(first.selectPerk(.quickHands))
        XCTAssertTrue(first.requestLevelComplete())
        var run = try XCTUnwrap(first.nextLevel(unlockedSpellIds: []))
        run.testSetCarriedParts(fullParts)

        let selection = WandAssembly.cycled([:], type: .emitter, carried: run.carriedParts)
        let display = WandAssemblyDisplay(carried: run.carriedParts, selection: selection,
                                          currentWand: run.wands[0], baseSeed: run.seed, fasterManaRegen: false)
        guard case .ready(let plan) = display.preview else { return XCTFail("\(display.preview)") }

        let screen = try XCTUnwrap(screens().first)
        let items = panel(state(screen, display, activePerks: run.activePerks)).items
        let shown = try XCTUnwrap(Int(try statRow("Recharge", in: items)[1]))

        let ids = display.selection
        XCTAssertEqual(run.assembleWand(coreId: try XCTUnwrap(ids[.core]), gripId: try XCTUnwrap(ids[.grip]),
                                        emitterId: try XCTUnwrap(ids[.emitter])), .assembled)
        let assembled = run.wands[0]
        XCTAssertEqual(assembled.rechargeTimeTicks, plan.wand.rechargeTimeTicks)

        var controller = WandController(
            wand: assembled,
            manaPool: ManaPool(maximum: assembled.manaMax, regenerationPerTick: assembled.manaRegenPerTick,
                               startingMana: assembled.manaMax),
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
        XCTAssertEqual(live, shown)
        XCTAssertNotEqual(live, assembled.rechargeTimeTicks)
    }

    func testSanctuaryPanelHiddenWhileAssemblyOpenAndKeysDoNothing() throws {
        let keys: [SanctuaryPanelKey] = [.continueRun, .editWand, .assembleWand] + (0..<6).map { .buy(row: $0) }
        for screen in try screens() {
            let open = state(screen, assembly(carried: fullParts))
            var sanctuary = SanctuaryPanelComponent()
            var list = DisplayList(width: open.viewportWidth, height: open.viewportHeight)
            sanctuary.renderScaled(into: &list, state: open, provider: provider)
            XCTAssertEqual(list.items, [], screen.name)
            for key in keys {
                XCTAssertNil(SanctuaryPanelComponent.actionTag(for: key, state: open), "\(screen.name): \(key)")
            }
            XCTAssertEqual(SanctuaryPanelComponent.actionTag(for: .assembleWand, state: state(screen, nil)),
                           .openWandAssembly, screen.name)
        }
    }

    func testPanelHiddenWhenClosedOrCovered() throws {
        let screen = try XCTUnwrap(screens().first)
        let open = assembly(carried: fullParts)
        let hidden: [(name: String, state: DisplayListState)] = [
            ("closed", state(screen, nil)),
            ("not in sanctuary", state(screen, open, sanctuaryState: .notInSanctuary)),
            ("pause", state(screen, open, pauseOpen: true)),
            ("settings", state(screen, open, settingsOpen: true)),
            ("world map", state(screen, open, worldMapOpen: true)),
            ("wand edit", state(screen, open, wandEditMode: true)),
        ]
        for entry in hidden {
            XCTAssertEqual(panel(entry.state).items, [], entry.name)
        }
    }

    func testActionTagsRoundTripThroughJSON() {
        let tags: [DisplayActionTag] = [.openWandAssembly, .confirmWandAssembly, .cancelWandAssembly]
            + WandPartType.allCases.map { .cycleWandAssemblyPart($0) }
        XCTAssertEqual(tags.map { DisplayActionTag.from(json: $0.jsonString) }, tags)
        XCTAssertNil(DisplayActionTag.from(json: "cycleWandAssemblyPart:bogus"))
    }
}
