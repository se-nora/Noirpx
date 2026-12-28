/// The summoner's timed calls: the cadence, the placement ring, the forfeits,
/// determinism, the save round trip and the streamed population.
@testable import SimulationCore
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

    // MARK: - Determinism and saves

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
    /// corner, holding a summoner 100 ticks old.
    private func paintedRun() throws -> CaveRun {
        let base = try CaveRun(seed: 7, width: 256, height: 128)
        var run = CaveRun(seed: base.seed, size: base.size, world: base.world,
                          character: FixtureCharacter(position: CellPosition(x: 110, y: Self.groundY)),
                          outcome: .playing, simulation: base.simulation, fallLimit: base.fallLimit,
                          wands: base.wands, biomeName: base.biomeName)
        // A row a tick, under the per-tick command cap, from the top so nothing
        // falls into a painted row.
        for y in (0...55).reversed() {
            for x in 0...127 {
                let isWall = y <= 10 || y == 55 || x == 0 || x == 127
                try run.testEnqueueMaterial(isWall ? .solid : .empty, at: CellPosition(x: x, y: y))
            }
            try run.advance(horizontal: 0, jump: false)
        }
        XCTAssertNotNil(run.addCreature(kind: .summoner, at: CellPosition(x: 50, y: Self.groundY)))
        try advance(&run, ticks: 100)
        return run
    }

    func testSaveMidIntervalKeepsTheCadence() throws {
        var control = try paintedRun()
        let runtimes = control.wands.indices.map {
            WandController(wand: control.wands[$0], manaPool: ManaPool(), seed: control.seed, wandIndex: $0)
                .saveRuntimeState()
        }
        let state = try XCTUnwrap(control.makeSaveState(wandRuntime: runtimes))
        let codec = SaveCodec()
        var loaded = try CaveRun.restore(from: try codec.decodeRun(try codec.encodeRun(state)))
        control.resetCreaturePathing()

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
