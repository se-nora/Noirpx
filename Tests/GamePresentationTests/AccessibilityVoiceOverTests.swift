import XCTest
import GamePersistence
@testable import GamePresentation
import SimulationCore

/// Test-only UIComponent that emits hit regions for specified tags at given frames.
/// Used to construct a GameUI with known hit regions for round-trip testing.
private struct TestHitRegionComponent: UIComponent, Sendable {
    let id: String
    var frame: ComponentFrame = .init()
    let regions: [(DisplayRect, DisplayActionTag)]

    public init(id: String, regions: [(DisplayRect, DisplayActionTag)]) {
        self.id = id
        self.regions = regions
    }

    public mutating func render(into list: inout DisplayList, state: DisplayListState) {
        for (rect, tag) in regions {
            list.append(.hitRegion(rect: rect, actionTag: tag))
        }
    }
}

final class AccessibilityVoiceOverTests: XCTestCase {

    // MARK: - Fixtures

    private func makeTestState() -> DisplayListState {
        DisplayListState(
            version: "0.144.0",
            worldKind: .cave,
            seed: 42,
            worldWidth: 256,
            worldHeight: 128,
            position: CellPosition(x: 40, y: 60),
            tick: 100,
            outcome: .playing,
            health: 2,
            maxHealth: 3,
            energy: 2,
            maxEnergy: 3,
            selectedMaterial: .sand,
            wand: Wand(slots: [Spell(blueprint: .placeholder), nil, nil, nil]),
            manaPool: ManaPool(startingMana: 80),
            showCraftingGrid: false,
            craftingAllowed: false,
            craftingGrid: CraftingGrid(),
            pauseOpen: false,
            settingsOpen: false,
            settingsTab: .audio,
            masterVolume: 1.0,
            sfxVolume: 1.0,
            musicVolume: 1.0,
            isMuted: false,
            textScale: 1.0,
            reducedMotion: false,
            highContrast: false,
            colorblindMode: "none"
        )
    }

    private var allDisplayActionTags: [DisplayActionTag] {
        [
            .restart,
            .newRun,
            .toggleCrafting,
            .closeCrafting,
            .craft,
            .selectMaterial(.sand),
            .selectErase,
            .craftingSlot(0),
            .clearCraftingSlot(0),
            .buySanctuaryOffer(0),
            .takeSanctuaryPerk(.fireImmunity),
            .takeSanctuaryPerk(.glassCannon),
            .rerollSanctuaryShop,
            .exitSanctuary,
            .wandSlot(0),
            .wandDropTarget(0),
            .removeWandSpell(0),
            .commitWandEdit,
            .discardWandEdit,
            .enterWandEdit,
            .openWandAssembly,
            .cycleWandAssemblyPart(.core),
            .confirmWandAssembly,
            .cancelWandAssembly,
            .pauseResume,
            .pauseSettings,
            .pauseSaveQuit,
            .pauseRestart,
            .pauseNewRun,
            .pauseQuitMenu,
            .settingsTab(.audio),
            .adjustMasterVolume(trackX: 100, trackY: 200, trackW: 300, trackH: 8, thumbSize: 24, progress: 50),
            .adjustSfxVolume(trackX: 100, trackY: 250, trackW: 300, trackH: 8, thumbSize: 24, progress: 75),
            .adjustMusicVolume(trackX: 100, trackY: 300, trackW: 300, trackH: 8, thumbSize: 24, progress: 25),
            .settingsToggleMute,
            .setTextScale(1.0),
            .setReducedMotion(false),
            .setHighContrast(false),
            .setColorblindMode("none"),
            .settingsClose,
            .settingsScrim,
            .titleNewRun,
            .titleDailyRun,
            .titleContinue,
            .titleSettings,
            .titleQuit,
            .titleSeedEntry,
            .titleSeedDigit(0),
            .titleSeedBackspace,
            .titleSeedClear,
            .titleSeedRandom,
            .titleSeedStart,
            .titleModifierToggle(.hardcore),
            .slotPickerSelect(1),
            .slotPickerClose,
            .slotOverwriteConfirm,
            .slotOverwriteCancel,
            .slotDeleteRequest(2),
            .slotDeleteConfirm,
            .slotDeleteCancel,
            .titleSandbox,
            .sandboxScenario(0),
            .sandboxPage(1),
            .sandboxBack,
            .sandboxRestart,
            .sandboxToTitle,
        ]
    }

