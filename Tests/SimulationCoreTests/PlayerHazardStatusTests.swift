/// Statuses the player takes from material contact and blasts: fire and lava burn,
/// acid poisons, ice freezes a wet player, a blast that reaches the body stuns.
@testable import SimulationCore
import XCTest

final class PlayerHazardStatusTests: XCTestCase {
    /// Player position in the authored worlds; the body is x 20...26, y 10...25,
    /// standing on the floor at y 9, above the exit band so the level never completes.
    private let spawn = CellPosition(x: 20, y: 10)

    private var bodyRows: Range<Int> { spawn.y..<(spawn.y + FixtureCharacter.height) }

    /// A body cell: the middle column, a few rows up.
    private var bodyCell: CellPosition { CellPosition(x: spawn.x + FixtureCharacter.width / 2, y: spawn.y + 1) }

    /// A world with an indestructible floor (y 0...9) plus `cells`, which win over the floor.
    private func makeRun(_ cells: [CellPosition: Material] = [:]) throws -> CaveRun {
        var all: [CellPosition: Material] = [:]
        for x in 0..<64 {
            for y in 0...9 { all[CellPosition(x: x, y: y)] = .sanctuaryWall }
        }
        all.merge(cells) { _, new in new }
        return try CaveRun.authored(seed: 7, width: 64, height: 96, cells: all, playerPosition: spawn)
    }

    /// A walled shaft filled with `material` well above the player's head.
    private func makeTank(_ material: Material) throws -> CaveRun {
        var cells: [CellPosition: Material] = [:]
        for y in spawn.y...35 {
            cells[CellPosition(x: 17, y: y)] = .sanctuaryWall
            cells[CellPosition(x: 29, y: y)] = .sanctuaryWall
            for x in 18...28 { cells[CellPosition(x: x, y: y)] = material }
        }
        return try makeRun(cells)
    }

    /// Walls hugging a body full of blood, with `materials` in its bottom row.
    /// Lava has no empty neighbor there, so it throws no fire.
    private func makeSlot(_ materials: [Material]) throws -> CaveRun {
        var cells: [CellPosition: Material] = [:]
        for y in bodyRows {
            cells[CellPosition(x: spawn.x - 1, y: y)] = .sanctuaryWall
            cells[CellPosition(x: spawn.x + FixtureCharacter.width, y: y)] = .sanctuaryWall
            for x in spawn.x..<(spawn.x + FixtureCharacter.width) {
                cells[CellPosition(x: x, y: y)] = .blood
            }
        }
        for (offset, material) in materials.enumerated() {
            cells[CellPosition(x: spawn.x + 2 + offset, y: spawn.y)] = material
        }
        return try makeRun(cells)
    }

    /// Ice in the row under the body, at `x`.
    private func iceUnderBody(at x: Int = 22) -> [CellPosition: Material] {
        [CellPosition(x: x, y: spawn.y - 1): .ice]
    }

    private func hazardCells(of run: CaveRun) -> (lava: Int, acid: Int, fire: Int) {
        CaveRun.hazardCellCounts(origin: run.character.position) { run.simulation.materialForGameplay(at: $0) }
    }

    private func advance(_ run: inout CaveRun, ticks: Int = 1) throws {
        for _ in 0..<ticks { try run.advance(horizontal: 0, jump: false) }
    }

    private func effect(_ status: CreatureStatus, _ ticks: Int, _ potency: Int, _ source: StatusSource) -> StatusEffect {
        StatusEffect(status: status, remainingTicks: ticks, source: source, potency: potency)
    }

    private func wet(_ ticks: Int = 1000) -> StatusEffect { effect(.wet, ticks, 0, .spell) }

    private func blast(at center: CellPosition, radius: Int) -> ExplosionDamageEvent {
        ExplosionDamageEvent(center: center, power: 1, radius: radius, tick: 1)
    }

    /// A run with the fire-immunity perk, so the fire a blast leaves adds no loss.
    private func makeBlastRun(_ perk: PerkType? = nil) throws -> CaveRun {
        var run = try makeRun()
        run.character.perkFireImmunity = true
        if let perk { XCTAssertTrue(run.selectPerk(perk)) }
        return run
    }

    private func blastLoss(radius: Int) -> Int {
        min(CaveRun.maxExplosionHitPoints, CaveRun.explosionHitPointsPerRadiusCell * radius) * 1000
    }

    // MARK: - Fire

