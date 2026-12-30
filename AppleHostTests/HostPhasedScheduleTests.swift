import XCTest
import GamePersistence
import GamePresentation
import InputAdapters
import SimulationCore
@testable import Noirpx

/// Every Cave Run construction path of a never-started worker builds its run
/// on the phased schedule with the host worker count, and the published
/// snapshots of the same seed and inputs do not depend on the worker count.
final class HostPhasedScheduleTests: XCTestCase {

    private static let seed: UInt64 = DailyWorld.seed

    /// A worker on the host worker count with a new run of `modifiers` applied.
    private func startedWorker(modifiers: RunModifiers = .none,
                               startingRunCache: StartingRunCache? = hostTestStartingRunCache) -> SimulationWorker {
        let worker = SimulationWorker(startingRunCache: startingRunCache)
        worker.enqueueRunStart(.newRun(seed: Self.seed, modifiers: modifiers))
        worker.pump(steps: 0)
        return worker
    }

    private func assertHostSchedule(_ worker: SimulationWorker, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(worker.caveRunForTesting?.schedule.phasedWorkerCount, SimulationWorker.hostPhasedWorkerCount,
                       file: file, line: line)
    }

    /// Latches level completion on the worker's run, as reaching the exit band does.
    private func completeLevel(_ worker: SimulationWorker) throws {
        var run = try XCTUnwrap(worker.caveRunForTesting)
        XCTAssertTrue(run.requestLevelComplete())
        worker.caveRunForTesting = run
    }

    /// Runs one run-control command enqueued at tick 0 without advancing.
    private func apply(_ command: Noirpx.SimulationCommand, on worker: SimulationWorker) {
        worker.enqueueCommand(command, targetTick: 0)
        worker.pump(steps: 0)
    }

    // MARK: - Construction paths

    func testNewRunUsesPhasedSchedule() {
        let worker = SimulationWorker(startingRunCache: hostTestStartingRunCache)
        XCTAssertNil(worker.caveRunForTesting)
        worker.enqueueRunStart(.newRun(seed: Self.seed, modifiers: .none))
        worker.pump(steps: 0)
        XCTAssertEqual(worker.caveRunForTesting?.seed, Self.seed)
        assertHostSchedule(worker)
    }

    func testRestartUsesPhasedSchedule() throws {
        let worker = startedWorker()
        let freshTick = try XCTUnwrap(worker.caveRunForTesting?.currentTick)
        worker.pump(steps: 3)
        XCTAssertEqual(worker.caveRunForTesting?.currentTick, freshTick + 3)

        worker.enqueueRunStart(.restart(newSeed: false))
        worker.pump(steps: 0)
        XCTAssertEqual(worker.caveRunForTesting?.currentTick, freshTick, "the restart built a new run")
        XCTAssertEqual(worker.caveRunForTesting?.seed, Self.seed)
        assertHostSchedule(worker)

        worker.enqueueRunStart(.restart(newSeed: true))
        worker.pump(steps: 0)
        XCTAssertNotEqual(worker.caveRunForTesting?.seed, Self.seed, "the restart drew a new seed")
        assertHostSchedule(worker)
    }

    func testLoadRunUsesPhasedSchedule() throws {
        let saved = startedWorker()
        saved.pump(steps: 5)
        let run = try XCTUnwrap(saved.caveRunForTesting)
        let wandController = try XCTUnwrap(saved.wandControllerForTesting)
        let bytes = try SaveCodec().encodeRun(RunSavePreparation.saveState(run: run, wandController: wandController))

        let worker = SimulationWorker(startingRunCache: hostTestStartingRunCache)
        worker.enqueueRunStart(.loadRun(slot: 1, bytes: bytes, runIdentity: nil, request: 1))
        worker.pump(steps: 0)
        let loaded = try XCTUnwrap(worker.caveRunForTesting, "the load restored a run")
        XCTAssertEqual(loaded.seed, run.seed)
        XCTAssertEqual(loaded.character.position, run.character.position)
        assertHostSchedule(worker)
    }

    func testNextLevelUsesPhasedSchedule() throws {
        let worker = startedWorker(modifiers: .noSanctuary)
        XCTAssertEqual(worker.readFront().level, 1)
        try completeLevel(worker)

        apply(.nextLevel, on: worker)
        XCTAssertEqual(worker.readFront().level, 2)
        XCTAssertEqual(worker.readFront().sanctuaryState, .notInSanctuary)
        assertHostSchedule(worker)
    }