    // MARK: - Sanctuary reroll

    func testRerollButtonHasLabelAndHint() {
        let tag = DisplayActionTag.rerollSanctuaryShop
        let state = makeTestState()
        XCTAssertEqual(HUDAccessibility.label(for: tag), "Reroll shop")
        XCTAssertEqual(HUDAccessibility.hint(for: tag),
                       "Replaces the unsold offers for \(SanctuaryVisit.rerollPrice) gold, once per visit")
        XCTAssertEqual(HUDAccessibility.hint(for: tag), "Replaces the unsold offers for 10 gold, once per visit")
        XCTAssertNil(HUDAccessibility.value(for: tag, state: state))
        XCTAssertEqual(HUDAccessibility.label(for: tag, state: state), "Reroll shop")
    }

    // MARK: - Sandbox labels

    func testSandboxTagsHaveMeaningfulLabelsAndHints() {
        let expected: [(DisplayActionTag, String, String)] = [
            (.titleSandbox, "Sandbox", "Lists the showcase scenarios"),
            (.sandboxScenario(0), "Scenario 1", "Plays this scenario from the start"),
            (.sandboxScenario(4), "Scenario 5", "Plays this scenario from the start"),
            (.sandboxPage(0), "Scenario page 1", "Shows page 1 of the scenario list"),
            (.sandboxPage(2), "Scenario page 3", "Shows page 3 of the scenario list"),
            (.sandboxBack, "Back", "Returns to the title screen"),
            (.sandboxRestart, "Restart scenario", "Plays the scenario again from the start"),
            (.sandboxToTitle, "Return to Title", "Leaves the scenario for the title screen"),
        ]
        let state = makeTestState()
        for (tag, label, hint) in expected {
            XCTAssertEqual(HUDAccessibility.label(for: tag), label, tag.jsonString)
            XCTAssertEqual(HUDAccessibility.hint(for: tag), hint, tag.jsonString)
            XCTAssertNil(HUDAccessibility.value(for: tag, state: state), tag.jsonString)
            XCTAssertEqual(HUDAccessibility.label(for: tag, state: state), label,
                           "without a scenario list the state-aware label is the plain one: \(tag.jsonString)")
        }
    }

    /// A scenario list entry is announced by its scenario title; an index the
    /// list does not carry falls back to the numbered label.
    func testScenarioEntryElementsAreNamedByTheirScenario() {
        let titles = ["Lava meets water", "Firebolt into an oil pool", "Creatures at the lava trench"]
        let state = DisplayListState(version: "0.0.0", worldKind: .cave, seed: 0, worldWidth: 0, worldHeight: 0,
                                     tick: 0, selectedMaterial: .sand, viewportWidth: 800, viewportHeight: 450,
                                     sandboxList: SandboxListDisplay(titles: titles))
        XCTAssertEqual(HUDAccessibility.label(for: .sandboxScenario(1), state: state), "Play Firebolt into an oil pool")
        XCTAssertEqual(HUDAccessibility.label(for: .sandboxScenario(3), state: state), "Scenario 4")
        XCTAssertEqual(HUDAccessibility.label(for: .sandboxBack, state: state), "Back")

        let list = standardHUDList(width: 800, height: 450, state: state)
        let regions = list.items.compactMap { item -> HitRegion? in
            if case .hitRegion(let rect, let tag) = item { return HitRegion(rect: rect, tag: tag) }
            return nil
        }
        let specs = HUDAccessibility.elementSpecs(for: regions, state: state)
        for (index, title) in titles.enumerated() {
            let entry = specs.filter { spec in regions.contains { $0.rect == spec.rect && $0.tag == .sandboxScenario(index) } }
            XCTAssertEqual(entry.count, 1, "one element for scenario \(index)")
            XCTAssertEqual(entry.first?.label, "Play \(title)")
            XCTAssertEqual(entry.first?.hint, "Plays this scenario from the start")
        }
        XCTAssertTrue(specs.contains { $0.label == "Back" })
    }

