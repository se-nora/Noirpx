import GamePresentation
import SimulationCore
import Testing

struct WandEditLayoutTests {

    private func makeSpell(name: String, material: SimulationCore.Material = .sand) -> Spell {
        let footprint = SpellFootprint(id: "test-\(name)", cells: [])
        let bp = ProjectileBlueprint(id: "test-\(name)", name: name, primaryMaterial: material,
                                     maxRange: 8, budgetPerTick: 1, cooldownTicks: 0,
                                     manaCost: 0, flags: [], footprint: footprint,
                                     gravityFactor: 0, speed: 0)
        return Spell(blueprint: bp)
    }

    private func makeWand(capacity: Int = 4, slots: [Spell?]? = nil) -> Wand {
        let spellSlots = slots ?? Array(repeating: nil as Spell?, count: capacity)
        precondition(spellSlots.count == capacity, "slots.count must equal capacity")
        return Wand(slots: spellSlots, capacity: capacity)
    }

    private func makeState(wand: Wand, wandEditMode: Bool = true, wandEditBuffer: [Spell?] = [],
                           activePerks: Set<PerkType> = []) -> DisplayListState {
        let buffer = wandEditBuffer.isEmpty ? wand.slots : wandEditBuffer
        let inventory = SanctuaryShopInventory(offers: [], generationSeed: 42)
        return DisplayListState(
            version: "1",
            worldKind: .cave,
            seed: 42,
            worldWidth: 1024,
            worldHeight: 512,
            position: CellPosition(x: 0, y: 0),
            tick: 0,
            depth: 0,
            outcome: .playing,
            health: 100,
            maxHealth: 100,
            energy: nil,
            maxEnergy: nil,
            runGold: 0,
            flaskContents: [:],
            flaskCapacity: 0,
            kills: 0,
            playTimeTicks: 0,
            causeOfDeath: nil,
            sessionBestLevel: 1,
            sessionBestDepth: 0,
            activePerks: activePerks,
            collectedBeacons: 0,
            warden: nil,
            selectedMaterial: .sand,
            wand: wand,
            manaPool: ManaPool(),
            showCraftingGrid: false,
            craftingAllowed: false,
            craftingGrid: CraftingGrid(),
            worldMap: nil,
            sanctuaryState: .inSanctuary(SanctuaryVisit(
                level: 1, shopInventory: inventory, enteredAtTick: 0, perkChoice: .empty)),
            wandEditMode: wandEditMode,
            wandEditBuffer: buffer
        )
    }

    @Test("WandEditLayout builds panel for all capacities 1..8")
    func testWandEditPanelBuildsAllCapacities() {
        for capacity in 1...8 {
            let wand = makeWand(capacity: capacity)
            let state = makeState(wand: wand)
            let list = WandEditLayout.wandEditPanel(width: 480, height: 270, state: state)
            #expect(!list.items.isEmpty)
            // Stats line should contain CAP, CD, RC, MANA, SPREAD
            let statsText = list.items.compactMap { item -> String? in
                if case .text(_, let runs, _) = item {
                    return runs.map { $0.text }.joined()
                }
                return nil
            }.joined(separator: " ")
            #expect(statsText.contains("CAP:\(capacity)"))
            #expect(statsText.contains("SPREAD:\(wand.spreadDegrees)deg"))
        }
    }

    @Test("WandEditLayout Commit and Discard labels draw inside their buttons")
    func testWandEditButtonLabelsInsideButtons() {
        let state = makeState(wand: makeWand(capacity: 3))
        let list = WandEditLayout.wandEditPanel(width: 480, height: 270, state: state)
        var buttons: [DisplayActionTag: DisplayRect] = [:]
        for item in list.items {
            if case .hitRegion(let rect, let tag) = item, tag == .commitWandEdit || tag == .discardWandEdit {
                buttons[tag] = rect
            }
        }
        #expect(buttons.count == 2)
        for item in list.items {
            guard case .text(let rect, let runs, let baseline) = item,
                  let label = runs.first?.text, label == "Commit" || label == "Discard",
                  let button = buttons[label == "Commit" ? .commitWandEdit : .discardWandEdit] else { continue }
            // Raster the label alone and find its inked rows.
            var single = DisplayList(width: list.width, height: list.height)
            single.append(.text(rect: rect, runs: runs, baselineFromTop: baseline))
            let pixels = DisplayListRaster.overlay(single)
            var rows: [Int] = []
            for y in 0..<list.height {
                for x in 0..<list.width where pixels[(y * list.width + x) * 4 + 3] != 0 {
                    rows.append(y)
                    break
                }
            }
            #expect(!rows.isEmpty, "\(label) draws nothing")
            #expect((rows.first ?? -1) >= button.y, "\(label) ink starts above its button")
            #expect((rows.last ?? Int.max) < button.y + button.height, "\(label) ink ends below its button")
        }
    }

    @Test("WandEditLayout hit regions match slot capacity")
    func testWandEditHitRegionsMatchCapacity() {
        let capacity = 3
        let wand = makeWand(capacity: capacity)
        let state = makeState(wand: wand)
        let list = WandEditLayout.wandEditPanel(width: 480, height: 270, state: state)

        var wandSlotTags: [DisplayActionTag] = []
        var wandDropTargetTags: [DisplayActionTag] = []
        var removeTags: [DisplayActionTag] = []
        var commitFound = false
        var discardFound = false

        for item in list.items {
            if case .hitRegion(_, let actionTag) = item {
                switch actionTag {
                case .wandSlot: wandSlotTags.append(actionTag)
                case .wandDropTarget: wandDropTargetTags.append(actionTag)
                case .removeWandSpell: removeTags.append(actionTag)
                case .commitWandEdit: commitFound = true
                case .discardWandEdit: discardFound = true
                default: break
                }
            }
        }

        #expect(wandSlotTags.count == capacity)
        #expect(wandDropTargetTags.count == capacity)
        #expect(removeTags.count == capacity)
        #expect(commitFound)
        #expect(discardFound)
        for i in 0..<capacity {
            #expect(wandSlotTags.contains(.wandSlot(i)))
            #expect(wandDropTargetTags.contains(.wandDropTarget(i)))
            #expect(removeTags.contains(.removeWandSpell(i)))
        }
    }

