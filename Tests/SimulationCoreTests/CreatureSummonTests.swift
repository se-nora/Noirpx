/// The summoner's timed calls: the cadence, the placement ring, the forfeits,
/// the minion's lifetime, determinism, the save round trip and the streamed
/// population.
@testable import SimulationCore
import WorldTestSupport
import XCTest

final class CreatureSummonTests: XCTestCase {
    /// The floor's top row is y 10, so a creature standing on it has y 11.
    private static let groundY = 11
    private static let summonerX = 40

    private struct Call: Equatable {
        let tick: Int
        let id: UInt64
        let position: CellPosition
    }

    /// A flat stone floor over y 0...10 across 192 cells, plus `extra` cells.
    private func makeRun(extra: [CellPosition: Material] = [:]) throws -> CaveRun {
        var cells = extra
        for x in 0..<192 {
            for y in 0...10 {
                cells[CellPosition(x: x, y: y)] = .solid
            }
        }
        return try CaveRun.authored(seed: 5, width: 192, height: 48, cells: cells,
                                    playerPosition: CellPosition(x: 180, y: Self.groundY))
    }

    /// Adds a summoner near the left wall, outside its detection range of the
    /// player, and returns its id.
    private func addSummoner(to run: inout CaveRun) throws -> UInt64 {
        try XCTUnwrap(run.addCreature(kind: .summoner,
                                      at: CellPosition(x: Self.summonerX, y: Self.groundY)))
    }

    private func advance(_ run: inout CaveRun, ticks: Int) throws {
        for _ in 0..<ticks {
            try run.advance(horizontal: 0, jump: false)
        }
    }

    private func minions(_ run: CaveRun) -> [Creature] {
        run.creatures.filter { $0.kind == .minion }
    }

    private func summoner(_ run: CaveRun) throws -> Creature {
        try XCTUnwrap(run.creatures.first { $0.kind == .summoner })
    }

    /// Steps `run` for `ticks` ticks and returns every minion at the tick it
    /// first appears, counting ticks from `firstTick`.
    private func calls(_ run: inout CaveRun, ticks: Int, firstTick: Int = 1) throws -> [Call] {
        var known = Set(minions(run).map(\.id))
        var calls: [Call] = []
        for tick in firstTick..<(firstTick + ticks) {
            try run.advance(horizontal: 0, jump: false)
            for minion in minions(run) where known.insert(minion.id).inserted {
                calls.append(Call(tick: tick, id: minion.id, position: minion.position))
            }
        }
        return calls
    }

    private func cell(_ base: CellPosition, _ dx: Int, _ dy: Int) -> CellPosition {
        CellPosition(x: base.x + dx, y: base.y + dy)
    }

    // MARK: - Cadence

    func testFirstMinionAtTick180SecondAt360() throws {
        var run = try makeRun()
        _ = try addSummoner(to: &run)

        for tick in 1...360 {
            try run.advance(horizontal: 0, jump: false)
            XCTAssertEqual(minions(run).count, tick / 180, "tick \(tick)")
        }
    }

    // MARK: - Placement

    func testCalledMinionsStandClearAndSurviveTheirFirstAdvance() throws {
        var run = try makeRun()
        _ = try addSummoner(to: &run)
        try advance(&run, ticks: 180)

        let minion = try XCTUnwrap(minions(run).first)
        let caller = try summoner(run)
        for dx in 0..<minion.width {
            XCTAssertTrue(run.simulation.material(at: cell(minion.position, dx, -1)).blocksCharacter)
        }
        for body in minion.bodyCells {
            XCTAssertFalse(run.simulation.material(at: body).blocksCharacter)
            XCTAssertFalse(caller.bodyCells.contains(body))
            XCTAssertFalse(run.character.bodyCells.contains(body))
        }
        XCTAssertEqual(minion.phase, 0, "the minion has not acted on its spawn tick")
        XCTAssertEqual(minion.health, minion.maxHealth)

        try advance(&run, ticks: 1)
        XCTAssertEqual(minions(run).map(\.alive), [true])

        var lava = try makeRun()
        _ = try addSummoner(to: &lava)
        try advance(&lava, ticks: 179)
        let position = try summoner(lava).position
        for dx in 0..<species(for: .minion).width {
            try lava.testEnqueueMaterial(.lava, at: cell(position, 4 + dx, -1))
        }
        try advance(&lava, ticks: 1)
        XCTAssertEqual(minions(lava).map(\.position), [cell(position, -3, 0)])
    }

