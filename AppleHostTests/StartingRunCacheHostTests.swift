import XCTest
import GamePersistence
import GamePresentation
import InputAdapters
import SimulationCore
@testable import Noirpx

/// The starting runs every opted-in hosted test of this process shares, so that
/// the first test to start a run generates it and the later ones copy it. A test
/// that builds the same inputs twice to compare the two, or that watches a build
/// in flight on a running simulation thread, passes nil instead.
let hostTestStartingRunCache = StartingRunCache()

/// Which runs the host takes from a starting run cache: none as the game builds
/// it, and every run it starts once a cache is passed.
final class StartingRunCacheHostTests: XCTestCase {

    private static let seed: UInt64 = DailyWorld.seed

    /// Applies one run start without advancing and returns the worker's run.
    private func run(_ worker: SimulationWorker, after command: Noirpx.SimulationCommand,
                     file: StaticString = #filePath, line: UInt = #line) throws -> CaveRun {
        worker.enqueueRunStart(command)
        worker.pump(steps: 0)
        return try XCTUnwrap(worker.caveRunForTesting, file: file, line: line)
    }

    /// Whether both runs come from one generation: untouched copies share the
    /// storage of their arrays. Both are alive here, so equal addresses mean one
    /// storage.
    private func areCopies(_ first: CaveRun, _ second: CaveRun) -> Bool {
        first.wands.withUnsafeBufferPointer { mine in
            second.wands.withUnsafeBufferPointer { mine.baseAddress == $0.baseAddress }
        }
    }

    @MainActor
    func testDefaultConstructionGeneratesEveryRun() throws {
        func model(_ cache: StartingRunCache?) -> GameModel {
            GameModel(settingsStorage: InMemorySettingsStorage(), startsSimulationThread: false, startingRunCache: cache)
        }
        let start = Noirpx.SimulationCommand.newRun(seed: Self.seed, modifiers: .none)

        // The default arguments are what the game passes.
        let models = (0..<2).map { _ in
            GameModel(settingsStorage: InMemorySettingsStorage(), startsSimulationThread: false)
        }
        let modelRuns = try models.map { try run($0.simulationWorker, after: start) }
        XCTAssertFalse(areCopies(modelRuns[0], modelRuns[1]), "a default model has no cache")

        let workers = [SimulationWorker(), SimulationWorker()]
        let workerRuns = try workers.map { try run($0, after: start) }
        XCTAssertFalse(areCopies(workerRuns[0], workerRuns[1]), "a default worker has no cache")

        // A cache of one instance's own would not show between two instances,
        // only when the same one starts the same run again.
        for (worker, first) in [(models[0].simulationWorker, modelRuns[0]), (workers[0], workerRuns[0])] {
            XCTAssertFalse(areCopies(try run(worker, after: .restart(newSeed: false)), first),
                           "a default construction generates the run again on restart")
        }

        // The same check sees a cache where there is one.
        let cache = StartingRunCache()
        let cachedModels = [model(cache), model(cache)]
        let cachedRuns = try cachedModels.map { try run($0.simulationWorker, after: start) }
        XCTAssertTrue(areCopies(cachedRuns[0], cachedRuns[1]), "the model hands its cache to the worker")
    }

    func testAPassedCacheServesEveryRunStart() throws {
        let cache = StartingRunCache()
        let first = SimulationWorker(startingRunCache: cache)
        let second = SimulationWorker(startingRunCache: cache)

        let started = try run(first, after: .newRun(seed: Self.seed, modifiers: .none))
        XCTAssertTrue(areCopies(try run(first, after: .restart(newSeed: false)), started), "restart")
        XCTAssertTrue(areCopies(try run(first, after: .restart(newSeed: true)),
                                try run(second, after: .newRun(seed: first.sessionSeedForTesting, modifiers: .none))),
                      "restart on a new seed")

        // A load rebuilds the session, which keeps the cache.
        let saved = try run(first, after: .newRun(seed: Self.seed, modifiers: .none))
        let bytes = try SaveCodec().encodeRun(RunSavePreparation.saveState(
            run: saved, wandController: try XCTUnwrap(first.wandControllerForTesting)))
        let loaded = try run(second, after: .loadRun(slot: 1, bytes: bytes, runIdentity: nil, request: 1))
        XCTAssertFalse(areCopies(loaded, started), "a load restores its run")
        XCTAssertTrue(areCopies(try run(second, after: .restart(newSeed: false)), started), "restart after a load")
    }

    /// A worker on a stored run plays as one that generated its run, also after
    /// another worker painted and stepped its own copy.
    func testARunFromTheCachePlaysAsAGeneratedOne() throws {
        let cache = StartingRunCache()
        let start = Noirpx.SimulationCommand.newRun(seed: Self.seed, modifiers: .none)
        let earlier = SimulationWorker(startingRunCache: cache)
        let position = try run(earlier, after: start).character.position
        earlier.enqueueCommand(.paint(at: CellPosition(x: position.x + 10, y: position.y + 20), material: .sand),
                               targetTick: 1)
        earlier.writeInput(InputSnapshot(horizontal: -1))
        earlier.pump(steps: 60)

        let cached = SimulationWorker(startingRunCache: cache)
        let generated = SimulationWorker()
        for worker in [cached, generated] { _ = try run(worker, after: start) }
        XCTAssertEqual(cached.readFront().snapshot.digest, generated.readFront().snapshot.digest)
        for direction: Int8 in [1, -1, 0] {
            for worker in [cached, generated] {
                worker.writeInput(InputSnapshot(horizontal: direction, jump: true))
                worker.pump(steps: 20)
            }
            XCTAssertEqual(try XCTUnwrap(cached.caveRunForTesting).sessionDigest,
                           try XCTUnwrap(generated.caveRunForTesting).sessionDigest, "direction \(direction)")
        }
        XCTAssertNotEqual(cached.readFront().snapshot.digest, earlier.readFront().snapshot.digest)
    }
}
