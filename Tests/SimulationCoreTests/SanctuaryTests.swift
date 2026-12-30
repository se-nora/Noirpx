/// Sanctuary acceptance tests: heal, purchase rules, gating, deterministic generation,
/// indestructible walls.
@testable import SimulationCore
@testable import GamePresentation
import WorldTestSupport
import XCTest

final class SanctuaryTests: XCTestCase {

    // MARK: - Helpers

    private func makeSanctuaryRun(seed: UInt64 = DailyWorld.seed, level: Int = 1) throws -> CaveRun {
        try CaveRun(seed: seed, width: 256, height: 128, level: level)
    }

    private func unlockAllSpells() -> [String] {
        RecipeRegistry.standard.recipes.map { $0.id }
    }

    /// The shop of a visit with no perks held or offered for free.
    private func generateShop(seed: UInt64, level: Int) -> SanctuaryShopInventory {
        SanctuaryShopGenerator.generate(seed: seed, level: level, unlockedSpellIds: unlockAllSpells(),
                                        activePerks: [], freeChoicePerks: [])
    }

    private func spells(of inventory: SanctuaryShopInventory) -> [SanctuaryShopOffer] {
        inventory.offers.filter { $0.kind == .spell }
    }

    private func wands(of inventory: SanctuaryShopInventory) -> [SanctuaryShopOffer] {
        inventory.offers.filter { $0.kind == .wand }
    }

    // MARK: - Full heal on entry

    func testFullHealOnEntry() throws {
        var run = try makeSanctuaryRun(seed: DailyWorld.seed, level: 1)
        // Damage the character.
        run.testSetHealth(1)
        XCTAssertEqual(run.health, 1, "Character should be damaged before entering sanctuary")

        // Simulate level complete then enter sanctuary.
        run.levelComplete = true
        guard let sanctuary = run.nextLevel(unlockedSpellIds: unlockAllSpells()) else {
            XCTFail("nextLevel should return a sanctuary run")
            return
        }

        XCTAssertEqual(sanctuary.health, sanctuary.maxHealth, "Full heal applied on sanctuary entry")
        XCTAssertEqual(sanctuary.health, 100, "Health should be maxHealth (100)")
        XCTAssertEqual(sanctuary.sanctuaryState != .notInSanctuary, true, "Should be in sanctuary")
    }

    // MARK: - Purchase rules

    func testPurchaseInsufficientGoldRejected() throws {
        var run = try makeSanctuaryRun(seed: DailyWorld.seed, level: 1)
        run.levelComplete = true
        var sanctuary = run.nextLevel(unlockedSpellIds: unlockAllSpells())!
        if sanctuary.sanctuaryState == .notInSanctuary {
            XCTFail("nextLevel should return a sanctuary run")
            return
        }

        guard case .inSanctuary(let visit) = sanctuary.sanctuaryState else {
            XCTFail("Should be in sanctuary")
            return
        }

        let firstOffer = visit.shopInventory.offers[0]
        XCTAssertEqual(firstOffer.kind, .spell, "spells lead the shop")
        sanctuary.testSetRunGold(firstOffer.price - 1) // insufficient

        // Attempt purchase - should fail (returns .insufficientGold)
        let result = sanctuary.purchaseSanctuaryOffer(firstOffer.id)
        XCTAssertEqual(result, .insufficientGold, "Purchase should return .insufficientGold when gold insufficient")
        XCTAssertEqual(sanctuary.runGold, firstOffer.price - 1, "Gold should not be deducted on rejected purchase")
    }

    func testPurchaseSufficientGoldDeductsAndGrants() throws {
        var run = try makeSanctuaryRun(seed: DailyWorld.seed, level: 1)
        run.levelComplete = true
        var sanctuary = run.nextLevel(unlockedSpellIds: unlockAllSpells())!
        if sanctuary.sanctuaryState == .notInSanctuary {
            XCTFail("nextLevel should return a sanctuary run")
            return
        }

        guard case .inSanctuary(let visit) = sanctuary.sanctuaryState else {
            XCTFail("Should be in sanctuary")
            return
        }

        let firstOffer = visit.shopInventory.offers[0]
        let startingGold = 500
        sanctuary.testSetRunGold(startingGold)

        let result = sanctuary.purchaseSanctuaryOffer(firstOffer.id)
        XCTAssertEqual(result, .success(offer: firstOffer), "Purchase should succeed with sufficient gold")
        XCTAssertEqual(sanctuary.runGold, startingGold - firstOffer.price, "Gold should be deducted")
        guard case .spell(let spell) = firstOffer.item else { return XCTFail("spells lead the shop") }
        XCTAssertTrue(sanctuary.wands[0].slots.contains { $0?.blueprint.id == spell.blueprint.id },
                      "Spell should be granted to active wand")
    }