    func testBlockedFirstOffsetUsesTheNextValidOne() throws {
        var run = try makeRun()
        _ = try addSummoner(to: &run)
        try advance(&run, ticks: 179)
        let position = try summoner(run).position

        try run.testEnqueueMaterial(.solid, at: cell(position, 4, 0))
        try advance(&run, ticks: 1)

        XCTAssertEqual(try summoner(run).position, position)
        XCTAssertEqual(minions(run).map(\.position), [cell(position, -3, 0)])
    }

    func testNoValidOffsetForfeitsWithoutUsingAnId() throws {
        var walls: [CellPosition: Material] = [:]
        for y in Self.groundY...(Self.groundY + 3) {
            walls[CellPosition(x: Self.summonerX - 1, y: y)] = .solid
            walls[CellPosition(x: Self.summonerX + 4, y: y)] = .solid
        }
        var run = try makeRun(extra: walls)
        _ = try addSummoner(to: &run)
        let nextId = run.nextCreatureId

        try advance(&run, ticks: 180)
        XCTAssertTrue(try summoner(run).alive)
        XCTAssertEqual(try summoner(run).position, CellPosition(x: Self.summonerX, y: Self.groundY))
        XCTAssertTrue(minions(run).isEmpty)
        XCTAssertEqual(run.nextCreatureId, nextId)

        try advance(&run, ticks: 179)
        XCTAssertTrue(minions(run).isEmpty, "a lost attempt is not retried")
        for y in Self.groundY...(Self.groundY + 3) {
            try run.testEnqueueMaterial(.empty, at: CellPosition(x: Self.summonerX + 4, y: y))
        }
        try advance(&run, ticks: 1)
        XCTAssertEqual(minions(run).map(\.id), [nextId])
    }

    /// The floor under the body stays stone, so only the damaging cell in the
    /// body can reject the first offset.
    func testDamagingCellInTheBodyAboveSolidFloorRejectsTheOffset() throws {
        for hazard in [Material.lava, .acid, .fire] {
            var run = try makeRun()
            _ = try addSummoner(to: &run)
            try advance(&run, ticks: 179)
            let position = try summoner(run).position
            try run.testEnqueueMaterial(hazard, at: cell(position, 5, 0))
            try advance(&run, ticks: 1)

            var footprint: [Material] = []
            for dx in 4...6 {
                XCTAssertTrue(run.simulation.material(at: cell(position, dx, -1)).blocksCharacter, "\(hazard)")
                for dy in 0...1 {
                    footprint.append(run.simulation.material(at: cell(position, dx, dy)))
                }
            }
            XCTAssertTrue(footprint.contains(hazard), "\(hazard)")
            XCTAssertFalse(footprint.contains { $0.blocksCharacter }, "\(hazard)")
            XCTAssertEqual(minions(run).map(\.position), [cell(position, -3, 0)], "\(hazard)")
        }
    }

    func testStepDownOffsetIsUsedWhenTheFloorDrops() throws {
        var run = try makeRun()
        _ = try addSummoner(to: &run)
        try advance(&run, ticks: 179)
        let position = try summoner(run).position
        for dx in 4...6 {
            try run.testEnqueueMaterial(.empty, at: cell(position, dx, -1))
        }
        try advance(&run, ticks: 1)

        XCTAssertEqual(minions(run).map(\.position), [cell(position, 4, -1)])
    }

    func testStepUpOffsetOnTheLeftIsUsedWhenEarlierOnesAreBlocked() throws {
        var run = try makeRun()
        _ = try addSummoner(to: &run)
        try advance(&run, ticks: 179)
        let position = try summoner(run).position
        for dy in 0...3 {
            try run.testEnqueueMaterial(.solid, at: cell(position, 4, dy))
        }
        for dx in -3...(-1) {
            try run.testEnqueueMaterial(.solid, at: cell(position, dx, 0))
        }
        try advance(&run, ticks: 1)

        XCTAssertEqual(try summoner(run).position, position)
        XCTAssertEqual(minions(run).map(\.position), [cell(position, -3, 1)])
    }

