/// Player, flask and spell-hit audio events emitted by `CaveRun`: how many per
/// tick, when they are silent, and that playback never changes the simulation.
@testable import SimulationCore
import XCTest

final class PlayerAudioEventTests: XCTestCase {

    // MARK: - Helpers

    /// Player body spans x 50...54, y 5...13 on a solid floor at y = 4, above the
    /// exit band so repeated ticks do not complete the level.
    private let playerPosition = CellPosition(x: 50, y: 5)
    /// Top of a one-cell-wide water column within flask reach, right of the body.
    private let shaftTop = CellPosition(x: 55, y: 12)
    /// Empty cell in the air within flask reach, left of the body.
    private let pourTarget = CellPosition(x: 49, y: 11)

    /// `shafts` are the x positions of walled water columns spanning y 6...12.
    private func makeRun(extra: [CellPosition: Material] = [:], shafts: [Int] = []) throws -> CaveRun {
        var cells: [CellPosition: Material] = [:]
        for x in 0..<64 {
            cells[CellPosition(x: x, y: 4)] = .solid
        }
        for x in shafts {
            for y in 5...shaftTop.y {
                cells[CellPosition(x: x - 1, y: y)] = .solid
                cells[CellPosition(x: x + 1, y: y)] = .solid
                cells[CellPosition(x: x, y: y)] = y == 5 ? .solid : .water
            }
        }
        cells.merge(extra) { _, new in new }
        return try CaveRun.authored(seed: 7, width: 64, height: 32, cells: cells,
                                    playerPosition: playerPosition)
    }

    private func attach(to run: inout CaveRun) -> MockAudioPlayback {
        let mock = MockAudioPlayback()
        run.setAudioPlayback(mock)
        mock.reset()
        return mock
    }

    private var lavaFloor: [CellPosition: Material] {
        Dictionary(uniqueKeysWithValues: (44...60).map { (CellPosition(x: $0, y: 5), Material.lava) })
    }

    private func playerEvents(_ mock: MockAudioPlayback) -> [AudioEvent] {
        mock.recordedCalls().filter {
            switch $0 {
            case .playerHurt, .playerDeath, .goldPickup: return true
            default: return false
            }
        }
    }

    private func flaskEvents(_ mock: MockAudioPlayback) -> [AudioEvent] {
        mock.recordedCalls().filter {
            switch $0 {
            case .flaskCollect, .flaskPour, .flaskThrow: return true
            default: return false
            }
        }
    }

    private func spellHits(_ mock: MockAudioPlayback) -> [CellPosition] {
        mock.recordedCalls().compactMap {
            if case .spellHit(let position, _) = $0 { return position }
            return nil
        }
    }

    // MARK: - Hurt and death

    func testNonLethalHitEmitsOneHurtWithTickDamage() throws {
        var run = try makeRun(extra: lavaFloor)
        run.healthThousandths = 99_500
        let mock = attach(to: &run)
        let healthBefore = run.health

        try run.advance(horizontal: 0, jump: false)

        XCTAssertLessThan(run.health, healthBefore)
        XCTAssertEqual(playerEvents(mock), [.playerHurt(position: run.character.cameraCenter,
                                                        damage: healthBefore - run.health,
                                                        tick: run.currentTick)])
    }

    func testTwoHitsInOneTickEmitOneHurtWithSummedDamage() throws {
        var run = try makeRun()
        let mock = attach(to: &run)

        run.damagePlayer(thousandths: 10_000, cause: .contact)
        run.damagePlayer(thousandths: 15_000, cause: .explosion)
        XCTAssertEqual(playerEvents(mock), [], "hurt waits for the end of the tick")
        run.flushPlayerAudio()
        run.flushPlayerAudio()

        XCTAssertEqual(playerEvents(mock), [.playerHurt(position: run.character.cameraCenter,
                                                        damage: 25, tick: run.currentTick)])
    }

    func testNoHurtWhileShownHealthIsUnchanged() throws {
        var run = try makeRun()
        let mock = attach(to: &run)
        run.healthThousandths = 99_999

        // 99.999 down to 99.001 still shows 100.
        run.damagePlayer(thousandths: 998, cause: .contact)
        run.flushPlayerAudio()
        XCTAssertEqual(playerEvents(mock), [])

        run.damagePlayer(thousandths: 1, cause: .contact)
        run.flushPlayerAudio()
        XCTAssertEqual(playerEvents(mock), [.playerHurt(position: run.character.cameraCenter,
                                                        damage: 1, tick: run.currentTick)])
    }