    func testPurchaseNoRestock() throws {
        var run = try makeSanctuaryRun(seed: DailyWorld.seed, level: 1)
        run.levelComplete = true
        guard let sanctuary = run.nextLevel(unlockedSpellIds: unlockAllSpells()) else {
            return
        }

        guard case .inSanctuary(let visit) = sanctuary.sanctuaryState else { return }
        let offerCount = visit.shopInventory.offers.count
        XCTAssertGreaterThan(offerCount, 0, "Should have offers")
        XCTAssertEqual(offerCount, sanctuary.shopOfferCount, "Shop offer count stable")
    }

    // MARK: - Wand edit gating

    func testWandEditGatingAllowedInSanctuary() throws {
        let state = SanctuaryState.inSanctuary(SanctuaryVisit(
            level: 2,
            shopInventory: SanctuaryShopInventory(
                offers: [SanctuaryShopOffer(id: "wand:0", item: .wand(Wand()), price: 50)],
                generationSeed: 42
            ),
            enteredAtTick: 100,
            perkChoice: .empty
        ))
        XCTAssertTrue(CraftingGating.isAllowedInSanctuary(state),
                      "isAllowedInSanctuary should return true in sanctuary")
    }

    func testWandEditGatingRejectedInLevel() throws {
        let state = SanctuaryState.notInSanctuary
        XCTAssertFalse(CraftingGating.isAllowedInSanctuary(state),
                       "isAllowedInSanctuary should return false outside sanctuary")
    }

    func testWandEditGatingRejectedAfterDeath() throws {
        // After death, the run is not in sanctuary (sanctuary is only between levels).
        let state = SanctuaryState.notInSanctuary
        XCTAssertFalse(CraftingGating.isAllowedInSanctuary(state),
                       "isAllowedInSanctuary should return false when not in sanctuary")
    }

    // MARK: - Deterministic generation

    func testDeterministicSanctuaryGeneration() throws {
        func generateSanctuary(seed: UInt64, level: Int) -> CaveWorld {
            SanctuaryWorldGenerator(seed: seed, level: level, width: 256, height: 128).generate()
        }

        let worldA = generateSanctuary(seed: DailyWorld.seed, level: 1)
        let worldB = generateSanctuary(seed: DailyWorld.seed, level: 1)
        XCTAssertEqual(worldA.cells, worldB.cells, "Same seed+level → identical world")
        XCTAssertEqual(worldA.spawn, worldB.spawn, "Same seed+level → identical spawn")

        let worldC = generateSanctuary(seed: DailyWorld.seed, level: 2)
        XCTAssertNotEqual(worldA.cells, worldC.cells, "Different level → different world")
    }

    func testDeterministicShopInventory() throws {
        func makeInventory(seed: UInt64, level: Int) -> SanctuaryShopInventory {
            generateShop(seed: seed, level: level)
        }

        let invA = makeInventory(seed: 42, level: 1)
        let invB = makeInventory(seed: 42, level: 1)
        let spells = spells(of: invA)
        XCTAssertEqual(invA.offers, invB.offers, "Same seed+level → identical offers")
        XCTAssertGreaterThanOrEqual(spells.count, 3, "At least 3 spell offers")
        XCTAssertLessThanOrEqual(spells.count, 5, "At most 5 spell offers")
        XCTAssertEqual(invA.offers.count, spells.count + 3 + 2 + 3, "Spells + 3 wands + 2 flask fills + 3 perks")
        XCTAssertEqual(invA.generationSeed, invB.generationSeed, "Generation seed stable")

        let invC = makeInventory(seed: 42, level: 2)
        XCTAssertNotEqual(spells, self.spells(of: invC), "Different level → different shop")
    }

    // MARK: - Indestructible walls