    func testOneFireCellBurnsAndCostsFlatPlusBurning() throws {
        var run = try makeRun()
        try run.paint(.fire, at: bodyCell)

        try advance(&run)

        XCTAssertGreaterThanOrEqual(hazardCells(of: run).fire, 1)
        // Burning 180 ticks, one of them counted down in the same tick.
        XCTAssertEqual(run.playerStatuses[.burning], effect(.burning, 179, 5, .materialFire))
        // The flat fire 33 plus burning's 83 (potency 5 at 60 ticks a second).
        XCTAssertEqual(100_000 - run.healthThousandths, 116)
    }

    /// Contact is sampled where the tick's move ends, also while the materials
    /// around the player are frozen.
    func testContactIsSampledAfterTheMoveInAFrozenRegion() throws {
        let frozen = ChunkRegion(x: 100...100, y: 100...100)

        var leaving = try makeRun()
        try leaving.paint(.fire, at: CellPosition(x: spawn.x, y: spawn.y + 1))
        try leaving.advance(horizontal: 1, jump: false, activeChunks: frozen)
        XCTAssertEqual(leaving.character.position, CellPosition(x: spawn.x + 1, y: spawn.y))
        XCTAssertEqual(leaving.healthThousandths, 100_000)
        XCTAssertNil(leaving.playerStatuses[.burning])

        var entering = try makeRun()
        try entering.paint(.fire, at: CellPosition(x: spawn.x + FixtureCharacter.width, y: spawn.y + 1))
        try entering.advance(horizontal: 0, jump: false, activeChunks: frozen)
        XCTAssertEqual(entering.healthThousandths, 100_000, "fire beside the body")
        try entering.advance(horizontal: 1, jump: false, activeChunks: frozen)
        XCTAssertEqual(entering.character.position, CellPosition(x: spawn.x + 1, y: spawn.y))
        XCTAssertEqual(entering.healthThousandths, 100_000 - 33 - 83)
        XCTAssertEqual(entering.playerStatuses[.burning], effect(.burning, 179, 5, .materialFire))
    }

    func testBurningRunsOutAfterLeavingTheFire() throws {
        var run = try makeRun()
        try run.paint(.fire, at: bodyCell)
        try advance(&run)
        XCTAssertEqual(run.playerStatuses[.burning]?.remainingTicks, 179)
        try run.paint(.empty, at: bodyCell)

        for further in 1...179 {
            let before = run.healthThousandths
            try advance(&run)
            XCTAssertEqual(hazardCells(of: run).fire, 0, "further advance \(further)")
            XCTAssertEqual(before - run.healthThousandths, 83, "further advance \(further)")
            XCTAssertEqual(run.playerStatuses[.burning] == nil, further == 179, "further advance \(further)")
        }

        // The tick of contact 33, then 180 ticks of 83.
        XCTAssertEqual(run.healthThousandths, 100_000 - 33 - 14_940)
        XCTAssertEqual(run.outcome, .playing)
    }

    func testConsecutiveFireTicksKeepTheSlotAtItsStart() throws {
        var run = try makeRun()
        for tick in 1...30 {
            try run.paint(.fire, at: bodyCell)
            try advance(&run)
            XCTAssertGreaterThanOrEqual(hazardCells(of: run).fire, 1, "tick \(tick)")
            XCTAssertEqual(run.playerStatuses[.burning], effect(.burning, 179, 5, .materialFire), "tick \(tick)")
        }
        XCTAssertEqual(run.healthThousandths, 100_000 - 30 * 116)
    }

    func testFireRefreshesALongerStatusWithoutLoweringIt() throws {
        var longer = try makeRun()
        XCTAssertTrue(longer.applyPlayerStatus(effect(.burning, 500, 2, .spell)))
        try longer.paint(.fire, at: bodyCell)
        try advance(&longer)
        // The longer duration, the higher potency and the first source.
        XCTAssertEqual(longer.playerStatuses[.burning], effect(.burning, 499, 5, .spell))

        var stronger = try makeRun()
        XCTAssertTrue(stronger.applyPlayerStatus(effect(.burning, 100, 9, .spell)))
        try stronger.paint(.fire, at: bodyCell)
        try advance(&stronger)
        XCTAssertEqual(stronger.playerStatuses[.burning], effect(.burning, 179, 9, .spell))
    }

    // MARK: - Lava and acid

    func testTwoAcidCellsPoison() throws {
        var run = try makeSlot([.acid, .acid])

        try advance(&run)

        let cells = hazardCells(of: run)
        XCTAssertEqual(cells.acid, 2)
        XCTAssertEqual(run.playerStatuses[.poisoned], effect(.poisoned, 239, 3, .materialAcid))
        XCTAssertNil(run.playerStatuses[.burning])
        // 236 per cell, then poison's 50 (potency 3).
        XCTAssertEqual(100_000 - run.healthThousandths, 236 * cells.acid + 50)
    }