    /// A sanctuary offer is announced by its row title and price; an index the
    /// shop does not carry, or a state outside a sanctuary, gets the numbered label.
    func testSanctuaryOfferElementsAreNamedByTheirTitleAndPrice() throws {
        let blueprint = try XCTUnwrap(RecipeRegistry.blueprintById.values.min { $0.id < $1.id })
        let shop = SanctuaryShopInventory(
            offers: [SanctuaryShopOffer(id: SanctuaryShopOffer.spellId(blueprintId: blueprint.id),
                                        item: .spell(Spell(blueprint: blueprint)), price: 30),
                     SanctuaryShopOffer(id: SanctuaryShopOffer.perkId(.fireImmunity),
                                        item: .perk(.fireImmunity), price: 300)],
            generationSeed: 42)
        let visit = SanctuaryVisit(level: 1, shopInventory: shop, enteredAtTick: 10,
                                   perkChoice: .empty)
        let inSanctuary = DisplayListState(version: "0.0.0", worldKind: .cave, seed: 0, worldWidth: 0,
                                           worldHeight: 0, tick: 0, runGold: 1000, selectedMaterial: .sand,
                                           sanctuaryState: .inSanctuary(visit))
        XCTAssertEqual(HUDAccessibility.label(for: .buySanctuaryOffer(0), state: inSanctuary),
                       "Buy \(blueprint.name), 30 gold")
        XCTAssertEqual(HUDAccessibility.label(for: .buySanctuaryOffer(1), state: inSanctuary),
                       "Buy Perk: \(PerkText.name(.fireImmunity)), 300 gold")

        let plain = HUDAccessibility.label(for: .buySanctuaryOffer(2))
        XCTAssertEqual(plain, "Buy sanctuary offer 3")
        XCTAssertEqual(HUDAccessibility.label(for: .buySanctuaryOffer(2), state: inSanctuary), plain,
                       "an index past the shop falls back")
        XCTAssertEqual(HUDAccessibility.label(for: .buySanctuaryOffer(0), state: makeTestState()),
                       HUDAccessibility.label(for: .buySanctuaryOffer(0)), "outside a sanctuary")
        XCTAssertEqual(HUDAccessibility.label(for: .buySanctuaryOffer(0)), "Buy sanctuary offer 1")
    }

    // MARK: - Test 1: Exhaustive mapping

    func testHUDAccessibilityMappingExhaustive() {
        let state = makeTestState()
        let tags = allDisplayActionTags

        for tag in tags {
            let label = HUDAccessibility.label(for: tag)
            let hint = HUDAccessibility.hint(for: tag)
            let value = HUDAccessibility.value(for: tag, state: state)

            // Label must be non-empty and not the generic "Button"
            XCTAssertFalse(label.isEmpty, "Label empty for \(tag.jsonString)")
            XCTAssertNotEqual(label, "Button", "Label is generic 'Button' for \(tag.jsonString)")

            // Hint must be non-nil for actionable tags (all current tags are actionable)
            XCTAssertNotNil(hint, "Hint nil for actionable tag \(tag.jsonString)")

            // Stateful tags should return correct value
            switch tag {
            case .selectMaterial(let m):
                XCTAssertEqual(value, m == state.selectedMaterial ? "Selected" : nil, "Value for selectMaterial(\(m))")
            case .selectErase:
                XCTAssertEqual(value, state.selectedMaterial == .empty ? "Selected" : nil, "Value for selectErase")
            case .setReducedMotion(let on):
                XCTAssertEqual(value, on ? "On" : "Off", "Value for setReducedMotion(\(on))")
            case .setHighContrast(let on):
                XCTAssertEqual(value, on ? "On" : "Off", "Value for setHighContrast(\(on))")
            case .setColorblindMode(let m):
                XCTAssertEqual(value, m == state.colorblindMode ? "Selected" : nil, "Value for setColorblindMode(\(m))")
            case .setTextScale(let v):
                XCTAssertEqual(value, "\(Int(v * 100))%", "Value for setTextScale(\(v))")
            case .adjustMasterVolume(_, _, _, _, _, let progress),
                 .adjustSfxVolume(_, _, _, _, _, let progress),
                 .adjustMusicVolume(_, _, _, _, _, let progress):
                XCTAssertEqual(value, "\(progress)%", "Value for \(tag.jsonString)")
            case .settingsToggleMute:
                XCTAssertEqual(value, state.isMuted ? "On" : "Off", "Value for settingsToggleMute")
            case .wandSlot(let i):
                XCTAssertEqual(value, i == state.wand.activeSlotIndex ? "Active" : nil, "Value for wandSlot(\(i))")
            default:
                XCTAssertNil(value, "Unexpected value for non-stateful tag \(tag.jsonString): \(value ?? "nil")")
            }
        }
    }