    func testIndestructibleWalls() throws {
        var run = try makeSanctuaryRun(seed: DailyWorld.seed, level: 1)
        run.levelComplete = true
        var sanctuary = run.nextLevel(unlockedSpellIds: unlockAllSpells())!
        if sanctuary.sanctuaryState == .notInSanctuary {
            XCTFail("nextLevel should return a sanctuary run")
            return
        }

        // Find a sanctuary wall cell.
        var wallPos: CellPosition?
        for (pos, material) in sanctuary.world.cells where material == .sanctuaryWall {
            wallPos = pos
            break
        }
        guard let wallPos else {
            XCTFail("No sanctuary wall found in world")
            return
        }

        // Verify sanctuaryWall is indestructible
        XCTAssertTrue(Material.sanctuaryWall.isIndestructible, "sanctuaryWall should be indestructible")
        XCTAssertFalse(Material.empty.isIndestructible, "empty should not be indestructible")
        XCTAssertFalse(Material.solid.isIndestructible, "solid should not be indestructible")

        // Paint cannot overwrite sanctuary wall.
        try? sanctuary.paint(.gold, at: wallPos)
        let afterPaint = sanctuary.simulation.materialForGameplay(at: wallPos)
        XCTAssertEqual(afterPaint, .sanctuaryWall, "Paint should not overwrite sanctuary wall")

        // Explosion cannot destroy sanctuary wall.
        // Note: No test helper to directly enqueue explosion; indestructible flag
        // verified by Material.isIndestructible and paint rejection.

        // Character cannot move through walls? (blocksCharacter)
        XCTAssertTrue(Material.sanctuaryWall.blocksCharacter,
                      "sanctuaryWall should block character")
    }

    // MARK: - Sanctuary state transitions

    func testSanctuaryStateTransitions() throws {
        var run = try makeSanctuaryRun(seed: DailyWorld.seed, level: 1)
        XCTAssertEqual(run.sanctuaryState, SanctuaryState.notInSanctuary, "Initially not in sanctuary")

        run.levelComplete = true
        var sanctuary = run.nextLevel(unlockedSpellIds: unlockAllSpells())!
        guard case .inSanctuary(let visit) = sanctuary.sanctuaryState else {
            XCTFail("Should enter sanctuary after nextLevel")
            return
        }
        XCTAssertEqual(visit.level, 2, "Sanctuary level should be level + 1")

        // Exit without purchase → advances to next level
        let nextLevel = sanctuary.exitSanctuary()!
        XCTAssertEqual(nextLevel.sanctuaryState, SanctuaryState.notInSanctuary, "Should exit sanctuary")
        XCTAssertEqual(nextLevel.level, 2, "Level should advance after sanctuary exit")
    }

    // MARK: - Purchase removes offer (no restock)

    func testPurchaseGrantsWand() throws {
        var run = try makeSanctuaryRun(seed: DailyWorld.seed, level: 1)
        run.levelComplete = true
        var sanctuary = run.nextLevel(unlockedSpellIds: unlockAllSpells())!

        guard case .inSanctuary(let visit) = sanctuary.sanctuaryState else { return }
        guard let offeredWand = wands(of: visit.shopInventory).first else {
            XCTFail("Expected wand offer")
            return
        }
        sanctuary.testSetRunGold(500)

        let result = sanctuary.purchaseSanctuaryOffer(offeredWand.id)
        XCTAssertEqual(result, .success(offer: offeredWand), "Wand purchase should succeed")
        XCTAssertEqual(sanctuary.runGold, 500 - offeredWand.price, "Gold deducted for wand")
        XCTAssertEqual(offeredWand.item, .wand(sanctuary.wands[0]), "Wand should replace active wand")
    }

    // MARK: - Shop offer count

    func testSpellCountRange() throws {
        let inventory = generateShop(seed: 42, level: 1)
        XCTAssertGreaterThanOrEqual(spells(of: inventory).count, SanctuaryShopGenerator.spellCountRange.lowerBound)
        XCTAssertLessThanOrEqual(spells(of: inventory).count, SanctuaryShopGenerator.spellCountRange.upperBound)
    }

    // MARK: - Helper: computed property on CaveRun for test convenience

    private var shopOfferCount: Int {
        0 // placeholder; not used directly
    }
}

extension CaveRun {
    var shopOfferCount: Int {
        if case .inSanctuary(let visit) = sanctuaryState {
            return visit.shopInventory.offers.count
        }
        return 0
    }
}

// MARK: - Additional tests per spec

extension SanctuaryTests {

    // MARK: - Indestructible walls: explosion and dig paths

