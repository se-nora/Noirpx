import WorldTestSupport
import XCTest
@testable import SimulationCore

/// Status slots on the Cave Run player: countdown, burning and poisoned damage,
/// where ticking stops, and their part in the session digest.
final class PlayerStatusTests: XCTestCase {

    // MARK: - Fixtures

    private let fullHealth = CaveRun.baseMaxHealth * 1000

    /// Builds a playable `CaveRun` over a hand-placed floor (no creatures, no
    /// hazards), with the character standing on it.
    private func makeRun(floorY: Int = -2) throws -> CaveRun {
        let seed: UInt64 = DailyWorld.seed
        let world = CaveWorldGenerator(seed: seed, width: 128, height: 64).generate()
        var simulation = Simulation(seed: seed)
        for x in -30...30 {
            try simulation.enqueue(.init(tick: 1, position: .init(x: x, y: floorY), material: .solid))
        }
        try simulation.advance()
        return CaveRun(
            seed: seed, size: CaveWorldSize(width: 128, height: 64),
            world: world, character: FixtureCharacter(position: .init(x: 0, y: floorY + 1)),
            outcome: .playing, simulation: simulation, fallLimit: -1_000
        )
    }

    private func burning(ticks: Int, potency: Int, source: StatusSource = .spell) -> StatusEffect {
        StatusEffect(status: .burning, remainingTicks: ticks, source: source, potency: potency)
    }

    private func poisoned(ticks: Int, potency: Int) -> StatusEffect {
        StatusEffect(status: .poisoned, remainingTicks: ticks, source: .contact, potency: potency)
    }

    private func wet(ticks: Int) -> StatusEffect {
        StatusEffect(status: .wet, remainingTicks: ticks, source: .materialWater, potency: 0)
    }

    private func advance(_ run: inout CaveRun, ticks: Int = 1) throws {
        for _ in 0..<ticks {
            try run.advance(horizontal: 0, jump: false)
        }
    }

    // MARK: - Slots

    func testNewRunHasNoPlayerStatuses() throws {
        XCTAssertEqual(try CaveRun(seed: DailyWorld.seed, width: 128, height: 64).playerStatuses.count, 0)
        XCTAssertEqual(try makeRun().playerStatuses.count, 0)
    }

    func testStatusCountsDownAndExpiresAfterExactlyNTicks() throws {
        var run = try makeRun()
        XCTAssertTrue(run.applyPlayerStatus(wet(ticks: 5)))

        for tick in 1...4 {
            try advance(&run)
            XCTAssertEqual(run.playerStatuses[.wet]?.remainingTicks, 5 - tick)
        }
        try advance(&run)
        XCTAssertNil(run.playerStatuses[.wet])
        try advance(&run)
        XCTAssertEqual(run.playerStatuses.count, 0)
    }

    func testReapplyKeepsMaxDurationAndPotency() throws {
        var run = try makeRun()
        run.applyPlayerStatus(burning(ticks: 10, potency: 5))
        run.applyPlayerStatus(burning(ticks: 4, potency: 9, source: .contact))
        XCTAssertEqual(run.playerStatuses[.burning], burning(ticks: 10, potency: 9))

        run.applyPlayerStatus(burning(ticks: 20, potency: 1, source: .materialFire))
        XCTAssertEqual(run.playerStatuses[.burning], burning(ticks: 20, potency: 9))
    }

    func testApplyRejectsInvalidEffects() throws {
        var run = try makeRun()
        let limit = Int(Int32.max)
        XCTAssertFalse(run.applyPlayerStatus(burning(ticks: 0, potency: 1)))
        XCTAssertFalse(run.applyPlayerStatus(burning(ticks: -1, potency: 1)))
        XCTAssertFalse(run.applyPlayerStatus(burning(ticks: limit + 1, potency: 1)))
        XCTAssertFalse(run.applyPlayerStatus(burning(ticks: 1, potency: -1)))
        XCTAssertFalse(run.applyPlayerStatus(burning(ticks: 1, potency: limit + 1)))
        XCTAssertEqual(run.playerStatuses.count, 0)

        XCTAssertTrue(run.applyPlayerStatus(burning(ticks: limit, potency: limit)))
        XCTAssertEqual(run.playerStatuses.count, 1)
    }

    // MARK: - Damage

    /// Applies `effects` for `ticks` ticks and checks the health lost on each one,
    /// and none afterwards.
    private func assertDamage(_ effects: [StatusEffect], ticks: Int, perTick: Int,
                              file: StaticString = #filePath, line: UInt = #line) throws {
        var run = try makeRun()
        for effect in effects {
            XCTAssertTrue(run.applyPlayerStatus(effect), file: file, line: line)
        }
        for tick in 1...ticks {
            try advance(&run)
            XCTAssertEqual(run.healthThousandths, fullHealth - perTick * tick, "tick \(tick)", file: file, line: line)
        }
        XCTAssertEqual(run.playerStatuses.count, 0, file: file, line: line)
        try advance(&run, ticks: 10)
        XCTAssertEqual(run.healthThousandths, fullHealth - perTick * ticks, file: file, line: line)
    }

