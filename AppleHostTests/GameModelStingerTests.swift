import GamePersistence
import GamePresentation
import XCTest
@testable import SimulationCore
@testable import Noirpx

/// The stingers `GameModel` plays at run moments, on never-started workers
/// (every tick and frame is the test's) and a `.skipped` audio engine, which
/// never finishes a stinger, so each play is a "start" or a "replace" line.
@MainActor
final class GameModelStingerTests: XCTestCase {

    private static let runSeed = DailyWorld.seed
    private static let runStart = "sting/run_start"
    private static let death = "sting/death"
    private static let newBest = "sting/new_best"
    private static let levelComplete = "sting/level_complete"
    private static let perkTaken = "sting/perk_taken"

    override func setUp() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("noirpx_test_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        SaveStore.setSharedForTesting(SaveStore(directory: directory))
    }

    override func tearDown() async throws {
        SaveStore.setSharedForTesting(nil)
    }

    // MARK: - Helpers

    private func makeModel() -> (model: GameModel, engine: AudioEngine, lines: LineCollector) {
        let engine = AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()),
                                 engineStartMode: .skipped)
        let lines = LineCollector()
        engine.setStingerLogSinkForTesting { lines.append($0) }
        let model = GameModel(settingsStorage: InMemorySettingsStorage(), audioEngine: engine,
                              startsSimulationThread: false, startingRunCache: hostTestStartingRunCache)
        return (model, engine, lines)
    }

    /// The stinger keys played so far, in order.
    private func playedKeys(engine: AudioEngine, lines: LineCollector) -> [String] {
        engine.flushMusicForTesting()
        let prefixes = ["stinger start ", "stinger replace "]
        return lines.all.compactMap { line in
            prefixes.first { line.hasPrefix($0) }.map { String(line.dropFirst($0.count)) }
        }
    }

    /// One worker tick and one frame at a time until the loading screen is dismissed.
    private func pumpRunStart(_ model: GameModel) {
        let deadline = Date().addingTimeInterval(hostTestHangLimit)
        while model.loadingProgress != nil, Date() < deadline {
            model.simulationWorker.pump(steps: 1)
            model.update(at: ProcessInfo.processInfo.systemUptime)
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        XCTAssertNil(model.loadingProgress, "Loading screen never dismissed")
    }

    /// `rounds` worker ticks, each followed by one frame.
    private func pumpRounds(_ model: GameModel, _ rounds: Int) {
        for _ in 0..<rounds {
            model.simulationWorker.pump(steps: 1)
            model.update(at: ProcessInfo.processInfo.systemUptime)
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
    }

    /// Pumps worker ticks and frames until the model settles its pending save
    /// or load; returns how it settled.
    private func pumpUntilSettled(_ model: GameModel, steps: Int = 0) -> GameModel.RunRequestEvent? {
        var settled: GameModel.RunRequestEvent?
        model.onRunRequestSettled = { settled = $0 }
        defer { model.onRunRequestSettled = nil }
        let deadline = Date().addingTimeInterval(hostTestHangLimit)
        while settled == nil, Date() < deadline {
            model.simulationWorker.pump(steps: steps)
            model.update(at: ProcessInfo.processInfo.systemUptime)
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        model.update(at: ProcessInfo.processInfo.systemUptime)
        return settled
    }

    /// Frames (no worker ticks) until `condition` holds or the hang limit passes.
    private func pumpFrames(_ model: GameModel, until condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(hostTestHangLimit)
        while !condition(), Date() < deadline {
            model.update(at: ProcessInfo.processInfo.systemUptime)
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        return condition()
    }

    /// Starts a Cave Run of `seed` from the title screen and waits for its first frame.
    private func startCaveRun(_ model: GameModel, seed: UInt64? = nil) {
        model.startTitleRun(seed: seed ?? Self.runSeed)
        pumpRunStart(model)
        XCTAssertNotNil(model.simulationWorker.caveRunForTesting)
    }

    /// Falls to the exit band of the first level, as in
    /// `LevelCompleteTransitionTests`, and lets the model's frame on the latch
    /// ask for the next level, which opens the sanctuary.
    private func enterSanctuary(_ model: GameModel,
                                file: StaticString = #filePath, line: UInt = #line) throws {
        XCTAssertEqual(model.currentBundle?.level, 1, file: file, line: line)
        for _ in 0..<600 where model.currentBundle?.isLevelComplete != true {
            try fallOneTick(model, file: file, line: line)
            if model.currentBundle?.isLevelComplete != true {
                model.update(at: ProcessInfo.processInfo.systemUptime)
            }
        }
        XCTAssertEqual(model.currentBundle?.isLevelComplete, true, "the exit band was not reached",
                       file: file, line: line)
        model.update(at: ProcessInfo.processInfo.systemUptime)
        model.simulationWorker.pump(steps: 0)
        model.update(at: ProcessInfo.processInfo.systemUptime)
        XCTAssertEqual(try sanctuaryVisit(model, file: file, line: line).level, 2, file: file, line: line)
    }

    private func sanctuaryVisit(_ model: GameModel,
                                file: StaticString = #filePath, line: UInt = #line) throws -> SanctuaryVisit {
        guard case .inSanctuary(let visit) = model.sanctuaryState else {
            return try XCTUnwrap(nil as SanctuaryVisit?, "not in the sanctuary", file: file, line: line)
        }
        return visit
    }

    /// Takes the sanctuary's exit and waits for level 2's first frame.
    private func exitSanctuary(_ model: GameModel,
                               file: StaticString = #filePath, line: UInt = #line) throws {
        let generation = try XCTUnwrap(model.currentBundle, file: file, line: line).runGeneration
        model.handleActionTag(.exitSanctuary)
        model.simulationWorker.pump(steps: 0)
        model.update(at: ProcessInfo.processInfo.systemUptime)
        XCTAssertEqual(model.sanctuaryState, .notInSanctuary, file: file, line: line)
        let bundle = try XCTUnwrap(model.currentBundle, file: file, line: line)
        XCTAssertEqual(bundle.level, 2, file: file, line: line)
        XCTAssertGreaterThan(bundle.runGeneration, generation, file: file, line: line)
    }

    /// Saves the run to `slot`; with `quit`, as Save & Quit, back to the title.
    private func saveRun(_ model: GameModel, slot: Int, quit: Bool = false,
                         file: StaticString = #filePath, line: UInt = #line) {
        model.saveRun(slot: slot, quitOnSuccess: quit)
        XCTAssertEqual(pumpUntilSettled(model), .saveCompleted, file: file, line: line)
        if quit {
            XCTAssertEqual(model.appScreen, .title, file: file, line: line)
        }
    }

    /// Kills the worker's Cave Run, steps it once, and waits for the death screen.
    private func killCaveRun(_ model: GameModel, file: StaticString = #filePath, line: UInt = #line) throws {
        let worker = model.simulationWorker
        var run = try XCTUnwrap(worker.caveRunForTesting, file: file, line: line)
        run.killPlayer(cause: .lava)
        worker.caveRunForTesting = run
        worker.pump(steps: 1)
        XCTAssertEqual(worker.caveRunForTesting?.outcome, .died, file: file, line: line)
        XCTAssertTrue(pumpFrames(model) { model.appScreen == .died }, "no death screen", file: file, line: line)
    }

    /// Puts the character `depth` cells under the world spawn, then kills the Cave Run there.
    private func killCaveRun(_ model: GameModel, atDepth depth: Int,
                             file: StaticString = #filePath, line: UInt = #line) throws {
        let worker = model.simulationWorker
        var run = try XCTUnwrap(worker.caveRunForTesting, file: file, line: line)
        XCTAssertEqual(run.outcome, .playing, file: file, line: line)
        run.character = FixtureCharacter(
            position: CellPosition(x: run.character.position.x, y: run.world.spawn.y - depth)
        )
        worker.caveRunForTesting = run
        try killCaveRun(model, file: file, line: line)
        let front = worker.readFront()
        XCTAssertEqual(front.worldSpawnY - front.character.position.y, depth, file: file, line: line)
    }

    /// Restarts the dead run on its seed and waits for the new run's first frame.
    private func restartAfterDeath(_ model: GameModel, file: StaticString = #filePath, line: UInt = #line) {
        let deadGeneration = model.simulationWorker.readFront().runGeneration
        model.restart(newSeed: false)
        pumpRunStart(model)
        XCTAssertGreaterThan(model.simulationWorker.readFront().runGeneration, deadGeneration,
                             file: file, line: line)
        XCTAssertEqual(model.appScreen, .playing, file: file, line: line)
    }

    /// Writes a Cave Run of `seed` into `slot` of the shared store with its
    /// bytes from index 24 on set to 0xFF: header and sidecar stay valid, the
    /// worker's decode rejects it as damaged content.
    private func writeDamagedCaveSave(seed: UInt64, slot: Int) throws {
        var run = try CaveRun(seed: seed, width: 256, height: 128, level: 1)
        for _ in 0..<10 {
            try run.advance(horizontal: 0, jump: false)
        }
        let wand = run.wands[0]
        let controller = WandController(
            wand: wand,
            manaPool: ManaPool(maximum: wand.manaMax, regenerationPerTick: wand.manaRegenPerTick,
                               startingMana: wand.manaMax),
            seed: run.seed,
            wandIndex: 0
        )
        var bytes = try SaveCodec().encodeRun(
            try RunSavePreparation.saveState(run: run, wandController: controller)
        )
        let metadata = SaveSlotMetadataExtraction().metadata(from: run, slot: slot, date: Date(),
                                                             fileSize: bytes.count)
        for index in 24..<bytes.count { bytes[index] = 0xFF }
        try SaveStore.effectiveShared.save(slot: slot, runBytes: bytes, metadata: metadata)
        XCTAssertThrowsError(try SaveCodec().decodeRun(bytes)) { error in
            XCTAssertEqual(RunLoadFailureKind(error), .damagedContent, "\(error)")
        }
    }

    // MARK: - Tests

    func testNewRunPlaysRunStartOnce() {
        let (model, engine, lines) = makeModel()
        startCaveRun(model)
        pumpRounds(model, 5)
        XCTAssertEqual(playedKeys(engine: engine, lines: lines), [Self.runStart])
    }

    func testDeathThenRestartPlaysDeathThenRunStart() throws {
        let (model, engine, lines) = makeModel()
        startCaveRun(model)
        try killCaveRun(model)
        XCTAssertEqual(playedKeys(engine: engine, lines: lines), [Self.runStart, Self.death])
        let seed = try XCTUnwrap(model.simulationWorker.caveRunForTesting?.seed)

        model.restart(newSeed: false)
        pumpRunStart(model)
        XCTAssertEqual(playedKeys(engine: engine, lines: lines), [Self.runStart, Self.death, Self.runStart])
        XCTAssertEqual(model.simulationWorker.caveRunForTesting?.seed, seed, "a restart keeps the seed")
    }

    func testSessionBestDepthFollowsEveryCaveDeath() throws {
        let (model, _, _) = makeModel()
        startCaveRun(model)
        try killCaveRun(model, atDepth: 10)
        XCTAssertEqual(model.sessionBestDepth, 10)

        restartAfterDeath(model)
        try killCaveRun(model, atDepth: 30)
        XCTAssertEqual(model.sessionBestDepth, 30, "a deeper second death raises the best")

        restartAfterDeath(model)
        try killCaveRun(model, atDepth: 20)
        XCTAssertEqual(model.sessionBestDepth, 30, "a shallower death keeps the best")
    }

    func testDeeperSecondDeathPlaysNewBestOncePerDeath() throws {
        let (model, engine, lines) = makeModel()
        startCaveRun(model)
        try killCaveRun(model, atDepth: 10)
        restartAfterDeath(model)
        try killCaveRun(model, atDepth: 30)
        restartAfterDeath(model)
        try killCaveRun(model, atDepth: 20)
        XCTAssertEqual(playedKeys(engine: engine, lines: lines),
                       [Self.runStart, Self.death, Self.runStart, Self.newBest, Self.runStart, Self.death])
    }

    func testNewSeedRunAfterDeathPlaysRunStart() throws {
        let (model, engine, lines) = makeModel()
        startCaveRun(model)
        try killCaveRun(model)
        let seed = try XCTUnwrap(model.simulationWorker.caveRunForTesting?.seed)

        model.restart(newSeed: true)
        pumpRunStart(model)
        XCTAssertNotEqual(model.simulationWorker.caveRunForTesting?.seed, seed)
        XCTAssertEqual(playedKeys(engine: engine, lines: lines), [Self.runStart, Self.death, Self.runStart])
    }

    func testSanctuaryAndExitPlayLevelCompleteOnce() throws {
        let (model, engine, lines) = makeModel()
        startCaveRun(model)
        XCTAssertEqual(playedKeys(engine: engine, lines: lines), [Self.runStart])

        try enterSanctuary(model)
        pumpRounds(model, 5)
        try exitSanctuary(model)
        pumpRounds(model, 5)

        XCTAssertEqual(playedKeys(engine: engine, lines: lines), [Self.runStart, Self.levelComplete])
    }

    func testTakingAPerkPlaysPerkTakenOnce() throws {
        let (model, engine, lines) = makeModel()
        startCaveRun(model)
        try enterSanctuary(model)
        let keysBefore = playedKeys(engine: engine, lines: lines)
        XCTAssertEqual(keysBefore, [Self.runStart], "the level rises at the sanctuary's exit")
        let perk = try XCTUnwrap(try sanctuaryVisit(model).perkChoice.offers.first)
        let perkCount = model.activePerks.count

        model.handleActionTag(.takeSanctuaryPerk(perk))
        pumpRounds(model, 5)
        XCTAssertEqual(model.activePerks.count, perkCount + 1)
        XCTAssertEqual(playedKeys(engine: engine, lines: lines), keysBefore + [Self.perkTaken])

        try exitSanctuary(model)
        pumpRounds(model, 5)
        XCTAssertEqual(playedKeys(engine: engine, lines: lines),
                       keysBefore + [Self.perkTaken, Self.levelComplete])
    }

    func testDailyRunPlaysRunStart() {
        let (model, engine, lines) = makeModel()
        let date = Date()
        model.dailyDateProvider = { date }

        model.handleActionTag(.titleDailyRun)
        pumpRunStart(model)
        pumpRounds(model, 5)

        XCTAssertEqual(model.appScreen, .playing)
        XCTAssertEqual(model.simulationWorker.caveRunForTesting?.seed, SimulationCore.DailySeed.seed(for: date))
        XCTAssertEqual(playedKeys(engine: engine, lines: lines), [Self.runStart])
    }

    func testContinueFromPausePlaysNoStinger() {
        let (model, engine, lines) = makeModel()
        startCaveRun(model)
        pumpRounds(model, 3)
        XCTAssertEqual(playedKeys(engine: engine, lines: lines), [Self.runStart])

        model.handleActionTag(.pauseGame)
        XCTAssertEqual(model.appScreen, .paused)
        XCTAssertTrue(model.isPaused)
        pumpRounds(model, 3)
        let paused = model.simulationWorker.readFront()

        model.handleActionTag(.pauseResume)
        XCTAssertEqual(model.appScreen, .playing)
        XCTAssertFalse(model.isPaused)
        pumpRounds(model, 5)

        let resumed = model.simulationWorker.readFront()
        XCTAssertGreaterThan(resumed.totalSteps, paused.totalSteps, "the run plays on after Continue")
        XCTAssertEqual(resumed.level, 1, "a level 1 frame of a forgotten run would play run_start")
        XCTAssertEqual(playedKeys(engine: engine, lines: lines), [Self.runStart])
    }

    /// A silent first frame after Continue would lose a moment the model had
    /// not seen yet when the pause started.
    func testPerkAppliedDuringAPausePlaysOnceAfterContinue() throws {
        let (model, engine, lines) = makeModel()
        startCaveRun(model)
        try enterSanctuary(model)
        let keysBefore = playedKeys(engine: engine, lines: lines)
        let perk = try XCTUnwrap(try sanctuaryVisit(model).perkChoice.offers.first)
        let perkCount = model.activePerks.count

        model.handleActionTag(.takeSanctuaryPerk(perk))
        model.handleActionTag(.pauseGame)
        XCTAssertEqual(model.appScreen, .paused)
        pumpRounds(model, 3)
        XCTAssertEqual(model.activePerks.count, perkCount + 1, "the worker applied the perk in the pause")
        XCTAssertEqual(playedKeys(engine: engine, lines: lines), keysBefore, "a paused model takes no frame")

        model.handleActionTag(.pauseResume)
        XCTAssertEqual(model.appScreen, .playing)
        pumpRounds(model, 5)
        XCTAssertEqual(playedKeys(engine: engine, lines: lines), keysBefore + [Self.perkTaken])
    }

    func testCompletedLoadPlaysNoStinger() throws {
        let (model, engine, lines) = makeModel()
        startCaveRun(model)
        saveRun(model, slot: 1, quit: true)
        let keysBefore = playedKeys(engine: engine, lines: lines)
        XCTAssertEqual(keysBefore, [Self.runStart])

        try model.loadRun(slot: 1)
        XCTAssertEqual(pumpUntilSettled(model), .loadCompleted)
        model.update(at: ProcessInfo.processInfo.systemUptime)
        pumpRounds(model, 5)

        XCTAssertEqual(playedKeys(engine: engine, lines: lines), keysBefore)
        XCTAssertEqual(model.simulationWorker.readFront().level, 1)
        engine.flushMusicForTesting()
        XCTAssertEqual(engine.musicChangeLogForTesting.last?.hasPrefix("biome/"), true,
                       "the loaded run's frames were accepted")
    }

    func testFailedLoadPlaysNoStinger() throws {
        let (model, engine, lines) = makeModel()
        startCaveRun(model)
        pumpRounds(model, 3)
        XCTAssertEqual(playedKeys(engine: engine, lines: lines), [Self.runStart])
        let before = model.simulationWorker.readFront()

        try writeDamagedCaveSave(seed: Self.runSeed, slot: 1)
        try model.loadRun(slot: 1)
        XCTAssertEqual(pumpUntilSettled(model), .loadFailed)
        pumpRounds(model, 5)

        let after = model.simulationWorker.readFront()
        XCTAssertGreaterThan(after.totalSteps, before.totalSteps, "the run plays on after the failed load")
        XCTAssertEqual(after.runGeneration, before.runGeneration, "the failed load kept the run generation")
        XCTAssertEqual(after.level, 1)
        XCTAssertEqual(playedKeys(engine: engine, lines: lines), [Self.runStart])
    }

    func testReturnToTitleThenNewRunPlaysRunStartOnce() {
        let (model, engine, lines) = makeModel()
        startCaveRun(model)
        pumpRounds(model, 2)
        model.returnToTitle()
        model.update(at: ProcessInfo.processInfo.systemUptime)
        XCTAssertEqual(model.appScreen, .title)

        startCaveRun(model, seed: DailyWorld.seeds[1])
        pumpRounds(model, 5)
        XCTAssertEqual(playedKeys(engine: engine, lines: lines), [Self.runStart, Self.runStart])
    }

    func testSandboxRunPlaysNoStinger() {
        let (model, engine, lines) = makeModel()
        model.openSandboxList()
        XCTAssertEqual(model.appScreen, .sandboxList)
        XCTAssertFalse(model.sandboxCatalog.isEmpty)
        model.startSandbox(index: 0)
        XCTAssertEqual(model.appScreen, .sandbox)
        model.simulationWorker.pump(steps: 0)
        model.update(at: ProcessInfo.processInfo.systemUptime)
        pumpRounds(model, 10)
        XCTAssertNotNil(model.simulationWorker.readFront().sandbox)
        XCTAssertEqual(playedKeys(engine: engine, lines: lines), [])
    }

    func testAcceptRunFrameSeamPlaysNoStinger() {
        let (model, engine, lines) = makeModel()
        let input = MusicBundleInput(seed: 11, level: 1, biomeName: CaveBiomeRoster.biomeName(forLevel: 1),
                                     inSanctuary: false, isStreamed: false)
        model.acceptRunFrameForTesting(input)
        model.acceptRunFrameForTesting(input)
        XCTAssertEqual(playedKeys(engine: engine, lines: lines), [])
    }
}

private final class LineCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var lines: [String] = []
    var all: [String] { lock.withLock { lines } }
    func append(_ line: String) { lock.withLock { lines.append(line) } }
}