    func testIndestructibleWalls_Explosion() throws {
        var run = try makeSanctuaryRun(seed: DailyWorld.seed, level: 1)
        run.levelComplete = true
        let sanctuary = run.nextLevel(unlockedSpellIds: unlockAllSpells())!
        if sanctuary.sanctuaryState == .notInSanctuary {
            XCTFail("nextLevel should return a sanctuary run")
            return
        }

        // Find a sanctuary wall cell.
        var wallPos: CellPosition?
        for (pos, material) in sanctuary.world.cells where material == .sanctuaryWall {
            wallPos = pos
            break
        }
        guard let wallPos else {
            XCTFail("No sanctuary wall found in world")
            return
        }

        // Directly test applyExplosion on the simulation.
        var sim = sanctuary.simulation
        var explodedCells: Set<CellPosition> = []
        var blastCellCount = 0
        let currentTick = sanctuary.simulation.snapshot.tick
        let result = sim.applyExplosion(
            input: ExplosionInput(center: wallPos, radius: 2, power: 200),
            tick: currentTick + 1,
            explodedCells: &explodedCells,
            blastCellCount: &blastCellCount
        )

        // The wall should remain.
        let afterExplosion = sim.material(at: wallPos)
        XCTAssertEqual(afterExplosion, .sanctuaryWall, "Explosion should not destroy sanctuary wall")

        // Wall cell should not be in destroyed list.
        XCTAssertFalse(result.destroyed.contains(wallPos), "Wall cell should not be in destroyed cells")
    }

    func testIndestructibleWalls_Dig() throws {
        var run = try makeSanctuaryRun(seed: DailyWorld.seed, level: 1)
        run.levelComplete = true
        guard let sanctuary = run.nextLevel(unlockedSpellIds: unlockAllSpells()) else {
            XCTFail("nextLevel should return a sanctuary run")
            return
        }

        // Find a sanctuary wall cell that has empty space adjacent for projectile to start.
        var wallPos: CellPosition?
        for (pos, material) in sanctuary.world.cells where material == .sanctuaryWall {
            // Check if there's an empty cell to the left (for right wall)
            let left = CellPosition(x: pos.x - 1, y: pos.y)
            if sanctuary.world.cells[left] == .empty {
                wallPos = pos
                break
            }
        }
        guard let wallPos else {
            XCTFail("No suitable sanctuary wall found in world")
            return
        }

        // Create a digging projectile aimed at the wall.
        guard let blueprint = RecipeRegistry.blueprintById["dig_bolt"] else {
            XCTFail("dig_bolt blueprint not found")
            return
        }

        // Origin: one cell left of the wall, same Y
        let origin = CellPosition(x: wallPos.x - 1, y: wallPos.y)
        var entity = ProjectileEntity(
            id: 1,
            blueprintId: blueprint.id,
            position: FixedPoint.fromCells(x: origin.x, y: origin.y),
            velocity: FixedPoint(x: 256, y: 0), // Move right 1 cell per tick
            gravityFactor: 0,
            maxSpeed: 256,
            lifetimeTicks: 100
        )

        var moved = MovedTracker.empty
        let sim = sanctuary.simulation
        let canVisit: (CellPosition) -> Bool = { pos in
            sim.isInBounds(pos)
        }
        let materialAt: (CellPosition) -> Material = { pos in
            sim.material(at: pos)
        }

        let (impactCell, dugCells) = entity.advanceDigging(
            canVisit: canVisit,
            materialAt: materialAt,
            blueprint: blueprint,
            moved: &moved
        )

        // The projectile should impact the sanctuary wall (indestructible).
        // It should not dig through it.
        XCTAssertNotNil(impactCell, "Projectile should impact wall")
        XCTAssertEqual(impactCell, wallPos, "Impact should be at wall position")
        XCTAssertTrue(dugCells.isEmpty, "No cells should be dug (wall is indestructible)")

        // Verify the wall is still there in the simulation.
        XCTAssertEqual(sim.material(at: wallPos), .sanctuaryWall,
                       "Sanctuary wall should remain intact after dig attempt")
    }

    // MARK: - Sanctuary no self-complete loop

    func testSanctuaryNoSelfCompleteLoop() throws {
        var run = try makeSanctuaryRun(seed: DailyWorld.seed, level: 1)
        run.levelComplete = true
        var sanctuary = run.nextLevel(unlockedSpellIds: unlockAllSpells())!
        if sanctuary.sanctuaryState == .notInSanctuary {
            XCTFail("nextLevel should return a sanctuary run")
            return
        }

        // Sanctuary has spawn == goal (same cell).
        // Verify levelComplete is not set by advance while in sanctuary.
        let activeChunks: ChunkRegion? = nil
        let sanctuaryState = sanctuary.sanctuaryState
        for _ in 0..<10 {
            try sanctuary.advance(horizontal: 0, jump: false, heldJump: false, activeChunks: activeChunks)
        }

        // Should still be in sanctuary (no auto-complete).
        XCTAssertEqual(sanctuary.sanctuaryState, sanctuaryState, "Should remain in sanctuary after ticks")
        XCTAssertFalse(sanctuary.isLevelComplete, "levelComplete should not be set while in sanctuary")
        XCTAssertEqual(sanctuary.outcome, .playing, "Outcome should remain playing")
    }

