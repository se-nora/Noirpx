@testable import GamePresentation
import XCTest
@testable import HUDRender
import SimulationCore

final class UICatalogTests: XCTestCase {
    func testEveryStandardHUDComponentDrawsInSomeEntry() throws {
        let canvas = try UICatalog.canvas().canvas
        let components = GameUI.standard(canvas: canvas).children
        var undrawn = Set(components.map(\.id))
        for entry in try UICatalog.entries() {
            guard case .hud(let state) = entry.content else { continue }
            for component in components where undrawn.contains(component.id) {
                var alone = GameUI(outputHeight: canvas.height, designHeight: canvas.height)
                alone.addChild(component)
                let draws = alone.displayList(state: state).items.contains { item in
                    switch item {
                    case .clip, .hitRegion: return false
                    case .fillRect, .strokeRect, .roundRect, .text, .swatch: return true
                    }
                }
                if draws { undrawn.remove(component.id) }
            }
        }
        XCTAssertEqual(undrawn, [], "add a UICatalog entry that shows these components")
    }

    func testRenderingTwiceGivesIdenticalBytes() throws {
        let first = try UICatalog.entries()
        let second = try UICatalog.entries()
        XCTAssertEqual(first.map(\.name), second.map(\.name))
        XCTAssertEqual(Set(first.map(\.name)).count, first.count, "duplicate entry names")
        for (a, b) in zip(first, second) {
            XCTAssertEqual(try UICatalog.png(for: a), try UICatalog.png(for: b), a.name)
        }
    }

    func testWandAssemblyEntryDrawsAPanelReadyToAssemble() throws {
        let canvas = try UICatalog.canvas().canvas
        let entry = try XCTUnwrap(UICatalog.entries().first { $0.name == "sanctuary-wand-assembly" })
        guard case .hud(let state) = entry.content else { return XCTFail("not a HUD entry") }
        var ui = GameUI.standard(canvas: canvas)
        let tags = ui.displayList(state: state).items.compactMap { item -> DisplayActionTag? in
            guard case .hitRegion(_, let tag) = item else { return nil }
            return tag
        }
        XCTAssertTrue(tags.contains(.confirmWandAssembly), "\(tags)")
        XCTAssertTrue(tags.contains(.cancelWandAssembly), "\(tags)")
        XCTAssertFalse(tags.contains(.exitSanctuary), "the sanctuary panel gives way")
    }

    func testQuickHandsWandPanelEntriesShowTheEffectiveRecharge() throws {
        let canvas = try UICatalog.canvas().canvas
        let entries = try UICatalog.entries()
        func hud(_ name: String) throws -> DisplayListState {
            let entry = try XCTUnwrap(entries.first { $0.name == name }, name)
            guard case .hud(let state) = entry.content else { throw NotAHUDEntry(name: name) }
            XCTAssertEqual(state.activePerks, [.quickHands], name)
            return state
        }

        let edit = try hud("wand-edit-quick-hands")
        let base = edit.wand.rechargeTimeTicks
        XCTAssertNotEqual(base - base / 4, base)
        var editUI = GameUI.standard(canvas: canvas)
        let statsLines = editUI.displayList(state: edit).items.compactMap { item -> String? in
            guard case .text(_, let runs, _) = item else { return nil }
            let text = runs.map(\.text).joined()
            return text.hasPrefix("CAP:") ? text : nil
        }
        XCTAssertEqual(statsLines.count, 1)
        XCTAssertTrue(statsLines.first?.contains(" RC:\(base - base / 4) ") == true, "\(statsLines)")

        let assembly = try hud("sanctuary-wand-assembly-quick-hands")
        let display = try XCTUnwrap(assembly.wandAssembly)
        guard case .ready(let plan) = display.preview else { return XCTFail("\(display.preview)") }
        var assemblyUI = GameUI(outputHeight: canvas.height, designHeight: canvas.height)
        assemblyUI.addChild(WandAssemblyPanelComponent())
        let drawn = assemblyUI.displayList(state: assembly).items.compactMap { item -> (DisplayRect, String)? in
            guard case .text(let rect, let runs, _) = item else { return nil }
            return (rect, runs.map(\.text).joined())
        }
        let label = try XCTUnwrap(drawn.first { $0.1 == "Recharge" }).0
        let values = drawn.filter { $0.0.y == label.y && $0.0.x > label.x }.map(\.1)
        let bases = [display.currentWand.rechargeTimeTicks, plan.wand.rechargeTimeTicks]
        XCTAssertEqual(values, bases.map { "\($0 - $0 / 4)" })
        XCTAssertNotEqual(values, bases.map { "\($0)" })
    }