    func testTwoLavaCellsBurn() throws {
        var run = try makeSlot([.lava, .lava])

        try advance(&run)

        let cells = hazardCells(of: run)
        XCTAssertEqual(cells.lava, 2)
        XCTAssertEqual(cells.fire, 0)
        XCTAssertEqual(run.playerStatuses[.burning], effect(.burning, 179, 5, .materialLava))
        XCTAssertNil(run.playerStatuses[.poisoned])
        // 142 per cell, then burning's 83.
        XCTAssertEqual(100_000 - run.healthThousandths, 142 * cells.lava + 83)
    }

    func testLoneLavaOrAcidCellDoesNothing() throws {
        for material in [Material.lava, .acid] {
            var run = try makeSlot([material])

            try advance(&run, ticks: 5)

            XCTAssertEqual(run.playerStatuses.count, 0, "\(material)")
            XCTAssertEqual(run.healthThousandths, 100_000, "\(material)")
        }
    }

    func testFireAndLavaShareOneBurningSlotFromFire() throws {
        var run = try makeRun([CellPosition(x: spawn.x + 2, y: spawn.y): .lava])
        try run.paint(.fire, at: CellPosition(x: spawn.x + 2, y: spawn.y + 5))

        try advance(&run)

        let cells = hazardCells(of: run)
        XCTAssertEqual(cells.lava, 1)
        XCTAssertGreaterThanOrEqual(cells.fire, 1)
        XCTAssertEqual(run.playerStatuses[.burning], effect(.burning, 179, 5, .materialFire))
        XCTAssertNil(run.playerStatuses[.poisoned])
        XCTAssertEqual(run.playerStatuses.count, 1)
        // Lava 142 and fire 33 raw, then one burning's 83.
        XCTAssertEqual(100_000 - run.healthThousandths, 142 + 33 + 83)
    }

    func testLavaAndAcidGiveBothStatuses() throws {
        var run = try makeSlot([.lava, .acid])

        try advance(&run)

        XCTAssertEqual(run.playerStatuses[.burning], effect(.burning, 179, 5, .materialLava))
        XCTAssertEqual(run.playerStatuses[.poisoned], effect(.poisoned, 239, 3, .materialAcid))
        XCTAssertEqual(100_000 - run.healthThousandths, 142 + 236 + 83 + 50)
    }

    // MARK: - Ice

    func testWetPlayerOnIceFreezesAndStaysWet() throws {
        var run = try makeRun(iceUnderBody())
        XCTAssertTrue(run.applyPlayerStatus(wet()))

        try advance(&run)

        XCTAssertEqual(run.playerStatuses[.frozen], effect(.frozen, 119, 0, .materialIce))
        XCTAssertEqual(run.playerStatuses[.wet], effect(.wet, 999, 0, .spell))
        XCTAssertEqual(run.healthThousandths, 100_000)
    }

    func testIceFreezesAtEveryBodyColumn() throws {
        for x in spawn.x..<(spawn.x + FixtureCharacter.width) {
            var run = try makeRun(iceUnderBody(at: x))
            XCTAssertTrue(run.applyPlayerStatus(wet()))

            try advance(&run)

            XCTAssertNotNil(run.playerStatuses[.frozen], "column \(x)")
        }
    }

    func testIceWithoutWetDoesNotFreeze() throws {
        var run = try makeRun(iceUnderBody())

        try advance(&run, ticks: 5)

        XCTAssertEqual(run.playerStatuses.count, 0)
    }

    func testIceOutsideTheSupportRowDoesNotFreeze() throws {
        let misplaced: [(String, CellPosition)] = [
            ("left of the body", CellPosition(x: spawn.x - 1, y: spawn.y - 1)),
            ("right of the body", CellPosition(x: spawn.x + FixtureCharacter.width, y: spawn.y - 1)),
            ("above the body", CellPosition(x: spawn.x + 2, y: spawn.y + FixtureCharacter.height + 1)),
            ("two rows below", CellPosition(x: spawn.x + 2, y: spawn.y - 2)),
        ]
        for (name, position) in misplaced {
            var run = try makeRun([position: .ice])
            XCTAssertTrue(run.applyPlayerStatus(wet()))

            try advance(&run, ticks: 3)

            XCTAssertNil(run.playerStatuses[.frozen], name)
            XCTAssertNotNil(run.playerStatuses[.wet], name)
        }
    }