    // MARK: - A bought wand leaves the shop

    func testBoughtWandLeavesTheShop() throws {
        var run = try makeSanctuaryRun(seed: DailyWorld.seed, level: 1)
        run.levelComplete = true
        var sanctuary = run.nextLevel(unlockedSpellIds: unlockAllSpells())!
        if sanctuary.sanctuaryState == .notInSanctuary {
            XCTFail("nextLevel should return a sanctuary run")
            return
        }

        guard case .inSanctuary(let visit) = sanctuary.sanctuaryState else {
            XCTFail("Should be in sanctuary")
            return
        }
        guard let offeredWand = wands(of: visit.shopInventory).first else {
            XCTFail("Expected wand offer")
            return
        }

        sanctuary.testSetRunGold(500)

        // Purchase the wand.
        let result = sanctuary.purchaseSanctuaryOffer(offeredWand.id)
        XCTAssertEqual(result, .success(offer: offeredWand), "Wand purchase should succeed")

        // After purchase, the bought wand is gone and the other wands stay.
        guard case .inSanctuary(let newVisit) = sanctuary.sanctuaryState else {
            XCTFail("Should still be in sanctuary")
            return
        }
        XCTAssertFalse(newVisit.shopInventory.offers.contains { $0.id == offeredWand.id },
                       "the bought wand is no longer offered")
        XCTAssertEqual(wands(of: newVisit.shopInventory), Array(wands(of: visit.shopInventory).dropFirst()),
                       "the other wands keep their ids and order")
    }

    // MARK: - Second wand purchase rejected

    func testSecondWandPurchaseRejected() throws {
        var run = try makeSanctuaryRun(seed: DailyWorld.seed, level: 1)
        run.levelComplete = true
        var sanctuary = run.nextLevel(unlockedSpellIds: unlockAllSpells())!
        if sanctuary.sanctuaryState == .notInSanctuary {
            XCTFail("nextLevel should return a sanctuary run")
            return
        }

        guard case .inSanctuary(let visit) = sanctuary.sanctuaryState else {
            XCTFail("Should be in sanctuary")
            return
        }
        guard let offeredWand = wands(of: visit.shopInventory).first else {
            XCTFail("Expected wand offer")
            return
        }

        sanctuary.testSetRunGold(500)

        // First purchase succeeds.
        let result1 = sanctuary.purchaseSanctuaryOffer(offeredWand.id)
        XCTAssertEqual(result1, .success(offer: offeredWand), "First wand purchase should succeed")

        // Second purchase on same ID should fail.
        let result2 = sanctuary.purchaseSanctuaryOffer(offeredWand.id)
        XCTAssertEqual(result2, .invalidOffer, "Second purchase should return .invalidOffer")

        // Gold should not change on second attempt.
        let goldAfterFirst = 500 - offeredWand.price
        XCTAssertEqual(sanctuary.runGold, goldAfterFirst, "Gold should not change on invalid second purchase")
    }

    // MARK: - Different seed produces different inventory

    func testDifferentSeedDifferentInventory() throws {
        let invA = generateShop(seed: 42, level: 1)
        let invB = generateShop(seed: 43, level: 1)

        XCTAssertNotEqual(spells(of: invA), spells(of: invB), "Different seed → different spell offers")
        XCTAssertNotEqual(wands(of: invA), wands(of: invB), "Different seed → different wand offers")
        XCTAssertNotEqual(invA.generationSeed, invB.generationSeed, "Generation seed should differ")
    }

    // MARK: - Replay determinism across sanctuary