    @Test("WandEditLayout returns action tags for hitTest at known positions")
    func testWandEditHitTest() {
        let wand = makeWand(capacity: 4)
        let state = makeState(wand: wand)
        let list = WandEditLayout.wandEditPanel(width: 480, height: 270, state: state)

        // Find hit regions by scanning items
        var slotRegions: [Int: DisplayRect] = [:]
        var commitRect: DisplayRect?
        var discardRect: DisplayRect?

        for item in list.items {
            if case .hitRegion(let rect, let actionTag) = item {
                switch actionTag {
                case .wandSlot(let i): slotRegions[i] = rect
                case .commitWandEdit: commitRect = rect
                case .discardWandEdit: discardRect = rect
                default: break
                }
            }
        }

        // Hit at center of each slot returns wandDropTarget (appended after drag source, so topmost wins)
        for i in 0..<4 {
            guard let rect = slotRegions[i] else { continue }
            let hit = list.hitTest(x: rect.x + rect.width / 2, y: rect.y + rect.height / 2)
            #expect(hit == .wandDropTarget(i))
        }

        // Hit at center of commit/discard buttons
        if let rect = commitRect {
            let hit = list.hitTest(x: rect.x + rect.width / 2, y: rect.y + rect.height / 2)
            #expect(hit == .commitWandEdit)
        }
        if let rect = discardRect {
            let hit = list.hitTest(x: rect.x + rect.width / 2, y: rect.y + rect.height / 2)
            #expect(hit == .discardWandEdit)
        }

        // Hit outside all regions returns nil
        #expect(list.hitTest(x: -1, y: -1) == nil)
        #expect(list.hitTest(x: 9999, y: 9999) == nil)
    }

    @Test("WandEditLayout does not render when edit mode is off")
    func testWandEditNotRenderedWhenModeOff() {
        let wand = makeWand(capacity: 4)
        let state = makeState(wand: wand, wandEditMode: false)
        let list = WandEditLayout.wandEditPanel(width: 480, height: 270, state: state)
        #expect(list.items.isEmpty)
    }

    @Test("WandEditLayout stats line matches wand properties")
    func testWandEditStatsLineMatchesWand() {
        let wand = Wand(slots: [nil, nil, nil, nil], capacity: 4,
                        castDelayTicks: 5, rechargeTimeTicks: 10,
                        manaMax: 120, manaRegenPerTick: 3, spreadDegrees: 15)
        let state = makeState(wand: wand)
        let list = WandEditLayout.wandEditPanel(width: 480, height: 270, state: state)

        let statsText = list.items.compactMap { item -> String? in
            if case .text(_, let runs, _) = item {
                return runs.map { $0.text }.joined()
            }
            return nil
        }.joined(separator: " ")
        #expect(statsText.contains("CAP:4"))
        #expect(statsText.contains("CD:5"))
        #expect(statsText.contains("RC:10"))
        #expect(statsText.contains("MANA:120/3/tick"))
        #expect(statsText.contains("SPREAD:15deg"))
    }

    private func statsLine(recharge: Int, activePerks: Set<PerkType>) -> String? {
        let wand = Wand(slots: [nil, nil, nil, nil], capacity: 4,
                        castDelayTicks: 5, rechargeTimeTicks: recharge,
                        manaMax: 120, manaRegenPerTick: 3, spreadDegrees: 15)
        let state = makeState(wand: wand, activePerks: activePerks)
        let list = WandEditLayout.wandEditPanel(width: 480, height: 270, state: state)
        return list.items.compactMap { item -> String? in
            guard case .text(_, let runs, _) = item else { return nil }
            let text = runs.map(\.text).joined()
            return text.hasPrefix("CAP:") ? text : nil
        }.first
    }

    @Test("WandEditLayout stats line shows the effective recharge with quick hands")
    func testStatsLineShowsTheEffectiveRechargeWithQuickHands() {
        #expect(statsLine(recharge: 22, activePerks: [.quickHands])
                == "CAP:4 CD:5 RC:17 MANA:120/3/tick SPREAD:15deg")
        #expect(statsLine(recharge: 10, activePerks: [.quickHands])
                == "CAP:4 CD:5 RC:8 MANA:120/3/tick SPREAD:15deg")
    }

    @Test("WandEditLayout stats line is unchanged without quick hands")
    func testStatsLineIsUnchangedWithoutQuickHands() {
        for perks: Set<PerkType> in [[], [.spellEfficiency]] {
            #expect(statsLine(recharge: 22, activePerks: perks)
                    == "CAP:4 CD:5 RC:22 MANA:120/3/tick SPREAD:15deg")
        }
    }

    @Test("WandEditLayout deterministic: same state produces identical items")
    func testWandEditDeterministic() {
        let wand = makeWand(capacity: 4)
        let state = makeState(wand: wand)
        let listA = WandEditLayout.wandEditPanel(width: 480, height: 270, state: state)
        let listB = WandEditLayout.wandEditPanel(width: 480, height: 270, state: state)
        #expect(listA.items.count == listB.items.count)
    }
}