    func testSanctuaryEnterExitUsesPhasedSchedule() throws {
        let worker = startedWorker()
        try completeLevel(worker)

        apply(.nextLevel, on: worker)
        guard case .inSanctuary = worker.readFront().sanctuaryState else {
            return XCTFail("the completed level entered the sanctuary")
        }
        assertHostSchedule(worker)

        apply(.exitSanctuary, on: worker)
        XCTAssertEqual(worker.readFront().sanctuaryState, .notInSanctuary)
        XCTAssertEqual(worker.readFront().level, 2)
        assertHostSchedule(worker)
    }

    func testNewStreamedRunUsesWorkerPhasedCount() throws {
        for count in [4, 1] {
            let worker = SimulationWorker(phasedWorkerCount: count)
            XCTAssertNil(worker.streamedRunForTesting)
            worker.enqueueRunStart(.newStreamedRun(seed: DailyWorld.seed, start: .spawnPad))
            worker.pump(steps: 0)
            XCTAssertEqual(worker.streamedRunForTesting?.workerCount, count)

            let freshTick = try XCTUnwrap(worker.streamedRunForTesting?.currentTick)
            worker.pump(steps: 3)
            XCTAssertEqual(worker.streamedRunForTesting?.currentTick, freshTick + 3)

            worker.enqueueRunStart(.restart(newSeed: false))
            worker.pump(steps: 0)
            XCTAssertEqual(worker.streamedRunForTesting?.currentTick, freshTick, "the restart built a new run")
            XCTAssertEqual(worker.streamedRunForTesting?.workerCount, count)
        }
    }

    // MARK: - Run storage ownership

    /// Painting, pouring and advancing mutate the worker's run in place, so it
    /// never copies the chunk storage it already owns.
    func testAdvancingAndCommandsMutateTheRunWithoutCopyingItsStorage() throws {
        // No starting run cache: the test counts the storage copies of a run built here.
        let worker = startedWorker(startingRunCache: nil)
        worker.caveRunForTesting?.flask.contents = [.water: 4]
        // Read single values: a run held across the pump would share the
        // worker's storage and force the copy this test counts.
        let copies = try XCTUnwrap(worker.caveRunForTesting?.simulation.storageCopyCount)
        let startTick = try XCTUnwrap(worker.caveRunForTesting?.currentTick)
        let spawn = try XCTUnwrap(worker.caveRunForTesting?.character.position)
        let cell = CellPosition(x: spawn.x + 10, y: spawn.y + FixtureCharacter.height + 8)
        // The flask reaches 3 cells from the body's center; the body is 5 wide.
        let center = worker.readFront().character.cameraCenter
        let beside = CellPosition(x: center.x + 3, y: center.y)
        XCTAssertEqual(try worker.readFront().snapshot.material(at: beside), .empty)

        worker.enqueueCommand(.paint(at: cell, material: .sand), targetTick: 1)
        worker.enqueueCommand(.fluidAction(.pour(at: beside)), targetTick: 2)
        worker.pump(steps: 30)

        XCTAssertEqual(worker.caveRunForTesting?.currentTick, startTick + 30)
        XCTAssertEqual(worker.caveRunForTesting?.flask.totalCells, 3, "the pour landed")
        XCTAssertEqual(worker.caveRunForTesting?.simulation.storageCopyCount, copies)
    }

    // MARK: - Host worker count

    func testHostWorkerCountIsTwoOnMultiCoreMachinesAndDefaultsNewRuns() {
        let expected = ProcessInfo.processInfo.activeProcessorCount >= 2 ? 2 : 1
        XCTAssertEqual(SimulationWorker.hostPhasedWorkerCount, expected)
        XCTAssertEqual(startedWorker().caveRunForTesting?.schedule.phasedWorkerCount, expected)
    }

    // MARK: - Worker-count parity