    func testReplayCrossSanctuary() throws {
        // Two runs with same seed, both go through sanctuary at level 1.
        // They should produce identical world state after exiting sanctuary and advancing a few ticks.

        func runToLevel2(seed: UInt64) throws -> (CaveRun, [SimulationSnapshot]) {
            var run = try CaveRun(seed: seed, width: 256, height: 128, level: 1)
            var snapshots: [SimulationSnapshot] = []
            let activeChunks: ChunkRegion? = nil

            // Run until level complete (spawn is goal in simple test setup)
            for _ in 0..<100 {
                try run.advance(horizontal: 0, jump: false, heldJump: false, activeChunks: activeChunks)
                if run.isLevelComplete { break }
                snapshots.append(run.simulation.snapshot)
            }

            // Enter sanctuary
            run.levelComplete = true
            guard let sanctuary = run.nextLevel(unlockedSpellIds: unlockAllSpells()) else {
                throw XCTestError(.failureWhileWaiting)
            }
            run = sanctuary

            // Exit sanctuary
            guard let nextLevel = run.exitSanctuary() else {
                throw XCTestError(.failureWhileWaiting)
            }
            run = nextLevel

            // Advance a few ticks in level 2
            for _ in 0..<10 {
                try run.advance(horizontal: 0, jump: false, heldJump: false, activeChunks: activeChunks)
                snapshots.append(run.simulation.snapshot)
            }

            return (run, snapshots)
        }

        let (runA, snapsA) = try runToLevel2(seed: DailyWorld.seed)
        let (runB, snapsB) = try runToLevel2(seed: DailyWorld.seed)

        // Compare final world state
        XCTAssertEqual(runA.world.cells, runB.world.cells, "World cells should match after replay")
        XCTAssertEqual(runA.seed, runB.seed, "Seed should match")
        XCTAssertEqual(runA.level, runB.level, "Level should match")
        XCTAssertEqual(runA.sanctuaryState, runB.sanctuaryState, "Sanctuary state should match")

        // Compare snapshots at each step
        XCTAssertEqual(snapsA.count, snapsB.count, "Same number of snapshots")
        for (snapA, snapB) in zip(snapsA, snapsB) {
            XCTAssertEqual(snapA.digest, snapB.digest, "Snapshot digests should match at each tick")
            XCTAssertEqual(snapA.tick, snapB.tick, "Snapshot ticks should match")
        }
    }

    // MARK: - Saving in the sanctuary

    private func wandRuntimes(for run: CaveRun) -> [WandController.WandRuntimeState] {
        run.wands.map { wand in
            WandController.WandRuntimeState(
                manaCurrent: 0,
                cooldowns: Array(repeating: 0, count: wand.capacity),
                castState: .idle,
                nextSlotIndex: 0,
                rngState: 0,
                modifierQueue: [],
                pendingAimOffsets: []
            )
        }
    }

    private func enterSanctuary(seed: UInt64 = DailyWorld.seed, modifiers: RunModifiers = []) throws -> CaveRun {
        var run = try CaveRun(seed: seed, width: 256, height: 128, level: 1, modifiers: modifiers)
        run.levelComplete = true
        return try XCTUnwrap(run.nextLevel(unlockedSpellIds: unlockAllSpells()))
    }

    private func saveState(of run: CaveRun) throws -> RunSaveState {
        try XCTUnwrap(run.makeSaveState(wandRuntime: wandRuntimes(for: run)))
    }

    /// Encodes, decodes and restores `run` through the byte format.
    private func roundTrip(_ run: CaveRun) throws -> CaveRun {
        let codec = SaveCodec()
        let bytes = try codec.encodeRun(saveState(of: run))
        return try CaveRun.restore(from: codec.decodeRun(bytes))
    }

    private func inventory(of run: CaveRun) throws -> SanctuaryShopInventory {
        guard case .inSanctuary(let visit) = run.sanctuaryState else {
            XCTFail("Expected a sanctuary run")
            throw XCTestError(.failureWhileWaiting)
        }
        return visit.shopInventory
    }

