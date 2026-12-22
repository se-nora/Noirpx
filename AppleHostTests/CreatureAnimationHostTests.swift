import XCTest
@testable import GamePersistence
@testable import GamePresentation
import SandboxScenarios
@testable import SimulationCore
@testable import Noirpx

/// The worker keeps one creature animation tracking across the bundles of a
/// run generation and starts a new one with each generation. Never-started
/// workers: every tick is the test's.
final class CreatureAnimationHostTests: XCTestCase {
    private let pass = CreaturePass()

    // MARK: - Animation API

    /// The frame of the front bundle; its absence fails the test, so that a
    /// creature "not drawn" is one missing from a real frame.
    private func frontFrame(_ worker: SimulationWorker, line: UInt = #line) -> RenderFrame? {
        let frame = worker.readFront().renderFrame
        XCTAssertNotNil(frame, "the front bundle has no frame", line: line)
        return frame
    }

    /// Creature `id` as the front bundle of `worker` draws it; nil when absent.
    private func drawn(_ id: UInt64 = 1, _ worker: SimulationWorker) -> RenderCreature? {
        frontFrame(worker)?.creatures.first { $0.id == id }
    }

    private func entryTick(of creature: RenderCreature?) -> UInt64? {
        creature?.animationEntryTick
    }

    /// The atlas frame the front bundle draws for creature `id`; nil when absent.
    private func frameIndex(of id: UInt64 = 1, _ worker: SimulationWorker) -> Int? {
        guard let frame = frontFrame(worker), let creature = drawn(id, worker) else { return nil }
        return pass.animationFrameIndex(for: creature, tick: frame.tick)
    }

    private func tracking(_ worker: SimulationWorker) -> CreatureAnimationTracking {
        worker.creatureAnimationTrackingForTesting
    }

    // MARK: - Helpers

    /// A small Cave Run at `tick` whose only creature is a crawler `id` in
    /// `state` on the player's cells, so that an attacker stays in contact.
    private func caveRun(id: UInt64 = 1, state: Creature.State, tick: UInt64) throws -> CaveRun {
        var base = try CaveRun(seed: 42, width: 256, height: 128)
        base = run(base, creatures: [])
        while base.currentTick < tick {
            try base.advance(horizontal: 0, jump: false)
        }
        var crawler = Creature(id: id, kind: .crawler, position: base.character.position)
        crawler.state = state
        return run(base, creatures: [crawler])
    }

    private func run(_ base: CaveRun, creatures: [Creature]) -> CaveRun {
        CaveRun(seed: base.seed, size: base.size, world: base.world, character: base.character,
                outcome: base.outcome, simulation: base.simulation, fallLimit: base.fallLimit,
                creatures: creatures, nextCreatureId: (creatures.map(\.id).max() ?? 0) + 1,
                wands: base.wands, level: base.level, biomeName: base.biomeName)
    }

    /// Loads `run` into `worker` from its save bytes and publishes its baseline bundle.
    private func load(_ run: CaveRun, into worker: SimulationWorker) throws {
        let wand = run.wands[0]
        let controller = WandController(
            wand: wand,
            manaPool: ManaPool(maximum: wand.manaMax, regenerationPerTick: wand.manaRegenPerTick,
                               startingMana: wand.manaMax),
            seed: run.seed,
            wandIndex: 0
        )
        let bytes = try SaveCodec().encodeRun(try RunSavePreparation.saveState(run: run, wandController: controller))
        worker.onLoadFailed = { _, _, error in XCTFail("Load failed: \(error)") }
        worker.enqueueRunStart(.loadRun(slot: 1, bytes: bytes, runIdentity: nil, request: 1))
        worker.pump(steps: 0)
        XCTAssertEqual(worker.readFront().snapshot.tick, run.currentTick)
    }