    func testOffsetOutsideTheWorldIsSkipped() throws {
        var run = try makeRun()
        _ = try addSummoner(to: &run)
        try advance(&run, ticks: 179)
        // Against the right edge of the 192 cell world, away from the player.
        let edge = CellPosition(x: 188, y: Self.groundY)
        run.testMutateCreature(at: 0) { $0.position = edge }
        run.character = FixtureCharacter(position: CellPosition(x: 20, y: Self.groundY))
        try advance(&run, ticks: 1)

        XCTAssertEqual(try summoner(run).position, edge)
        XCTAssertEqual(minions(run).map(\.position), [cell(edge, -3, 0)])
    }

    // MARK: - Two summoners

    /// Both summoners call on tick 180 from positions set just before it.
    private func playSharedCall(secondAt second: Int, walls: [CellPosition: Material] = [:]) throws
        -> (run: CaveRun, nextId: UInt64) {
        var run = try makeRun(extra: walls)
        _ = try addSummoner(to: &run)
        XCTAssertNotNil(run.addCreature(kind: .summoner, at: CellPosition(x: second, y: Self.groundY)))
        try advance(&run, ticks: 179)
        run.testMutateCreature(at: 0) { $0.position = CellPosition(x: Self.summonerX, y: Self.groundY) }
        run.testMutateCreature(at: 1) { $0.position = CellPosition(x: second, y: Self.groundY) }
        let nextId = run.nextCreatureId
        try advance(&run, ticks: 1)
        return (run, nextId)
    }

    func testTwoSummonersCallInListOrder() throws {
        let both = try playSharedCall(secondAt: 60)

        XCTAssertEqual(minions(both.run).map(\.id), [both.nextId, both.nextId + 1])
        XCTAssertEqual(minions(both.run).map(\.position),
                       [CellPosition(x: 44, y: Self.groundY), CellPosition(x: 64, y: Self.groundY)])
    }

    /// The second summoner's only open ground is the spot the first one fills.
    func testSecondSummonerDoesNotOverlapTheFirstsMinion() throws {
        var wall: [CellPosition: Material] = [:]
        for y in Self.groundY...(Self.groundY + 3) {
            wall[CellPosition(x: 51, y: y)] = .solid
        }
        let shared = try playSharedCall(secondAt: 47, walls: wall)

        XCTAssertEqual(shared.run.creatures.filter { $0.kind == .summoner && $0.alive }.count, 2)
        XCTAssertEqual(minions(shared.run).map(\.id), [shared.nextId])
        XCTAssertEqual(minions(shared.run).map(\.position), [CellPosition(x: 44, y: Self.groundY)])
        XCTAssertEqual(shared.run.nextCreatureId, shared.nextId + 1)
    }

    // MARK: - Forfeits

    func testFullCapForfeitsUntilTheNextBoundary() throws {
        var run = try makeRun()
        _ = try addSummoner(to: &run)
        var fillers: [UInt64] = []
        for index in 0..<(run.maxAliveCreatures - 1) {
            fillers.append(try XCTUnwrap(run.addCreature(
                kind: .turretmoth, at: CellPosition(x: 84 + 5 * index, y: Self.groundY))))
        }

        try advance(&run, ticks: 180)
        XCTAssertEqual(run.creatures.filter(\.alive).count, run.maxAliveCreatures)
        XCTAssertTrue(try summoner(run).alive)
        XCTAssertTrue(minions(run).isEmpty)

        run.killCreature(id: try XCTUnwrap(fillers.last))
        for tick in 181...359 {
            try run.advance(horizontal: 0, jump: false)
            XCTAssertTrue(minions(run).isEmpty, "tick \(tick)")
        }
        try advance(&run, ticks: 1)
        XCTAssertEqual(minions(run).count, 1)
    }