    // MARK: - Slot picker tags

    func testSlotPickerTagsRoundTripThroughJSON() {
        let tags: [DisplayActionTag] = [
            .slotPickerSelect(1), .slotPickerSelect(3), .slotPickerClose,
            .slotOverwriteConfirm, .slotOverwriteCancel,
        ]
        for tag in tags {
            XCTAssertEqual(DisplayActionTag.from(json: tag.jsonString), tag, tag.jsonString)
        }
        XCTAssertEqual(DisplayActionTag.slotOverwriteConfirm.jsonString, "slotOverwriteConfirm")
        XCTAssertEqual(DisplayActionTag.slotOverwriteCancel.jsonString, "slotOverwriteCancel")
        XCTAssertEqual(DisplayActionTag.slotPickerSelect(2).jsonString, "slotPickerSelect:2")
        XCTAssertEqual(DisplayActionTag.slotPickerClose.jsonString, "slotPickerClose")
        XCTAssertNil(DisplayActionTag.from(json: "slotPickerSelect:x"))
    }

    func testSlotPickerLabelsAndHints() {
        XCTAssertEqual(HUDAccessibility.label(for: .slotPickerSelect(2)), "Slot 2")
        XCTAssertEqual(HUDAccessibility.hint(for: .slotPickerSelect(2)), "Selects slot 2")
        XCTAssertEqual(HUDAccessibility.label(for: .slotPickerClose), "Close")
        XCTAssertEqual(HUDAccessibility.hint(for: .slotPickerClose), "Closes the slot list")
        XCTAssertEqual(HUDAccessibility.hint(for: .titleContinue), "Opens the saved run list")
    }

    func testOverwriteDialogLabelsAndHints() {
        XCTAssertEqual(HUDAccessibility.label(for: .slotOverwriteConfirm), "Overwrite")
        XCTAssertEqual(HUDAccessibility.label(for: .slotOverwriteCancel), "Cancel")
        XCTAssertEqual(HUDAccessibility.hint(for: .slotOverwriteConfirm),
                       "Replaces the saved run in this slot, then quits to title")
        XCTAssertEqual(HUDAccessibility.hint(for: .slotOverwriteCancel),
                       "Keeps the saved run and returns to the slot list")
        let state = makeTestState()
        XCTAssertNil(HUDAccessibility.value(for: .slotOverwriteConfirm, state: state))
        XCTAssertNil(HUDAccessibility.value(for: .slotOverwriteCancel, state: state))
    }

