/// Tests for seed-derived starting wand generation.
@testable import SimulationCore
import WorldTestSupport
import XCTest

final class WandFactoryTests: XCTestCase {

    // MARK: - Pool validation

    /// Every spell id in the starting pool must resolve in the recipe registry.
    func testStartingSpellPool_allBlueprintsExist() {
        for id in WandFactory.startingSpellPool {
            XCTAssertNotNil(RecipeRegistry.blueprintById[id], "Starting spell pool id '\(id)' not found in RecipeRegistry.blueprintById")
        }
    }

    // MARK: - Determinism

    /// Same seed → bit-identical starting wand (spell blueprint ids in slot order + all stats).
    func testStartingWand_deterministicPerSeed() {
        let seeds: [UInt64] = [1, 42, 99, 12345, UInt64.max]
        for seed in seeds {
            let wandA = WandFactory.startingWand(seed: seed)
            let wandB = WandFactory.startingWand(seed: seed)
            XCTAssertEqual(wandA, wandB, "Wand must be bit-identical for seed \(seed)")
            XCTAssertEqual(wandA.slots.count, wandB.slots.count, "Slot count mismatch for seed \(seed)")
            for i in 0..<wandA.slots.count {
                let idA = wandA.slots[i]?.blueprint.id
                let idB = wandB.slots[i]?.blueprint.id
                XCTAssertEqual(idA, idB, "Slot \(i) blueprint id mismatch for seed \(seed)")
            }
            XCTAssertEqual(wandA.capacity, wandB.capacity, "Capacity mismatch for seed \(seed)")
            XCTAssertEqual(wandA.castDelayTicks, wandB.castDelayTicks, "Cast delay mismatch for seed \(seed)")
            XCTAssertEqual(wandA.rechargeTimeTicks, wandB.rechargeTimeTicks, "Recharge time mismatch for seed \(seed)")
            XCTAssertEqual(wandA.manaMax, wandB.manaMax, "Mana max mismatch for seed \(seed)")
            XCTAssertEqual(wandA.manaRegenPerTick, wandB.manaRegenPerTick, "Mana regen mismatch for seed \(seed)")
            XCTAssertEqual(wandA.spreadDegrees, wandB.spreadDegrees, "Spread degrees mismatch for seed \(seed)")
        }
    }

    // MARK: - Variation across seeds

    /// Different seeds → different starting wands: across 64 seeds, not all identical.
    func testStartingWand_variesAcrossSeeds() {
        var uniqueWands = Set<WandSignature>()
        var slotZeroIds = Set<String>()
        for seed in 1...64 {
            let wand = WandFactory.startingWand(seed: UInt64(seed))
            uniqueWands.insert(WandSignature(wand: wand))
            if let firstSpell = wand.slots.first, let id = firstSpell?.blueprint.id {
                slotZeroIds.insert(id)
            }
        }
        XCTAssertGreaterThan(uniqueWands.count, 1, "All 64 seeds produced identical wands (unique count: \(uniqueWands.count))")
        XCTAssertGreaterThanOrEqual(slotZeroIds.count, 2, "Slot 0 blueprint id diversity too low across 64 seeds: \(slotZeroIds)")
    }

    // MARK: - Castability

    /// Starting wand always castable: manaMax ≥ mana cost of at least one slotted spell.
    func testStartingWand_alwaysCastable() {
        for seed in 1...256 {
            let wand = WandFactory.startingWand(seed: UInt64(seed))

            // Wand preconditions
            XCTAssertEqual(wand.slots.count, wand.capacity, "slots.count == capacity violated for seed \(seed)")
            XCTAssertTrue(wand.capacity >= 1 && wand.capacity <= 8, "capacity out of range 1…8 for seed \(seed): \(wand.capacity)")
            XCTAssertTrue(wand.activeSlotIndex >= 0 && wand.activeSlotIndex < wand.capacity, "activeSlotIndex out of bounds for seed \(seed)")

            // At least one spell exists
            let spells = wand.slots.compactMap { $0 }
            XCTAssertFalse(spells.isEmpty, "No spells in wand for seed \(seed)")

            // Mana must cover cheapest spell
            let cheapestCost = spells.map { Int($0.blueprint.manaCost) }.min()!
            XCTAssertGreaterThanOrEqual(Int(wand.manaMax), cheapestCost, "manaMax (\(wand.manaMax)) < cheapest spell cost (\(cheapestCost)) for seed \(seed)")
        }
    }

    // MARK: - Integration with CaveRun

    /// CaveRun.init uses the generated wand for the active wand.
    func testCaveRunInit_usesGeneratedWand() throws {
        let seeds: [UInt64] = [1, 42]
        for seed in seeds {
            let run = try CaveRun(seed: seed, width: 128, height: 64)
            let expectedWand = WandFactory.startingWand(seed: seed)
            XCTAssertEqual(run.wands[0], expectedWand, "Active wand must match WandFactory output for seed \(seed)")

            // Secondary wand (wandB) remains the fixed fallback: ice_shard + waterjet, capacity 5
            XCTAssertEqual(run.wands[1].capacity, 5, "Secondary wand capacity must be 5")
            XCTAssertEqual(run.wands[1].slots.count, 5, "Secondary wand slot count must be 5")
            let spellIds = run.wands[1].slots.compactMap { $0?.blueprint.id }
            XCTAssertTrue(spellIds.contains("ice_shard"), "Secondary wand must have ice_shard")
            XCTAssertTrue(spellIds.contains("waterjet"), "Secondary wand must have waterjet")
        }

        // Same seed twice → identical active wands
        let run1 = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        let run2 = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        XCTAssertEqual(run1.wands[0], run2.wands[0], "Two CaveRun inits with same seed must produce identical active wands")
    }

    // MARK: - Helper

    /// Comparable signature for wand equality in Set.
    private struct WandSignature: Hashable {
        let slotBlueprintIds: [String?]
        let capacity: Int
        let castDelayTicks: Int
        let rechargeTimeTicks: Int
        let manaMax: UInt8

        init(wand: Wand) {
            self.slotBlueprintIds = wand.slots.map { $0?.blueprint.id }
            self.capacity = wand.capacity
            self.castDelayTicks = wand.castDelayTicks
            self.rechargeTimeTicks = wand.rechargeTimeTicks
            self.manaMax = wand.manaMax
        }
    }
}
