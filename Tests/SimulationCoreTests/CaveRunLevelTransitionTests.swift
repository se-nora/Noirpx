/// Tests for level transition and per-biome generation in Cave Run.
/// Covers: level increment through the sanctuary, deterministic generation per
/// seed+level, connectivity of each biome, biome change per level, exit-band
/// completion and its latch, sanctuary clearing, and runKills carry-over.
@testable import SimulationCore
import WorldTestSupport
import XCTest

final class CaveRunLevelTransitionTests: XCTestCase {

    // MARK: - Level increment via nextLevel()

    /// nextLevel() advances from level 1 to sanctuary (level stays 1, biome becomes "sanctuary"),
    /// then exitSanctuary() advances to level 2 with collapsed mine biome.
    func testNextLevelAdvancesAndChangesBiome() throws {
        var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        XCTAssertEqual(run.level, 1)
        XCTAssertEqual(run.biomeName, "Mossy Surface")

        run.levelComplete = true
        // First call: enters sanctuary
        guard var sanctuary = run.nextLevel(unlockedSpellIds: []) else {
            XCTFail("nextLevel should return sanctuary run")
            return
        }
        XCTAssertEqual(sanctuary.level, 1) // level unchanged during sanctuary
        XCTAssertEqual(sanctuary.biomeName, "sanctuary")
        XCTAssertNotEqual(sanctuary.sanctuaryState, .notInSanctuary)

        // Exit sanctuary: advances to level 2
        guard let nextLevel = sanctuary.exitSanctuary() else {
            XCTFail("exitSanctuary should return next level run")
            return
        }
        XCTAssertEqual(nextLevel.level, 2)
        XCTAssertEqual(nextLevel.biomeName, "Collapsed Mine")
        XCTAssertEqual(nextLevel.sanctuaryState, .notInSanctuary)
        XCTAssertNotEqual(nextLevel.world.seed, DailyWorld.seed)
    }

    /// Level 1 uses the surface biome config, sanctuary is between levels.
    func testBiomeChangesPerLevel() throws {
        var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        XCTAssertEqual(run.biomeName, "Mossy Surface")

        run.levelComplete = true
        guard var sanctuary = run.nextLevel(unlockedSpellIds: []) else {
            XCTFail("nextLevel should return sanctuary run")
            return
        }
        XCTAssertEqual(sanctuary.biomeName, "sanctuary")

        // After exiting sanctuary, level 2 uses collapsed mine biome.
        guard let nextLevel = sanctuary.exitSanctuary() else {
            XCTFail("exitSanctuary should return next level run")
            return
        }
        XCTAssertEqual(nextLevel.level, 2)
        XCTAssertEqual(nextLevel.biomeName, "Collapsed Mine")
    }

    /// nextLevel() does nothing when levelComplete is false.
    func testNextLevelNoopWhenIncomplete() throws {
        var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        XCTAssertNil(run.nextLevel(unlockedSpellIds: []))
        XCTAssertEqual(run.level, 1)
    }