    func testHostErrorEntriesShowTheErrorWithTheDebugPanelClosed() throws {
        let entries = try UICatalog.entries()
        func errorTexts(_ name: String) throws -> [String] {
            let entry = try XCTUnwrap(entries.first { $0.name == name }, name)
            guard case .hud(let state) = entry.content else { throw NotAHUDEntry(name: name) }
            XCTAssertFalse(state.debugPanelOpen, name)
            var ui = GameUI.standard(canvas: try entry.canvas ?? UICatalog.canvas().canvas)
            return ui.displayList(state: state).items.flatMap { item -> [String] in
                guard case .text(_, let runs, _) = item else { return [] }
                return runs.filter { $0.color == HUDPanelStyle.error }.map(\.text)
            }
        }
        XCTAssertEqual(try errorTexts("host-error"), ["Next level failed. Start a new run."])
        let phone = try errorTexts("host-error-phone")
        XCTAssertEqual(phone.count, 1)
        XCTAssertTrue(phone.first?.hasPrefix("Metal frame failed: ") == true, "\(phone)")
        XCTAssertTrue(phone.first?.hasSuffix("...") == true, "\(phone)")
    }

    private struct NotASanctuaryEntry: Error { let name: String }
    private struct NotAHUDEntry: Error { let name: String }

    func testBoughtSanctuaryEntryLacksTheFirstOfferOfEachKind() throws {
        let entries = try UICatalog.entries()
        func scene(_ name: String) throws -> (offers: [SanctuaryShopOffer], perks: Set<PerkType>) {
            let entry = try XCTUnwrap(entries.first { $0.name == name }, name)
            guard case .hud(let state) = entry.content,
                  case .inSanctuary(let visit) = state.sanctuaryState else {
                throw NotASanctuaryEntry(name: name)
            }
            return (visit.shopInventory.offers, state.activePerks)
        }
        let full = try scene("sanctuary-panel")
        let bought = try scene("sanctuary-panel-bought")
        var firstOfKind: [SanctuaryShopOffer] = []
        var kinds = Set<SanctuaryShopItem.Kind>()
        for offer in full.offers where kinds.insert(offer.kind).inserted { firstOfKind.append(offer) }
        XCTAssertEqual(firstOfKind.count, 4)
        XCTAssertEqual(bought.offers.count, full.offers.count - 4)
        XCTAssertEqual(bought.offers, full.offers.filter { offer in !firstOfKind.contains { $0.id == offer.id } })
        let boughtPerks = firstOfKind.compactMap { offer -> PerkType? in
            if case .perk(let perk) = offer.item { return perk }
            return nil
        }
        XCTAssertEqual(boughtPerks.count, 1)
        XCTAssertTrue(bought.perks.isSuperset(of: boughtPerks), "\(bought.perks)")
        XCTAssertTrue(full.perks.isDisjoint(with: boughtPerks))
    }

    func testRerollUsedEntryKeepsKindCountsAndDimsReroll() throws {
        let entries = try UICatalog.entries()
        func scene(_ name: String) throws -> (visit: SanctuaryVisit, tags: [DisplayActionTag], dimReroll: Bool) {
            let entry = try XCTUnwrap(entries.first { $0.name == name }, name)
            guard case .hud(let state) = entry.content,
                  case .inSanctuary(let visit) = state.sanctuaryState else {
                throw NotASanctuaryEntry(name: name)
            }
            XCTAssertGreaterThanOrEqual(state.runGold, SanctuaryVisit.rerollPrice, name)
            var ui = GameUI.standard(canvas: try entry.canvas ?? UICatalog.canvas().canvas)
            let items = ui.displayList(state: state).items
            let tags = items.compactMap { item -> DisplayActionTag? in
                guard case .hitRegion(_, let tag) = item else { return nil }
                return tag
            }
            let dim = items.contains { item in
                guard case .text(_, let runs, _) = item, let run = runs.first else { return false }
                return run.text == SanctuaryPanelComponent.rerollLabel && run.color == HUDPanelStyle.dim
            }
            return (visit, tags, dim)
        }
        let full = try scene("sanctuary-panel")
        let used = try scene("sanctuary-panel-reroll-used")
        XCTAssertFalse(full.visit.isRerollUsed)
        XCTAssertTrue(used.visit.isRerollUsed)
        XCTAssertTrue(full.tags.contains(.rerollSanctuaryShop), "the unused shop can be rerolled")
        XCTAssertFalse(full.dimReroll)
        XCTAssertFalse(used.tags.contains(.rerollSanctuaryShop), "the used reroll has no hit region")
        XCTAssertTrue(used.dimReroll)

        func kindCounts(_ visit: SanctuaryVisit) -> [SanctuaryShopItem.Kind: Int] {
            Dictionary(visit.shopInventory.offers.map { ($0.kind, 1) }, uniquingKeysWith: +)
        }
        XCTAssertEqual(kindCounts(used.visit), kindCounts(full.visit))
        XCTAssertNotEqual(used.visit.shopInventory.offers, full.visit.shopInventory.offers)
    }

