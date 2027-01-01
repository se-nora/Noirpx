/// Every explosion of a tick damages each creature it reaches, once and in the
/// order of the simulation's `explosionDamageEvents` list: a creature killed by
/// an earlier event takes nothing from the later ones, defenses apply per
/// event, and the creature step clears the list so nothing carries over.
@testable import SimulationCore
import WorldTestSupport
import XCTest

final class CreatureExplosionEventsTests: XCTestCase {
    // MARK: - Helpers

    private func p(_ x: Int, _ y: Int) -> CellPosition { .init(x: x, y: y) }

    private func makeRun(creatures: [Creature]) throws -> CaveRun {
        let base = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128)  // Pin to 256×128: test scenario sized for small world; default is now 1024×512
        let distant = FixtureCharacter(position: CellPosition(x: base.world.spawn.x + 200,
                                                              y: base.world.spawn.y - 200))
        return CaveRun(
            seed: base.seed,
            size: base.size,
            world: base.world,
            character: distant,
            outcome: .playing,
            simulation: base.simulation,
            fallLimit: base.fallLimit,
            creatures: creatures,
            nextCreatureId: UInt64(creatures.count + 1)
        )
    }

    /// A creature of `kind` with `health` at the spawn of the run `makeRun` builds.
    private func creature(_ kind: Creature.Kind = .crawler, health: Int) throws -> Creature {
        let spawn = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128).world.spawn
        var creature = Creature(id: 1, kind: kind, position: spawn)
        creature.health = health
        return creature
    }

    private func blast(at center: CellPosition, power: Int, radius: Int = 3,
                       type: DamageType = .explosive) -> ExplosionDamageEvent {
        ExplosionDamageEvent(center: center, power: power, radius: radius, tick: 1, damageType: type)
    }

    private struct Outcome {
        let health: Int
        let alive: Bool
        let center: CellPosition
        let lastDamageSource: Creature.DamageSource?
        /// Damage of each hurt sound the creature made, in order.
        let hurt: [Int]
        let deaths: Int
    }

    /// Runs a run holding only `creature` through one creature step per entry
    /// of `ticks`, each with that entry's events injected, and records the
    /// creature and its hurt and death sounds.
    private func outcome(_ creature: Creature, ticks: [[ExplosionDamageEvent]]) throws -> Outcome {
        var run = try makeRun(creatures: [creature])
        let audio = MockAudioPlayback()
        run.setAudioPlayback(audio)
        for events in ticks {
            run.testInjectDamage(projectilePaths: [], explosions: events)
            run.advanceCreatures()
        }
        let stepped = try XCTUnwrap(run.creatures.first { $0.id == creature.id })
        var hurt: [Int] = []
        var deaths = 0
        for call in audio.recordedCalls() {
            switch call {
            case .creatureHurt(let id, _, let damage, _, _, _) where id == creature.id:
                hurt.append(damage)
            case .creatureDeath(let id, _, _, _, _) where id == creature.id:
                deaths += 1
            default:
                break
            }
        }
        return Outcome(health: stepped.health, alive: stepped.alive, center: stepped.center,
                       lastDamageSource: stepped.lastDamageSource, hurt: hurt, deaths: deaths)
    }

    /// One creature step with `events`.
    private func outcome(_ creature: Creature, _ events: [ExplosionDamageEvent]) throws -> Outcome {
        try outcome(creature, ticks: [events])
    }

    /// Health `events` take from `creature` in one step, against a control
    /// step without events in which the creature is not hurt.
    private func loss(_ creature: Creature, _ events: [ExplosionDamageEvent]) throws -> Int {
        let control = try outcome(creature, [])
        XCTAssertEqual(control.hurt, [], "the control step hurts nothing")
        let hit = try outcome(creature, events)
        return control.health - hit.health
    }

    // MARK: - Several events in one tick

    func testTwoExplosionsInOneTickBothDamageACreature() throws {
        let crawler = try creature(health: 50)
        let center = crawler.center

        XCTAssertEqual(try loss(crawler, [blast(at: center, power: 4)]), 4)
        XCTAssertEqual(try loss(crawler, [blast(at: center, power: 7)]), 7)
        XCTAssertEqual(try loss(crawler, [blast(at: center, power: 4), blast(at: center, power: 7)]), 11)

        let both = try outcome(crawler, [blast(at: center, power: 4), blast(at: center, power: 7)])
        XCTAssertEqual(both.hurt, [4, 7], "one hurt sound per event, in list order")
        XCTAssertTrue(both.alive)
        XCTAssertEqual(both.lastDamageSource, .explosion)
    }

    /// The hurt sound reports the event's damage after defenses, not clamped
    /// to the health that was left.
    func testCreatureKilledByAnEarlierEventTakesNoLaterDamageOrHurtAudio() throws {
        let crawler = try creature(health: 2)
        let killed = try outcome(crawler, [blast(at: crawler.center, power: 10),
                                           blast(at: crawler.center, power: 10)])

        XCTAssertEqual(killed.hurt, [10], "only the first event hurts")
        XCTAssertEqual(killed.deaths, 1)
        XCTAssertEqual(killed.health, 0)
        XCTAssertFalse(killed.alive)
        XCTAssertEqual(killed.lastDamageSource, .explosion)
    }

    func testOutOfRangeEventDoesNotHurtAndDoesNotStopTheList() throws {
        let crawler = try creature(health: 50)
        let center = crawler.center
        let events = [blast(at: p(center.x + 40, center.y), power: 9), blast(at: center, power: 4)]

        XCTAssertEqual(try loss(crawler, events), 4)
        XCTAssertEqual(try outcome(crawler, events).hurt, [4])
    }

    /// Basher: armored, explosive 0.5, so 5 rounds to 3 per event. Emberwing:
    /// elemental, immune to fire, explosive 1.0.
    func testDefensesAndImmunitiesApplyPerEvent() throws {
        let basher = try creature(.basher, health: 50)
        let armored = [blast(at: basher.center, power: 5), blast(at: basher.center, power: 5)]
        XCTAssertEqual(try loss(basher, armored), 6)
        XCTAssertEqual(try outcome(basher, armored).hurt, [3, 3])

        let emberwing = try creature(.emberwing, health: 50)
        let mixed = [blast(at: emberwing.center, power: 5, type: .fire),
                     blast(at: emberwing.center, power: 5)]
        XCTAssertEqual(try loss(emberwing, mixed), 5)
        XCTAssertEqual(try outcome(emberwing, mixed).hurt, [5])
    }

    // MARK: - The list's lifetime

    /// The same run with and without injected events: a creature step clears
    /// the list, a second step reapplies nothing, and a simulation step starts
    /// its own list, which a tick without explosions leaves empty.
    func testQuietTickLeavesTheListEmptyAndCaveRunEventsDoNotCarryOver() throws {
        let crawler = try creature(health: 50)
        let event = blast(at: crawler.center, power: 4)

        func sequence(injecting events: [ExplosionDamageEvent]) throws -> (healths: [Int], lists: [[ExplosionDamageEvent]]) {
            var run = try makeRun(creatures: [crawler])
            var healths: [Int] = []
            var lists: [[ExplosionDamageEvent]] = []
            func record() {
                healths.append(run.creatures[0].health)
                lists.append(run.simulation.explosionDamageEvents)
            }
            run.testInjectDamage(projectilePaths: [], explosions: events)
            run.advanceCreatures()
            record()
            run.advanceCreatures()
            record()
            run.testInjectDamage(projectilePaths: [], explosions: events)
            try run.testAdvanceSimulation()
            lists.append(run.simulation.explosionDamageEvents)
            run.advanceCreatures()
            record()
            return (healths, lists)
        }

        let control = try sequence(injecting: [])
        let injected = try sequence(injecting: [event])
        XCTAssertEqual(zip(control.healths, injected.healths).map { $0 - $1 }, [4, 4, 4])
        XCTAssertEqual(control.lists, [[], [], [], []])
        XCTAssertEqual(injected.lists, [[], [], [], []])
    }

    // MARK: - Streamed creatures

    func testStreamedCreaturesApplyEventsOnceAndClearTheList() throws {
        let focus = CellPosition(x: 143 * 64 + 32, y: -80 * 64 + 32)
        let character = FixtureCharacter(position: CellPosition(x: 64, y: -200))
        // A creature that survives one point of damage, whatever the cave
        // around the focus spawns. A power-1 blast takes exactly one point from
        // every species that is not immune: 0.5 rounds away from zero.
        func populated() throws -> (world: StreamedWorld, population: StreamedCreatures, targetId: UInt64) {
            var population = StreamedCreatures()
            var world = try StreamedWorld(seed: StreamedRunTests.seed)
            _ = try world.recenter(on: focus)
            // A closed room, so that the target stands in the open.
            for y in (focus.y - 2)...(focus.y + 9) {
                for x in (focus.x - 12)...(focus.x + 12) {
                    let isRoom = (focus.y..<(focus.y + 8)).contains(y) && abs(x - focus.x) < 11
                    try world.enqueue(SimulationCommand(tick: world.currentTick + 1, position: CellPosition(x: x, y: y),
                                                        material: isRoom ? .empty : .solid))
                }
            }
            _ = try world.advance(focus: focus)
            _ = population.advance(world: &world, character: character, stepCreatures: false)
            let targetId = population.testAdd(kind: .crawler, position: focus, character: character)
            return (world, population, targetId)
        }
        var (controlWorld, controlPopulation, _) = try populated()
        var (world, population, targetId) = try populated()

        let target = try XCTUnwrap(population.creatures.first { $0.id == targetId })
        XCTAssertGreaterThanOrEqual(target.health, 2)
        XCTAssertGreaterThan(species(for: target.kind).resistanceProfile.multiplier(for: .explosive), 0)
        XCTAssertEqual(controlPopulation.creatures.map(\.id), population.creatures.map(\.id))
        let event = blast(at: target.center, power: 1, radius: 10)
        func health(_ population: StreamedCreatures) throws -> Int {
            try XCTUnwrap(population.creatures.first { $0.id == target.id }).health
        }

        _ = try controlWorld.advance(focus: focus)
        _ = controlPopulation.advance(world: &controlWorld, character: character, stepCreatures: true)
        _ = try world.advance(focus: focus)
        // The world's tick starts its list afresh, so the event goes in after it.
        world.withSimulation { $0.explosionDamageEvents.append(event) }
        _ = population.advance(world: &world, character: character, stepCreatures: true)

        let stepped = try XCTUnwrap(controlPopulation.creatures.first { $0.id == target.id })
        XCTAssertTrue(explosionReachesCreature(dx: stepped.center.x - event.center.x,
                                               dy: stepped.center.y - event.center.y, radius: event.radius),
                      "the creature is in reach after its step")
        XCTAssertEqual(try health(controlPopulation) - health(population), 1)
        let cleared = world.withSimulation { $0.explosionDamageEvents.isEmpty }
        XCTAssertTrue(cleared, "the creature step clears the list")

        _ = try controlWorld.advance(focus: focus)
        _ = controlPopulation.advance(world: &controlWorld, character: character, stepCreatures: true)
        _ = try world.advance(focus: focus)
        _ = population.advance(world: &world, character: character, stepCreatures: true)
        XCTAssertEqual(try health(controlPopulation) - health(population), 1, "the event does not apply again")
    }

    // MARK: - Painted blast and its chains

    /// A painted blast in gunpowder leads the tick's list and its chains
    /// follow. Moved onto a crawler sitting on the chain nearest the painted
    /// center, every event in reach hurts it, the painted blast first.
    func testPaintedBlastIsTheFirstEventAndItsChainsAlsoDamageACreature() throws {
        let radius = 10
        var sim = Simulation(seed: 1)
        let extent = radius + 4
        for y in -extent...extent {
            for x in -extent...extent {
                let inner = abs(x) < extent && abs(y) < extent
                sim.set(inner ? .gunpowder : .solid, at: p(x, y), thermal: .zero)
            }
        }
        XCTAssertTrue(try sim.enqueuePaintedBlast(center: p(0, 0), radius: radius, tick: sim.currentTick + 1))
        try sim.advance()

        let events = sim.explosionDamageEvents
        let painted = try XCTUnwrap(events.first)
        XCTAssertEqual(painted.center, p(0, 0))
        XCTAssertEqual(painted.power, paintedBlastPower(radius: radius))
        XCTAssertEqual(painted.radius, radius)
        XCTAssertGreaterThan(events.count, 1, "the gunpowder chains")
        XCTAssertTrue(events.dropFirst().allSatisfy { $0.radius < radius }, "every later event is a chain")

        let crawler = try creature(health: 5000)
        let anchor = try XCTUnwrap(events.dropFirst().min {
            $0.center.x * $0.center.x + $0.center.y * $0.center.y
                < $1.center.x * $1.center.x + $1.center.y * $1.center.y
        }).center
        let shifted = events.map { event in
            ExplosionDamageEvent(center: p(event.center.x - anchor.x + crawler.center.x,
                                           event.center.y - anchor.y + crawler.center.y),
                                 power: event.power, radius: event.radius, tick: event.tick,
                                 damageType: event.damageType)
        }

        // The creature moves before it takes damage, so reach is measured from
        // where the control step leaves it.
        let control = try outcome(crawler, [])
        XCTAssertEqual(control.hurt, [])
        let reached = shifted.filter {
            explosionReachesCreature(dx: control.center.x - $0.center.x,
                                     dy: control.center.y - $0.center.y, radius: $0.radius)
        }.map(\.power)
        let hit = try outcome(crawler, shifted)

        XCTAssertEqual(hit.hurt, reached)
        XCTAssertGreaterThanOrEqual(hit.hurt.count, 2, "the painted blast and at least one chain")
        XCTAssertEqual(hit.hurt.first, paintedBlastPower(radius: radius))
        XCTAssertEqual(control.health - hit.health, reached.reduce(0, +))
        XCTAssertTrue(hit.alive)
    }
}