    /// Deterministic: same seed + level produces identical world cells.
    func testDeterministicGenerationPerSeedAndLevel() throws {
        let level1 = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64, level: 1)
        let level1b = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64, level: 1)
        XCTAssertEqual(level1.world.cells, level1b.world.cells)
        XCTAssertEqual(level1.world.spawn, level1b.world.spawn)
        XCTAssertEqual(level1.world.goal, level1b.world.goal)

        let level2 = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64, level: 2)
        XCTAssertNotEqual(level1.world.cells, level2.world.cells, "Level 2 must differ from level 1")

        let level2b = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64, level: 2)
        XCTAssertEqual(level2.world.cells, level2b.world.cells)
    }

    // MARK: - Connectivity

    /// Spawn can reach goal via empty cells in the surface biome (level 1).
    func testConnectivitySurfaceBiome() throws {
        let run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64, level: 1)
        XCTAssertTrue(pathExists(from: run.world.spawn, to: run.world.goal, world: run.world),
                      "Surface biome: spawn cannot reach goal")
    }

    /// Spawn can reach goal via empty cells in the collapsed mine biome (level 2).
    func testConnectivityCollapsedMineBiome() throws {
        let run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64, level: 2)
        XCTAssertTrue(pathExists(from: run.world.spawn, to: run.world.goal, world: run.world),
                      "Collapsed mine biome: spawn cannot reach goal")
    }

    // MARK: - Helpers

    private func pathExists(from start: CellPosition, to goal: CellPosition, world: CaveWorld) -> Bool {
        func isEmpty(_ p: CellPosition) -> Bool {
            world.material(at: p) == .empty
        }
        guard isEmpty(start), isEmpty(goal) else { return false }
        var visited: Set<CellPosition> = [start]
        var queue: [CellPosition] = [start]
        while !queue.isEmpty {
            let current = queue.removeFirst()
            if current == goal { return true }
            for delta in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                let next = CellPosition(x: current.x + delta.0, y: current.y + delta.1)
                guard !visited.contains(next), isEmpty(next) else { continue }
                visited.insert(next)
                queue.append(next)
            }
        }
        return false
    }

    // MARK: - Biome roster validation

    /// Each of the 8 main-path levels has a distinct biome name.
    func testBiomeNamesPerLevel() throws {
        let expectedNames = [
            "Mossy Surface", "Collapsed Mine", "Coal Works",
            "Flooded Galleries", "Frozen Vault", "Fungal Hollow",
            "Ember Shafts", "Crystal Lab"
        ]
        for (idx, expectedName) in expectedNames.enumerated() {
            let level = idx + 1
            let run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64, level: level)
            XCTAssertEqual(run.biomeName, expectedName, "Level \(level) biome name mismatch")
        }
    }

    /// Levels 1–8 generate connected worlds (spawn reaches goal).
    /// Uses CaveWorldGenerator directly, so every biome gets the same seed
    /// (CaveRun mixes the seed by level).
    func testConnectivityAllBiomes() throws {
        let seed: UInt64 = DailyWorld.seed
        for level in 1...8 {
            let config = CaveBiomeRoster.config(forLevel: level, height: 128)
            let gen = CaveWorldGenerator(seed: seed, width: 256, height: 128,
                                         biomeConfig: config)
            let world = gen.generate()
            let start = world.spawn
            let goal = world.goal
            XCTAssertTrue(pathExists(from: start, to: goal, world: world),
                          "Level \(level) (\(CaveBiomeRoster.biomeName(forLevel: level))) is not connected")
        }
    }

    /// Deterministic generation per seed + level for all 8 biomes.
    func testDeterministicGenerationPerSeedAndLevelAllBiomes() throws {
        for level in 1...8 {
            for seed in DailyWorld.seeds {
                let run1 = try CaveRun(seed: seed, width: 128, height: 64, level: level)
                let run2 = try CaveRun(seed: seed, width: 128, height: 64, level: level)
                XCTAssertEqual(run1.world.spawn, run2.world.spawn, "Level \(level) seed \(seed): spawn differs")
                XCTAssertEqual(run1.world.goal, run2.world.goal, "Level \(level) seed \(seed): goal differs")
                // Compare world cells
                for cell in run1.world.cells {
                    XCTAssertEqual(run1.world.cells[cell.key], run2.world.cells[cell.key],
                                   "Level \(level) seed \(seed): cell \(cell.key) differs")
                }
            }
        }
    }

    // MARK: - Exit-band completion (acceptance 1)

    /// Level completes when the body bottom row is on the exit band (cellsToExitBand == 0).
    func testCompletionAtExitBand() throws {
        var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        let bandY = run.exitBandY
        run.character = FixtureCharacter(position: CellPosition(x: run.world.spawn.x, y: bandY))
        XCTAssertEqual(run.cellsToExitBand, 0)

        try run.advance(horizontal: 0, jump: false)
        XCTAssertTrue(run.isLevelComplete, "Level should complete at exit band")
    }

    /// One row above the band (cellsToExitBand == 1) does not complete.
    func testCompletionNotTriggeredOneRowAboveBand() throws {
        var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        let bandY = run.exitBandY
        run.character = FixtureCharacter(position: CellPosition(x: run.world.spawn.x, y: bandY + 1))
        XCTAssertEqual(run.cellsToExitBand, 1, "Should be one row above band")

        try run.advance(horizontal: 0, jump: false)
        XCTAssertFalse(run.isLevelComplete, "Level should not complete one row above band")
    }

    /// Lava that kills on the band tick wins over completion; the same position without lava latches.
    func testDeathWinsOverCompletionSameTick() throws {
        var control = try bandFloorRun()
        XCTAssertEqual(control.cellsToExitBand, 0)
        try control.advance(horizontal: 0, jump: false)
        XCTAssertTrue(control.isLevelComplete, "Without the hazard this position latches on the first tick")
        XCTAssertEqual(control.outcome, .playing)

        var run = try bandFloorRun()
        run.testSetHealth(1)
        let body = run.character.position
        for y in body.y..<(body.y + FixtureCharacter.height) {
            for x in body.x..<(body.x + FixtureCharacter.width) {
                try run.paint(.lava, at: CellPosition(x: x, y: y))
            }
        }
        let tickBefore = run.simulation.snapshot.tick
        try run.advance(horizontal: 0, jump: false)
        XCTAssertEqual(run.simulation.snapshot.tick, tickBefore + 1, "Death and band arrival share one tick")
        XCTAssertLessThanOrEqual(run.cellsToExitBand, 0, "The body is in the band on the death tick")
        XCTAssertEqual(run.outcome, .died)
        XCTAssertEqual(run.causeOfDeath, .lava)
        XCTAssertFalse(run.isLevelComplete, "Death on the same tick must not latch completion")
    }

    /// A tick that ends at the fall limit kills without latching, although the body is below the band.
    func testFallLimitDeathWinsOverCompletionSameTick() throws {
        var run = try CaveRun.authored(seed: 1, width: 64, height: 64, cells: [:],
                                       playerPosition: CellPosition(x: 30, y: 0))
        // Terminal speed (3 cells per tick) from three rows above the fall limit.
        run.character = FixtureCharacter(position: CellPosition(x: 30, y: run.fallLimit + 3),
                                         grounded: false, verticalVelocity: -12, verticalRemainder: 0)
        try run.advance(horizontal: 0, jump: false)
        XCTAssertLessThanOrEqual(run.character.position.y, run.fallLimit)
        XCTAssertLessThanOrEqual(run.cellsToExitBand, 0)
        XCTAssertEqual(run.outcome, .died)
        XCTAssertEqual(run.causeOfDeath, .fellBelowLimit)
        XCTAssertFalse(run.isLevelComplete, "Fall-limit death on the same tick must not latch completion")
    }

    /// A fall that lands in the band with lethal fall damage kills without latching; the same
    /// fall at full health survives, takes fall damage and latches completion.
    func testFallDamageDeathWinsOverCompletionSameTick() throws {
        func fallOntoBandFloor(health: Int?) throws -> CaveRun {
            var run = try bandFloorRun()
            if let health { run.testSetHealth(health) }
            run.character = FixtureCharacter(position: CellPosition(x: 30, y: 55),
                                             grounded: false, verticalVelocity: 0, verticalRemainder: 0)
            var ticks = 0
            while run.outcome == .playing && !run.isLevelComplete && ticks < 200 {
                try run.advance(horizontal: 0, jump: false)
                ticks += 1
            }
            return run
        }

        let control = try fallOntoBandFloor(health: nil)
        XCTAssertEqual(control.outcome, .playing)
        XCTAssertTrue(control.isLevelComplete, "The landing in the band latches completion at full health")
        XCTAssertEqual(control.lastDamageCause, .fallDamage)
        XCTAssertLessThan(control.health, control.maxHealth, "The landing costs fall damage")

        let run = try fallOntoBandFloor(health: 1)
        XCTAssertEqual(run.cellsToExitBand, 0, "The body landed on the band floor")
        XCTAssertEqual(run.outcome, .died)
        XCTAssertEqual(run.causeOfDeath, .fallDamage)
        XCTAssertFalse(run.isLevelComplete, "Lethal fall damage on the landing tick must not latch completion")
    }

    // MARK: - Fresh run not complete (acceptance 2)

    /// Fresh runs, for two seeds, are not complete at creation or after the first tick.
    private func assertFreshRunsNotComplete(width: Int, height: Int) throws {
        for seed in DailyWorld.seeds.prefix(2) {
            for level in 1...8 {
                var run = try CaveRun(seed: seed, width: width, height: height, level: level)
                let label = "seed \(seed) level \(level) at \(width)x\(height)"
                XCTAssertFalse(run.isLevelComplete, "\(label) fresh run should not be complete")
                XCTAssertGreaterThan(run.cellsToExitBand, 0, "\(label) should be above the exit band at start")
                try run.advance(horizontal: 0, jump: false)
                XCTAssertFalse(run.isLevelComplete, "\(label) should not be complete after the first tick")
            }
        }
    }

    /// Fresh run is not complete at 1024x512 for levels 1-8.
    func testFreshRunNotCompleteAt1024x512Levels1to8() throws {
        try assertFreshRunsNotComplete(width: 1024, height: 512)
    }

    /// Fresh run is not complete at 256x128 for levels 1-8.
    func testFreshRunNotCompleteAt256x128Levels1to8() throws {
        try assertFreshRunsNotComplete(width: 256, height: 128)
    }

    // MARK: - Latch behavior (acceptance 3)

    /// No damage after completion latch; the same fire damages an unlatched run at the same position.
    func testNoDamageAfterCompletionLatch() throws {
        var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        let bandY = run.exitBandY
        func paintFireOverBody(_ run: inout CaveRun) throws {
            for y in bandY..<(bandY + FixtureCharacter.height) {
                for x in run.world.spawn.x..<(run.world.spawn.x + FixtureCharacter.width) {
                    try run.paint(.fire, at: CellPosition(x: x, y: y))
                }
            }
        }

        var control = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        control.character = FixtureCharacter(position: CellPosition(x: control.world.spawn.x, y: bandY))
        try paintFireOverBody(&control)
        try control.advance(horizontal: 0, jump: false)
        XCTAssertLessThan(control.healthThousandths, control.maxHealth * 1000,
                          "Control: the painted fire damages an unlatched run")
        XCTAssertEqual(control.lastDamageCause, .fire)

        run.character = FixtureCharacter(position: CellPosition(x: run.world.spawn.x, y: bandY))
        try run.advance(horizontal: 0, jump: false)
        XCTAssertTrue(run.isLevelComplete)
        let healthAfterLatch = run.healthThousandths
        try paintFireOverBody(&run)
        try run.advance(horizontal: 0, jump: false)
        XCTAssertEqual(run.healthThousandths, healthAfterLatch, "No damage after completion latch")
        XCTAssertEqual(run.outcome, .playing)
    }

    /// No death after completion latch.
    func testNoDeathAfterCompletionLatch() throws {
        var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        let bandY = run.exitBandY
        run.character = FixtureCharacter(position: CellPosition(x: run.world.spawn.x, y: bandY))
        try run.advance(horizontal: 0, jump: false)
        XCTAssertTrue(run.isLevelComplete)
        run.character = FixtureCharacter(position: CellPosition(x: run.world.spawn.x, y: run.fallLimit - 10))
        try run.advance(horizontal: 0, jump: false)
        XCTAssertEqual(run.outcome, .playing, "No death after completion latch")
    }

    // MARK: - Movement-only path to band (acceptance 4)

    /// Walking off a ledge into an open shaft reaches the band through input and gravity alone,
    /// latching mid-fall before the landing, with no damage on the way.
    func testReachBandBySimulatedDescent() throws {
        // 48×128: walls x 0..<8 and 40..<48, floor rows 0..<4, a ledge x 8..<20 topped at y 104.
        var cells: [CellPosition: Material] = [:]
        for y in 0..<128 {
            for x in Array(0..<8) + Array(40..<48) { cells[CellPosition(x: x, y: y)] = .solid }
        }
        for y in 0..<4 {
            for x in 8..<40 { cells[CellPosition(x: x, y: y)] = .solid }
        }
        for y in 96..<104 {
            for x in 8..<20 { cells[CellPosition(x: x, y: y)] = .solid }
        }
        var run = try CaveRun.authored(seed: 1, width: 48, height: 128, cells: cells,
                                       playerPosition: CellPosition(x: 10, y: 104))
        let startHealth = run.health
        XCTAssertEqual(run.cellsToExitBand, 96, "Exit band is 128 / 16 = 8")

        try run.advance(horizontal: 0, jump: false)
        XCTAssertTrue(run.character.grounded, "Starts standing on the ledge")
        XCTAssertFalse(run.isLevelComplete)

        let tickLimit = 120
        var ticks = 1
        while !run.isLevelComplete && run.outcome == .playing && ticks < tickLimit {
            try run.advance(horizontal: 1, jump: false)
            ticks += 1
        }
        XCTAssertTrue(run.isLevelComplete, "Descent reaches the band within \(tickLimit) ticks")
        XCTAssertEqual(run.outcome, .playing)
        XCTAssertLessThanOrEqual(run.cellsToExitBand, 0)
        XCTAssertFalse(run.character.grounded, "Completion latches mid-fall, before the landing")
        XCTAssertEqual(run.health, startHealth, "No fall damage on the way to the band")
    }

    // MARK: - Rock-opening action at level start (acceptance 5)

    /// Erase (painting `.empty`), available from the first tick, opens the rock under the spawn
    /// and the body falls into the hole.
    func testStartingActionOpensRock() throws {
        var run = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128)
        var settleTicks = 0
        while !run.character.grounded && settleTicks < 60 {
            try run.advance(horizontal: 0, jump: false)
            settleTicks += 1
        }
        XCTAssertTrue(run.character.grounded, "The body settles on the spawn floor")
        let start = run.character.position
        let hole = (1...6).flatMap { depth in
            (0..<FixtureCharacter.width).map { column in
                CellPosition(x: start.x + column, y: start.y - depth)
            }
        }
        let rock = hole.filter { run.simulation.materialForGameplay(at: $0) == .solid }
        XCTAssertTrue(rock.contains { $0.y == start.y - 1 }, "The body stands on solid rock")

        for cell in hole {
            try run.paint(.empty, at: cell)
        }
        try run.advance(horizontal: 0, jump: false)
        for cell in rock {
            XCTAssertEqual(run.simulation.materialForGameplay(at: cell), .empty, "Erase opened \(cell)")
        }
        for _ in 1...20 {
            try run.advance(horizontal: 0, jump: false)
        }
        XCTAssertLessThan(run.character.position.y, start.y, "The body falls into the opened rock")
    }

    // MARK: - Sanctuary clearing (acceptance 6)

    /// Entering the sanctuary clears the previous level's creatures and biome hazards.
    /// The player has no status effects (FixtureCharacter has no status slots), so none carry.
    func testSanctuaryClearsCreaturesAndBiomeHazards() throws {
        var run = try levelWithCreaturesAndHazards()
        XCTAssertTrue(run.requestLevelComplete())
        let sanctuary = try XCTUnwrap(run.nextLevel(unlockedSpellIds: []))
        guard case .inSanctuary = sanctuary.sanctuaryState else {
            XCTFail("Should be in sanctuary state")
            return
        }
        XCTAssertTrue(sanctuary.creatures.isEmpty, "Creatures should be cleared in sanctuary")
        XCTAssertTrue(sanctuary.biomeHazards.isEmpty, "Biome hazards should be cleared in sanctuary")
        XCTAssertEqual(sanctuary.nextCreatureId, 1, "Creature ID counter should reset")
        XCTAssertEqual(sanctuary.nextHazardId, 1, "Hazard ID counter should reset")
    }

    /// Health stays unchanged over 600 sanctuary ticks after a level with creatures and hazards.
    func testHealthStableInSanctuaryWithPriorHazards() throws {
        var run = try levelWithCreaturesAndHazards()
        XCTAssertTrue(run.requestLevelComplete())
        var sanctuary = try XCTUnwrap(run.nextLevel(unlockedSpellIds: []))
        let initialHealth = sanctuary.health
        for _ in 1...600 {
            try sanctuary.advance(horizontal: 0, jump: false)
        }
        XCTAssertEqual(sanctuary.health, initialHealth, "Health should not change in sanctuary over 600 ticks")
        XCTAssertEqual(sanctuary.outcome, .playing)
        XCTAssertTrue(sanctuary.creatures.isEmpty)
        XCTAssertTrue(sanctuary.biomeHazards.isEmpty)
    }

    /// A hazard placed over the character neither moves nor damages in the sanctuary; the same
    /// hazard in the same run with the sanctuary state cleared falls, hits and damages.
    func testBiomeHazardsInertInSanctuary() throws {
        var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        XCTAssertTrue(run.requestLevelComplete())
        let sanctuary = try XCTUnwrap(run.nextLevel(unlockedSpellIds: []))
        guard case .inSanctuary = sanctuary.sanctuaryState else {
            XCTFail("Should be in sanctuary state")
            return
        }
        let body = sanctuary.character.position
        // One row above the head: a single fall step puts it on the top body row.
        let hazard = BiomeHazard(id: 100, kind: .fallingIce,
                                 position: CellPosition(x: body.x + 2, y: body.y + FixtureCharacter.height),
                                 size: CellPosition(x: 1, y: 1), fallSpeed: 1, damage: 1)

        var inSanctuary = sanctuary
        inSanctuary.biomeHazards = [hazard]
        let healthBefore = inSanctuary.health
        for _ in 0..<5 {
            try inSanctuary.advance(horizontal: 0, jump: false)
        }
        XCTAssertEqual(inSanctuary.biomeHazards, [hazard], "Hazard must not move or land in the sanctuary")
        XCTAssertEqual(inSanctuary.health, healthBefore, "Hazard must not damage in the sanctuary")

        var outside = sanctuary
        outside.sanctuaryState = .notInSanctuary
        outside.biomeHazards = [hazard]
        try outside.advance(horizontal: 0, jump: false)
        XCTAssertTrue(outside.biomeHazards.isEmpty, "Control: outside the sanctuary the hazard lands on the body")
        XCTAssertEqual(outside.lastDamageCause, .fallingIce)
        XCTAssertLessThan(outside.health, healthBefore)
    }

    // MARK: - runKills carries through both paths (acceptance 7)

    /// A kill made on level 1 is still counted on level 2 after the sanctuary.
    func testRunKillsCarriedThroughSanctuaryPath() throws {
        var run = try levelWithOneKill(modifiers: [])
        let killsAtTransition = run.runKills
        XCTAssertTrue(run.requestLevelComplete())
        var sanctuary = try XCTUnwrap(run.nextLevel(unlockedSpellIds: []))
        XCTAssertEqual(sanctuary.runKills, killsAtTransition)
        let nextLevel = try XCTUnwrap(sanctuary.exitSanctuary())
        XCTAssertEqual(nextLevel.level, 2)
        XCTAssertEqual(nextLevel.runKills, killsAtTransition, "runKills should carry through sanctuary path")
    }

    /// A kill made on level 1 is still counted on level 2 with `.noSanctuary`.
    func testRunKillsCarriedThroughNoSanctuaryPath() throws {
        var run = try levelWithOneKill(modifiers: [.noSanctuary])
        let killsAtTransition = run.runKills
        XCTAssertTrue(run.requestLevelComplete())
        let nextLevel = try XCTUnwrap(run.nextLevel(unlockedSpellIds: []))
        XCTAssertEqual(nextLevel.level, 2)
        XCTAssertEqual(nextLevel.sanctuaryState, .notInSanctuary)
        XCTAssertEqual(nextLevel.runKills, killsAtTransition, "runKills should carry through .noSanctuary path")
    }

    // MARK: - carriedParts carries through both paths

    private let heldParts = [WandPart(partType: .core, tier: 2, partId: "held-core", flags: [.manaFree]),
                             WandPart(partType: .grip, tier: 0, partId: "held-grip")]

    func testCarriedPartsCarriedThroughSanctuaryPath() throws {
        var run = try levelWithOneKill(modifiers: [])
        run.testSetCarriedParts(heldParts)
        XCTAssertTrue(run.requestLevelComplete())
        var sanctuary = try XCTUnwrap(run.nextLevel(unlockedSpellIds: []))
        XCTAssertEqual(sanctuary.carriedParts, heldParts)
        let nextLevel = try XCTUnwrap(sanctuary.exitSanctuary())
        XCTAssertEqual(nextLevel.level, 2)
        XCTAssertEqual(nextLevel.carriedParts, heldParts)
    }

    func testCarriedPartsCarriedThroughNoSanctuaryPath() throws {
        var run = try levelWithOneKill(modifiers: [.noSanctuary])
        run.testSetCarriedParts(heldParts)
        XCTAssertTrue(run.requestLevelComplete())
        let nextLevel = try XCTUnwrap(run.nextLevel(unlockedSpellIds: []))
        XCTAssertEqual(nextLevel.level, 2)
        XCTAssertEqual(nextLevel.carriedParts, heldParts)
    }

    func testNewRunStartsWithEmptyCarriedParts() throws {
        let run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        XCTAssertEqual(run.carriedParts, [])
    }

    /// The level number keeps part ids apart even though creature ids restart per level.
    func testPartIdsUniqueAcrossLevels() throws {
        func killSpitlingPartIds(in run: inout CaveRun) throws -> [String] {
            let extents = run.world.extents
            let id = try XCTUnwrap(run.addCreature(kind: .spitling,
                                                   at: CellPosition(x: extents.minX + 2, y: extents.minY + 2)))
            run.killCreature(id: id)
            try run.advance(horizontal: 0, jump: false)
            return run.pickups.compactMap { pickup in
                if case .wandPart(let part) = pickup.drop { return part.partId }
                return nil
            }
        }
        var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64, modifiers: [.noSanctuary])
        let first = try killSpitlingPartIds(in: &run)
        XCTAssertTrue(run.requestLevelComplete())
        var second = try XCTUnwrap(run.nextLevel(unlockedSpellIds: []))
        let secondIds = try killSpitlingPartIds(in: &second)

        XCTAssertFalse(first.isEmpty)
        XCTAssertFalse(secondIds.isEmpty)
        XCTAssertTrue(first.allSatisfy { $0.hasPrefix("part-L1-") }, "\(first)")
        XCTAssertTrue(secondIds.allSatisfy { $0.hasPrefix("part-L2-") }, "\(secondIds)")
        XCTAssertTrue(Set(first).isDisjoint(with: secondIds))
    }

    // MARK: - Reachability measurement (acceptance 8)

    /// Measures, for the daily seeds per biome level at 1024×512, whether a 5×9 body can move from the
    /// spawn to any position whose bottom row is in the exit band through cells that do not block
    /// the character (4-neighbour moves; no jump or fall rules, so an upper bound on walkability).
    func testReachabilityMeasurement() throws {
        try skipUnlessSlowTier()
        let seeds = DailyWorld.seeds
        var lines = ["REACHABILITY (1024x512, open 5x9-body path from spawn to bottom row <= band)",
                     "level | biome | reachable/5 | seeds reached"]
        for level in 1...8 {
            let config = CaveBiomeRoster.config(forLevel: level, height: 512)
            var reached: [UInt64] = []
            for seed in seeds {
                let world = CaveWorldGenerator(seed: seed, width: 1024, height: 512, biomeConfig: config).generate()
                if bodyCanReachBand(world: world, bandY: world.extents.minY + 512 / CaveRun.completionBandFraction) {
                    reached.append(seed)
                }
            }
            lines.append("\(level) | \(CaveBiomeRoster.biomeName(forLevel: level)) | \(reached.count)/5 | \(reached)")
        }
        print(lines.joined(separator: "\n"))
        XCTAssertEqual(lines.count, 10)
    }

    // MARK: - Sanctuary no completion (acceptance 1)

    /// No completion while in sanctuary.
    func testNoCompletionWhileInSanctuary() throws {
        var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        run.levelComplete = true
        guard var sanctuary = run.nextLevel(unlockedSpellIds: []) else {
            XCTFail("nextLevel should return sanctuary")
            return
        }
        let bandY = sanctuary.character.position.y - sanctuary.cellsToExitBand
        sanctuary.character = FixtureCharacter(position: CellPosition(x: sanctuary.world.spawn.x, y: bandY))
        try sanctuary.advance(horizontal: 0, jump: false)
        XCTAssertFalse(sanctuary.isLevelComplete, "Should not complete while in sanctuary")
        guard case .inSanctuary = sanctuary.sanctuaryState else {
            XCTFail("Should be in sanctuary state")
            return
        }
    }

    // MARK: - Public API

    /// cellsToExitBand decreases as character descends.
    func testCellsRemainingToExitDecreasesDuringDescent() throws {
        var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        let initialCells = run.cellsToExitBand
        XCTAssertGreaterThan(initialCells, 0)
        run.character = FixtureCharacter(position: CellPosition(x: run.world.spawn.x, y: run.world.spawn.y - 10))
        XCTAssertEqual(run.cellsToExitBand, initialCells - 10, "cellsToExitBand should follow the body down")
    }

    /// requestLevelComplete only works when playing and not in sanctuary.
    func testRequestLevelCompleteOnlyWhenAllowed() throws {
        var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        XCTAssertTrue(run.requestLevelComplete())
        XCTAssertTrue(run.isLevelComplete)

        var run2 = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        run2.levelComplete = true
        guard var sanctuary = run2.nextLevel(unlockedSpellIds: []) else {
            XCTFail("nextLevel should return sanctuary")
            return
        }
        XCTAssertFalse(sanctuary.requestLevelComplete(), "requestLevelComplete should fail in sanctuary")
    }

    /// A dead run refuses completion: requestLevelComplete returns false and nothing latches.
    func testRequestLevelCompleteRefusedAfterDeath() throws {
        var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        run.testSetHealth(1)
        run.damagePlayer(thousandths: 30_000, cause: .lava)
        XCTAssertEqual(run.outcome, .died, "Precondition: the run died")
        XCTAssertFalse(run.requestLevelComplete(), "requestLevelComplete must fail after death")
        XCTAssertFalse(run.isLevelComplete)
    }

    /// exitBoundaryRow publishes the band row (extents.minY + 72 / 16; generated worlds are centred
    /// on y = 0, so minY is -36) while the level runs, also on a dead run, and is nil once
    /// completion latches and in a sanctuary; the next level publishes its own.
    func testExitBoundaryRowTracksBandAndClearsOnLatchAndSanctuary() throws {
        var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 72)
        XCTAssertEqual(run.exitBoundaryRow, run.world.extents.minY + 4)
        XCTAssertEqual(run.exitBoundaryRow, run.exitBandY)

        var dead = run
        dead.testSetHealth(1)
        dead.damagePlayer(thousandths: 30_000, cause: .lava)
        XCTAssertEqual(dead.outcome, .died, "Precondition: the run died")
        XCTAssertEqual(dead.exitBoundaryRow, dead.world.extents.minY + 4, "A dead run still publishes the row")

        var inSanctuary = run
        inSanctuary.enterSanctuary(unlockedSpellIds: [])
        XCTAssertNotEqual(inSanctuary.sanctuaryState, .notInSanctuary, "Precondition: in the sanctuary")
        XCTAssertNil(inSanctuary.exitBoundaryRow, "No exit row in the sanctuary")

        XCTAssertTrue(run.requestLevelComplete())
        XCTAssertNil(run.exitBoundaryRow, "No exit row once completion latched")
        var sanctuary = try XCTUnwrap(run.nextLevel(unlockedSpellIds: []))
        XCTAssertNil(sanctuary.exitBoundaryRow)
        let levelTwo = try XCTUnwrap(sanctuary.exitSanctuary())
        XCTAssertEqual(levelTwo.level, 2)
        XCTAssertEqual(levelTwo.exitBoundaryRow, levelTwo.exitBandY)
        XCTAssertEqual(levelTwo.exitBoundaryRow, levelTwo.world.extents.minY + 4)

        var direct = try CaveRun(seed: DailyWorld.seed, width: 128, height: 72, modifiers: [.noSanctuary])
        XCTAssertTrue(direct.requestLevelComplete())
        XCTAssertNil(direct.exitBoundaryRow)
        let directNext = try XCTUnwrap(direct.nextLevel(unlockedSpellIds: []))
        XCTAssertEqual(directNext.level, 2)
        XCTAssertEqual(directNext.exitBoundaryRow, directNext.world.extents.minY + 4,
                       "The .noSanctuary next level publishes its row")
    }

    // MARK: - Exit-band helpers

    /// Authored 64×64 run with a solid floor in rows 0..<4: the body standing on it has its
    /// bottom row at y = 4, which is the exit band (64 / 16).
    private func bandFloorRun() throws -> CaveRun {
        var cells: [CellPosition: Material] = [:]
        for y in 0..<4 {
            for x in 0..<64 { cells[CellPosition(x: x, y: y)] = .solid }
        }
        return try CaveRun.authored(seed: 1, width: 64, height: 64, cells: cells,
                                    playerPosition: CellPosition(x: 30, y: 4))
    }

    /// A level with a creature and a biome hazard, both added so that they are present
    /// whatever the world holds.
    private func levelWithCreaturesAndHazards() throws -> CaveRun {
        var run = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128, level: 5)
        let extents = run.world.extents
        _ = try XCTUnwrap(run.addCreature(kind: .crawler, at: CellPosition(x: extents.minX + 2, y: extents.minY + 2)))
        XCTAssertFalse(run.creatures.isEmpty, "Precondition: creatures present before the sanctuary")
        run.biomeHazards.append(BiomeHazard(id: 1_000, kind: .fallingIce,
                                            position: CellPosition(x: extents.maxX - 2, y: extents.maxY - 2),
                                            size: CellPosition(x: 1, y: 1), fallSpeed: 1, damage: 1))
        return run
    }

    /// A level-1 run in which one added creature has been killed and counted.
    private func levelWithOneKill(modifiers: RunModifiers) throws -> CaveRun {
        var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64, modifiers: modifiers)
        XCTAssertEqual(run.runKills, 0)
        let extents = run.world.extents
        let id = try XCTUnwrap(run.addCreature(kind: .crawler, at: CellPosition(x: extents.minX + 2, y: extents.minY + 2)))
        run.killCreature(id: id)
        try run.advance(horizontal: 0, jump: false)
        XCTAssertEqual(run.outcome, .playing)
        XCTAssertGreaterThanOrEqual(run.runKills, 1, "Precondition: the kill is counted before the transition")
        return run
    }

    /// Breadth-first search over 5×9 body positions (bottom-left corner) inside the extents whose
    /// cells do not block the character; true when one with bottom row <= `bandY` is reachable.
    private func bodyCanReachBand(world: CaveWorld, bandY: Int) -> Bool {
        let extents = world.extents
        let width = extents.maxX - extents.minX + 1
        let height = extents.maxY - extents.minY + 1
        var blockedPrefix = [Int](repeating: 0, count: (width + 1) * (height + 1))
        var blocked = [Bool](repeating: false, count: width * height)
        for (position, material) in world.cells where material.blocksCharacter {
            let column = position.x - extents.minX
            let row = position.y - extents.minY
            guard (0..<width).contains(column), (0..<height).contains(row) else { continue }
            blocked[row * width + column] = true
        }
        for row in 0..<height {
            for column in 0..<width {
                blockedPrefix[(row + 1) * (width + 1) + column + 1] = (blocked[row * width + column] ? 1 : 0)
                    + blockedPrefix[row * (width + 1) + column + 1]
                    + blockedPrefix[(row + 1) * (width + 1) + column]
                    - blockedPrefix[row * (width + 1) + column]
            }
        }
        let bodyWidth = FixtureCharacter.width
        let bodyHeight = FixtureCharacter.height
        func fits(_ column: Int, _ row: Int) -> Bool {
            guard column >= 0, row >= 0, column + bodyWidth <= width, row + bodyHeight <= height else { return false }
            let top = row + bodyHeight
            let right = column + bodyWidth
            return blockedPrefix[top * (width + 1) + right] - blockedPrefix[row * (width + 1) + right]
                - blockedPrefix[top * (width + 1) + column] + blockedPrefix[row * (width + 1) + column] == 0
        }
        let startColumn = world.spawn.x - extents.minX
        let startRow = world.spawn.y - extents.minY
        let bandRow = bandY - extents.minY
        guard fits(startColumn, startRow) else { return false }
        var visited = [Bool](repeating: false, count: width * height)
        visited[startRow * width + startColumn] = true
        var queue = [(startColumn, startRow)]
        var head = 0
        while head < queue.count {
            let (column, row) = queue[head]
            head += 1
            if row <= bandRow { return true }
            for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                let nextColumn = column + dx
                let nextRow = row + dy
                guard fits(nextColumn, nextRow), !visited[nextRow * width + nextColumn] else { continue }
                visited[nextRow * width + nextColumn] = true
                queue.append((nextColumn, nextRow))
            }
        }
        return false
    }
}
