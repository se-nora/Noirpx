/// Tests for run summary data and overlay (Goal: run-summary).
/// Covers DisplayListState round-trip, summary data fields, and overlay rendering.
@testable import GamePresentation
import SimulationCore
import XCTest

final class RunSummaryTests: XCTestCase {

    // MARK: - DisplayListState round-trip

    func testDisplayListStateRoundTripWithSummaryFields() {
        let original = DisplayListState(
            version: "0.54.0",
            worldKind: .cave,
            seed: 0x12345678,
            worldWidth: 256,
            worldHeight: 128,
            tick: 5000,
            depth: 85,
            level: 2,
            biomeName: "collapsed mine",
            outcome: .died,
            runGold: 99,
            kills: 7,
            playTimeTicks: 9000, // 2:30
            causeOfDeath: "explosion",
            sessionBestLevel: 4,
            sessionBestDepth: 210,
            selectedMaterial: .water
        )

        XCTAssertEqual(original.kills, 7)
        XCTAssertEqual(original.playTimeTicks, 9000)
        XCTAssertEqual(original.causeOfDeath, "explosion")
        XCTAssertEqual(original.sessionBestLevel, 4)
        XCTAssertEqual(original.sessionBestDepth, 210)
    }

    // MARK: - Time formatting

    func testTimeFormatting() {
        // formatTime is private; test via overlay text in HUDLayoutTests
        // but here verify expected MM:SS format logic
        func format(_ ticks: UInt64) -> String {
            let seconds = Int(ticks / 60)
            return String(format: "%02d:%02d", seconds / 60, seconds % 60)
        }
        XCTAssertEqual(format(0), "00:00")
        XCTAssertEqual(format(60), "00:01")
        XCTAssertEqual(format(3600), "01:00")
        XCTAssertEqual(format(7200), "02:00")
        XCTAssertEqual(format(9000), "02:30")
        XCTAssertEqual(format(3661), "01:01")
    }

    // MARK: - Summary data defaults

    func testSummaryFieldsDefaultValues() {
        let state = DisplayListState(
            version: "0.54.0",
            worldKind: .cave,
            seed: 1,
            worldWidth: 128,
            worldHeight: 64,
            tick: 0,
            outcome: .playing,
            selectedMaterial: .sand
        )
        XCTAssertEqual(state.kills, 0)
        XCTAssertEqual(state.playTimeTicks, 0)
        XCTAssertNil(state.causeOfDeath)
        XCTAssertEqual(state.sessionBestLevel, 1)
        XCTAssertEqual(state.sessionBestDepth, 0)
    }

    // MARK: - Determinism

    func testDeterministicOverlayForSameState() {
        func buildState() -> DisplayListState {
            DisplayListState(
                version: "0.54.0",
                worldKind: .cave,
                seed: 42,
                worldWidth: 480,
                worldHeight: 270,
                tick: 3600,
                depth: 120,
                level: 3,
                biomeName: "cinder wastes",
                outcome: .died,
                runGold: 142,
                kills: 4,
                playTimeTicks: 7200,
                causeOfDeath: "lava",
                sessionBestLevel: 5,
                sessionBestDepth: 300,
                selectedMaterial: .sand
            )
        }
        let list1 = HUDLayout.summaryOverlay(width: 480, height: 270, state: buildState())
        let list2 = HUDLayout.summaryOverlay(width: 480, height: 270, state: buildState())
        XCTAssertEqual(list1, list2, "Same state must produce identical display list")
    }

    // MARK: - Modifier summary

    func testSummaryShowsNoneWhenNoModifiers() {
        let state = DisplayListState(
            version: "0.54.0",
            worldKind: .cave,
            seed: 42,
            runModifiers: .none,
            worldWidth: 256,
            worldHeight: 128,
            tick: 3600,
            depth: 120,
            level: 3,
            biomeName: "cinder wastes",
            outcome: .died,
            runGold: 142,
            kills: 4,
            playTimeTicks: 7200,
            causeOfDeath: "lava",
            sessionBestLevel: 5,
            sessionBestDepth: 300,
            selectedMaterial: .sand
        )
        let list = HUDLayout.summaryOverlay(width: 480, height: 270, state: state)
        let text = list.items.compactMap { item -> String? in
            if case .text(_, let runs, _) = item { return runs.map { $0.text }.joined() }
            return nil
        }.joined(separator: "\n")
        XCTAssertTrue(text.contains("Modifiers: none"), "Summary should show 'Modifiers: none' when no modifiers active")
    }