    func testSupportRowScanStaysInsideTheWorld() {
        let ice: (CellPosition) -> Material = { _ in .ice }
        XCTAssertTrue(CaveRun.supportRowHasIce(origin: CellPosition(x: 20, y: 10), materialAt: ice))
        XCTAssertFalse(CaveRun.supportRowHasIce(origin: CellPosition(x: 20, y: Simulation.coordinateBounds.lowerBound),
                                                materialAt: ice))
        XCTAssertFalse(CaveRun.supportRowHasIce(origin: CellPosition(x: Simulation.coordinateBounds.upperBound + 1,
                                                                     y: 10), materialAt: ice))
    }

    // MARK: - Blasts

    func testBlastReachingTheBodyStunsAndHurts() throws {
        for radius in [3, 8] {
            var run = try makeBlastRun()
            run.testInjectDamage(projectilePaths: [], explosions: [blast(at: bodyCell, radius: radius)])

            run.advanceCreatures()

            XCTAssertEqual(run.healthThousandths, 100_000 - blastLoss(radius: radius), "radius \(radius)")
            XCTAssertEqual(run.playerStatuses[.stunned], effect(.stunned, 60, 0, .explosion), "radius \(radius)")
        }
    }

    func testBlastStunCountsDownInAFullAdvance() throws {
        var run = try makeBlastRun()
        XCTAssertTrue(try run.enqueuePaintedBlast(center: bodyCell, radius: 3))

        try advance(&run)

        XCTAssertEqual(run.lastDamageCause, .explosion)
        XCTAssertEqual(run.healthThousandths, 100_000 - blastLoss(radius: 3))
        XCTAssertEqual(run.playerStatuses[.stunned], effect(.stunned, 59, 0, .explosion))
    }

    func testExplosionImmunityBlocksTheStun() throws {
        var run = try makeBlastRun(.explosionImmunity)
        run.testInjectDamage(projectilePaths: [], explosions: [blast(at: bodyCell, radius: 3)])

        run.advanceCreatures()

        XCTAssertEqual(run.healthThousandths, 100_000)
        XCTAssertEqual(run.playerStatuses.count, 0)
    }

    func testBlastMissingTheBodyDoesNothing() throws {
        // Three cells right of the body's last column, with a radius of 2.
        let near = CellPosition(x: spawn.x + FixtureCharacter.width + 2, y: spawn.y)
        var run = try makeBlastRun()
        run.testInjectDamage(projectilePaths: [], explosions: [blast(at: near, radius: 2)])

        run.advanceCreatures()

        XCTAssertEqual(run.healthThousandths, 100_000)
        XCTAssertEqual(run.playerStatuses.count, 0)
    }

    func testRadiusZeroBlastInTheBodyStunsWithoutDamage() throws {
        var run = try makeBlastRun()
        run.testInjectDamage(projectilePaths: [], explosions: [blast(at: spawn, radius: 0)])

        run.advanceCreatures()

        XCTAssertEqual(run.healthThousandths, 100_000)
        XCTAssertEqual(run.playerStatuses[.stunned], effect(.stunned, 60, 0, .explosion))
    }

    func testLethalBlastAddsNoStun() throws {
        var run = try makeBlastRun()
        run.healthThousandths = 10_000
        run.testInjectDamage(projectilePaths: [], explosions: [blast(at: bodyCell, radius: 3)])

        run.advanceCreatures()

        XCTAssertEqual(run.outcome, .died)
        XCTAssertEqual(run.lastDamageCause, .explosion)
        XCTAssertEqual(run.playerStatuses.count, 0)
    }

    // MARK: - Fire immunity

    func testFireImmunityBlocksFireLavaAndAcidStatuses() throws {
        var fire = try makeRun()
        fire.character.perkFireImmunity = true
        try fire.paint(.fire, at: bodyCell)
        try advance(&fire, ticks: 3)
        XCTAssertGreaterThanOrEqual(hazardCells(of: fire).fire, 1)
        XCTAssertEqual(fire.playerStatuses.count, 0)
        XCTAssertEqual(fire.healthThousandths, 100_000)

        var pair = try makeSlot([.lava, .acid, .lava])
        pair.character.perkFireImmunity = true
        try advance(&pair, ticks: 3)
        let cells = hazardCells(of: pair)
        XCTAssertEqual([cells.lava, cells.acid], [2, 1])
        XCTAssertEqual(pair.playerStatuses.count, 0)
        XCTAssertEqual(pair.healthThousandths, 100_000)
    }

    func testFireImmunityStillLetsAWetPlayerFreeze() throws {
        var run = try makeRun(iceUnderBody())
        run.character.perkFireImmunity = true
        XCTAssertTrue(run.applyPlayerStatus(wet()))

        try advance(&run)

        XCTAssertEqual(run.playerStatuses[.frozen], effect(.frozen, 119, 0, .materialIce))
    }