    func testSlotDeleteTagsRoundTripThroughJSON() {
        let tags: [DisplayActionTag] = [.slotDeleteRequest(1), .slotDeleteRequest(3), .slotDeleteConfirm, .slotDeleteCancel]
        for tag in tags {
            XCTAssertEqual(DisplayActionTag.from(json: tag.jsonString), tag, tag.jsonString)
        }
        XCTAssertEqual(DisplayActionTag.slotDeleteRequest(2).jsonString, "slotDeleteRequest:2")
        XCTAssertEqual(DisplayActionTag.slotDeleteConfirm.jsonString, "slotDeleteConfirm")
        XCTAssertEqual(DisplayActionTag.slotDeleteCancel.jsonString, "slotDeleteCancel")
        XCTAssertNil(DisplayActionTag.from(json: "slotDeleteRequest:x"))
    }

    func testSlotDeleteLabelsAndHints() {
        XCTAssertEqual(HUDAccessibility.label(for: .slotDeleteRequest(2)), "Delete Slot 2")
        XCTAssertEqual(HUDAccessibility.hint(for: .slotDeleteRequest(2)),
                       "Asks before deleting the damaged save in slot 2")
        XCTAssertEqual(HUDAccessibility.label(for: .slotDeleteConfirm), "Delete")
        XCTAssertEqual(HUDAccessibility.hint(for: .slotDeleteConfirm), "Deletes the damaged save in this slot")
        XCTAssertEqual(HUDAccessibility.label(for: .slotDeleteCancel), "Cancel")
        XCTAssertEqual(HUDAccessibility.hint(for: .slotDeleteCancel),
                       "Keeps the slot as it is and returns to the slot list")
        let state = makeTestState()
        for tag in [DisplayActionTag.slotDeleteRequest(2), .slotDeleteConfirm, .slotDeleteCancel] {
            XCTAssertNil(HUDAccessibility.value(for: tag, state: state), tag.jsonString)
        }
    }

    func testSaveQuitHintDescribesTheSlotList() {
        XCTAssertEqual(HUDAccessibility.hint(for: .pauseSaveQuit), "Opens the slot list to save and quit")
    }

    private func savePickerState(picker: SlotPickerMode?) -> DisplayListState {
        let meta = SaveSlotMetadata(
            slotIndex: 1, seed: 12345, level: 3, biomeName: "caverns", depthY: 150, runGold: 500,
            playTimeTicks: 36000, saveDate: Date(timeIntervalSince1970: 1_765_000_000),
            formatVersion: 1, fileSize: 100
        )
        return DisplayListState(
            version: "v0", worldKind: .cave, seed: 42, worldWidth: 256, worldHeight: 128,
            tick: 0, selectedMaterial: .sand, pauseOpen: true,
            saveSlotStatuses: [.occupied(meta), .corrupted, .empty], slotPicker: picker
        )
    }

    func testSaveModeHintDiffersFromLoadModeHint() {
        let save = savePickerState(picker: .save)
        XCTAssertEqual(HUDAccessibility.hint(for: .slotPickerSelect(2), state: save), "Saves the run to slot 2")
        XCTAssertEqual(HUDAccessibility.hint(for: .slotPickerSelect(2)), "Selects slot 2")
        let load = savePickerState(picker: .load)
        XCTAssertEqual(HUDAccessibility.hint(for: .slotPickerSelect(2), state: load), "Selects slot 2")
        XCTAssertEqual(HUDAccessibility.hint(for: .slotPickerClose, state: save), "Closes the slot list")
    }

    func testSaveModeValueNamesEmptyAndCorruptedSlots() {
        let save = savePickerState(picker: .save)
        XCTAssertEqual(HUDAccessibility.value(for: .slotPickerSelect(2), state: save), "Corrupted")
        XCTAssertEqual(HUDAccessibility.value(for: .slotPickerSelect(3), state: save), "Empty")
        XCTAssertTrue(HUDAccessibility.value(for: .slotPickerSelect(1), state: save)?.contains("Seed 12345") == true)
        XCTAssertNil(HUDAccessibility.value(for: .slotPickerSelect(4), state: save))
        let load = savePickerState(picker: .load)
        XCTAssertNil(HUDAccessibility.value(for: .slotPickerSelect(2), state: load))
        XCTAssertNil(HUDAccessibility.value(for: .slotPickerSelect(3), state: load))
    }