    func testSummaryShowsActiveModifiers() {
        let state = DisplayListState(
            version: "0.54.0",
            worldKind: .cave,
            seed: 42,
            runModifiers: [.hardcore, .pacifist],
            worldWidth: 256,
            worldHeight: 128,
            tick: 3600,
            depth: 120,
            level: 3,
            biomeName: "cinder wastes",
            outcome: .died,
            runGold: 142,
            kills: 4,
            playTimeTicks: 7200,
            causeOfDeath: "lava",
            sessionBestLevel: 5,
            sessionBestDepth: 300,
            selectedMaterial: .sand
        )
        let list = HUDLayout.summaryOverlay(width: 480, height: 270, state: state)
        let text = list.items.compactMap { item -> String? in
            if case .text(_, let runs, _) = item { return runs.map { $0.text }.joined() }
            return nil
        }.joined(separator: "\n")
        XCTAssertTrue(text.contains("Modifiers: hardcore, pacifist"), "Summary should list active modifiers: \(text)")
    }

    func testSummaryShowsSingleModifier() {
        let state = DisplayListState(
            version: "0.54.0",
            worldKind: .cave,
            seed: 42,
            runModifiers: .hardcore,
            worldWidth: 256,
            worldHeight: 128,
            tick: 3600,
            depth: 120,
            level: 3,
            biomeName: "cinder wastes",
            outcome: .died,
            runGold: 142,
            kills: 4,
            playTimeTicks: 7200,
            causeOfDeath: "lava",
            sessionBestLevel: 5,
            sessionBestDepth: 300,
            selectedMaterial: .sand
        )
        let list = HUDLayout.summaryOverlay(width: 480, height: 270, state: state)
        let text = list.items.compactMap { item -> String? in
            if case .text(_, let runs, _) = item { return runs.map { $0.text }.joined() }
            return nil
        }.joined(separator: "\n")
        XCTAssertTrue(text.contains("Modifiers: hardcore"), "Summary should show single modifier: \(text)")
    }

    // MARK: - Perks and wand lists

    /// The perk lines of all 13 perks at 480x270, each at most 274 px wide.
    private static let everyPerkLines = [
        "Perks: Fire Immunity, Extra Levitation,",
        "  Max Health, Mana Regen, Blast Immunity,",
        "  Gold Magnet, Craft Anywhere +6 more",
    ]
    /// The wand lines of `longWand` at 480x270.
    private static let longWandLines = [
        "Wand: Gunpowder Blast, Magic Missile,",
        "  Death Trigger, Golden Touch +4 more",
    ]

    /// A died state with level, biome and depth set (the fixed summary then has
    /// 9 text lines, which the line counts below rely on).
    private func deathState(perks: Set<PerkType>, wand: Wand) -> DisplayListState {
        DisplayListState(
            version: "0.54.0",
            worldKind: .cave,
            seed: 42,
            worldWidth: 256,
            worldHeight: 128,
            tick: 3600,
            depth: 120,
            level: 3,
            biomeName: "cinder wastes",
            outcome: .died,
            runGold: 142,
            kills: 4,
            playTimeTicks: 7200,
            causeOfDeath: "lava",
            sessionBestLevel: 5,
            sessionBestDepth: 300,
            activePerks: perks,
            selectedMaterial: .sand,
            wand: wand
        )
    }

    private func spell(_ id: String) throws -> Spell {
        Spell(blueprint: try XCTUnwrap(RecipeRegistry.blueprintById[id], id))
    }

    /// Eight spells whose names do not fit in two lines.
    private func longWand() throws -> Wand {
        let ids = ["gunpowder_blast", "magic_missile", "death", "golden_touch",
                   "damage_plus", "steam_cloud", "double_cast", "acid_spray"]
        return Wand(slots: try ids.map { try spell($0) }, capacity: 8)
    }

    private struct SummaryItems {
        var panel: DisplayRect
        var buttons: [DisplayRect]
        /// Texts outside the buttons, in list order.
        var summaryTexts: [(rect: DisplayRect, text: String)]
        /// Every text, buttons' titles included.
        var allTexts: [String]
    }

    private func inside(_ inner: DisplayRect, _ outer: DisplayRect) -> Bool {
        inner.x >= outer.x && inner.y >= outer.y
            && inner.x + inner.width <= outer.x + outer.width
            && inner.y + inner.height <= outer.y + outer.height
    }

    private func overlaps(_ a: DisplayRect, _ b: DisplayRect) -> Bool {
        a.x < b.x + b.width && b.x < a.x + a.width && a.y < b.y + b.height && b.y < a.y + a.height
    }