    func testHurtSpacing() throws {
        var run = try makeRun()
        let mock = attach(to: &run)
        let start = run.currentTick

        for _ in 0..<41 {
            run.damagePlayer(thousandths: 1_000, cause: .contact)
            try run.advance(horizontal: 0, jump: false)
        }

        let hurtTicks = playerEvents(mock).compactMap { event -> UInt64? in
            guard case .playerHurt(_, _, let tick) = event else { return nil }
            return tick
        }
        XCTAssertEqual(hurtTicks, [start + 1, start + 21, start + 41])
    }

    func testLethalHitEmitsDeathAndNoHurt() throws {
        var run = try makeRun(extra: lavaFloor)
        run.healthThousandths = 500
        let mock = attach(to: &run)

        try run.advance(horizontal: 0, jump: false)

        XCTAssertEqual(run.outcome, .died)
        XCTAssertEqual(playerEvents(mock), [.playerDeath(position: run.character.cameraCenter,
                                                         tick: run.currentTick)])
    }

    func testHurtThenFallLimitDeathEmitsOnlyDeath() throws {
        var run = try makeRun()
        let mock = attach(to: &run)

        run.damagePlayer(thousandths: 10_000, cause: .contact)
        run.killPlayer(cause: .fellBelowLimit)
        run.flushPlayerAudio()

        XCTAssertEqual(playerEvents(mock), [.playerDeath(position: run.character.cameraCenter,
                                                         tick: run.currentTick)])
        XCTAssertEqual(run.causeOfDeath, .fellBelowLimit)
    }

    /// A run whose fall limit is above the player, so the first tick breaches it.
    private func makeFallingRun() throws -> CaveRun {
        let base = try makeRun()
        return CaveRun(seed: base.seed, size: base.size, world: base.world, character: base.character,
                       outcome: .playing, simulation: base.simulation, fallLimit: 100)
    }

    func testFallLimitBreachEmitsOneDeath() throws {
        var run = try makeFallingRun()
        let mock = attach(to: &run)

        try run.advance(horizontal: 0, jump: false)

        XCTAssertEqual(run.causeOfDeath, .fellBelowLimit)
        XCTAssertEqual(playerEvents(mock), [.playerDeath(position: run.character.cameraCenter,
                                                         tick: run.currentTick)])
    }

    func testDeadRunEmitsNoFurtherDeath() throws {
        var run = try makeFallingRun()
        try run.advance(horizontal: 0, jump: false)
        let mock = attach(to: &run)

        try run.advance(horizontal: 0, jump: false)
        run.killPlayer(cause: .contact)

        XCTAssertEqual(playerEvents(mock), [])
    }

    // MARK: - Gold

    func testGoldCellsAndGoldLootInOneTickEmitOneGoldPickupWithTotal() throws {
        var run = try makeRun(extra: [CellPosition(x: 49, y: 5): .gold, CellPosition(x: 55, y: 5): .gold])
        run.testAppendPickup(.gold(amount: 7), at: CellPosition(x: 55, y: 6))
        let mock = attach(to: &run)
        let goldBefore = run.runGold

        try run.advance(horizontal: 0, jump: false)

        XCTAssertEqual(run.runGold - goldBefore, 9)
        XCTAssertEqual(playerEvents(mock), [.goldPickup(position: run.character.cameraCenter,
                                                        cells: 9, tick: run.currentTick)])
    }

    func testTickWithoutGoldEmitsNone() throws {
        var run = try makeRun()
        let mock = attach(to: &run)

        try run.advance(horizontal: 0, jump: false)

        XCTAssertEqual(playerEvents(mock), [])
    }

    func testFlaskLootPickupIsSilent() throws {
        var run = try makeRun()
        run.testAppendPickup(.flask(FlaskFill(material: .water, cells: 5)), at: CellPosition(x: 55, y: 5))
        let mock = attach(to: &run)

        try run.advance(horizontal: 0, jump: false)

        XCTAssertEqual(run.flask.totalCells, 5)
        XCTAssertEqual(playerEvents(mock), [])
        XCTAssertEqual(flaskEvents(mock), [])
    }