    func testFrozenSummonerForfeitsUntilALaterBoundary() throws {
        var run = try makeRun()
        _ = try addSummoner(to: &run)
        try advance(&run, ticks: 170)
        run.testApplyStatusToCreature(at: 0, StatusEffect(status: .frozen, remainingTicks: 30,
                                                          source: .spell, potency: 0))

        try advance(&run, ticks: 10)
        XCTAssertNotNil(try summoner(run).statuses[.frozen])
        XCTAssertTrue(try summoner(run).alive)
        XCTAssertTrue(minions(run).isEmpty)

        for tick in 181...359 {
            try run.advance(horizontal: 0, jump: false)
            XCTAssertTrue(minions(run).isEmpty, "tick \(tick)")
        }
        try advance(&run, ticks: 1)
        XCTAssertEqual(minions(run).count, 1)
    }

    private enum DeathCause: CaseIterable {
        case poison, projectile, bite
    }

    func testSummonerDyingOnTheAttemptTickCallsNothing() throws {
        var killed = try makeRun()
        let id = try addSummoner(to: &killed)
        try advance(&killed, ticks: 100)
        killed.killCreature(id: id)
        try advance(&killed, ticks: 80)
        XCTAssertTrue(minions(killed).isEmpty)

        let healthAfterSurviving: [DeathCause: Int] = [.poison: 7, .projectile: 7, .bite: 2]
        for cause in DeathCause.allCases {
            let dead = try playAttemptTick(hurtBy: cause, health: 1)
            XCTAssertFalse(try summoner(dead.run).alive, "\(cause)")
            XCTAssertTrue(minions(dead.run).isEmpty, "\(cause)")
            XCTAssertEqual(dead.run.nextCreatureId, dead.nextId, "\(cause)")

            let survivor = try playAttemptTick(hurtBy: cause, health: 8)
            XCTAssertEqual(try summoner(survivor.run).health, healthAfterSurviving[cause], "\(cause)")
            XCTAssertEqual(minions(survivor.run).map(\.id), [survivor.nextId], "\(cause)")
        }
    }

    /// Runs 179 ticks, then plays tick 180 with the summoner at `health` and
    /// hurt by `cause`, returning the run and the id the next creature got
    /// before that tick.
    private func playAttemptTick(hurtBy cause: DeathCause, health: Int) throws
        -> (run: CaveRun, nextId: UInt64) {
        var run = try makeRun()
        _ = try addSummoner(to: &run)
        try advance(&run, ticks: 179)
        let caller = try summoner(run)
        XCTAssertTrue(caller.alive)
        run.testMutateCreature(at: 0) { $0.health = health }
        switch cause {
        case .poison:
            run.testApplyStatusToCreature(at: 0, StatusEffect(status: .poisoned, remainingTicks: 10,
                                                              source: .spell, potency: 1))
        case .projectile:
            break
        case .bite:
            XCTAssertNotNil(run.addCreature(kind: .broodmite, at: caller.position))
        }
        let nextId = run.nextCreatureId

        try run.testAdvanceSimulation()
        if cause == .projectile {
            let row = (caller.position.x - 2...caller.position.x + caller.width + 1).map {
                CellPosition(x: $0, y: caller.center.y)
            }
            run.testInjectDamage(projectilePaths: [(projectileId: 1, cells: row, damageType: .physical,
                                                    damageBonus: 0, owner: .player)],
                                 explosions: [])
        }
        run.advanceCreatures()
        return (run, nextId)
    }

    // MARK: - Lifetime

    /// A run whose walls hold the summoner and its minions out of detection
    /// range of the player.
    private func makePennedRun() throws -> CaveRun {
        var walls: [CellPosition: Material] = [:]
        for y in Self.groundY...(Self.groundY + 3) {
            for x in [20, 21, 70, 71] {
                walls[CellPosition(x: x, y: y)] = .solid
            }
        }
        return try makeRun(extra: walls)
    }

    private func creature(_ run: CaveRun, id: UInt64) throws -> Creature {
        try XCTUnwrap(run.creatures.first { $0.id == id })
    }

    private func mutate(_ run: inout CaveRun, id: UInt64, _ change: (inout Creature) -> Void) throws {
        run.testMutateCreature(at: try XCTUnwrap(run.creatures.firstIndex { $0.id == id }), change)
    }

    private struct Life: Equatable {
        let id: UInt64
        let calledTick: Int
        var expiredTick: Int?
    }