    func testElementSpecsUseSaveModeHintAndValue() throws {
        let state = savePickerState(picker: .save)
        let regions = [
            HitRegion(rect: DisplayRect(x: 0, y: 0, width: 480, height: 270), tag: .hudPanel),
            HitRegion(rect: DisplayRect(x: 10, y: 10, width: 100, height: 60), tag: .slotPickerSelect(2)),
            HitRegion(rect: DisplayRect(x: 10, y: 80, width: 100, height: 60), tag: .slotPickerSelect(3)),
        ]
        let specs = HUDAccessibility.elementSpecs(for: regions, state: state)
        XCTAssertEqual(specs.count, 2, "the .hudPanel region has no element")
        XCTAssertEqual(specs[0].label, "Slot 2")
        XCTAssertEqual(specs[0].hint, "Saves the run to slot 2")
        XCTAssertEqual(specs[0].value, "Corrupted")
        XCTAssertEqual(specs[1].hint, "Saves the run to slot 3")
        XCTAssertEqual(specs[1].value, "Empty")
    }

    func testSlotPickerSelectValueReadsPreview() throws {
        let meta = SaveSlotMetadata(
            slotIndex: 1, seed: 12345, level: 3, biomeName: "caverns", depthY: 150, runGold: 500,
            playTimeTicks: 36000, saveDate: Date(timeIntervalSince1970: 1_765_000_000),
            formatVersion: 1, fileSize: 100, health: 73, maxHealth: 100, wandSummary: "Firebolt +2"
        )
        let state = DisplayListState(
            version: "v0", worldKind: .cave, seed: 42, worldWidth: 256, worldHeight: 128,
            tick: 0, selectedMaterial: .sand, titleScreen: true,
            saveSlotStatuses: [.occupied(meta)], slotPicker: .load
        )
        let value = try XCTUnwrap(HUDAccessibility.value(for: .slotPickerSelect(1), state: state))
        XCTAssertTrue(value.contains("Seed 12345"), value)
        XCTAssertTrue(value.hasSuffix(", HP 73/100, Firebolt +2"), value)
    }

    func testSlotPickerSelectValueDescribesOccupiedSlotOnly() {
        let meta = SaveSlotMetadata(
            slotIndex: 1, seed: 12345, level: 3, biomeName: "caverns", depthY: 150, runGold: 500,
            playTimeTicks: 36000, saveDate: Date(timeIntervalSince1970: 1_765_000_000),
            formatVersion: 1, fileSize: 100
        )
        let state = DisplayListState(
            version: "v0", worldKind: .cave, seed: 42, worldWidth: 256, worldHeight: 128,
            tick: 0, selectedMaterial: .sand, titleScreen: true,
            saveSlotStatuses: [.occupied(meta), .corrupted, .empty], slotPicker: .load
        )
        let value = HUDAccessibility.value(for: .slotPickerSelect(1), state: state)
        XCTAssertTrue(value?.contains("Seed 12345") == true, value ?? "nil")
        XCTAssertTrue(value?.contains("level 3") == true, value ?? "nil")
        XCTAssertTrue(value?.contains("saved ") == true, value ?? "nil")
        XCTAssertNil(HUDAccessibility.value(for: .slotPickerSelect(2), state: state))
        XCTAssertNil(HUDAccessibility.value(for: .slotPickerSelect(3), state: state))
        XCTAssertNil(HUDAccessibility.value(for: .slotPickerSelect(0), state: state))
        XCTAssertNil(HUDAccessibility.value(for: .slotPickerSelect(4), state: state))
        XCTAssertNil(HUDAccessibility.value(for: .slotPickerClose, state: state))
    }

    // MARK: - Test 2: Effective reduce motion