    // MARK: - Not playing

    func testNoStatusAfterDeath() throws {
        var run = try makeSlot([.lava, .acid])
        run.killPlayer(cause: .contact)

        try advance(&run, ticks: 3)
        run.testInjectDamage(projectilePaths: [], explosions: [blast(at: bodyCell, radius: 3)])
        run.advanceCreatures()

        XCTAssertEqual(run.outcome, .died)
        XCTAssertEqual(run.playerStatuses.count, 0)
    }

    func testNoStatusInTheSanctuary() throws {
        func makeHazardousSanctuary() throws -> CaveRun {
            var run = try makeRun()
            run.levelComplete = true
            var sanctuary = try XCTUnwrap(run.nextLevel(unlockedSpellIds: ["firebolt"]))
            XCTAssertNotEqual(sanctuary.sanctuaryState, .notInSanctuary)
            let origin = sanctuary.character.position
            for offset in 0..<FixtureCharacter.width {
                try sanctuary.paint(.lava, at: CellPosition(x: origin.x + offset, y: origin.y + 4))
            }
            XCTAssertTrue(try sanctuary.enqueuePaintedBlast(center: CellPosition(x: origin.x, y: origin.y + 8),
                                                            radius: 1))
            return sanctuary
        }
        var probe = try makeHazardousSanctuary()
        var sanctuary = try makeHazardousSanctuary()
        try probe.testAdvanceSimulation()
        XCTAssertEqual(probe.simulation.explosionDamageEvents.count, 1)
        XCTAssertGreaterThanOrEqual(hazardCells(of: probe).lava, 2)

        try advance(&sanctuary, ticks: 3)

        XCTAssertEqual(sanctuary.playerStatuses.count, 0)
    }

    func testNoStatusWhileLevelCompleteIsLatched() throws {
        var run = try makeSlot([.lava, .acid])
        run.levelComplete = true

        try advance(&run, ticks: 3)
        run.testInjectDamage(projectilePaths: [], explosions: [blast(at: bodyCell, radius: 3)])
        run.advanceCreatures()

        XCTAssertEqual(run.playerStatuses.count, 0)
    }

    // MARK: - Death attribution

    func testLethalRawLavaKeepsLavaAndAppliesNoStatus() throws {
        var run = try makeSlot([.lava, .lava])
        // 284 of raw lava kills a player with 200.
        run.healthThousandths = 200

        try advance(&run)

        XCTAssertEqual(run.outcome, .died)
        XCTAssertEqual(run.lastDamageCause, .lava)
        XCTAssertNil(run.playerStatuses[.burning])
    }

    func testSurvivedRawLavaThenDiesOfBurning() throws {
        var run = try makeSlot([.lava, .lava])
        // 284 of raw lava leaves 16, and burning's 83 ends the run.
        run.healthThousandths = 300

        try advance(&run)

        XCTAssertEqual(run.outcome, .died)
        XCTAssertEqual(run.lastDamageCause, .fire)
        XCTAssertNotNil(run.playerStatuses[.burning])
    }

    func testLethalRawAcidKeepsAcidAndAppliesNoStatus() throws {
        var run = try makeSlot([.acid, .acid])
        // 472 of raw acid kills a player with 400.
        run.healthThousandths = 400

        try advance(&run)

        XCTAssertEqual(run.outcome, .died)
        XCTAssertEqual(run.lastDamageCause, .acid)
        XCTAssertNil(run.playerStatuses[.poisoned])
    }

    func testSurvivedRawAcidThenDiesOfPoison() throws {
        var run = try makeSlot([.acid, .acid])
        // 472 of raw acid leaves 28, and poison's 50 ends the run.
        run.healthThousandths = 500

        try advance(&run)

        XCTAssertEqual(run.outcome, .died)
        XCTAssertEqual(run.lastDamageCause, .poison)
    }

    func testSubmergedLavaKillStaysLavaAndDoesNotRefreshBurning() throws {
        var run = try makeTank(.lava)
        try advance(&run, ticks: 6)
        XCTAssertEqual(run.outcome, .playing)
        let burning = try XCTUnwrap(run.playerStatuses[.burning])
        XCTAssertEqual(burning, effect(.burning, 179, 5, .materialLava))

        try advance(&run)

        XCTAssertEqual(run.outcome, .died)
        XCTAssertEqual(run.lastDamageCause, .lava)
        XCTAssertEqual(run.playerStatuses[.burning], burning, "the lethal tick neither applies nor counts down")
    }
}
