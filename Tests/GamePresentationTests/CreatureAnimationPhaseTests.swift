import WorldTestSupport
import XCTest
@testable import GamePresentation
@testable import SimulationCore

/// A creature's wind-up, attack and death carry the tick they began, whatever
/// that tick is, and a corpse is published for six ticks. Frames come from
/// `RenderFrameBuilder.make` with one tracking value kept across calls, as the
/// host does.
final class CreatureAnimationPhaseTests: XCTestCase {
    private static let position = CellPosition(x: 40, y: 40)

    // MARK: - Animation API

    private typealias Tracking = CreatureAnimationTracking

    /// The frame of `creatures` at `tick`, built by the real builder.
    private func makeFrame(_ creatures: [Creature], tick: UInt64, tracking: inout Tracking) -> RenderFrame {
        let snapshot = SimulationSnapshot(tick: tick, seed: 1, randomState: 1, chunks: [ChunkSnapshot](),
                                          blastFlash: BlastFlash(cells: [], tick: 0), projectiles: [],
                                          debris: [], rigidBodies: [])
        return RenderFrameBuilder.make(
            snapshot: snapshot, character: FixtureCharacter(position: Self.position),
            witch: nil, creatures: creatures, blastFlash: snapshot.blastFlash,
            projectileSnapshots: snapshot.projectiles, debrisSnapshots: snapshot.debris,
            rigidBodySnapshots: snapshot.rigidBodies, animationTracking: &tracking
        )
    }

    /// The tick the state of creature `id` of `frame` began; nil when absent.
    private func entryTick(of id: UInt64 = 1, in frame: RenderFrame) -> UInt64? {
        frame.creatures.first { $0.id == id }?.animationEntryTick
    }

    // MARK: - Helpers

    private func creature(_ state: Creature.State, id: UInt64 = 1, hitFlashTicks: Int = 0,
                          velocity: SIMD2<Int32> = .zero) -> Creature {
        var creature = Creature(id: id, kind: .crawler, position: Self.position)
        creature.state = state
        creature.hitFlashTicksRemaining = hitFlashTicks
        creature.velocity = velocity
        return creature
    }

    /// A corpse as the simulation leaves it: `diedThisTick` is never cleared.
    private func corpse(id: UInt64 = 1) -> Creature {
        var creature = creature(.dead, id: id)
        creature.health = 0
        creature.diedThisTick = true
        return creature
    }

    // MARK: - Attack

    func testAttackKeepsTheTickItBeganAtEveryStartTick() {
        for state in [Creature.State.attack, .windingUp] {
            for start in UInt64(100)..<104 {
                var tracking = Tracking()
                let entries = (0..<6).map { offset in
                    entryTick(in: makeFrame([creature(state)], tick: start + offset, tracking: &tracking))
                }
                XCTAssertEqual(entries, Array(repeating: start, count: 6), "\(state) from tick \(start)")
            }
        }
    }

    func testWindUpContinuesIntoTheAttackWithoutRestarting() {
        var tracking = Tracking()
        let states: [Creature.State] = [.windingUp, .windingUp, .attack, .attack, .windingUp]
        let entries = states.enumerated().map { offset, state in
            entryTick(in: makeFrame([creature(state)], tick: 101 + UInt64(offset), tracking: &tracking))
        }
        XCTAssertEqual(entries, [101, 101, 101, 101, 101])
    }

    func testAttackRestartsWhenReentered() {
        for interruption in [creature(.idle), creature(.attack, hitFlashTicks: 3)] {
            var tracking = Tracking()
            for tick in UInt64(101)...103 {
                _ = makeFrame([creature(.attack)], tick: tick, tracking: &tracking)
            }
            let interrupted = makeFrame([interruption], tick: 104, tracking: &tracking)
            XCTAssertNotEqual(interrupted.creatures.first?.animationState, .attack)

            let entries = (UInt64(105)...106).map {
                entryTick(in: makeFrame([creature(.attack)], tick: $0, tracking: &tracking))
            }
            XCTAssertEqual(entries, [105, 105])
        }
    }

    // MARK: - Death

    func testACorpseIsPublishedForSixTicksAtEveryStartTick() {
        for start in UInt64(102)..<108 {
            var tracking = Tracking()
            _ = makeFrame([creature(.idle)], tick: start - 1, tracking: &tracking)
            let entries = (0..<9).map { offset in
                entryTick(in: makeFrame([corpse()], tick: start + offset, tracking: &tracking))
            }
            XCTAssertEqual(entries, Array(repeating: start, count: 6) + [nil, nil, nil], "death at tick \(start)")
        }
    }