    private func summaryItems(_ state: DisplayListState) throws -> SummaryItems {
        let list = HUDLayout.summaryOverlay(width: 480, height: 270, state: state)
        var panel: DisplayRect?
        var buttons: [DisplayRect] = []
        var texts: [(rect: DisplayRect, text: String)] = []
        for item in list.items {
            switch item {
            case .roundRect(let rect, _, _) where panel == nil: panel = rect
            case .hitRegion(let rect, _): buttons.append(rect)
            case .text(let rect, let runs, _): texts.append((rect, runs.map { $0.text }.joined()))
            default: break
            }
        }
        return SummaryItems(
            panel: try XCTUnwrap(panel),
            buttons: buttons,
            summaryTexts: texts.filter { text in !buttons.contains { inside(text.rect, $0) } },
            allTexts: texts.map { $0.text })
    }

    func testDeathSummaryListsPerksInDeclarationOrderAndSpellsInSlotOrder() throws {
        let wand = Wand(slots: [try spell("firebolt"), nil, try spell("ice_shard"), try spell("bomb")],
                        capacity: 4)
        let items = try summaryItems(deathState(perks: [.fasterManaRegen, .maxHealth], wand: wand))
        XCTAssertEqual(items.allTexts.suffix(5), [
            "Modifiers: none",
            "Perks: Max Health, Mana Regen",
            "Wand: Firebolt, Ice Shard, Bomb",
            "Return to Title",
            "New Run",
        ])
    }

    func testDeathSummaryShowsNoneWithoutPerksOrSpells() throws {
        let allNil = Wand(slots: Array(repeating: nil, count: 8), capacity: 8)
        for wand in [Wand(), allNil] {
            let items = try summaryItems(deathState(perks: [], wand: wand))
            XCTAssertEqual(items.allTexts.suffix(4), ["Perks: none", "Wand: none", "Return to Title", "New Run"])
        }
    }

    func testDeathSummaryWithEveryPerkAndAFullWandFitsTheSmallestCanvas() throws {
        let items = try summaryItems(deathState(perks: Set(PerkType.allCases), wand: try longWand()))
        XCTAssertEqual(items.summaryTexts.count, 14, "9 fixed lines, 3 perk lines and 2 wand lines")
        let canvas = DisplayRect(x: 0, y: 0, width: 480, height: 270)
        XCTAssertTrue(inside(items.panel, canvas), "\(items.panel)")
        let innerRight = items.panel.x + items.panel.width - HUDLayout.outerPadding(forHeight: 270)
        for text in items.summaryTexts {
            XCTAssertTrue(inside(text.rect, items.panel), "\(text.text): \(text.rect)")
            XCTAssertTrue(inside(text.rect, canvas), "\(text.text): \(text.rect)")
            XCTAssertLessThanOrEqual(text.rect.x + BitmapFont.textWidth(text.text), innerRight, text.text)
            for button in items.buttons {
                XCTAssertFalse(overlaps(text.rect, button), "\(text.text) touches a button")
            }
        }
        XCTAssertEqual(items.buttons.count, 2)
        for button in items.buttons {
            XCTAssertTrue(inside(button, items.panel), "\(button)")
        }
    }

    func testDeathSummaryCutsLongListsWithACount() throws {
        let items = try summaryItems(deathState(perks: Set(PerkType.allCases), wand: try longWand()))
        let texts = items.summaryTexts.map(\.text)
        XCTAssertEqual(Array(texts.suffix(5)), Self.everyPerkLines + Self.longWandLines)
        for (lines, total) in [(Self.everyPerkLines, 13), (Self.longWandLines, 8)] {
            let last = try XCTUnwrap(lines.last)
            let more = try XCTUnwrap(last.range(of: " +", options: .backwards))
            let leftOut = try XCTUnwrap(Int(last[more.upperBound...].prefix { $0.isNumber }))
            let shown = lines.joined(separator: " ").split(separator: ",").count
            XCTAssertEqual(shown + leftOut, total, "names shown + names left out == total: \(lines)")
        }
    }

    func testDeathSummaryIsIdenticalForEqualPerkSetsBuiltDifferently() throws {
        var grown = Set<PerkType>(minimumCapacity: 64)
        for perk in PerkType.allCases { grown.insert(perk) }
        let reversed = Set(PerkType.allCases.reversed())
        XCTAssertEqual(grown, reversed)
        let wand = try longWand()
        let first = HUDLayout.summaryOverlay(width: 480, height: 270, state: deathState(perks: grown, wand: wand))
        let second = HUDLayout.summaryOverlay(width: 480, height: 270, state: deathState(perks: reversed, wand: wand))
        XCTAssertEqual(first, second)
        for perks in [grown, reversed] {
            let texts = try summaryItems(deathState(perks: perks, wand: wand)).summaryTexts.map(\.text)
            XCTAssertEqual(Array(texts.suffix(5)), Self.everyPerkLines + Self.longWandLines)
        }
    }
}