    /// Steps `run` for `ticks` ticks and returns when each minion appeared and
    /// when it was first dead, with the most minions alive at once.
    private func lives(_ run: inout CaveRun, ticks: Int) throws -> (lives: [Life], mostAlive: Int) {
        var lives: [Life] = []
        var mostAlive = 0
        for tick in 1...ticks {
            try run.advance(horizontal: 0, jump: false)
            for minion in minions(run) {
                if let index = lives.firstIndex(where: { $0.id == minion.id }) {
                    if !minion.alive, lives[index].expiredTick == nil {
                        lives[index].expiredTick = tick
                    }
                } else {
                    lives.append(Life(id: minion.id, calledTick: tick, expiredTick: nil))
                }
            }
            mostAlive = max(mostAlive, minions(run).filter(\.alive).count)
        }
        return (lives, mostAlive)
    }

    func testOnlyTheMinionHasALifetime() {
        for kind in Creature.Kind.allCases {
            XCTAssertEqual(species(for: kind).lifetimeTicks, kind == .minion ? 600 : nil, "\(kind)")
        }
    }

    func testCalledMinionExpires600TicksAfterItsCall() throws {
        var run = try makePennedRun()
        _ = try addSummoner(to: &run)
        try advance(&run, ticks: 180)
        let id = try XCTUnwrap(minions(run).first).id

        try advance(&run, ticks: 599)
        let before = try creature(run, id: id)
        XCTAssertTrue(before.alive, "tick 779")

        try advance(&run, ticks: 1)
        let after = try creature(run, id: id)
        XCTAssertFalse(after.alive, "tick 780")
        XCTAssertEqual(after.position, before.position, "it does not move on its last tick")
        XCTAssertTrue(try summoner(run).alive)
        XCTAssertEqual(run.outcome, .playing)
    }

    func testExpiringMinionDoesNotBite() throws {
        for (phase, bites) in [(598, true), (599, false)] {
            var run = try makeRun()
            let id = try XCTUnwrap(run.addCreature(kind: .minion, at: run.character.position))
            try mutate(&run, id: id) {
                $0.phase = phase
                $0.state = .chase
            }
            let health = run.health

            try advance(&run, ticks: 1)
            XCTAssertEqual(try creature(run, id: id).alive, bites, "phase \(phase)")
            XCTAssertEqual(run.health < health, bites, "phase \(phase)")
        }
    }

    func testMinionPastItsLifetimeDiesWithoutBiting() throws {
        var run = try makeRun()
        let id = try XCTUnwrap(run.addCreature(kind: .minion, at: run.character.position))
        try mutate(&run, id: id) {
            $0.phase = 700
            $0.state = .chase
        }
        let health = run.health
        let kills = run.runKills

        try advance(&run, ticks: 1)

        let minion = try creature(run, id: id)
        XCTAssertFalse(minion.alive)
        XCTAssertEqual(minion.phase, 600)
        XCTAssertEqual(run.health, health)
        XCTAssertEqual(run.runKills, kills)
    }

    func testFrozenMinionExpiresOnTheSameTick() throws {
        var run = try makePennedRun()
        _ = try addSummoner(to: &run)
        try advance(&run, ticks: 180)
        let id = try XCTUnwrap(minions(run).first).id
        try advance(&run, ticks: 120)
        run.testApplyStatusToCreature(at: try XCTUnwrap(run.creatures.firstIndex { $0.id == id }),
                                      StatusEffect(status: .frozen, remainingTicks: 100,
                                                   source: .spell, potency: 0))

        try advance(&run, ticks: 90)
        XCTAssertNotNil(try creature(run, id: id).statuses[.frozen])

        try advance(&run, ticks: 389)
        XCTAssertTrue(try creature(run, id: id).alive, "tick 779")
        try advance(&run, ticks: 1)
        XCTAssertFalse(try creature(run, id: id).alive, "tick 780")
    }

    func testOtherKindsDoNotDieOfAge() throws {
        var run = try makePennedRun()
        let summonerId = try addSummoner(to: &run)
        let crawlerId = try XCTUnwrap(run.addCreature(kind: .crawler,
                                                      at: CellPosition(x: 60, y: Self.groundY)))

        try advance(&run, ticks: 700)

        XCTAssertTrue(try creature(run, id: summonerId).alive)
        XCTAssertTrue(try creature(run, id: crawlerId).alive)
        XCTAssertEqual(run.outcome, .playing)
    }