    // MARK: - Flask

    func testHeldCollectPlaysAtMostEverySixTicksAndStillCollects() throws {
        var run = try makeRun(shafts: [49, 55])
        let mock = attach(to: &run)
        let start = run.currentTick
        // A fresh top-of-column cell for each of the 13 ticks.
        let targets = (0..<13).map {
            CellPosition(x: $0 < 7 ? 55 : 49, y: shaftTop.y - $0 % 7)
        }

        for (tick, target) in targets.enumerated() {
            XCTAssertTrue(run.collectFluid(at: target), "tick \(tick) has water in reach")
            try run.testAdvanceSimulation()
        }

        XCTAssertEqual(run.flask.totalCells, 13)
        XCTAssertEqual(flaskEvents(mock), [0, 6, 12].map {
            .flaskCollect(position: targets[$0], material: .water, tick: start + UInt64($0))
        })
    }

    func testTwoCollectsInOneTickPlayOnce() throws {
        var run = try makeRun(shafts: [55])
        let mock = attach(to: &run)

        XCTAssertTrue(run.collectFluid(at: shaftTop))
        XCTAssertTrue(run.collectFluid(at: CellPosition(x: shaftTop.x, y: shaftTop.y - 1)))

        XCTAssertEqual(flaskEvents(mock).count, 1)
    }

    func testHeldPourPlaysAtMostEverySixTicksAndStillPours() throws {
        var run = try makeRun()
        XCTAssertEqual(run.flask.collect(material: .water, cells: 16), 16)
        let mock = attach(to: &run)
        let start = run.currentTick
        // Rising targets: poured water only falls, so each one is still empty.
        let targets = (0..<13).map {
            CellPosition(x: $0 % 2 == 0 ? 49 : 55, y: 6 + $0 / 2)
        }

        for (tick, target) in targets.enumerated() {
            XCTAssertTrue(run.pourFluid(at: target), "tick \(tick) has an empty target")
            try run.testAdvanceSimulation()
        }

        XCTAssertEqual(run.flask.totalCells, 3)
        XCTAssertEqual(flaskEvents(mock), [0, 6, 12].map {
            .flaskPour(position: targets[$0], material: .water, tick: start + UInt64($0))
        })
    }

    func testTwoPoursInOneTickPlayOnce() throws {
        var run = try makeRun()
        XCTAssertEqual(run.flask.collect(material: .water, cells: 2), 2)
        let mock = attach(to: &run)

        XCTAssertTrue(run.pourFluid(at: pourTarget))
        XCTAssertTrue(run.pourFluid(at: CellPosition(x: pourTarget.x, y: pourTarget.y - 1)))

        XCTAssertEqual(flaskEvents(mock).count, 1)
    }

    func testCollectAndPourThrottleIndependently() throws {
        var run = try makeRun(shafts: [55])
        let mock = attach(to: &run)

        XCTAssertTrue(run.collectFluid(at: shaftTop))
        XCTAssertTrue(run.pourFluid(at: pourTarget))

        XCTAssertEqual(flaskEvents(mock), [
            .flaskCollect(position: shaftTop, material: .water, tick: run.currentTick),
            .flaskPour(position: pourTarget, material: .water, tick: run.currentTick),
        ])
    }

    func testThrowEmitsOnSuccessOnly() throws {
        var run = try makeRun()
        let mock = attach(to: &run)

        XCTAssertFalse(run.throwFlask(at: pourTarget))
        XCTAssertEqual(flaskEvents(mock), [])

        XCTAssertEqual(run.flask.collect(material: .water, cells: 2), 2)
        XCTAssertTrue(run.throwFlask(at: pourTarget))
        XCTAssertEqual(flaskEvents(mock), [.flaskThrow(impact: pourTarget, tick: run.currentTick)])
    }

    func testFailedCollectEmitsNothing() throws {
        var run = try makeRun()
        let mock = attach(to: &run)

        XCTAssertFalse(run.collectFluid(at: pourTarget))

        XCTAssertEqual(flaskEvents(mock), [])
    }

    // MARK: - Spell hits

    private func spawn(_ kind: Creature.Kind, x: Int, in run: inout CaveRun) throws -> CellPosition {
        let id = try XCTUnwrap(run.addCreature(kind: kind, at: CellPosition(x: x, y: 5)))
        return try XCTUnwrap(run.creatures.first { $0.id == id }).position
    }