    func testEffectiveReduceMotion() {
        // system=false, pref=false -> false
        XCTAssertFalse(HUDAccessibility.effectiveReduceMotion(system: false, preference: false))
        // system=true, pref=false -> true
        XCTAssertTrue(HUDAccessibility.effectiveReduceMotion(system: true, preference: false))
        // system=false, pref=true -> true
        XCTAssertTrue(HUDAccessibility.effectiveReduceMotion(system: false, preference: true))
        // system=true, pref=true -> true
        XCTAssertTrue(HUDAccessibility.effectiveReduceMotion(system: true, preference: true))
    }

    // MARK: - Test 3: SwiftUI label functions match mapping

    func testSwiftUILabelFunctionsMatchMapping() {
        let state = makeTestState()
        let representativeTags: [DisplayActionTag] = [
            .restart,
            .newRun,
            .toggleCrafting,
            .craft,
            .selectMaterial(.sand),
            .selectErase,
            .enterWandEdit,
            .openWandAssembly,
            .cycleWandAssemblyPart(.emitter),
            .confirmWandAssembly,
            .cancelWandAssembly,
            .pauseResume,
            .pauseSettings,
            .setReducedMotion(true),
            .setHighContrast(true),
            .settingsClose,
            .titleNewRun,
            .titleDailyRun,
            .titleSeedStart,
        ]

        for tag in representativeTags {
            let label = HUDAccessibility.label(for: tag)
            let hint = HUDAccessibility.hint(for: tag)

            // Basic sanity: labels are short noun phrases, hints are verb phrases
            XCTAssertFalse(label.isEmpty, "Label empty for \(tag.jsonString)")
            XCTAssertNotEqual(label, "Button", "Label is generic for \(tag.jsonString)")
            XCTAssertNotNil(hint, "Hint nil for \(tag.jsonString)")

            // For stateful tags, value should be non-nil and match mapping
            let value = HUDAccessibility.value(for: tag, state: state)
            if tag == .selectMaterial(.sand) {
                XCTAssertEqual(value, "Selected", "selectMaterial(.sand) should be Selected")
            } else if tag == .setReducedMotion(true) {
                XCTAssertEqual(value, "On", "setReducedMotion(true) value")
            } else if tag == .setHighContrast(true) {
                XCTAssertEqual(value, "On", "setHighContrast(true) value")
            }
        }
    }

    // MARK: - Test 4: Element specs from hit regions

    func testElementSpecsFromHitRegions() {
        let state = makeTestState()

        let regions: [HitRegion] = [
            HitRegion(rect: DisplayRect(x: 100, y: 10, width: 80, height: 30), tag: .restart),
            HitRegion(rect: DisplayRect(x: 200, y: 10, width: 80, height: 30), tag: .newRun),
            HitRegion(rect: DisplayRect(x: 50, y: 50, width: 60, height: 40), tag: .selectMaterial(.sand)),
            HitRegion(rect: DisplayRect(x: 150, y: 50, width: 60, height: 40), tag: .selectErase),
            HitRegion(rect: DisplayRect(x: 10, y: 100, width: 100, height: 40), tag: .toggleCrafting),
        ]

        let specs = HUDAccessibility.elementSpecs(for: regions, state: state)

        XCTAssertEqual(specs.count, 5)

        // Check order: sorted by (y, x) ascending
        XCTAssertEqual(specs[0].rect.y, 10)
        XCTAssertEqual(specs[0].rect.x, 100) // restart at x=100
        XCTAssertEqual(specs[1].rect.x, 200) // newRun at x=200

        XCTAssertEqual(specs[2].rect.y, 50)
        XCTAssertEqual(specs[2].rect.x, 50)  // selectMaterial at x=50
        XCTAssertEqual(specs[3].rect.x, 150) // selectErase at x=150

        XCTAssertEqual(specs[4].rect.y, 100)
        XCTAssertEqual(specs[4].rect.x, 10)  // toggleCrafting at x=10

        // Check labels match tags
        XCTAssertEqual(specs[0].label, HUDAccessibility.label(for: .restart))
        XCTAssertEqual(specs[1].label, HUDAccessibility.label(for: .newRun))
        XCTAssertEqual(specs[2].label, HUDAccessibility.label(for: .selectMaterial(.sand)))
        XCTAssertEqual(specs[3].label, HUDAccessibility.label(for: .selectErase))
        XCTAssertEqual(specs[4].label, HUDAccessibility.label(for: .toggleCrafting))

        // Check traits
        for spec in specs {
            XCTAssertEqual(spec.traits, .button)
        }

        // Check values for stateful tags
        XCTAssertEqual(specs[2].value, "Selected") // selectMaterial(.sand) is selected
        XCTAssertNil(specs[3].value) // selectErase not selected
        XCTAssertNil(specs[0].value)
        XCTAssertNil(specs[1].value)
        XCTAssertNil(specs[4].value)
    }