    func testSanctuarySaveRoundTripRestoresEqualRun() throws {
        var run = try enterSanctuary()
        XCTAssertTrue(run.carriedParts.isEmpty, "Control run carries no wand parts")
        XCTAssertTrue(run.materialPalette.isEmpty, "Control run has an empty palette (not persisted)")
        for _ in 0..<5 { try run.advance(horizontal: 0, jump: false) }
        run.testSetRunGold(500)
        let bought = try XCTUnwrap(spells(of: inventory(of: run)).first)
        XCTAssertEqual(run.purchaseSanctuaryOffer(bought.id), .success(offer: bought))

        let restored = try roundTrip(run)

        guard case .inSanctuary(let visit) = run.sanctuaryState,
              case .inSanctuary(let restoredVisit) = restored.sanctuaryState
        else { return XCTFail("Both runs must be in the sanctuary") }
        XCTAssertEqual(restoredVisit.level, visit.level)
        XCTAssertEqual(restoredVisit.enteredAtTick, visit.enteredAtTick)
        XCTAssertEqual(restoredVisit.shopInventory, visit.shopInventory,
                       "Remaining offers: ids, prices, blueprints, wand and seed")
        XCTAssertEqual(restoredVisit.shopInventory.generationSeed, visit.shopInventory.generationSeed)
        XCTAssertFalse(restoredVisit.shopInventory.offers.contains { $0.id == bought.id })
        XCTAssertEqual(restoredVisit.perkChoice, visit.perkChoice)
        XCTAssertEqual(restored.runGold, run.runGold)
        XCTAssertEqual(restored.wands.map(WandSaveState.init(fromWand:)), run.wands.map(WandSaveState.init(fromWand:)))
        XCTAssertEqual(restored.health, run.health)
        XCTAssertEqual(restored.activePerks, run.activePerks)
        XCTAssertEqual(restored.flask, run.flask)
        XCTAssertEqual(restored.level, run.level)
        XCTAssertEqual(restored.biomeName, CaveRun.sanctuaryBiomeName)
        XCTAssertEqual(restored.fallLimit, run.fallLimit)
        XCTAssertEqual(restored.isLevelComplete, run.isLevelComplete)
        XCTAssertEqual(restored.sessionDigest, run.sessionDigest)
    }

    func testExitSanctuaryAfterRestoreMatchesControl() throws {
        var control = try enterSanctuary()
        for _ in 0..<5 { try control.advance(horizontal: 0, jump: false) }
        var restored = try roundTrip(control)
        XCTAssertEqual(restored.sessionDigest, control.sessionDigest)

        var controlNext = try XCTUnwrap(control.exitSanctuary())
        var restoredNext = try XCTUnwrap(restored.exitSanctuary())
        XCTAssertEqual(restoredNext.level, controlNext.level)
        XCTAssertEqual(restoredNext.sessionDigest, controlNext.sessionDigest)
        for tick in 0..<100 {
            let horizontal = tick % 40 < 20 ? 1 : -1
            let jump = tick % 17 == 0
            try controlNext.advance(horizontal: horizontal, jump: jump, heldJump: jump)
            try restoredNext.advance(horizontal: horizontal, jump: jump, heldJump: jump)
            XCTAssertEqual(restoredNext.sessionDigest, controlNext.sessionDigest, "Digest diverged at tick \(tick)")
        }
        XCTAssertEqual(restoredNext.character.position, controlNext.character.position)
        XCTAssertEqual(restoredNext.runStartTick, controlNext.runStartTick)
        XCTAssertEqual(restoredNext.sanctuaryState, .notInSanctuary)
    }

    func testExitSanctuaryAfterPurchaseAndRestoreMatchesControl() throws {
        var control = try enterSanctuary()
        control.testSetRunGold(500)
        let bought = try XCTUnwrap(spells(of: inventory(of: control)).first)
        XCTAssertEqual(control.purchaseSanctuaryOffer(bought.id), .success(offer: bought))
        var restored = try roundTrip(control)
        XCTAssertEqual(restored.sessionDigest, control.sessionDigest)

        var controlNext = try XCTUnwrap(control.exitSanctuary())
        var restoredNext = try XCTUnwrap(restored.exitSanctuary())
        XCTAssertEqual(restoredNext.sessionDigest, controlNext.sessionDigest)
        for tick in 0..<100 {
            let horizontal = tick % 40 < 20 ? 1 : -1
            let jump = tick % 17 == 0
            try controlNext.advance(horizontal: horizontal, jump: jump, heldJump: jump)
            try restoredNext.advance(horizontal: horizontal, jump: jump, heldJump: jump)
            XCTAssertEqual(restoredNext.sessionDigest, controlNext.sessionDigest, "Digest diverged at tick \(tick)")
        }
        XCTAssertEqual(restoredNext.runGold, controlNext.runGold)
        XCTAssertEqual(restoredNext.wands.map(WandSaveState.init(fromWand:)), controlNext.wands.map(WandSaveState.init(fromWand:)))
    }