    /// A flat sandbox with one living crawler; `durationTicks` 0 makes it invalid.
    private func sandbox(durationTicks: Int = 30) -> SandboxScenario {
        SandboxScenario(
            id: "fixture", title: "Fixture", summary: "A small scenario with one creature.",
            durationTicks: durationTicks, durationRationale: "Covers the pumped ticks.",
            worldWidth: 32, worldHeight: 32, seed: 1,
            layout: SandboxLayout(shapes: [SandboxShape(.solid, SandboxRect(x: 1, y: 1, width: 30, height: 5))],
                                  player: CellPosition(x: 10, y: 6),
                                  creatures: [SandboxCreature(kind: .crawler, position: CellPosition(x: 2, y: 6), direction: 1)],
                                  spells: []),
            inputs: [],
            camera: SandboxCamera(center: CellPosition(x: 16, y: 16), longEdgeCells: 32)
        )
    }

    /// Starts the living sandbox on `worker` and publishes two ticks of it.
    private func startSandbox(on worker: SimulationWorker) {
        worker.enqueueRunStart(.startSandbox(sandbox()))
        worker.pump(steps: 2)
        XCTAssertEqual(frontFrame(worker)?.creatures.isEmpty, false)
        XCTAssertNotEqual(tracking(worker), .runStart)
    }

    // MARK: - Across the bundles of one run

    func testAttackKeepsItsEntryTickAcrossBundles() throws {
        let worker = SimulationWorker()
        try load(try caveRun(state: .attack, tick: 5), into: worker)

        XCTAssertEqual(entryTick(of: drawn(1, worker)), 5)
        XCTAssertEqual(frameIndex(worker), 0)
        for offset in 1...4 {
            worker.pump(steps: 1)
            XCTAssertEqual(worker.readFront().snapshot.tick, 5 + UInt64(offset))
            XCTAssertEqual(drawn(1, worker)?.animationState, .attack)
            XCTAssertEqual(entryTick(of: drawn(1, worker)), 5)
            XCTAssertEqual(frameIndex(worker), min(offset, 3))
        }
    }

    func testCorpseKeepsItsEntryTickForSixBundlesThenLeaves() throws {
        let worker = SimulationWorker()
        try load(try caveRun(state: .idle, tick: 5), into: worker)
        worker.pump(steps: 1)
        XCTAssertEqual(frontFrame(worker)?.creatures.map(\.id), [1])

        var run = try XCTUnwrap(worker.caveRunForTesting)
        run.killCreature(id: 1)
        worker.caveRunForTesting = run

        for offset in 0..<6 {
            worker.pump(steps: 1)
            XCTAssertEqual(drawn(1, worker)?.animationState, .death)
            XCTAssertEqual(entryTick(of: drawn(1, worker)), 7)
            XCTAssertEqual(frameIndex(worker), offset)
        }
        for _ in 0..<2 {
            worker.pump(steps: 1)
            XCTAssertNil(drawn(1, worker))
        }
        XCTAssertEqual(worker.caveRunForTesting?.creatures.first?.diedThisTick, true)
    }

    // MARK: - Run generations

    func testLoadedRunRestartsTheAttackOfACreatureWithTheSameId() throws {
        let worker = SimulationWorker()
        try load(try caveRun(state: .attack, tick: 6), into: worker)
        XCTAssertEqual(frameIndex(worker), 0)

        try load(try caveRun(state: .attack, tick: 9), into: worker)
        XCTAssertEqual(drawn(1, worker)?.animationState, .attack)
        XCTAssertEqual(frameIndex(worker), 0)
        worker.pump(steps: 1)
        XCTAssertEqual(worker.readFront().snapshot.tick, 10)
        XCTAssertEqual(drawn(1, worker)?.animationState, .attack)
        XCTAssertEqual(frameIndex(worker), 1)
    }