    /// Plays one tick with a minion at each of `phases`, the ones listed in
    /// `shot` crossed by a lethal player shot. Each minion is handed a flask,
    /// because its species drops nothing that could show the loot filter.
    private func playMinionDeaths(phases: [Int], shot: Set<Int>) throws -> CaveRun {
        var run = try makeRun()
        var ids: [UInt64] = []
        for (index, phase) in phases.enumerated() {
            let id = try XCTUnwrap(run.addCreature(
                kind: .minion, at: CellPosition(x: 40 + 40 * index, y: Self.groundY)))
            try mutate(&run, id: id) {
                $0.phase = phase
                $0.carriedFlask = FlaskFill(material: .water, cells: 8)
            }
            ids.append(id)
        }

        try run.testAdvanceSimulation()
        let paths = try shot.sorted().map { index in
            let minion = try creature(run, id: ids[index])
            let row = (minion.position.x - 2...minion.position.x + minion.width + 1).map {
                CellPosition(x: $0, y: minion.center.y)
            }
            return (projectileId: UInt64(index + 1), cells: row, damageType: DamageType.physical,
                    damageBonus: 5, owner: ProjectileOwner.player)
        }
        run.testInjectDamage(projectilePaths: paths, explosions: [])
        run.advanceCreatures()
        return run
    }

    func testExpiryGivesNoKillCreditOrPickup() throws {
        let cases: [(phases: [Int], shot: Set<Int>, kills: Int)] = [
            ([599], [], 0),
            ([599], [0], 0),
            ([598], [0], 1),
            ([599, 0], [1], 1),
        ]
        for (phases, shot, kills) in cases {
            let run = try playMinionDeaths(phases: phases, shot: shot)
            let label = "phases \(phases), shot \(shot)"
            XCTAssertEqual(minions(run).map(\.alive), phases.map { _ in false }, label)
            XCTAssertEqual(run.runKills, kills, label)
            XCTAssertEqual(run.pickups.count, kills, "one flask per credited death, \(label)")
        }
    }

    func testExpiryFreesACapSlotForTheNextCall() throws {
        // The tick on which the minion dies of age; nil leaves it young.
        for expiryTick in [350, 360, nil] as [Int?] {
            let label = "expiry \(String(describing: expiryTick))"
            var run = try makeRun()
            _ = try addSummoner(to: &run)
            for index in 0..<(run.maxAliveCreatures - 2) {
                XCTAssertNotNil(run.addCreature(
                    kind: .turretmoth, at: CellPosition(x: 84 + 5 * index, y: Self.groundY)))
            }
            try advance(&run, ticks: 180)
            XCTAssertEqual(run.creatures.filter(\.alive).count, run.maxAliveCreatures, label)
            let id = try XCTUnwrap(minions(run).first).id
            if let expiryTick {
                // At the end of tick 180 + n the phase is n plus what is set
                // here, and it must be 599 the tick before the expiry.
                try mutate(&run, id: id) { $0.phase = 780 - expiryTick }
                try advance(&run, ticks: expiryTick - 181)
                XCTAssertTrue(try creature(run, id: id).alive, label)
                try advance(&run, ticks: 1)
                XCTAssertFalse(try creature(run, id: id).alive, label)
                try advance(&run, ticks: 360 - expiryTick)
            } else {
                try advance(&run, ticks: 180)
            }

            XCTAssertTrue(try summoner(run).alive, label)
            XCTAssertEqual(run.creatures.filter(\.alive).count, run.maxAliveCreatures, label)
            XCTAssertEqual(minions(run).filter(\.alive).count, 1, label)
            XCTAssertEqual(minions(run).count, expiryTick == nil ? 1 : 2, label)
        }
    }

    func testUndisturbedSummonerNeverHasMoreThanFourLivingMinions() throws {
        var run = try makePennedRun()
        _ = try addSummoner(to: &run)

        let played = try lives(&run, ticks: 1500)

        XCTAssertEqual(played.mostAlive, 4)
        XCTAssertTrue(try summoner(run).alive)
        XCTAssertEqual(run.outcome, .playing)
    }