    private func hit(_ cells: [CellPosition], type: DamageType = .fire, bonus: Int = 0, in run: inout CaveRun) {
        let paths: [(projectileId: UInt64, cells: [CellPosition], damageType: DamageType, damageBonus: Int, owner: ProjectileOwner)] = cells.enumerated().map {
            (projectileId: UInt64($0.offset + 1), cells: [$0.element], damageType: type, damageBonus: bonus, owner: ProjectileOwner.player)
        }
        run.testInjectDamage(projectilePaths: paths, explosions: [])
        run.advanceCreatures()
    }

    func testProjectileDamageEmitsOneSpellHitPerCreaturePerTick() throws {
        var run = try makeRun()
        let first = try spawn(.crawler, x: 10, in: &run)
        let second = try spawn(.crawler, x: 30, in: &run)
        let mock = attach(to: &run)

        hit([first, first, second], in: &run)

        XCTAssertEqual(spellHits(mock).count, 2)
    }

    func testKillingProjectileHitEmitsSpellHit() throws {
        var run = try makeRun()
        let target = try spawn(.crawler, x: 10, in: &run)
        let mock = attach(to: &run)

        hit([target], bonus: 999, in: &run)

        XCTAssertFalse(run.creatures[0].alive)
        XCTAssertEqual(spellHits(mock).count, 1)
    }

    func testExplosionEmitsNoSpellHit() throws {
        var run = try makeRun()
        let target = try spawn(.crawler, x: 10, in: &run)
        let healthBefore = run.creatures[0].health
        let mock = attach(to: &run)

        run.testInjectDamage(projectilePaths: [],
                             explosions: [ExplosionDamageEvent(center: target, power: 5, radius: 3,
                                                               tick: run.currentTick, damageType: .explosive)])
        run.advanceCreatures()

        XCTAssertLessThan(run.creatures[0].health, healthBefore)
        XCTAssertEqual(spellHits(mock), [])
    }

    func testImmuneCreatureEmitsNoSpellHit() throws {
        var run = try makeRun()
        let target = try spawn(.crystalstalker, x: 10, in: &run)
        let mock = attach(to: &run)

        hit([target], type: .poison, in: &run)

        XCTAssertEqual(spellHits(mock), [])
    }

    // MARK: - Determinism

    func testAudioPlaybackDoesNotChangeDigestsOrSaveBytes() throws {
        var heard = try makeRun(shafts: [55])
        var silent = try makeRun(shafts: [55])
        let mock = attach(to: &heard)
        let blueprint = try XCTUnwrap(RecipeRegistry.blueprintById.values.min { $0.id < $1.id })

        func script(_ run: inout CaveRun, step: Int) throws {
            switch step {
            case 0:
                XCTAssertTrue(run.collectFluid(at: shaftTop))
                XCTAssertTrue(run.collectFluid(at: CellPosition(x: shaftTop.x, y: shaftTop.y - 1)))
            case 1: XCTAssertTrue(run.pourFluid(at: pourTarget))
            case 2: XCTAssertTrue(run.throwFlask(at: CellPosition(x: 40, y: 9)))
            case 3: try run.castSpell(blueprint: blueprint, target: CellPosition(x: 10, y: 9))
            case 4: run.testAppendPickup(.gold(amount: 4), at: CellPosition(x: 49, y: 5))
            case 5: run.damagePlayer(thousandths: 10_000, cause: .contact)
            default: break
            }
        }

        for step in 0..<12 {
            try script(&heard, step: step)
            try script(&silent, step: step)
            try heard.advance(horizontal: 0, jump: false)
            try silent.advance(horizontal: 0, jump: false)
            XCTAssertEqual(heard.simulation.snapshot.digest, silent.simulation.snapshot.digest, "step \(step)")
            XCTAssertEqual(heard.sessionDigest, silent.sessionDigest, "step \(step)")
        }

        XCTAssertEqual(try SaveCodec().encodeRun(heard), try SaveCodec().encodeRun(silent))
        XCTAssertEqual(flaskEvents(mock).count, 3)
        XCTAssertEqual(playerEvents(mock).count, 2, "one gold pickup and one hurt")
    }
}