    // MARK: - Test 5: Element specs change detection

    func testElementSpecsChangeDetection() {
        let state = makeTestState()

        let regions: [HitRegion] = [
            HitRegion(rect: DisplayRect(x: 10, y: 10, width: 50, height: 30), tag: .restart),
            HitRegion(rect: DisplayRect(x: 70, y: 10, width: 50, height: 30), tag: .newRun),
        ]

        let specs1 = HUDAccessibility.elementSpecs(for: regions, state: state)
        let specs2 = HUDAccessibility.elementSpecs(for: regions, state: state)

        // Same inputs -> Equatable-equal specs (value equality)
        XCTAssertEqual(specs1, specs2, "Identical regions produce equal specs")

        // Modified regions -> different specs
        let modifiedRegions: [HitRegion] = [
            HitRegion(rect: DisplayRect(x: 10, y: 10, width: 50, height: 30), tag: .restart),
            HitRegion(rect: DisplayRect(x: 70, y: 10, width: 50, height: 30), tag: .craft), // tag changed
        ]
        let specs3 = HUDAccessibility.elementSpecs(for: modifiedRegions, state: state)
        XCTAssertNotEqual(specs1, specs3, "Modified regions produce different specs")
    }

    // MARK: - Test 6: Hit-test round-trip via GameUI

    func testHitTestRoundTrip() {
        let state = makeTestState()

        var gameUI = GameUI(outputHeight: 450, designHeight: 450, outerPadding: 8, fontSize: 12, lineHeight: 14)

        // Define test hit regions at known positions
        let testRegions: [(DisplayRect, DisplayActionTag)] = [
            (DisplayRect(x: 100, y: 50, width: 80, height: 40), .restart),
            (DisplayRect(x: 200, y: 50, width: 80, height: 40), .newRun),
            (DisplayRect(x: 100, y: 150, width: 100, height: 40), .selectMaterial(.sand)),
            (DisplayRect(x: 50, y: 250, width: 120, height: 40), .toggleCrafting),
            (DisplayRect(x: 300, y: 300, width: 80, height: 40), .craft),
        ]

        // Add test component to GameUI
        gameUI.addChild(TestHitRegionComponent(id: "test", regions: testRegions))

        // Build display list (populates hitRegistry)
        let _ = gameUI.displayList(state: state)

        // Get all regions from registry
        let allRegions = gameUI.hitRegistry.allRegions

        // Should have our 5 regions (order doesn't matter for registry)
        XCTAssertEqual(allRegions.count, 5, "Registry should contain 5 hit regions")

        // Build specs from regions
        let specs = HUDAccessibility.elementSpecs(for: allRegions, state: state)

        // For each spec, take rect center and hitTest — should return same tag
        for spec in specs {
            // Find expected tag by rect equality (DisplayRect is Equatable)
            let expectedTag = testRegions.first { $0.0 == spec.rect }?.1
            XCTAssertNotNil(expectedTag, "Spec rect not found in test regions: \(spec.rect)")

            let cx = spec.rect.x + spec.rect.width / 2
            let cy = spec.rect.y + spec.rect.height / 2
            let hitTag = gameUI.hitTest(x: cx, y: cy)

            XCTAssertEqual(hitTag, expectedTag, "hitTest at center returns expected tag for \(spec.label)")
        }
    }
}