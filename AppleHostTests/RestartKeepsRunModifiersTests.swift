import XCTest
import GamePersistence
import GamePresentation
import SimulationCore
import InputAdapters
@testable import Noirpx

/// Restart and load flows preserve the run modifiers set by the most recent
/// `.newRun(seed:modifiers:)` command. A new run with different modifiers
/// replaces them; a streamed run clears them.
final class RestartKeepsRunModifiersTests: XCTestCase {

    private static let seed: UInt64 = DailyWorld.seed

    private func makeWorker() -> SimulationWorker {
        SimulationWorker(startingRunCache: hostTestStartingRunCache)
    }

    private func startNewRun(_ worker: SimulationWorker, seed: UInt64 = DailyWorld.seed, modifiers: RunModifiers = RunModifiers.none) {
        worker.enqueueRunStart(.newRun(seed: seed, modifiers: modifiers))
        worker.pump(steps: 0)
    }

    private func restart(_ worker: SimulationWorker, newSeed: Bool) {
        worker.enqueueRunStart(.restart(newSeed: newSeed))
        worker.pump(steps: 0)
    }

    private func saveAndLoadRun(_ worker: SimulationWorker, directory: URL) throws -> SimulationWorker {
        let run = try XCTUnwrap(worker.caveRunForTesting)
        let wandController = try XCTUnwrap(worker.wandControllerForTesting)
        let bytes = try SaveCodec().encodeRun(RunSavePreparation.saveState(run: run, wandController: wandController))

        // Loaded run gets its own recorder with a unique sessionId to avoid "alreadyRecording" conflict
        let loadedRecorder = ReplayRecorder(directory: directory, sessionId: "session-loaded")
        let loadedWorker = SimulationWorker(replayRecorder: loadedRecorder, startingRunCache: hostTestStartingRunCache)
        loadedWorker.enqueueRunStart(.loadRun(slot: 1, bytes: bytes, runIdentity: nil, request: 1))
        loadedWorker.pump(steps: 0)
        return loadedWorker
    }

    private func startStreamedRun(_ worker: SimulationWorker) {
        worker.enqueueRunStart(.newStreamedRun(seed: Self.seed, start: .spawnPad))
        worker.pump(steps: 0)
    }

    // MARK: - Restart preserves modifiers

    func testRestartKeepsModifiers() throws {
        let worker = makeWorker()
        startNewRun(worker, modifiers: .pacifist)

        restart(worker, newSeed: false)
        XCTAssertEqual(worker.caveRunForTesting?.modifiers, .pacifist, "restart with same seed preserves modifiers")
    }

    func testRestartNewSeedKeepsModifiers() throws {
        let worker = makeWorker()
        startNewRun(worker, modifiers: .hardcore)
        let originalSeed = try XCTUnwrap(worker.caveRunForTesting?.seed)

        restart(worker, newSeed: true)
        let newRun = try XCTUnwrap(worker.caveRunForTesting)
        XCTAssertEqual(newRun.modifiers, .hardcore, "restart with new seed preserves modifiers")
        XCTAssertNotEqual(newRun.seed, originalSeed, "new seed is different from original")
    }

    // MARK: - Load preserves modifiers

    func testLoadRunPreservesModifiers() throws {
        let (worker, directory, _) = try makeRecorderWorker()
        startNewRun(worker, modifiers: .pacifist)
        let loadedWorker = try saveAndLoadRun(worker, directory: directory)
        XCTAssertEqual(loadedWorker.caveRunForTesting?.modifiers, .pacifist, "loaded run has original modifiers")

        restart(loadedWorker, newSeed: false)
        XCTAssertEqual(loadedWorker.caveRunForTesting?.modifiers, .pacifist, "restart after load preserves modifiers")
    }

    // MARK: - New run clears/replaces modifiers

    func testNewRunClearsModifiers() throws {
        let worker = makeWorker()
        startNewRun(worker, modifiers: .pacifist)
        XCTAssertEqual(worker.caveRunForTesting?.modifiers, .pacifist)

        startNewRun(worker, seed: DailyWorld.seeds[1], modifiers: RunModifiers.none)
        XCTAssertEqual(worker.caveRunForTesting?.modifiers, RunModifiers.none, "newRun with RunModifiers.none replaces modifiers")

        restart(worker, newSeed: false)
        XCTAssertEqual(worker.caveRunForTesting?.modifiers, RunModifiers.none, "restart after newRun with RunModifiers.none keeps RunModifiers.none")
    }

    // MARK: - Boss arena start clears modifiers

    func testBossArenaStartClearsModifiers() throws {
        let worker = makeWorker()
        startNewRun(worker, modifiers: .pacifist)
        XCTAssertEqual(worker.caveRunSessionModifiersForTesting, .pacifist)

        worker.enqueueRunStart(.startBossArena(seed: Self.seed))
        worker.pump(steps: 0)
        XCTAssertEqual(worker.caveRunForTesting?.level, CaveRun.bossLevel)
        XCTAssertNotNil(worker.caveRunForTesting?.boss)
        XCTAssertEqual(worker.caveRunSessionModifiersForTesting, RunModifiers.none)

        restart(worker, newSeed: true)
        XCTAssertEqual(worker.caveRunForTesting?.modifiers, RunModifiers.none, "restart after the boss arena keeps RunModifiers.none")
    }

    // MARK: - Streamed run clears modifiers