    // MARK: - Determinism and saves

    func testTwoRunsExpireIdenticalMinions() throws {
        var first = try makePennedRun()
        var second = try makePennedRun()
        _ = try addSummoner(to: &first)
        _ = try addSummoner(to: &second)

        let firstLives = try lives(&first, ticks: 1000).lives
        let secondLives = try lives(&second, ticks: 1000).lives

        XCTAssertEqual(firstLives.prefix(2).map(\.expiredTick), [780, 960])
        XCTAssertEqual(firstLives, secondLives)
        XCTAssertEqual(first.sessionDigest, second.sessionDigest)
    }

    func testTwoRunsCallIdenticalMinions() throws {
        var first = try makeRun()
        var second = try makeRun()
        _ = try addSummoner(to: &first)
        _ = try addSummoner(to: &second)

        let firstCalls = try calls(&first, ticks: 360)
        let secondCalls = try calls(&second, ticks: 360)

        XCTAssertEqual(firstCalls.map(\.tick), [180, 360])
        XCTAssertEqual(firstCalls, secondCalls)
        XCTAssertEqual(first.sessionDigest, second.sessionDigest)
    }

    /// A generated, so restorable, run with a walled flat room painted into its
    /// corner, holding a summoner 100 ticks old; `divider` walls it off from the
    /// player's side of the room.
    private func paintedRun(divider: Bool = false) throws -> CaveRun {
        let base = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128)
        var run = CaveRun(seed: base.seed, size: base.size, world: base.world,
                          character: base.character,
                          outcome: .playing, simulation: base.simulation, fallLimit: base.fallLimit,
                          wands: base.wands, biomeName: base.biomeName)
        // A row a tick, under the per-tick command cap, from the top so nothing
        // falls into a painted row.
        for y in (0...55).reversed() {
            for x in 0...127 {
                let isDivider = divider && (65...66).contains(x) && y <= Self.groundY + 3
                let isWall = y <= 10 || y == 55 || x == 0 || x == 127 || isDivider
                try run.testEnqueueMaterial(isWall ? .solid : .empty, at: CellPosition(x: x, y: y))
            }
            try run.advance(horizontal: 0, jump: false)
        }
        // The character waited on the spawn pad: before the floor was painted,
        // the cave could drop it or burn it here.
        run.character = FixtureCharacter(position: CellPosition(x: 110, y: Self.groundY))
        XCTAssertNotNil(run.addCreature(kind: .summoner, at: CellPosition(x: 50, y: Self.groundY)))
        try advance(&run, ticks: 100)
        return run
    }

    /// `control` saved and loaded through the run codec, with `control`'s
    /// pathing reset to match the loaded run, which holds none.
    private func saveAndLoad(_ control: inout CaveRun) throws -> CaveRun {
        let runtimes = control.wands.indices.map {
            WandController(wand: control.wands[$0], manaPool: ManaPool(), seed: control.seed, wandIndex: $0)
                .saveRuntimeState()
        }
        let state = try XCTUnwrap(control.makeSaveState(wandRuntime: runtimes))
        let codec = SaveCodec()
        let loaded = try CaveRun.restore(from: try codec.decodeRun(try codec.encodeRun(state)))
        control.resetCreaturePathing()
        return loaded
    }

    func testSaveMidLifeKeepsTheExpiryTick() throws {
        var control = try paintedRun(divider: true)
        // The summoner is 480 ticks old, so its first minion is 300.
        try advance(&control, ticks: 380)
        let minion = try XCTUnwrap(minions(control).first)
        XCTAssertEqual(minion.phase, 300)
        var loaded = try saveAndLoad(&control)

        // From tick 480 to the end of tick 779, then tick 780.
        for (ticks, alive) in [(299, true), (1, false)] {
            try advance(&control, ticks: ticks)
            try advance(&loaded, ticks: ticks)
            XCTAssertEqual(try creature(control, id: minion.id).alive, alive, "control, \(ticks) ticks on")
            XCTAssertEqual(try creature(loaded, id: minion.id).alive, alive, "loaded, \(ticks) ticks on")
        }
        XCTAssertEqual(loaded.sessionDigest, control.sessionDigest)
    }

    func testSaveMidIntervalKeepsTheCadence() throws {
        var control = try paintedRun()
        var loaded = try saveAndLoad(&control)

        let controlCalls = try calls(&control, ticks: 280, firstTick: 101)
        let loadedCalls = try calls(&loaded, ticks: 280, firstTick: 101)

        XCTAssertEqual(controlCalls.map(\.tick), [180, 360])
        XCTAssertEqual(loadedCalls, controlCalls)
        XCTAssertEqual(loaded.sessionDigest, control.sessionDigest)
    }

    // MARK: - Streamed

    /// A streamed world with a walled empty room around `home`, so that no
    /// hazard of the cave reaches the creatures in it.
    private func roomWorld(home: CellPosition) throws -> StreamedWorld {
        var world = try StreamedWorld(seed: StreamedRunTests.seed)
        _ = try world.recenter(on: home)
        for y in (home.y - 4)...(home.y + 24) {
            for x in (home.x - 60)...(home.x + 60) {
                let isRoom = (home.y..<(home.y + 20)).contains(y) && abs(x - home.x) < 56
                try world.enqueue(SimulationCommand(tick: world.currentTick + 1, position: CellPosition(x: x, y: y),
                                                    material: isRoom ? .empty : .solid))
            }
        }
        _ = try world.advance(focus: home)
        return world
    }

    func testStreamedMinionExpiresAndLeavesTheList() throws {
        let home = CellPosition(x: 143 * 64 + 32, y: -80 * 64 + 32)
        let farCharacter = FixtureCharacter(position: CellPosition(x: 64, y: -200))
        var world = try roomWorld(home: home)
        var population = StreamedCreatures(maxLive: 64, maxKilled: 4)
        XCTAssertNotEqual(population.testAdd(kind: .summoner, position: home, character: farCharacter), 0)
        var minionId: UInt64?
        // The cave around the room spawns creatures of its own.
        var spawned: Set<StreamedCreatures.SpawnIdentity> = []

        for tick in 1...786 {
            _ = try world.advance(focus: home)
            _ = population.advance(world: &world, character: farCharacter, stepCreatures: true)
            for creature in population.creatures {
                guard let identity = population.identity(of: creature.id) else { continue }
                XCTAssertNotEqual(creature.id, minionId, "a called minion has no identity to remember")
                spawned.insert(identity)
            }
            if tick == 180 {
                minionId = try XCTUnwrap(population.creatures.first { $0.kind == .minion }).id
            }
            guard let minionId, tick >= 779 else { continue }
            let minion = population.creatures.first { $0.id == minionId }
            XCTAssertEqual(minion?.alive, tick == 779 ? true : tick <= 785 ? false : nil, "tick \(tick)")
        }

        XCTAssertNotNil(minionId)
        XCTAssertTrue(spawned.isSuperset(of: population.killed), "only creatures the cave spawned are remembered")
    }

    func testStreamedSummonerCallsWithinTheLiveCap() throws {
        let home = CellPosition(x: 143 * 64 + 32, y: -80 * 64 + 32)
        let farCharacter = FixtureCharacter(position: CellPosition(x: 64, y: -200))
        // With a live cap of one, the summoner fills it.
        for (maxLive, expected) in [(64, 1), (1, 0)] {
            var world = try roomWorld(home: home)
            var population = StreamedCreatures(maxLive: maxLive, maxKilled: 4)
            let id = population.testAdd(kind: .summoner, position: home, character: farCharacter)
            XCTAssertNotEqual(id, 0)
            for tick in 1...180 {
                _ = try world.advance(focus: home)
                _ = population.advance(world: &world, character: farCharacter, stepCreatures: true)
                if tick == 179 {
                    XCTAssertFalse(population.creatures.contains { $0.kind == .minion }, "cap \(maxLive)")
                }
            }

            XCTAssertTrue(population.creatures.contains { $0.id == id && $0.alive }, "cap \(maxLive)")
            XCTAssertEqual(population.creatures.filter { $0.kind == .minion && $0.alive }.count, expected,
                           "cap \(maxLive)")
            XCTAssertLessThanOrEqual(population.creatures.filter(\.alive).count, maxLive)
        }
    }
}