    func testStreamedEntriesShowDepthAndMap() throws {
        let canvas = try UICatalog.canvas().canvas
        let entries = try UICatalog.entries()
        func items(_ name: String) throws -> [DisplayItem] {
            let entry = try XCTUnwrap(entries.first { $0.name == name }, name)
            guard case .hud(let state) = entry.content else {
                XCTFail("\(name) is not a HUD entry")
                return []
            }
            var ui = GameUI.standard(canvas: canvas)
            return ui.displayList(state: state).items
        }
        func texts(_ items: [DisplayItem]) -> [String] {
            items.compactMap { item in
                guard case .text(_, let runs, _) = item else { return nil }
                return runs.map(\.text).joined()
            }
        }
        func drawsExplored(_ items: [DisplayItem]) -> Bool {
            items.contains { item in
                guard case .fillRect(_, let color) = item else { return false }
                return color == StreamedWorldMapOverlay.exploredColor
            }
        }
        func togglesMap(_ items: [DisplayItem]) -> Bool {
            items.contains { item in
                guard case .hitRegion(_, let tag) = item else { return false }
                return tag == .toggleWorldMap
            }
        }

        let hud = try items("streamed-hud")
        XCTAssertTrue(texts(hud).contains("Depth 2399"), "\(texts(hud))")
        XCTAssertTrue(texts(hud).contains("Gold 137"), "\(texts(hud))")
        XCTAssertTrue(texts(hud).contains { StreamedWorldGenerator.bandNames.contains($0) }, "\(texts(hud))")
        XCTAssertTrue(texts(try items("streamed-sanctuary-hud")).contains("Sanctuary"))
        XCTAssertFalse(texts(hud).contains { $0.hasPrefix("Exit") })
        XCTAssertFalse(drawsExplored(hud))

        func togglesView(_ items: [DisplayItem]) -> Bool {
            items.contains { item in
                guard case .hitRegion(_, let tag) = item else { return false }
                return tag == .toggleWorldMapView
            }
        }
        // The 5x5 marker, not the 8x8 legend swatch of the same colour.
        func drawsSpawnMarker(_ items: [DisplayItem]) -> Bool {
            items.contains { item in
                guard case .fillRect(let rect, let color) = item else { return false }
                return color == StreamedWorldMapOverlay.spawnColor && rect.width == 5 && rect.height == 5
            }
        }

        let world = try items("streamed-map")
        XCTAssertTrue(togglesMap(world))
        XCTAssertTrue(drawsExplored(world))
        XCTAssertTrue(togglesView(world))
        XCTAssertTrue(texts(world).contains("LOCAL"), "\(texts(world))")
        XCTAssertTrue(drawsSpawnMarker(world))

        let local = try items("streamed-map-local")
        XCTAssertTrue(togglesMap(local))
        XCTAssertTrue(drawsExplored(local))
        XCTAssertTrue(togglesView(local))
        XCTAssertTrue(texts(local).contains("WORLD"), "\(texts(local))")
        XCTAssertFalse(drawsSpawnMarker(local), "the spawn is far above the local window")
    }