    func testStreamedRunClearsModifiers() throws {
        let worker = makeWorker()
        startNewRun(worker, modifiers: .pacifist)
        XCTAssertEqual(worker.caveRunForTesting?.modifiers, .pacifist)

        startStreamedRun(worker)
        XCTAssertNil(worker.caveRunForTesting, "streamed run replaces cave run")

        // Streamed run clears modifiers to .none when installed
        // The session modifiers are .none (set in installStreamedRun)
        XCTAssertEqual(worker.caveRunSessionModifiersForTesting, RunModifiers.none)

        // Restart after streamed run continues the streamed run (existing behavior)
        restart(worker, newSeed: false)
        XCTAssertNil(worker.caveRunForTesting, "restart after streamed run continues streamed run")
        // Session modifiers remain .none
        XCTAssertEqual(worker.caveRunSessionModifiersForTesting, RunModifiers.none)
    }

    // MARK: - Replay header modifiers match run modifiers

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

    private func makeRecorderWorker() throws -> (worker: SimulationWorker, directory: URL, recorder: ReplayRecorder) {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("noirpx_test_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let recorder = ReplayRecorder(directory: directory, sessionId: "session")
        let worker = SimulationWorker(replayRecorder: recorder, startingRunCache: hostTestStartingRunCache)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return (worker, directory, recorder)
    }

    private func header(of url: URL, file: StaticString = #filePath, line: UInt = #line) throws -> HeaderLine {
        let data = try Data(contentsOf: url)
        let firstLine = try XCTUnwrap(String(data: data, encoding: .utf8)?
            .split(separator: "\n", omittingEmptySubsequences: true).first,
            "empty file", file: file, line: line)
        return try JSONDecoder().decode(HeaderLine.self, from: Data(firstLine.utf8))
    }

    private func replayFiles(in directory: URL) throws -> [URL] {
        try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "jsonl" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    func testReplayHeaderModifiersMatchRunModifiers_RestartSameSeed() throws {
        let (worker, directory, _) = try makeRecorderWorker()
        startNewRun(worker, modifiers: .pacifist)
        worker.pump(steps: 2)

        restart(worker, newSeed: false)
        worker.pump(steps: 2)

        let files = try replayFiles(in: directory)
        XCTAssertEqual(files.count, 2)

        let run = try XCTUnwrap(worker.caveRunForTesting)
        let header = try header(of: files[1])
        XCTAssertEqual(header.modifiers, run.modifiers.rawValue)
    }

    func testReplayHeaderModifiersMatchRunModifiers_RestartNewSeed() throws {
        let (worker, directory, _) = try makeRecorderWorker()
        startNewRun(worker, modifiers: .hardcore)
        worker.pump(steps: 2)

        restart(worker, newSeed: true)
        worker.pump(steps: 2)

        let files = try replayFiles(in: directory)
        XCTAssertEqual(files.count, 2)

        let run = try XCTUnwrap(worker.caveRunForTesting)
        let header = try header(of: files[1])
        XCTAssertEqual(header.modifiers, run.modifiers.rawValue)
    }

    func testReplayHeaderModifiersMatchRunModifiers_LoadRun() throws {
        let (worker, directory, _) = try makeRecorderWorker()
        startNewRun(worker, modifiers: .noSanctuary)
        worker.pump(steps: 3)

        let loadedWorker = try saveAndLoadRun(worker, directory: directory)
        loadedWorker.pump(steps: 2)

        // Load creates a new session file, so there are 2 files (original + loaded)
        let files = try replayFiles(in: directory)
        XCTAssertEqual(files.count, 2)

        let run = try XCTUnwrap(loadedWorker.caveRunForTesting)
        let header = try header(of: files[1])
        XCTAssertEqual(header.modifiers, run.modifiers.rawValue)
    }

    func testReplayHeaderModifiersMatchRunModifiers_NewRunClears() throws {
        let (worker, directory, _) = try makeRecorderWorker()
        startNewRun(worker, modifiers: .pacifist)
        worker.pump(steps: 2)

        startNewRun(worker, seed: DailyWorld.seeds[1], modifiers: RunModifiers.none)
        worker.pump(steps: 2)

        let files = try replayFiles(in: directory)
        XCTAssertEqual(files.count, 2)

        let run = try XCTUnwrap(worker.caveRunForTesting)
        let header = try header(of: files[1])
        XCTAssertEqual(header.modifiers, run.modifiers.rawValue)
    }

    func testReplayHeaderModifiersMatchRunModifiers_StreamedRunClears() throws {
        let (worker, directory, _) = try makeRecorderWorker()
        startNewRun(worker, modifiers: .pacifist)
        worker.pump(steps: 2)

        startStreamedRun(worker)
        worker.pump(steps: 2)

        // Streamed run has no modifiers in replay header (nil)
        // The session modifiers are cleared to .none when streamed run is installed
        let filesAfterStreamed = try replayFiles(in: directory)
        XCTAssertEqual(filesAfterStreamed.count, 2)

        _ = try XCTUnwrap(worker.streamedRunForTesting)
        let streamedHeader = try header(of: filesAfterStreamed[1])
        // Streamed runs have no modifiers in replay header
        XCTAssertNil(streamedHeader.modifiers)
        // But session modifiers are .none
        XCTAssertEqual(worker.caveRunSessionModifiersForTesting, RunModifiers.none)

        // Restart continues the streamed run
        restart(worker, newSeed: false)
        worker.pump(steps: 2)

        let files = try replayFiles(in: directory)
        XCTAssertEqual(files.count, 3)

        // The restarted streamed run also has no modifiers in replay header
        _ = try XCTUnwrap(worker.streamedRunForTesting)
        let restartedHeader = try header(of: files[2])
        XCTAssertNil(restartedHeader.modifiers)

        // Session modifiers remain .none
        XCTAssertEqual(worker.caveRunSessionModifiersForTesting, RunModifiers.none)
    }
}