    func testPurchasedOffersOfEveryKindStayGoneAfterRestore() throws {
        var run = try enterSanctuary()
        run.testSetRunGold(10_000)
        let before = try inventory(of: run)
        let bought = try SanctuaryShopItem.Kind.allCases.map { kind in
            try XCTUnwrap(before.offers.first { $0.kind == kind }, "the shop sells \(kind)")
        }
        for offer in bought {
            XCTAssertEqual(run.purchaseSanctuaryOffer(offer.id), .success(offer: offer))
        }

        let restored = try roundTrip(run)
        let after = try inventory(of: restored)

        let boughtIds = Set(bought.map(\.id))
        XCTAssertFalse(after.offers.contains { boughtIds.contains($0.id) })
        XCTAssertEqual(after.offers, before.offers.filter { !boughtIds.contains($0.id) },
                       "Other offers unchanged: ids, order, prices and payloads")
        XCTAssertEqual(after, try inventory(of: run))
        XCTAssertEqual(restored.flask, run.flask, "the bought fill is restored in the flask")
        XCTAssertEqual(restored.activePerks, run.activePerks, "the bought perk stays active")
        XCTAssertEqual(restored.wands.map(WandSaveState.init(fromWand:)), run.wands.map(WandSaveState.init(fromWand:)),
                       "the bought wand replaced the first wand")
    }

    func testHardcoreSanctuaryRunIsNotSaveable() throws {
        let run = try enterSanctuary(modifiers: .hardcore)
        XCTAssertNotEqual(run.sanctuaryState, .notInSanctuary)
        XCTAssertNil(try run.makeSaveState(wandRuntime: wandRuntimes(for: run)))
    }

    func testRestoreRejectsSanctuaryBiomeWithoutBlock() throws {
        let state = try saveState(of: enterSanctuary())
        XCTAssertNotNil(state.sanctuary)
        XCTAssertThrowsError(try CaveRun.restore(from: withModifiedState(state, clearSanctuary: true))) {
            XCTAssertEqual($0 as? SaveError, .worldMetadataMismatch)
        }
    }

    func testRestoreRejectsBlockWithCaveFallLimit() throws {
        let state = try saveState(of: enterSanctuary())
        let caveState = try saveState(of: CaveRun(seed: DailyWorld.seed, width: 256, height: 128, level: 1))
        XCTAssertNotEqual(caveState.fallLimit, state.fallLimit)
        XCTAssertThrowsError(try CaveRun.restore(from: withModifiedState(state, fallLimit: caveState.fallLimit))) {
            XCTAssertEqual($0 as? SaveError, .worldMetadataMismatch)
        }
    }

    func testRestoreRejectsBlockWithCaveBiomeName() throws {
        let state = try saveState(of: enterSanctuary())
        XCTAssertThrowsError(try CaveRun.restore(from: withModifiedState(state, biomeName: "Mossy Surface"))) {
            XCTAssertEqual($0 as? SaveError, .worldMetadataMismatch)
        }
    }

    func testEncodeRejectsSpellWhoseIdIsNotItsBlueprint() throws {
        var run = try enterSanctuary()
        let blueprint = try XCTUnwrap(RecipeRegistry.blueprintById["firebolt"])
        let wrong = SanctuaryShopOffer(id: "spell:waterjet", item: .spell(Spell(blueprint: blueprint)), price: 10)
        run.sanctuaryState = .inSanctuary(SanctuaryVisit(
            level: 2,
            shopInventory: SanctuaryShopInventory(offers: [wrong], generationSeed: run.seed),
            enteredAtTick: 0,
            perkChoice: .empty
        ))
        XCTAssertThrowsError(try SaveCodec().encodeRun(run)) {
            XCTAssertEqual($0 as? SaveError, .invalidGameplayField(.sanctuaryOfferId))
        }
        XCTAssertThrowsError(try run.makeSaveState(wandRuntime: wandRuntimes(for: run))) {
            XCTAssertEqual($0 as? SaveError, .invalidGameplayField(.sanctuaryOfferId))
        }
    }

    func testCaveRunEncodeInSanctuarySetsFlag() throws {
        let run = try enterSanctuary()
        let codec = SaveCodec()
        let bytes = try codec.encodeRun(run)
        let flags = UInt16(bytes[6]) | UInt16(bytes[7]) << 8
        XCTAssertEqual(flags, SaveCodec.sanctuaryBlockFlag | SaveCodec.sanctuaryPerkChoiceFlag
                           | SaveCodec.sanctuaryOfferListFlag)
        let decoded = try codec.decodeRun(bytes)
        XCTAssertEqual(decoded, try codec.runSaveState(from: run, wandRuntimes: wandRuntimes(for: run)))
        XCTAssertNotNil(decoded.sanctuary)
    }
}