    /// The killing hit leaves its flash and `diedThisTick` set on the corpse
    /// for good; neither hides nor prolongs the time it is published.
    func testDamageKillPublishesTheCorpseForSixTicksOfARealRun() throws {
        let base = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128)
        let spawn = base.world.spawn
        var run = CaveRun(
            seed: base.seed, size: base.size, world: base.world, character: base.character,
            outcome: .playing, simulation: base.simulation, fallLimit: base.fallLimit,
            creatures: [Creature(id: 1, kind: .basher, position: spawn)], nextCreatureId: 2
        )
        var tracking = Tracking()
        _ = makeFrame(run.creatures, tick: run.currentTick, tracking: &tracking)
        try run.advance(horizontal: 0, jump: false)
        let path = [spawn, CellPosition(x: spawn.x + 1, y: spawn.y)]
        run.testInjectDamage(projectilePaths: [(projectileId: 1, cells: path, damageType: .physical, damageBonus: 100, owner: .player)],
                             explosions: [])
        run.advanceCreatures()

        let deathTick = run.currentTick
        var publishedTicks = 0
        for offset in 0..<9 {
            let basher = try XCTUnwrap(run.creatures.first { $0.id == 1 })
            XCTAssertFalse(basher.alive)
            XCTAssertEqual(basher.hitFlashTicksRemaining, Creature.hitFlashDurationTicks)
            XCTAssertTrue(basher.diedThisTick)

            let frame = makeFrame([basher], tick: run.currentTick, tracking: &tracking)
            if !frame.creatures.isEmpty {
                publishedTicks += 1
                XCTAssertEqual(offset, publishedTicks - 1, "published again after a gap")
                XCTAssertEqual(entryTick(in: frame), deathTick)
            }
            let tick = run.currentTick
            try run.advance(horizontal: 0, jump: false)
            XCTAssertEqual(run.currentTick, tick + 1, "the run stopped stepping")
        }
        XCTAssertEqual(publishedTicks, 6)
    }

    // MARK: - Tracking

    func testRepeatedTickLeavesTrackingUnchanged() {
        var tracking = Tracking()
        let creatures = [creature(.attack, id: 1), corpse(id: 2), creature(.idle, id: 3)]
        let first = makeFrame(creatures, tick: 101, tracking: &tracking)
        let afterFirst = tracking
        let repeated = makeFrame(creatures, tick: 101, tracking: &tracking)
        XCTAssertEqual(tracking, afterFirst)
        XCTAssertEqual(repeated.creatures, first.creatures)
    }

    func testSkippedTicksKeepTheEntryAndCountTowardsTheCorpse() {
        var tracking = Tracking()
        let creatures = [creature(.attack, id: 1), corpse(id: 2)]
        _ = makeFrame(creatures, tick: 101, tracking: &tracking)
        let second = makeFrame(creatures, tick: 103, tracking: &tracking)
        XCTAssertEqual(entryTick(of: 1, in: second), 101)
        XCTAssertEqual(entryTick(of: 2, in: second), 101)
        let third = makeFrame(creatures, tick: 106, tracking: &tracking)
        XCTAssertEqual(entryTick(of: 1, in: third), 101)
        XCTAssertEqual(entryTick(of: 2, in: third), 101)
        let fourth = makeFrame(creatures, tick: 110, tracking: &tracking)
        XCTAssertNil(entryTick(of: 2, in: fourth))
    }

    func testDepartedCreatureLosesItsEntry() {
        var tracking = Tracking()
        _ = makeFrame([creature(.attack, id: 1), creature(.attack, id: 2)], tick: 101, tracking: &tracking)
        _ = makeFrame([creature(.attack, id: 1)], tick: 102, tracking: &tracking)
        XCTAssertEqual(Array(tracking.entries.keys), [1])

        let returned = makeFrame([creature(.attack, id: 1), creature(.attack, id: 2)], tick: 103, tracking: &tracking)
        XCTAssertEqual(entryTick(of: 1, in: returned), 101)
        XCTAssertEqual(entryTick(of: 2, in: returned), 103)
    }

    func testRunStartNeverPublishesCreaturesThatWereAlreadyDead() {
        var tracking = Tracking.runStart
        for tick in UInt64(101)...104 {
            let frame = makeFrame([corpse(id: 1), creature(.idle, id: 2)], tick: tick, tracking: &tracking)
            XCTAssertEqual(frame.creatures.map(\.id), [2], "tick \(tick)")
        }
        let entries = (UInt64(105)...111).map {
            entryTick(of: 2, in: makeFrame([corpse(id: 1), corpse(id: 2)], tick: $0, tracking: &tracking))
        }
        XCTAssertEqual(entries, [105, 105, 105, 105, 105, 105, nil])
        XCTAssertNil(entryTick(of: 1, in: makeFrame([corpse(id: 1), corpse(id: 2)], tick: 112, tracking: &tracking)))
    }

    func testDefaultTrackingStartsADeathOnItsFirstUpdate() {
        var tracking = Tracking()
        XCTAssertEqual(entryTick(in: makeFrame([corpse()], tick: 101, tracking: &tracking)), 101)
    }
}