    /// The streamed gold pictures, at the catalog window and on the phone: the
    /// HUD readout inside the safe area, and the death summary with the run's
    /// gold, level 1 and no kills.
    func testStreamedGoldEntriesShowTheTotal() throws {
        let entries = try UICatalog.entries()
        func scene(_ name: String) throws -> (canvas: HUDCanvas, state: DisplayListState) {
            let entry = try XCTUnwrap(entries.first { $0.name == name }, name)
            guard case .hud(let state) = entry.content else { throw NotAHUDEntry(name: name) }
            return (try entry.canvas ?? UICatalog.canvas().canvas, state)
        }
        for name in ["streamed-hud", "streamed-hud-phone"] {
            let (canvas, state) = try scene(name)
            XCTAssertEqual(state.worldKind, .streamed, name)
            var ui = GameUI.standard(canvas: canvas)
            let gold = try XCTUnwrap(ui.displayList(state: state).items.compactMap { item -> DisplayRect? in
                guard case .text(let rect, let runs, _) = item,
                      runs.map(\.text).joined() == "Gold 137" else { return nil }
                return rect
            }.first, name)
            XCTAssertGreaterThanOrEqual(gold.x, state.safeAreaInsets.left, name)
            XCTAssertLessThanOrEqual(gold.y + gold.height, canvas.height - state.safeAreaInsets.bottom, name)
        }
        for name in ["streamed-death-summary", "streamed-death-summary-phone"] {
            let (canvas, state) = try scene(name)
            XCTAssertEqual(state.worldKind, .streamed, name)
            let texts = HUDLayout.summaryOverlay(width: canvas.width, height: canvas.height, state: state)
                .items.compactMap { item -> String? in
                    guard case .text(_, let runs, _) = item else { return nil }
                    return runs.map(\.text).joined()
                }
            for line in ["Level 1 . \(state.biomeName ?? "")", "Depth 2399", "Gold 137", "Kills 0",
                         "Session Best: Level 1 / Depth 2399"] {
                XCTAssertTrue(texts.contains(line), "\(name): \(line) in \(texts)")
            }
        }
        XCTAssertEqual(try scene("streamed-hud-phone").canvas.width, 852)
        XCTAssertEqual(try scene("streamed-death-summary-phone").canvas.width, 852)
    }

    func testLevitationMasterEntryShowsAHalfFullBarOfTheEffectiveMaximum() throws {
        let entries = try UICatalog.entries()
        func hud(_ name: String) throws -> DisplayListState {
            let entry = try XCTUnwrap(entries.first { $0.name == name }, name)
            guard case .hud(let state) = entry.content else { throw NotAHUDEntry(name: name) }
            return state
        }
        let master = try hud("hud-levitation-master")
        XCTAssertEqual(master.energy, 135)
        XCTAssertEqual(master.maxEnergy, 270)
        XCTAssertTrue(master.activePerks.contains(.levitationMaster))
        let playing = try hud("playing-hud")
        XCTAssertEqual(playing.maxEnergy, 180, "no perk keeps the base maximum")
        XCTAssertEqual(playing.energy, 180)
    }

    /// Spell efficiency takes Blood Boil from 15 mp to 12 on the wand strip and
    /// in the inventory. Quick hands does not change the mana costs this test
    /// reads; it shortens the recharge the inventory shows.
    func testPerkEffectsEntriesShowTheEffectiveManaCost() throws {
        let canvas = try UICatalog.canvas().canvas
        let entries = try UICatalog.entries()
        /// The entry's texts that name Blood Boil, each checked to be unclipped.
        func bloodBoilTexts(_ name: String, inventoryOpen: Bool) throws -> [String] {
            let entry = try XCTUnwrap(entries.first { $0.name == name }, name)
            guard case .hud(let state) = entry.content else { throw NotAHUDEntry(name: name) }
            XCTAssertEqual(state.activePerks, [.spellEfficiency, .quickHands], name)
            XCTAssertEqual(state.inventoryOpen, inventoryOpen, name)
            let selected = try XCTUnwrap(state.wand.activeSpell, name)
            XCTAssertEqual(selected.blueprint.id, "blood_boil", name)
            XCTAssertEqual(selected.blueprint.manaCost, 15, "the base cost differs from the shown one")
            var ui = GameUI.standard(canvas: canvas)
            return ui.displayList(state: state).items.compactMap { item in
                guard case .text(let rect, let runs, _) = item else { return nil }
                let text = runs.map(\.text).joined()
                guard text.contains("Blood Boil") else { return nil }
                XCTAssertEqual(rect.width, BitmapFont.textWidth(text), "\(name) clips \(text)")
                XCTAssertLessThanOrEqual(rect.x + rect.width, canvas.width, name)
                return text
            }
        }
        XCTAssertEqual(try bloodBoilTexts("hud-perk-effects", inventoryOpen: false), ["Blood Boil 12mp"])
        XCTAssertEqual(try bloodBoilTexts("inventory-perk-effects", inventoryOpen: true), [">1 Blood Boil 12mp"])
    }