    func testBurningPotencyFiveCosts83PerTickForNTicks() throws {
        try assertDamage([burning(ticks: 90, potency: 5)], ticks: 90, perTick: 83)
    }

    func testPoisonedPotencyThreeCosts50PerTickForNTicks() throws {
        try assertDamage([poisoned(ticks: 90, potency: 3)], ticks: 90, perTick: 50)
    }

    func testBurningAndPoisonedTogetherCost133PerTick() throws {
        try assertDamage([burning(ticks: 90, potency: 5), poisoned(ticks: 90, potency: 3)], ticks: 90, perTick: 133)
    }

    func testBurningNeverRefreshesItselfOrAddsStatuses() throws {
        var run = try makeRun()
        run.applyPlayerStatus(burning(ticks: 30, potency: 5))
        for tick in 1..<30 {
            try advance(&run)
            XCTAssertEqual(run.playerStatuses.count, 1)
            XCTAssertEqual(run.playerStatuses[.burning]?.remainingTicks, 30 - tick)
        }
        try advance(&run)
        XCTAssertEqual(run.playerStatuses.count, 0)
    }

    func testCreatureStatusTickUnchanged() throws {
        var creature = Creature(id: 1, kind: .crawler, position: .init(x: 0, y: 0))
        creature.statuses.apply(burning(ticks: 2, potency: 0))
        creature.statuses.apply(poisoned(ticks: 1, potency: 2))
        creature.statuses.apply(wet(ticks: 1))
        let scan = Creature.MaterialScan(inWater: false, inIce: false)

        let first = creature.tickStatuses(materialScan: scan)
        XCTAssertEqual(first.periodicDamageByType, [.fire: 0, .poison: 2])
        XCTAssertEqual(creature.statuses.count, 1)
        XCTAssertEqual(creature.statuses[.burning]?.remainingTicks, 1)

        let second = creature.tickStatuses(materialScan: scan)
        XCTAssertEqual(second.periodicDamageByType, [.fire: 0])
        XCTAssertEqual(creature.statuses.count, 0)
    }

    func testBurningDeathRecordsFire() throws {
        var run = try makeRun()
        run.testSetHealth(1)
        run.applyPlayerStatus(burning(ticks: 10, potency: 60))
        try advance(&run)
        XCTAssertEqual(run.outcome, .died)
        XCTAssertEqual(run.causeOfDeath, .fire)
    }

    func testPoisonDeathRecordsPoison() throws {
        var run = try makeRun()
        run.testSetHealth(1)
        run.applyPlayerStatus(poisoned(ticks: 10, potency: 60))
        try advance(&run)
        XCTAssertEqual(run.outcome, .died)
        XCTAssertEqual(run.causeOfDeath, .poison)
    }

    func testFireImmunityZeroesBurningButCountsDown() throws {
        var run = try makeRun()
        run.character.perkFireImmunity = true
        run.applyPlayerStatus(burning(ticks: 5, potency: 60))
        try advance(&run, ticks: 3)
        XCTAssertEqual(run.healthThousandths, fullHealth)
        XCTAssertEqual(run.playerStatuses[.burning]?.remainingTicks, 2)

        run.applyPlayerStatus(poisoned(ticks: 1, potency: 3))
        try advance(&run, ticks: 2)
        XCTAssertEqual(run.healthThousandths, fullHealth - 50)
        XCTAssertEqual(run.playerStatuses.count, 0)
    }

    func testDamageCauseDisplayNames() {
        XCTAssertEqual(CaveRun.DamageCause.fire.displayName, "fire")
        XCTAssertEqual(CaveRun.DamageCause.poison.displayName, "poison")
    }

    // MARK: - Where ticking stops

    func testNoTickAfterDeath() throws {
        var run = try makeRun()
        run.testSetHealth(1)
        run.applyPlayerStatus(burning(ticks: 100, potency: 60))
        try advance(&run)
        XCTAssertEqual(run.outcome, .died)
        let statuses = run.playerStatuses

        XCTAssertFalse(run.applyPlayerStatus(poisoned(ticks: 10, potency: 1)))
        try advance(&run, ticks: 5)
        XCTAssertEqual(run.playerStatuses, statuses)
        XCTAssertEqual(run.causeOfDeath, .fire)
    }

    func testDeathEarlierInTheTickLeavesStatusesUnticked() throws {
        var run = try makeRun()
        // Two rows: one row of lava deals less than the 1 HP left.
        for row in 1...2 {
            for offset in 0..<FixtureCharacter.width {
                try run.paint(.lava, at: CellPosition(x: offset, y: run.character.position.y + row))
            }
        }
        run.testSetHealth(1)
        run.applyPlayerStatus(poisoned(ticks: 10, potency: 60))
        let statuses = run.playerStatuses

        try advance(&run)
        XCTAssertEqual(run.outcome, .died)
        XCTAssertEqual(run.causeOfDeath, .lava)
        XCTAssertEqual(run.playerStatuses, statuses)
    }