    func testCorpseOfALoadedSaveIsNeverDrawn() throws {
        let corpseId: UInt64 = 900
        let worker = SimulationWorker()
        try load(try caveRun(state: .idle, tick: 6), into: worker)
        XCTAssertEqual(frontFrame(worker)?.creatures.map(\.id), [1])

        var dead = try caveRun(id: corpseId, state: .idle, tick: 5)
        dead.killCreature(id: corpseId)
        try dead.advance(horizontal: 0, jump: false)
        try load(dead, into: worker)

        let corpse = try XCTUnwrap(worker.caveRunForTesting?.creatures.first { $0.id == corpseId })
        XCTAssertFalse(corpse.alive)
        XCTAssertTrue(corpse.diedThisTick, "the save stores the flag of a corpse")
        XCTAssertNil(drawn(corpseId, worker))
        worker.pump(steps: 1)
        XCTAssertEqual(worker.readFront().snapshot.tick, 7)
        XCTAssertNil(drawn(corpseId, worker))
    }

    func testFailedSandboxStartResetsTracking() {
        let worker = SimulationWorker()
        startSandbox(on: worker)

        worker.enqueueRunStart(.startSandbox(sandbox(durationTicks: 0)))
        worker.pump(steps: 0)
        XCTAssertNil(worker.sandboxStateForTesting)
        XCTAssertEqual(tracking(worker), .runStart)
    }

    func testFailedStreamedStartAndItsRestartResetTracking() {
        let worker = SimulationWorker()
        startSandbox(on: worker)

        worker.enqueueRunStart(.newStreamedRun(seed: 7, start: .corridor(depth: 0)))
        worker.pump(steps: 0)
        XCTAssertNil(worker.streamedRunForTesting)
        XCTAssertEqual(tracking(worker), .runStart)

        startSandbox(on: worker)
        worker.enqueueRunStart(.restart(newSeed: false))
        worker.pump(steps: 0)
        XCTAssertNil(worker.caveRunForTesting)
        XCTAssertNil(worker.streamedRunForTesting)
        XCTAssertEqual(tracking(worker), .runStart)
    }

    func testRestartedRunsPublishNoEntryTickOfTheOldRun() {
        let worker = SimulationWorker()
        for _ in 0..<2 {
            worker.enqueueRunStart(.startSandbox(sandbox()))
            worker.pump(steps: 0)
            assertAllEntriesBeginAtTheFrontTick(worker)
            worker.pump(steps: 5)
        }

        worker.enqueueRunStart(.newStreamedRun(seed: 7, start: .spawnPad))
        for _ in 0..<2 {
            worker.pump(steps: 1)
            assertAllEntriesBeginAtTheFrontTick(worker)
            worker.pump(steps: 5)
            worker.enqueueRunStart(.restart(newSeed: false))
        }
    }

    private func assertAllEntriesBeginAtTheFrontTick(_ worker: SimulationWorker, line: UInt = #line) {
        guard let frame = frontFrame(worker, line: line) else { return }
        XCTAssertFalse(frame.creatures.isEmpty, line: line)
        for creature in frame.creatures {
            XCTAssertEqual(entryTick(of: creature), frame.tick, "creature \(creature.id)", line: line)
        }
    }

    // MARK: - A failed tick

    /// The run lives on after a failed tick, and so does an animation that the
    /// failed tick's bundle was the first to draw.
    func testAttackFirstDrawnByAFailedTickPlaysOnFromThere() throws {
        let worker = SimulationWorker()
        try load(try caveRun(state: .idle, tick: 6), into: worker)
        XCTAssertEqual(drawn(1, worker)?.animationState, .idle)

        worker.caveRunForTesting = try caveRun(state: .attack, tick: 6)
        worker.failsNextAdvanceForTesting = true
        worker.pump(steps: 1)

        XCTAssertFalse(worker.failsNextAdvanceForTesting)
        XCTAssertEqual(drawn(1, worker)?.animationState, .attack)
        XCTAssertEqual(entryTick(of: drawn(1, worker)), 6)
        XCTAssertEqual(frameIndex(worker), 0)

        worker.pump(steps: 1)
        XCTAssertEqual(worker.readFront().snapshot.tick, 7)
        XCTAssertEqual(entryTick(of: drawn(1, worker)), 6)
        XCTAssertEqual(frameIndex(worker), 1)
    }
}
