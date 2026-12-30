import XCTest
import GamePersistence
import GamePresentation
import InputAdapters
import SandboxScenarios
@testable import SimulationCore
@testable import Noirpx

/// Replay recording through the worker: never-started workers driven by
/// `pump(steps:)`, each with a recorder over a temporary folder. A file holds
/// one header line, then one line per consumed input, ticks 1, 2, 3, ... .
final class ReplayRecorderHostTests: XCTestCase {

    private static let seed: UInt64 = DailyWorld.seed

    private struct HeaderLine: Decodable {
        struct Size: Decodable {
            let width: Int
            let height: Int
        }

        let version: Int
        let seed: UInt64
        let size: Size
        let level: Int
        let biome: String
        let startTick: UInt64
        let modifiers: UInt16?
    }

    private struct TickLine: Decodable {
        let tick: UInt64
        let input: InputSnapshot
    }

    /// Counts the files a recorder tries to open; the closure that throws on
    /// the nth one needs a `Sendable` counter.
    private final class OpenCounter: @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0

        func next() -> Int {
            lock.lock()
            defer { lock.unlock() }
            count += 1
            return count
        }
    }

    private var savesDirectory: URL?

    override func setUp() {
        super.setUp()
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("noirpx_test_\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        savesDirectory = directory
        // A load must not reach the player's real saves.
        SaveStore.setSharedForTesting(SaveStore(directory: directory))
    }

    override func tearDown() {
        SaveStore.setSharedForTesting(nil)
        if let savesDirectory {
            try? FileManager.default.removeItem(at: savesDirectory)
        }
        savesDirectory = nil
        super.tearDown()
    }

    // MARK: - Helpers

    private func makeDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("noirpx_replay_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return directory
    }

    private func makeRecorder(in directory: URL) -> ReplayRecorder {
        ReplayRecorder(directory: directory, sessionId: "session")
    }

    /// A never-started worker over a new recorder in a new folder.
    private func makeWorker(startingRunCache: StartingRunCache? = hostTestStartingRunCache) throws
        -> (worker: SimulationWorker, recorder: ReplayRecorder, directory: URL) {
        let directory = try makeDirectory()
        let recorder = makeRecorder(in: directory)
        return (SimulationWorker(replayRecorder: recorder, startingRunCache: startingRunCache), recorder, directory)
    }

    private func start(_ worker: SimulationWorker, _ command: Noirpx.SimulationCommand) {
        worker.enqueueRunStart(command)
        worker.pump(steps: 0)
    }

    private func startCaveRun(_ worker: SimulationWorker, modifiers: RunModifiers = .none) {
        start(worker, .newRun(seed: Self.seed, modifiers: modifiers))
    }

    private func startStreamedRun(_ worker: SimulationWorker) {
        start(worker, .newStreamedRun(seed: Self.seed, start: .spawnPad))
    }

    /// The recordings in `directory`, oldest first.
    private func files(in directory: URL) throws -> [URL] {
        try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "jsonl" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private func lines(of url: URL) throws -> [String] {
        try String(contentsOf: url, encoding: .utf8)
            .split(separator: "\n", omittingEmptySubsequences: true)
            .map(String.init)
    }

    private func header(of url: URL, file: StaticString = #filePath, line: UInt = #line) throws -> HeaderLine {
        let first = try XCTUnwrap(lines(of: url).first, "empty file", file: file, line: line)
        return try JSONDecoder().decode(HeaderLine.self, from: Data(first.utf8))
    }

    private func tickLines(of url: URL) throws -> [TickLine] {
        try lines(of: url).dropFirst().map { try JSONDecoder().decode(TickLine.self, from: Data($0.utf8)) }
    }

    private func ticks(of url: URL) throws -> [UInt64] {
        try tickLines(of: url).map(\.tick)
    }

    private func assertHeader(_ url: URL, matches run: CaveRun,
                              file: StaticString = #filePath, line: UInt = #line) throws {
        let recorded = try header(of: url, file: file, line: line)
        XCTAssertEqual(recorded.version, 1, file: file, line: line)
        XCTAssertEqual(recorded.seed, run.seed, file: file, line: line)
        XCTAssertEqual(recorded.size.width, run.size.width, file: file, line: line)
        XCTAssertEqual(recorded.size.height, run.size.height, file: file, line: line)
        XCTAssertEqual(recorded.level, run.level, file: file, line: line)
        XCTAssertEqual(recorded.biome, run.biomeName, file: file, line: line)
        XCTAssertEqual(recorded.startTick, 0, file: file, line: line)
        XCTAssertEqual(recorded.modifiers, run.modifiers.rawValue, file: file, line: line)
    }

    private func assertStreamedHeader(_ url: URL, matches run: StreamedRun,
                                      file: StaticString = #filePath, line: UInt = #line) throws {
        let recorded = try header(of: url, file: file, line: line)
        XCTAssertEqual(recorded.seed, run.seed, file: file, line: line)
        XCTAssertEqual(recorded.size.width, 16_384, file: file, line: line)
        XCTAssertEqual(recorded.size.height, 32_768, file: file, line: line)
        XCTAssertEqual(recorded.level, 1, file: file, line: line)
        XCTAssertEqual(recorded.biome, run.biomeName, file: file, line: line)
        XCTAssertEqual(recorded.startTick, 0, file: file, line: line)
        XCTAssertNil(recorded.modifiers, file: file, line: line)
        XCTAssertFalse(try lines(of: url)[0].contains("\"modifiers\""), file: file, line: line)
    }

    private func moving(_ horizontal: Int) -> InputSnapshot {
        InputSnapshot(horizontal: Int8(clamping: horizontal))
    }

    /// Latches level completion and asks for the next level.
    private func completeLevel(_ worker: SimulationWorker,
                               file: StaticString = #filePath, line: UInt = #line) throws {
        var run = try XCTUnwrap(worker.caveRunForTesting, file: file, line: line)
        XCTAssertTrue(run.requestLevelComplete(), file: file, line: line)
        worker.caveRunForTesting = run
        worker.enqueueCommand(.nextLevel, targetTick: 0)
        worker.pump(steps: 0)
    }

    private func killCaveRun(_ worker: SimulationWorker,
                             file: StaticString = #filePath, line: UInt = #line) throws {
        var run = try XCTUnwrap(worker.caveRunForTesting, file: file, line: line)
        run.killPlayer(cause: .lava)
        worker.caveRunForTesting = run
        XCTAssertEqual(worker.caveRunForTesting?.outcome, .died, file: file, line: line)
    }

    private func poll(_ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(hostTestHangLimit)
        while Date() < deadline {
            if condition() { return true }
            Thread.sleep(forTimeInterval: 0.01)
        }
        return condition()
    }

    private func sandboxFixture() -> SandboxScenario {
        SandboxScenario(id: "fixture", title: "Fixture", summary: "A small valid scenario.",
                        durationTicks: 10, durationRationale: "Covers the scripted inputs.",
                        worldWidth: 32, worldHeight: 32, seed: 1,
                        layout: SandboxLayout(shapes: [SandboxShape(.solid, SandboxRect(x: 1, y: 1, width: 30, height: 5))],
                                              player: CellPosition(x: 10, y: 6), creatures: [], spells: []),
                        inputs: [],
                        camera: SandboxCamera(center: CellPosition(x: 16, y: 16), longEdgeCells: 32))
    }

    // MARK: - One file per run

    func testCaveRunRecordsAHeaderAndOneLinePerPumpedTick() throws {
        let (worker, recorder, directory) = try makeWorker()
        startCaveRun(worker)
        XCTAssertTrue(recorder.isRecording)
        worker.pump(steps: 20)

        let urls = try files(in: directory)
        XCTAssertEqual(urls.count, 1)
        let url = try XCTUnwrap(urls.first)
        XCTAssertEqual(try lines(of: url).count, 21)
        XCTAssertEqual(try ticks(of: url), Array(1...20))
        try assertHeader(url, matches: try XCTUnwrap(worker.caveRunForTesting))
    }

    func testStreamedRunRecordsAHeaderAndOneLinePerPumpedTick() throws {
        let (worker, recorder, directory) = try makeWorker()
        startStreamedRun(worker)
        XCTAssertTrue(recorder.isRecording)
        worker.pump(steps: 20)

        let urls = try files(in: directory)
        XCTAssertEqual(urls.count, 1)
        let url = try XCTUnwrap(urls.first)
        XCTAssertEqual(try lines(of: url).count, 21)
        XCTAssertEqual(try ticks(of: url), Array(1...20))
        try assertStreamedHeader(url, matches: try XCTUnwrap(worker.streamedRunForTesting))
    }

    func testRecordedLineIsTheConsumedInput() throws {
        let (worker, _, directory) = try makeWorker()
        startCaveRun(worker)
        let written = InputSnapshot(horizontal: 1, heldJump: true, selectedMaterial: .solid, jump: true)
        worker.writeInput(written)
        worker.pump(steps: 2)

        let url = try XCTUnwrap(try files(in: directory).first)
        let recorded = try tickLines(of: url)
        XCTAssertEqual(recorded.count, 2)
        XCTAssertEqual(recorded[0].input, written)
        XCTAssertTrue(recorded[0].input.jump, "the first tick consumed the jump press")
        var cleared = written
        cleared.clearOneShots()
        XCTAssertEqual(recorded[1].input, cleared, "the held fields remain; the one-shots were consumed once")
        XCTAssertFalse(recorded[1].input.jump)
        XCTAssertEqual(recorded[1].input.horizontal, 1)
    }

    /// The tick's input is consumed before its drain starts a run, so the line
    /// goes to the new run's file, as its tick 1. The run start drops the press
    /// for the brush, not for the recording.
    func testRecordedLineKeepsThePaintPressOfATickThatStartsARun() throws {
        let spell = Spell(blueprint: try XCTUnwrap(RecipeRegistry.blueprintById["firebolt"]))
        for streamed in [false, true] {
            let (worker, _, directory) = try makeWorker()
            let command: Noirpx.SimulationCommand = streamed
                ? .newStreamedRun(seed: Self.seed, start: .spawnPad)
                : .newRun(seed: Self.seed, modifiers: .none)
            start(worker, command)
            // Queued from the callback of a command the pump step drains first.
            worker.onCraftSettled = { [unowned worker] _, _ in worker.enqueueRunStart(command) }
            let pressCell = worker.readFront().character.position
            worker.writeInput(InputSnapshot(brushRadius: 8, explosionBrushSelected: true,
                                            paintPressed: true, paintPressCell: pressCell))
            worker.enqueueCommand(.tryCraft(spell: spell, request: 1), targetTick: 0)
            worker.pump(steps: 1)
            worker.onCraftSettled = nil

            XCTAssertEqual(worker.runStartsApplied(), 2, "streamed: \(streamed)")
            let urls = try files(in: directory)
            XCTAssertEqual(urls.count, 2, "streamed: \(streamed)")
            guard urls.count == 2 else { continue }
            XCTAssertEqual(try ticks(of: urls[0]), [], "streamed: \(streamed)")
            let recorded = try XCTUnwrap(try tickLines(of: urls[1]).first { $0.tick == 1 }, "streamed: \(streamed)")
            XCTAssertTrue(recorded.input.paintPressed, "streamed: \(streamed)")
            XCTAssertEqual(recorded.input.paintPressCell, pressCell, "streamed: \(streamed)")
        }
    }

    func testRecordingDoesNotChangeTheCaveRun() throws {
        // No starting run cache: the test compares two runs of the same inputs.
        let (recordedWorker, _, _) = try makeWorker(startingRunCache: nil)
        let plainWorker = SimulationWorker()
        for worker in [recordedWorker, plainWorker] {
            startCaveRun(worker)
        }
        for direction in [1, -1, 0] {
            for worker in [recordedWorker, plainWorker] {
                worker.writeInput(moving(direction))
                worker.pump(steps: 10)
            }
        }
        XCTAssertEqual(try XCTUnwrap(recordedWorker.caveRunForTesting).sessionDigest,
                       try XCTUnwrap(plainWorker.caveRunForTesting).sessionDigest)
        XCTAssertEqual(recordedWorker.readFront().tick, plainWorker.readFront().tick)
        XCTAssertGreaterThan(plainWorker.readFront().tick, 0)
    }

    func testRecordingDoesNotChangeTheStreamedRun() throws {
        let (recordedWorker, _, _) = try makeWorker()
        let plainWorker = SimulationWorker()
        for worker in [recordedWorker, plainWorker] {
            startStreamedRun(worker)
        }
        for direction in [1, -1, 0] {
            for worker in [recordedWorker, plainWorker] {
                worker.writeInput(moving(direction))
                worker.pump(steps: 10)
            }
        }
        XCTAssertEqual(try XCTUnwrap(recordedWorker.streamedRunForTesting).stateDigest,
                       try XCTUnwrap(plainWorker.streamedRunForTesting).stateDigest)
        XCTAssertEqual(recordedWorker.readFront().tick, plainWorker.readFront().tick)
        XCTAssertGreaterThan(plainWorker.readFront().tick, 0)
    }

    func testPausedPumpRecordsNothing() throws {
        let (worker, _, directory) = try makeWorker()
        startCaveRun(worker)
        worker.setSimulationPaused(true)
        worker.pump(steps: 5)

        let url = try XCTUnwrap(try files(in: directory).first)
        XCTAssertEqual(try lines(of: url).count, 1, "the header only")
    }

    // MARK: - Rotation

    func testCaveRestartRotatesToANewFileStartingAtTickOne() throws {
        let (worker, recorder, directory) = try makeWorker()
        startCaveRun(worker)
        worker.pump(steps: 3)
        start(worker, .restart(newSeed: true))
        XCTAssertTrue(recorder.isRecording)
        worker.pump(steps: 2)

        let urls = try files(in: directory)
        XCTAssertEqual(urls.count, 2)
        XCTAssertEqual(try ticks(of: urls[0]), [1, 2, 3])
        XCTAssertEqual(try ticks(of: urls[1]), [1, 2])
        try assertHeader(urls[1], matches: try XCTUnwrap(worker.caveRunForTesting))
        XCTAssertNotEqual(try header(of: urls[0]).seed, try header(of: urls[1]).seed)
    }

    func testStreamedRestartRotates() throws {
        let (worker, _, directory) = try makeWorker()
        startStreamedRun(worker)
        worker.pump(steps: 3)
        start(worker, .restart(newSeed: false))
        worker.pump(steps: 2)

        let urls = try files(in: directory)
        XCTAssertEqual(urls.count, 2)
        XCTAssertEqual(try ticks(of: urls[0]), [1, 2, 3])
        XCTAssertEqual(try ticks(of: urls[1]), [1, 2])
        try assertStreamedHeader(urls[1], matches: try XCTUnwrap(worker.streamedRunForTesting))
    }

    func testNewRunAndNewStreamedRunEachStartAFile() throws {
        let (worker, _, directory) = try makeWorker()
        startCaveRun(worker)
        worker.pump(steps: 2)
        start(worker, .newStreamedRun(seed: DailyWorld.seeds[1], start: .spawnPad))
        worker.pump(steps: 2)
        start(worker, .newRun(seed: DailyWorld.seeds[2], modifiers: .noSanctuary))
        worker.pump(steps: 2)

        let urls = try files(in: directory)
        XCTAssertEqual(urls.count, 3)
        for url in urls {
            XCTAssertEqual(try ticks(of: url), [1, 2])
        }
        XCTAssertEqual(try header(of: urls[0]).seed, Self.seed)
        XCTAssertEqual(try header(of: urls[1]).seed, DailyWorld.seeds[1])
        XCTAssertEqual(try header(of: urls[1]).size.width, 16_384)
        XCTAssertEqual(try header(of: urls[2]).seed, DailyWorld.seeds[2])
        XCTAssertEqual(try header(of: urls[2]).modifiers, RunModifiers.noSanctuary.rawValue)
        try assertHeader(urls[2], matches: try XCTUnwrap(worker.caveRunForTesting))
    }

    func testLoadRunRotatesInACaveRun() throws {
        let (worker, _, directory) = try makeWorker()
        startCaveRun(worker)
        worker.pump(steps: 4)
        let run = try XCTUnwrap(worker.caveRunForTesting)
        let wandController = try XCTUnwrap(worker.wandControllerForTesting)
        let bytes = try SaveCodec().encodeRun(RunSavePreparation.saveState(run: run, wandController: wandController))

        start(worker, .loadRun(slot: 1, bytes: bytes, runIdentity: nil, request: 1))
        worker.pump(steps: 2)

        let urls = try files(in: directory)
        XCTAssertEqual(urls.count, 2)
        XCTAssertEqual(try ticks(of: urls[0]), [1, 2, 3, 4])
        XCTAssertEqual(try ticks(of: urls[1]), [1, 2])
        try assertHeader(urls[1], matches: try XCTUnwrap(worker.caveRunForTesting))
        XCTAssertEqual(try header(of: urls[1]).seed, run.seed)
    }

    func testLoadRunRotatesInAStreamedRun() throws {
        let (worker, _, directory) = try makeWorker()
        startStreamedRun(worker)
        worker.pump(steps: 4)
        let bytes = try RunSavePreparation.streamedSaveBytes(run: try XCTUnwrap(worker.streamedRunForTesting),
                                                             wands: worker.wandControllerForTesting)

        start(worker, .loadRun(slot: 1, bytes: bytes, runIdentity: nil, request: 1))
        worker.pump(steps: 2)

        let urls = try files(in: directory)
        XCTAssertEqual(urls.count, 2)
        XCTAssertEqual(try ticks(of: urls[0]), [1, 2, 3, 4])
        XCTAssertEqual(try ticks(of: urls[1]), [1, 2])
        try assertStreamedHeader(urls[1], matches: try XCTUnwrap(worker.streamedRunForTesting))
    }

    func testFailedLoadKeepsTheCurrentRecording() throws {
        let (worker, recorder, directory) = try makeWorker()
        startCaveRun(worker)
        worker.pump(steps: 3)
        start(worker, .loadRun(slot: 1, bytes: [1, 2, 3], runIdentity: nil, request: 1))
        XCTAssertTrue(recorder.isRecording)
        worker.pump(steps: 2)

        let urls = try files(in: directory)
        XCTAssertEqual(urls.count, 1)
        XCTAssertEqual(try ticks(of: urls[0]), [1, 2, 3, 4, 5])
    }

    func testFailedNextLevelKeepsTheCurrentRecording() throws {
        let (worker, recorder, directory) = try makeWorker()
        startCaveRun(worker, modifiers: .noSanctuary)
        worker.pump(steps: 3)
        worker.failsNextLevelBuildForTesting = true
        try completeLevel(worker)
        XCTAssertTrue(recorder.isRecording)
        worker.pump(steps: 2)

        let urls = try files(in: directory)
        XCTAssertEqual(urls.count, 1)
        XCTAssertEqual(try ticks(of: urls[0]), [1, 2, 3, 4, 5])
    }

    func testNextLevelWithoutSanctuaryRotatesWithTheNextLevelsHeader() throws {
        let (worker, _, directory) = try makeWorker()
        startCaveRun(worker, modifiers: .noSanctuary)
        worker.pump(steps: 3)
        try completeLevel(worker)
        worker.pump(steps: 2)

        let urls = try files(in: directory)
        XCTAssertEqual(urls.count, 2)
        XCTAssertEqual(try ticks(of: urls[0]), [1, 2, 3])
        XCTAssertEqual(try ticks(of: urls[1]), [1, 2])
        let next = try XCTUnwrap(worker.caveRunForTesting)
        XCTAssertEqual(next.level, 2)
        XCTAssertEqual(try header(of: urls[1]).level, 2)
        XCTAssertEqual(try header(of: urls[1]).seed, next.seed)
        try assertHeader(urls[1], matches: next)
    }

    func testSanctuaryEntryAndExitEachRotate() throws {
        let (worker, _, directory) = try makeWorker()
        startCaveRun(worker)
        worker.pump(steps: 3)
        try completeLevel(worker)
        worker.pump(steps: 2)
        worker.enqueueCommand(.exitSanctuary, targetTick: 0)
        worker.pump(steps: 2)

        let urls = try files(in: directory)
        XCTAssertEqual(urls.count, 3)
        XCTAssertEqual(try ticks(of: urls[0]), [1, 2, 3])
        XCTAssertEqual(try ticks(of: urls[1]), [1, 2])
        XCTAssertEqual(try header(of: urls[1]).biome, "sanctuary")
        XCTAssertEqual(try ticks(of: urls[2]), [1, 2])
        XCTAssertEqual(try header(of: urls[2]).level, 2)
        XCTAssertNotEqual(try header(of: urls[2]).biome, "sanctuary")
        try assertHeader(urls[2], matches: try XCTUnwrap(worker.caveRunForTesting))
    }

    func testSanctuaryPurchaseDoesNotRotate() throws {
        let (worker, recorder, directory) = try makeWorker()
        startCaveRun(worker)
        try completeLevel(worker)
        worker.pump(steps: 2)
        worker.enqueueCommand(.purchaseSanctuaryOffer(offerId: "no such offer"), targetTick: 0)
        worker.pump(steps: 2)
        XCTAssertTrue(recorder.isRecording)

        let urls = try files(in: directory)
        XCTAssertEqual(urls.count, 2, "the level file and the sanctuary file")
        XCTAssertEqual(try header(of: urls[1]).biome, "sanctuary")
        XCTAssertEqual(try ticks(of: urls[1]), [1, 2, 3, 4])
    }

    func testSanctuaryPerkTakeDoesNotRotate() throws {
        let (worker, recorder, directory) = try makeWorker()
        startCaveRun(worker)
        try completeLevel(worker)
        worker.pump(steps: 2)
        guard case .inSanctuary(let visit) = try XCTUnwrap(worker.caveRunForTesting).sanctuaryState else {
            return XCTFail("expected the sanctuary")
        }
        let offered = try XCTUnwrap(visit.perkChoice.offers.first)
        worker.enqueueCommand(.takeSanctuaryPerk(offered), targetTick: 0)
        worker.pump(steps: 2)
        XCTAssertEqual(worker.caveRunForTesting?.activePerks.contains(offered), true, "the take applied")
        XCTAssertTrue(recorder.isRecording)

        let urls = try files(in: directory)
        XCTAssertEqual(urls.count, 2, "the level file and the sanctuary file")
        XCTAssertEqual(try header(of: urls[1]).biome, "sanctuary")
        XCTAssertEqual(try ticks(of: urls[1]), [1, 2, 3, 4])
    }

    func testStartSandboxFinishesTheRecording() throws {
        let (worker, recorder, directory) = try makeWorker()
        startCaveRun(worker)
        worker.pump(steps: 3)
        start(worker, .startSandbox(sandboxFixture()))
        XCTAssertFalse(recorder.isRecording)
        worker.pump(steps: 5)

        let urls = try files(in: directory)
        XCTAssertEqual(urls.count, 1, "no file for the scenario")
        XCTAssertEqual(try ticks(of: urls[0]), [1, 2, 3])
        XCTAssertFalse(recorder.isRecording)
    }

    func testFailedRecordingStartLeavesTheWorkerSteppingUnrecorded() throws {
        let directory = try makeDirectory()
        let opens = OpenCounter()
        let recorder = ReplayRecorder(directory: directory, sessionId: "session", openSink: { url in
            if opens.next() == 2 {
                throw ReplayRecorderError.cannotOpen(path: url.path, reason: "refused by the test")
            }
            return try FileReplaySink(creatingFileAt: url)
        })
        let worker = SimulationWorker(replayRecorder: recorder, startingRunCache: hostTestStartingRunCache)
        startCaveRun(worker)
        worker.pump(steps: 3)
        start(worker, .restart(newSeed: false))
        XCTAssertFalse(recorder.isRecording)
        let tickAfterRestart = worker.readFront().tick
        worker.pump(steps: 4)

        let urls = try files(in: directory)
        XCTAssertEqual(urls.count, 1, "the second file was never opened")
        XCTAssertEqual(try ticks(of: urls[0]), [1, 2, 3], "the first file is closed and complete")
        XCTAssertFalse(recorder.isRecording)
        XCTAssertGreaterThan(worker.readFront().tick, tickAfterRestart, "the run keeps stepping")
    }

    // MARK: - Dead runs

    func testDeadCaveRunStillRecordsEachConsumedInput() throws {
        let (worker, _, directory) = try makeWorker()
        startCaveRun(worker)
        worker.pump(steps: 2)
        try killCaveRun(worker)
        worker.writeInput(moving(1))
        worker.pump(steps: 5)

        let url = try XCTUnwrap(try files(in: directory).first)
        XCTAssertEqual(try ticks(of: url), Array(1...7))
        let recorded = try tickLines(of: url)
        XCTAssertEqual(recorded.suffix(5).map(\.input.horizontal), [1, 1, 1, 1, 1])
    }

    func testDeadStreamedRunStillRecordsEachConsumedInput() throws {
        let (worker, _, directory) = try makeWorker()
        startStreamedRun(worker)
        worker.pump(steps: 2)
        var run = try XCTUnwrap(worker.streamedRunForTesting)
        run.testDamage(10_000, cause: .lava)
        worker.streamedRunForTesting = run
        XCTAssertEqual(worker.streamedRunForTesting?.vitals.outcome, .died)
        worker.writeInput(moving(1))
        worker.pump(steps: 5)

        let url = try XCTUnwrap(try files(in: directory).first)
        XCTAssertEqual(try ticks(of: url), Array(1...7))
        let recorded = try tickLines(of: url)
        XCTAssertEqual(recorded.suffix(5).map(\.input.horizontal), [1, 1, 1, 1, 1])
    }

    // MARK: - Ownership and stopping

    func testNonOwnerWorkerWritesNothingToASharedRecorder() throws {
        let directory = try makeDirectory()
        let recorder = makeRecorder(in: directory)
        let owner = SimulationWorker(replayRecorder: recorder, startingRunCache: hostTestStartingRunCache)
        let other = SimulationWorker(replayRecorder: recorder, startingRunCache: hostTestStartingRunCache)
        startCaveRun(owner)
        startCaveRun(other)
        XCTAssertTrue(recorder.isRecording)

        other.pump(steps: 5)
        owner.pump(steps: 5)
        other.pump(steps: 5)
        other.stop()
        XCTAssertTrue(recorder.isRecording, "a worker that never opened the file does not close it")

        let urls = try files(in: directory)
        XCTAssertEqual(urls.count, 1)
        XCTAssertEqual(try ticks(of: urls[0]), Array(1...5))
        XCTAssertNoThrow(try recorder.stopRecording(), "the owner's file has no latched error")
    }

    func testStopOnANeverStartedWorkerClosesTheFile() throws {
        let (worker, recorder, directory) = try makeWorker()
        startCaveRun(worker)
        worker.pump(steps: 3)
        XCTAssertTrue(recorder.isRecording)
        worker.stop()

        XCTAssertFalse(recorder.isRecording)
        let url = try XCTUnwrap(try files(in: directory).first)
        XCTAssertEqual(try ticks(of: url), [1, 2, 3])
    }

    func testStopOnAStartedWorkerClosesTheFile() throws {
        let (worker, recorder, directory) = try makeWorker()
        worker.start()
        var stopped = false
        defer {
            if !stopped { worker.stop() }
        }
        worker.setSimulationPaused(false)
        let request = worker.enqueueRunStart(.newRun(seed: Self.seed, modifiers: .none))
        XCTAssertTrue(poll { worker.runStartsApplied() >= request }, "run start never applied")
        XCTAssertTrue(recorder.isRecording)
        let url = try XCTUnwrap(try files(in: directory).first)
        XCTAssertTrue(poll { ((try? self.ticks(of: url))?.count ?? 0) >= 2 }, "no ticks recorded by the running thread")
        stopped = true
        worker.stop()

        XCTAssertFalse(recorder.isRecording)
        let recorded = try ticks(of: url)
        XCTAssertGreaterThanOrEqual(recorded.count, 2)
        XCTAssertEqual(recorded, recorded.indices.map { UInt64($0 + 1) }, "the file holds whole, consecutive ticks")
    }

    @MainActor
    func testGameModelPassesItsRecorderToTheWorker() throws {
        let directory = try makeDirectory()
        let recorder = makeRecorder(in: directory)
        let engine = AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()),
                                 engineStartMode: .skipped)
        let model = GameModel(settingsStorage: InMemorySettingsStorage(), audioEngine: engine,
                              startsSimulationThread: false, replayRecorder: recorder,
                              startingRunCache: hostTestStartingRunCache)
        XCTAssertFalse(recorder.isRecording)
        model.newRun(seed: Self.seed, modifiers: .none)
        model.simulationWorker.pump(steps: 3)

        XCTAssertTrue(recorder.isRecording)
        let url = try XCTUnwrap(try files(in: directory).first)
        XCTAssertEqual(try ticks(of: url), [1, 2, 3])
    }
}