    func testCatalogPlayerStatusesSceneCarriesStatuses() throws {
        let canvas = try UICatalog.canvas().canvas
        let entry = try XCTUnwrap(UICatalog.entries().first { $0.name == "hud-player-statuses" })
        guard case .hud(let state) = entry.content else { return XCTFail("not a HUD entry") }
        XCTAssertEqual(state.playerStatuses.count, 3)
        XCTAssertEqual(state.playerStatuses[.burning],
                       StatusEffect(status: .burning, remainingTicks: 180, source: .materialFire, potency: 5))
        XCTAssertEqual(state.playerStatuses[.wet],
                       StatusEffect(status: .wet, remainingTicks: 120, source: .materialWater, potency: 0))
        XCTAssertEqual(state.playerStatuses[.stunned],
                       StatusEffect(status: .stunned, remainingTicks: 60, source: .explosion, potency: 0))
        XCTAssertTrue(state.playerBurning && state.playerStunned)

        var ui = GameUI.standard(canvas: canvas)
        let statusColors = CreatureStatus.allCases.map(HudBar.statusColor)
        let lines = ui.displayList(state: state).items.compactMap { item -> [String]? in
            guard case .text(_, let runs, _) = item,
                  runs.contains(where: { statusColors.contains($0.color) }) else { return nil }
            return runs.map(\.text)
        }
        XCTAssertEqual(lines, [["Burning 3", "  ", "Wet 2"], ["Stunned 1"]])
    }

    func testDeathSummaryEntriesListPerksAndWand() throws {
        let canvas = try UICatalog.canvas().canvas
        let entries = try UICatalog.entries()
        func summaryTexts(_ name: String) throws -> [String] {
            let entry = try XCTUnwrap(entries.first { $0.name == name }, name)
            guard case .hud(let state) = entry.content else {
                XCTFail("\(name) is not a HUD entry")
                return []
            }
            return HUDLayout.summaryOverlay(width: canvas.width, height: canvas.height, state: state)
                .items.compactMap { item in
                    guard case .text(_, let runs, _) = item else { return nil }
                    return runs.map(\.text).joined()
                }
        }
        let full = try summaryTexts("death-summary")
        XCTAssertTrue(full.contains("Perks: Max Health, Mana Regen"), "\(full)")
        XCTAssertTrue(full.contains("Wand: Firebolt, Ice Shard, Bomb"), "\(full)")
        let empty = try summaryTexts("death-summary-empty")
        XCTAssertTrue(empty.contains("Perks: none"), "\(empty)")
        XCTAssertTrue(empty.contains("Wand: none"), "\(empty)")
    }

    func testSanctuaryPerkEntriesShowTheChoice() throws {
        let entries = try UICatalog.entries()
        func scene(_ name: String) throws -> (canvas: HUDCanvas, state: DisplayListState) {
            let entry = try XCTUnwrap(entries.first { $0.name == name }, name)
            guard case .hud(let state) = entry.content else {
                XCTFail("\(name) is not a HUD entry")
                throw CancellationError()
            }
            return (try entry.canvas ?? UICatalog.canvas().canvas, state)
        }
        func perkTags(_ name: String) throws -> [DisplayActionTag] {
            let (canvas, state) = try scene(name)
            var ui = GameUI.standard(canvas: canvas)
            return ui.displayList(state: state).items.compactMap { item in
                guard case .hitRegion(_, let tag) = item, case .takeSanctuaryPerk = tag else { return nil }
                return tag
            }
        }
        XCTAssertEqual(try perkTags("sanctuary-panel"), [], "the picture without a choice is unchanged")
        XCTAssertEqual(try perkTags("sanctuary-perk-choice").count, 3)
        XCTAssertEqual(try perkTags("sanctuary-perk-taken"), [], "a taken choice has nothing to click")
        XCTAssertEqual(try perkTags("sanctuary-perk-choice-phone").count, 3)

        let (canvas, state) = try scene("sanctuary-perk-choice-phone")
        XCTAssertEqual(canvas.width, 852)
        XCTAssertEqual(canvas.height, 393)
        let placement = SanctuaryPerkPanelComponent.placement(
            state: state, provider: .standard, width: canvas.width, height: canvas.height)
        guard case .inShop = placement else {
            return XCTFail("the full shop leaves no room beside it on the phone: \(String(describing: placement))")
        }

        let (defaultCanvas, choice) = try scene("sanctuary-perk-choice")
        let desktop = SanctuaryPerkPanelComponent.placement(
            state: choice, provider: .standard, width: defaultCanvas.width, height: defaultCanvas.height)
        guard case .belowStrip = desktop else {
            return XCTFail("the desktop window shows the choice below the strip: \(String(describing: desktop))")
        }
    }