    func testNoTickWhileLevelCompleteLatched() throws {
        var run = try makeRun()
        run.applyPlayerStatus(burning(ticks: 10, potency: 5))
        XCTAssertTrue(run.requestLevelComplete())
        let statuses = run.playerStatuses

        XCTAssertFalse(run.applyPlayerStatus(poisoned(ticks: 10, potency: 1)))
        try advance(&run, ticks: 5)
        XCTAssertEqual(run.playerStatuses, statuses)
        XCTAssertEqual(run.healthThousandths, fullHealth)
    }

    func testNoTickInSanctuary() throws {
        var cave = try makeRun()
        XCTAssertTrue(cave.requestLevelComplete())
        var sanctuary = try XCTUnwrap(cave.nextLevel(unlockedSpellIds: []))
        XCTAssertNotEqual(sanctuary.sanctuaryState, .notInSanctuary)

        XCTAssertFalse(sanctuary.applyPlayerStatus(burning(ticks: 10, potency: 5)))
        XCTAssertEqual(sanctuary.playerStatuses.count, 0)
        sanctuary.playerStatuses.apply(burning(ticks: 10, potency: 5))
        try advance(&sanctuary, ticks: 5)
        XCTAssertEqual(sanctuary.playerStatuses[.burning]?.remainingTicks, 10)
        XCTAssertEqual(sanctuary.healthThousandths, fullHealth)
    }

    func testSanctuaryEntryClearsStatuses() throws {
        var cave = try makeRun()
        cave.applyPlayerStatus(burning(ticks: 100, potency: 5))
        XCTAssertTrue(cave.requestLevelComplete())
        let sanctuary = try XCTUnwrap(cave.nextLevel(unlockedSpellIds: []))
        XCTAssertEqual(sanctuary.playerStatuses.count, 0)
        XCTAssertEqual(cave.playerStatuses.count, 0)
    }

    func testNoSanctuaryNextLevelStartsEmpty() throws {
        var cave = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64, modifiers: .noSanctuary)
        XCTAssertTrue(cave.applyPlayerStatus(burning(ticks: 100, potency: 5)))
        XCTAssertTrue(cave.requestLevelComplete())
        let next = try XCTUnwrap(cave.nextLevel(unlockedSpellIds: []))
        XCTAssertEqual(next.level, 2)
        XCTAssertEqual(next.playerStatuses.count, 0)
    }

    func testDeathBeatsLevelCompletionSameTick() throws {
        let bandY = try makeRun().exitBandY
        var control = try makeRun(floorY: bandY - 1)
        var dying = control
        try advance(&control)
        XCTAssertTrue(control.isLevelComplete)

        dying.testSetHealth(1)
        dying.applyPlayerStatus(burning(ticks: 10, potency: 60))
        try advance(&dying)
        XCTAssertEqual(dying.outcome, .died)
        XCTAssertEqual(dying.causeOfDeath, .fire)
        XCTAssertFalse(dying.isLevelComplete)
    }

    // MARK: - Digest

    func testSameApplicationsGiveSameDigestEveryTick() throws {
        var first = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        var second = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        for tick in 0..<120 {
            if tick == 0 {
                XCTAssertTrue(first.applyPlayerStatus(burning(ticks: 60, potency: 2)))
                XCTAssertTrue(second.applyPlayerStatus(burning(ticks: 60, potency: 2)))
            }
            if tick == 30 {
                XCTAssertTrue(first.applyPlayerStatus(poisoned(ticks: 60, potency: 1)))
                XCTAssertTrue(second.applyPlayerStatus(poisoned(ticks: 60, potency: 1)))
            }
            try advance(&first)
            try advance(&second)
            XCTAssertEqual(first.sessionDigest, second.sessionDigest, "tick \(tick)")
        }
    }

    func testDigestDiffersByTicksPotencySourcePresence() throws {
        let base = try makeRun()
        func digest(_ effect: StatusEffect) -> UInt64 {
            var run = base
            XCTAssertTrue(run.applyPlayerStatus(effect))
            return run.sessionDigest
        }
        let digests = [
            base.sessionDigest,
            digest(burning(ticks: 10, potency: 5)),
            digest(burning(ticks: 11, potency: 5)),
            digest(burning(ticks: 10, potency: 6)),
            digest(burning(ticks: 10, potency: 5, source: .contact)),
            digest(poisoned(ticks: 10, potency: 5)),
        ]
        XCTAssertEqual(Set(digests).count, digests.count)
    }

    func testExpiredZeroPotencyStatusLeavesDigestUnchanged() throws {
        var control = try makeRun()
        var statused = control
        statused.applyPlayerStatus(burning(ticks: 3, potency: 0))
        XCTAssertNotEqual(statused.sessionDigest, control.sessionDigest)

        try advance(&control, ticks: 3)
        try advance(&statused, ticks: 3)
        XCTAssertEqual(statused.playerStatuses.count, 0)
        XCTAssertEqual(statused.sessionDigest, control.sessionDigest)
    }
}