    /// Two workers on 1 and 4 phased workers get the same seed, a sand stroke
    /// above the character and 300 ticks of walking and jumping, and publish
    /// the same snapshot digest, character position and level every tick.
    func testOneAndFourWorkersPublishIdenticalSnapshots() throws {
        // No starting run cache: the test compares two runs of the same seed.
        let workers = [1, 4].map { count -> SimulationWorker in
            let worker = SimulationWorker(phasedWorkerCount: count)
            worker.enqueueRunStart(.newRun(seed: Self.seed, modifiers: .none))
            worker.pump(steps: 0)
            // The material pass runs in the chunks around the viewport.
            worker.writeViewport(FixtureViewport(drawableWidth: 1600, drawableHeight: 900,
                                                 center: worker.readFront().character.cameraCenter))
            return worker
        }
        XCTAssertEqual(workers.map { $0.caveRunForTesting?.schedule.phasedWorkerCount }, [1, 4])

        let spawn = workers[0].readFront().character.position
        let strokeStart = CellPosition(x: spawn.x - 20, y: spawn.y + FixtureCharacter.height + 6)
        let strokeEnd = CellPosition(x: strokeStart.x + 40, y: strokeStart.y)
        for worker in workers {
            worker.enqueueCommand(.paintStroke(from: strokeStart, to: strokeEnd, radius: 4, material: .sand),
                                  targetTick: 1)
        }

        var digests: Set<UInt64> = []
        var positions: Set<CellPosition> = []
        for tick in 1...300 {
            let input = InputSnapshot(horizontal: (201...300).contains(tick) ? -1 : 1, jump: tick % 60 == 30)
            for worker in workers {
                worker.writeInput(input)
                worker.pump(steps: 1)
            }
            let one = workers[0].readFront()
            let four = workers[1].readFront()
            XCTAssertEqual(one.snapshot.digest, four.snapshot.digest, "digest at tick \(tick)")
            XCTAssertEqual(one.character.position, four.character.position, "character at tick \(tick)")
            XCTAssertEqual(one.level, four.level, "level at tick \(tick)")
            digests.insert(one.snapshot.digest)
            positions.insert(one.character.position)
        }
        // The comparison means something only if the inputs moved the world and the character.
        XCTAssertGreaterThan(digests.count, 20, "the world changed over the ticks")
        XCTAssertGreaterThan(positions.count, 20, "the character moved over the ticks")
    }

    // MARK: - Material-contact audio

    /// Records every audio event the worker's run plays.
    private final class AudioRecorder: AudioPlayback, @unchecked Sendable {
        private var recorded: [AudioEvent] = []
        private let lock = NSLock()
        var events: [AudioEvent] {
            lock.lock()
            defer { lock.unlock() }
            return recorded
        }
        func play(_ event: AudioEvent) {
            lock.lock()
            recorded.append(event)
            lock.unlock()
        }
    }

    /// A worker on the host worker count paints a solid cup holding lava beside
    /// water above the character; the run's phased material pass plays the
    /// lava-on-water contact at the water cell into the sink the worker injected.
    func testPhasedCaveRunDeliversMaterialContactToAudioSink() {
        let recorder = AudioRecorder()
        let worker = SimulationWorker(startingRunCache: hostTestStartingRunCache)
        worker.setAudioPlayback(recorder)
        worker.enqueueRunStart(.newRun(seed: Self.seed, modifiers: .none))
        worker.pump(steps: 0)
        assertHostSchedule(worker)
        worker.writeViewport(FixtureViewport(drawableWidth: 1600, drawableHeight: 900,
                                             center: worker.readFront().character.cameraCenter))

        let spawn = worker.readFront().character.position
        let lava = CellPosition(x: spawn.x + 10, y: spawn.y + FixtureCharacter.height + 8)
        let water = CellPosition(x: lava.x + 1, y: lava.y)
        var cup: [(CellPosition, Material)] = ((lava.x - 1)...(water.x + 1)).map {
            (CellPosition(x: $0, y: lava.y - 1), .solid)
        }
        cup += [(CellPosition(x: lava.x - 1, y: lava.y), .solid), (CellPosition(x: water.x + 1, y: lava.y), .solid),
                (lava, .lava), (water, .water)]
        for (cell, material) in cup {
            worker.enqueueCommand(.paint(at: cell, material: material), targetTick: 1)
        }
        worker.pump(steps: 5)

        let contacts = recorder.events.compactMap { event -> (Material, Material?, CellPosition)? in
            guard case .materialContact(let material, let secondary, let position, _, _) = event else { return nil }
            return (material, secondary, position)
        }
        XCTAssertTrue(contacts.contains { $0.0 == .lava && $0.1 == .water && $0.2 == water },
                      "no lava-on-water contact at \(water) in \(contacts)")
    }
}