    func testShopPhoneEntryDrawsEveryOfferInsideTheSafeArea() throws {
        let entry = try XCTUnwrap(UICatalog.entries().first { $0.name == "sanctuary-shop-phone" })
        guard case .hud(let state) = entry.content, case .inSanctuary(let visit) = state.sanctuaryState else {
            return XCTFail("sanctuary-shop-phone is not a sanctuary HUD entry")
        }
        let canvas = try entry.canvas ?? UICatalog.canvas().canvas
        var ui = GameUI.standard(canvas: canvas)
        let items = ui.displayList(state: state).items
        let buys = items.compactMap { item -> (rect: DisplayRect, tag: DisplayActionTag)? in
            guard case .hitRegion(let rect, let tag) = item, case .buySanctuaryOffer = tag else { return nil }
            return (rect, tag)
        }
        XCTAssertEqual(buys.count, visit.shopInventory.offers.count)
        XCTAssertGreaterThan(buys.count, 9, "the entry shows the full shop")
        for buy in buys {
            XCTAssertGreaterThanOrEqual(buy.rect.x, 59, "\(buy.tag)")
            XCTAssertLessThanOrEqual(buy.rect.x + buy.rect.width, canvas.width - 59, "\(buy.tag)")
            XCTAssertGreaterThanOrEqual(buy.rect.y, 0, "\(buy.tag)")
            XCTAssertLessThanOrEqual(buy.rect.y + buy.rect.height, canvas.height - 21, "\(buy.tag)")
            XCTAssertEqual(ui.hitTest(x: buy.rect.x + buy.rect.width / 2, y: buy.rect.y + buy.rect.height / 2),
                           buy.tag)
        }
    }

    func testShopSmallPhoneEntriesDrawALitReroll() throws {
        let entries = try UICatalog.entries()
        for name in ["sanctuary-shop-se-landscape", "sanctuary-shop-se-portrait"] {
            let entry = try XCTUnwrap(entries.first { $0.name == name }, name)
            guard case .hud(let state) = entry.content else { return XCTFail("\(name) is not a HUD entry") }
            let canvas = try XCTUnwrap(entry.canvas, name)
            var ui = GameUI.standard(canvas: canvas)
            let items = ui.displayList(state: state).items
            let regions = items.compactMap { item -> DisplayRect? in
                guard case .hitRegion(let rect, .rerollSanctuaryShop) = item else { return nil }
                return rect
            }
            XCTAssertEqual(regions.count, 1, name)
            let labels = items.compactMap { item -> (rect: DisplayRect, color: DisplayColor)? in
                guard case .text(let rect, let runs, _) = item, let run = runs.first,
                      run.text == SanctuaryPanelComponent.rerollLabel else { return nil }
                return (rect, run.color)
            }
            XCTAssertEqual(labels.map(\.color), [HUDPanelStyle.text], name)
            let region = try XCTUnwrap(regions.first, name)
            let label = try XCTUnwrap(labels.first, name).rect
            XCTAssertGreaterThanOrEqual(region.x, 0, name)
            XCTAssertGreaterThanOrEqual(region.y, 0, name)
            XCTAssertLessThanOrEqual(region.x + region.width, canvas.width, name)
            XCTAssertLessThanOrEqual(region.y + region.height, canvas.height, name)
            XCTAssertGreaterThanOrEqual(label.x, region.x, name)
            XCTAssertGreaterThanOrEqual(label.y, region.y, name)
            XCTAssertLessThanOrEqual(label.x + label.width, region.x + region.width, name)
            XCTAssertLessThanOrEqual(label.y + label.height, region.y + region.height, name)
        }
    }
}
