import WorldTestSupport
import XCTest
@testable import GamePresentation
@testable import SimulationCore

/// Creature attack and death animations play once from the tick the state
/// began, whatever that tick is. Frames come from `RenderFrameBuilder.make`
/// with one tracking value kept across calls, as the host does.
final class CreatureAnimationPhaseTests: XCTestCase {
    private static let position = CellPosition(x: 40, y: 40)

    private let pass = CreaturePass()
    private let atlas = CreatureSpriteAtlas()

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

    /// The atlas frame drawn for creature `id` of `frame`; nil when absent.
    private func frameIndex(of id: UInt64 = 1, in frame: RenderFrame) -> Int? {
        frame.creatures.first { $0.id == id }.map { pass.animationFrameIndex(for: $0, tick: frame.tick) }
    }

    /// The atlas frame drawn at `tick` for a hand-built crawler in `state`.
    private func frameIndex(state: CreatureAnimationState, entryTick: UInt64, tick: UInt64) -> Int {
        let creature = RenderCreature(id: 1, position: Self.position, kind: .crawler, velocity: .zero,
                                      animationState: state, animationEntryTick: entryTick,
                                      facing: 1, hitFlashTicks: 0,
                                      joints: CreatureFigureFixture.restingJoints(of: .crawler, at: Self.position),
                                      isFrozen: false)
        return pass.animationFrameIndex(for: creature, tick: tick)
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

    /// The RGBA pixels `CreaturePass` draws over the species-sized window of
    /// `creature`, row by row from its lowest cell.
    private func drawnPixels(_ creature: Creature, in frame: RenderFrame) throws -> [UInt8] {
        let viewport = try XCTUnwrap(FixtureViewport(
            drawableWidth: Double(FixtureViewport.longEdgeCells),
            drawableHeight: Double(FixtureViewport.longEdgeCells),
            center: creature.position, longEdgeCells: FixtureViewport.longEdgeCells, worldBounds: nil
        ))
        let output = pass.execute(context: RenderContext(viewport: viewport, frameIndex: frame.tick), frame: frame)
        let left = viewport.columns / 2
        let bottom = viewport.rows / 2 - 1
        return window(of: output.pixels, columns: viewport.columns, kind: creature.kind) { dx, dy in
            (left + dx, bottom - dy)
        }
    }

    /// The atlas pixels of frame `number` of `state` over the same window, for
    /// a creature facing right.
    private func atlasPixels(_ kind: Creature.Kind, _ state: CreatureAnimationState, frame number: Int) throws -> [UInt8] {
        let rect = try XCTUnwrap(atlas.frameRect(state: state, frame: number))
        let species = species(for: kind)
        let left = rect.x + (rect.width - species.width) / 2
        let top = rect.y + (rect.height - species.height) / 2
        return window(of: atlas.atlas(for: kind), columns: CreatureSpriteAtlas.atlasWidth, kind: kind) { dx, dy in
            (left + dx, top + dy)
        }
    }

    private func window(of pixels: [UInt8], columns: Int, kind: Creature.Kind,
                        at cell: (Int, Int) -> (x: Int, y: Int)) -> [UInt8] {
        let species = species(for: kind)
        var result: [UInt8] = []
        for dy in 0..<species.height {
            for dx in 0..<species.width {
                let (x, y) = cell(dx, dy)
                let start = (y * columns + x) * 4
                result.append(contentsOf: pixels[start..<start + 4])
            }
        }
        return result
    }

    // MARK: - Attack

    func testAttackPlaysOnceFromItsFirstFrameAtEveryStartTick() {
        for state in [Creature.State.attack, .windingUp] {
            for start in UInt64(100)..<104 {
                var tracking = Tracking()
                let indices = (0..<6).map { offset in
                    frameIndex(in: makeFrame([creature(state)], tick: start + offset, tracking: &tracking))
                }
                XCTAssertEqual(indices, [0, 1, 2, 3, 3, 3], "\(state) from tick \(start)")
            }
        }
    }

    func testWindUpContinuesIntoTheAttackWithoutRestarting() {
        var tracking = Tracking()
        let states: [Creature.State] = [.windingUp, .windingUp, .attack, .attack, .windingUp]
        let indices = states.enumerated().map { offset, state in
            frameIndex(in: makeFrame([creature(state)], tick: 101 + UInt64(offset), tracking: &tracking))
        }
        XCTAssertEqual(indices, [0, 1, 2, 3, 3])
    }

    func testAttackRestartsWhenReentered() {
        for interruption in [creature(.idle), creature(.attack, hitFlashTicks: 3)] {
            var tracking = Tracking()
            for tick in UInt64(101)...103 {
                _ = makeFrame([creature(.attack)], tick: tick, tracking: &tracking)
            }
            let interrupted = makeFrame([interruption], tick: 104, tracking: &tracking)
            XCTAssertNotEqual(interrupted.creatures.first?.animationState, .attack)

            let indices = (UInt64(105)...106).map {
                frameIndex(in: makeFrame([creature(.attack)], tick: $0, tracking: &tracking))
            }
            XCTAssertEqual(indices, [0, 1])
        }
    }

    func testAttackPixelsMatchTheAtlasFramesInOrder() throws {
        let attacker = creature(.attack)
        var tracking = Tracking()
        let first = try drawnPixels(attacker, in: makeFrame([attacker], tick: 101, tracking: &tracking))
        let second = try drawnPixels(attacker, in: makeFrame([attacker], tick: 102, tracking: &tracking))

        XCTAssertEqual(first, try atlasPixels(.crawler, .attack, frame: 0))
        XCTAssertEqual(second, try atlasPixels(.crawler, .attack, frame: 1))
        XCTAssertNotEqual(first, second)
    }

    // MARK: - Death

    func testDeathPlaysOnceForSixTicksAtEveryStartTick() {
        for start in UInt64(102)..<108 {
            var tracking = Tracking()
            _ = makeFrame([creature(.idle)], tick: start - 1, tracking: &tracking)
            let indices = (0..<9).map { offset in
                frameIndex(in: makeFrame([corpse()], tick: start + offset, tracking: &tracking))
            }
            XCTAssertEqual(indices, [0, 1, 2, 3, 4, 5, nil, nil, nil], "death at tick \(start)")
        }
    }

    /// The killing hit leaves its flash and `diedThisTick` set on the corpse
    /// for good; neither hides nor prolongs the death animation.
    func testDamageKillDrawsTheDeathFramesForSixTicksOfARealRun() throws {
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

        var drawnTicks = 0
        for offset in 0..<9 {
            let basher = try XCTUnwrap(run.creatures.first { $0.id == 1 })
            XCTAssertFalse(basher.alive)
            XCTAssertEqual(basher.hitFlashTicksRemaining, Creature.hitFlashDurationTicks)
            XCTAssertTrue(basher.diedThisTick)

            let frame = makeFrame([basher], tick: run.currentTick, tracking: &tracking)
            if !frame.creatures.isEmpty {
                drawnTicks += 1
                XCTAssertEqual(frameIndex(in: frame), offset)
                let pixels = try drawnPixels(basher, in: frame)
                if offset < 3 {
                    XCTAssertEqual(pixels, try atlasPixels(.basher, .death, frame: offset), "death frame \(offset)")
                }
                let white = stride(from: 0, to: pixels.count, by: 4).filter { pixels[$0..<$0 + 3].allSatisfy { $0 == 255 } }
                XCTAssertEqual(white, [], "white body pixels at offset \(offset)")
            }
            let tick = run.currentTick
            try run.advance(horizontal: 0, jump: false)
            XCTAssertEqual(run.currentTick, tick + 1, "the run stopped stepping")
        }
        XCTAssertEqual(drawnTicks, 6)
    }

    // MARK: - Frame index bounds

    func testOneShotFrameIndexIsClampedOutsideTheAnimation() {
        for (state, lastIndex) in [(CreatureAnimationState.attack, 3), (.death, 5)] {
            XCTAssertEqual(frameIndex(state: state, entryTick: 7, tick: .max), lastIndex)
            XCTAssertEqual(frameIndex(state: state, entryTick: 7, tick: 1_000), lastIndex)
            XCTAssertEqual(frameIndex(state: state, entryTick: 9, tick: 7), 0)
        }
    }

    // MARK: - Looping states

    /// Idle and walk loop on the global tick, whenever the state began.
    func testIdleAndWalkFollowTheGlobalTick() throws {
        let idle = creature(.idle)
        var idleTracking = Tracking()
        let idlePixels = try drawnPixels(idle, in: makeFrame([idle], tick: 8, tracking: &idleTracking))
        XCTAssertEqual(idlePixels, try atlasPixels(.crawler, .idle, frame: 1))
        XCTAssertNotEqual(idlePixels, try atlasPixels(.crawler, .idle, frame: 0))

        let walker = creature(.wander, velocity: SIMD2(1, 0))
        var walkTracking = Tracking()
        let walkPixels = try drawnPixels(walker, in: makeFrame([walker], tick: 4, tracking: &walkTracking))
        XCTAssertEqual(walkPixels, try atlasPixels(.crawler, .walk, frame: 1))
        XCTAssertNotEqual(walkPixels, try atlasPixels(.crawler, .walk, frame: 0))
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

    func testSkippedTicksAdvanceTheAnimationByTheElapsedTicks() {
        var tracking = Tracking()
        let creatures = [creature(.attack, id: 1), corpse(id: 2)]
        _ = makeFrame(creatures, tick: 101, tracking: &tracking)
        let second = makeFrame(creatures, tick: 103, tracking: &tracking)
        XCTAssertEqual(frameIndex(of: 1, in: second), 2)
        XCTAssertEqual(frameIndex(of: 2, in: second), 2)
        let third = makeFrame(creatures, tick: 106, tracking: &tracking)
        XCTAssertEqual(frameIndex(of: 1, in: third), 3)
        XCTAssertEqual(frameIndex(of: 2, in: third), 5)
        let fourth = makeFrame(creatures, tick: 110, tracking: &tracking)
        XCTAssertNil(frameIndex(of: 2, in: fourth))
    }

    func testDepartedCreatureLosesItsEntry() {
        var tracking = Tracking()
        _ = makeFrame([creature(.attack, id: 1), creature(.attack, id: 2)], tick: 101, tracking: &tracking)
        _ = makeFrame([creature(.attack, id: 1)], tick: 102, tracking: &tracking)
        XCTAssertEqual(Array(tracking.entries.keys), [1])

        let returned = makeFrame([creature(.attack, id: 1), creature(.attack, id: 2)], tick: 103, tracking: &tracking)
        XCTAssertEqual(frameIndex(of: 1, in: returned), 2)
        XCTAssertEqual(frameIndex(of: 2, in: returned), 0)
    }

    func testRunStartNeverDrawsCreaturesThatWereAlreadyDead() {
        var tracking = Tracking.runStart
        for tick in UInt64(101)...104 {
            let frame = makeFrame([corpse(id: 1), creature(.idle, id: 2)], tick: tick, tracking: &tracking)
            XCTAssertEqual(frame.creatures.map(\.id), [2], "tick \(tick)")
        }
        let indices = (UInt64(105)...111).map {
            frameIndex(of: 2, in: makeFrame([corpse(id: 1), corpse(id: 2)], tick: $0, tracking: &tracking))
        }
        XCTAssertEqual(indices, [0, 1, 2, 3, 4, 5, nil])
        XCTAssertNil(frameIndex(of: 1, in: makeFrame([corpse(id: 1), corpse(id: 2)], tick: 112, tracking: &tracking)))
    }

    func testDefaultTrackingStartsADeathOnItsFirstUpdate() {
        var tracking = Tracking()
        XCTAssertEqual(frameIndex(in: makeFrame([corpse()], tick: 101, tracking: &tracking)), 0)
    }
}
