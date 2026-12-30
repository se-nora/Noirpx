import XCTest
import GamePersistence
import GamePresentation
@testable import SimulationCore
@testable import Noirpx

/// Tests for GameModel.dailyRun() daily challenge command path.
@MainActor
final class DailyRunTests: XCTestCase {

    private func makeModel() -> GameModel {
        GameModel(settingsStorage: InMemorySettingsStorage())
    }

    func testDailyRunEnqueuesCorrectSeed() throws {
        let model = makeModel()

        // Keep the worker from consuming the command before the test reads it.
        // Restarted on exit because GameModel.deinit stops it again.
        model.simulationWorker.stop()
        defer { model.simulationWorker.start() }

        // Verify initial state
        XCTAssertEqual(model.appScreen, .title)

        // Call dailyRun
        model.dailyRun()

        // Verify state changes
        XCTAssertEqual(model.appScreen, .playing)
        XCTAssertEqual(model.titleSeed, SimulationCore.DailySeed.seed(for: Date()))

        // Verify the enqueued command has the correct seed
        let commands = model.simulationWorker.drainTestCommands(upToTick: 0)
        let newRunCommands = commands.compactMap { cmd -> UInt64? in
            if case let .newRun(seed: seed?, modifiers: .none) = cmd {
                return seed
            }
            return nil
        }
        XCTAssertEqual(newRunCommands.count, 1, "Exactly one newRun command should be enqueued")
        XCTAssertEqual(newRunCommands.first, SimulationCore.DailySeed.seed(for: Date()))
    }

    func testDailyRunSetsTitleSeedToDailySeed() throws {
        let model = makeModel()
        let expectedSeed = SimulationCore.DailySeed.seed(for: Date())

        model.dailyRun()

        XCTAssertEqual(model.titleSeed, expectedSeed, "titleSeed must be set to today's daily seed")
    }

    func testDailyRunResetsStateLikeNewRun() throws {
        let model = makeModel()

        // Set some state that should be reset
        model.brushRadius = 5
        model.isPaused = true

        model.dailyRun()

        // newRun resets these to defaults
        XCTAssertEqual(model.brushRadius, 1)
        XCTAssertFalse(model.isPaused)
    }

    func testHandleActionTagRoutesTitleDailyRunToDailyRun() throws {
        let model = makeModel()
        
        // Keep the worker from consuming the command before the test reads it.
        // Restarted on exit because GameModel.deinit stops it again.
        model.simulationWorker.stop()
        defer { model.simulationWorker.start() }

        // Inject a fixed date provider for deterministic testing
        let fixedDate = Date(timeIntervalSince1970: 1_700_000_000) // 2023-11-14
        model.dailyDateProvider = { fixedDate }
        let expectedSeed = SimulationCore.DailySeed.seed(for: fixedDate)

        // Call handleActionTag with .titleDailyRun
        model.handleActionTag(.titleDailyRun)

        // Verify state changes match dailyRun()
        XCTAssertEqual(model.appScreen, .playing)
        XCTAssertEqual(model.titleSeed, expectedSeed)

        // Verify the enqueued command has the correct seed
        let commands = model.simulationWorker.drainTestCommands(upToTick: 0)
        let newRunCommands = commands.compactMap { cmd -> UInt64? in
            if case let .newRun(seed: seed?, modifiers: .none) = cmd {
                return seed
            }
            return nil
        }
        XCTAssertEqual(newRunCommands.count, 1, "Exactly one newRun command should be enqueued")
        XCTAssertEqual(newRunCommands.first, expectedSeed)
    }

    // MARK: - Daily best depth recording

    /// 2023-11-14 22:00 UTC.
    private let start = Date(timeIntervalSince1970: 1_699_999_200)

    private var startHash: Int { GameModel.dateHash(for: start) }

    // MARK: Helpers (copies of `RunSavePermadeathHostTests`'s)

    /// Installs an empty temporary shared save store, removed on teardown.
    private func installTemporaryStore() {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("noirpx_daily_best_slots_\(UUID().uuidString)")
        SaveStore.setSharedForTesting(SaveStore(directory: directory))
        addTeardownBlock {
            SaveStore.setSharedForTesting(nil)
            try? FileManager.default.removeItem(at: directory)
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

    /// Pumps `steps` worker ticks and one frame at a time until the model
    /// settles its pending save or load; returns how it settled.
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

    private func load(_ model: GameModel, slot: Int,
                      file: StaticString = #filePath, line: UInt = #line) throws {
        try model.loadRun(slot: slot)
        XCTAssertEqual(pumpUntilSettled(model), .loadCompleted, file: file, line: line)
    }

    private func advancedCaveRun(seed: UInt64) throws -> CaveRun {
        var run = try CaveRun(seed: seed, width: 256, height: 128, level: 1)
        for _ in 0..<10 {
            try run.advance(horizontal: 0, jump: false)
        }
        return run
    }

    private func startingWandController(of run: CaveRun) -> WandController {
        let wand = run.wands[0]
        return WandController(
            wand: wand,
            manaPool: ManaPool(maximum: wand.manaMax, regenerationPerTick: wand.manaRegenPerTick,
                               startingMana: wand.manaMax),
            seed: run.seed,
            wandIndex: 0
        )
    }

    private func writeSlot(_ slot: Int, bytes: [UInt8], run: CaveRun) throws {
        let metadata = SaveSlotMetadataExtraction().metadata(from: run, slot: slot, date: Date(),
                                                             fileSize: bytes.count)
        try SaveStore.effectiveShared.save(slot: slot, runBytes: bytes, metadata: metadata)
    }

    /// Writes a Cave Run of `seed` advanced by 10 ticks into `slot` of the
    /// shared store, as a build without run identities did: no identity.
    private func writeCaveSave(seed: UInt64, slot: Int) throws {
        let run = try advancedCaveRun(seed: seed)
        let bytes = try SaveCodec().encodeRun(
            try RunSavePreparation.saveState(run: run, wandController: startingWandController(of: run))
        )
        try writeSlot(slot, bytes: bytes, run: run)
    }

    // MARK: Helpers (this suite)

    /// A model on a never-started worker over a fresh temporary store whose
    /// daily date is `date`.
    private func makePumpedModel(settings: InMemorySettingsStorage, date: Date) -> GameModel {
        installTemporaryStore()
        let model = GameModel(settingsStorage: settings, startsSimulationThread: false,
                              startingRunCache: hostTestStartingRunCache)
        model.dailyDateProvider = { date }
        return model
    }

    /// The depth of the newest published bundle, as the HUD shows it.
    private func frontDepth(_ model: GameModel) -> Int {
        let front = model.simulationWorker.readFront()
        return front.worldSpawnY - front.character.position.y
    }

    /// Places the character `k` cells above the world spawn, steps the worker
    /// once and one frame; returns the depth the published bundle reports.
    private func moveCharacter(_ model: GameModel, toDepth k: Int,
                               file: StaticString = #filePath, line: UInt = #line) throws -> Int {
        let worker = model.simulationWorker
        var run = try XCTUnwrap(worker.caveRunForTesting, file: file, line: line)
        run.character = FixtureCharacter(
            position: CellPosition(x: run.character.position.x, y: run.world.spawn.y - k)
        )
        worker.caveRunForTesting = run
        worker.pump(steps: 1)
        model.update(at: ProcessInfo.processInfo.systemUptime)
        return frontDepth(model)
    }

    /// Moves to depth `k`, kills the run and returns the deepest depth the run
    /// published: the moved depth or the death bundle's, whichever is larger.
    private func moveAndKill(_ model: GameModel, toDepth k: Int,
                             file: StaticString = #filePath, line: UInt = #line) throws -> Int {
        let moved = try moveCharacter(model, toDepth: k, file: file, line: line)
        XCTAssertGreaterThan(moved, 0, file: file, line: line)
        try killCaveRun(model, file: file, line: line)
        return max(moved, frontDepth(model))
    }

    // MARK: Tests

    func testDailyRunDeathRecordsDeepestDepthUnderStartDay() throws {
        let model = makePumpedModel(settings: InMemorySettingsStorage(), date: start)

        model.dailyRun()
        pumpRunStart(model)
        let depth = try moveAndKill(model, toDepth: 30)

        XCTAssertGreaterThan(depth, 0)
        XCTAssertEqual(model.dailyBestDepth(dateHash: startHash), depth)
    }

    func testSecondDailyDeathSameDayKeepsMaximum() throws {
        let model = makePumpedModel(settings: InMemorySettingsStorage(), date: start)

        model.dailyRun()
        pumpRunStart(model)
        let first = try moveAndKill(model, toDepth: 30)
        XCTAssertGreaterThan(first, 0)
        XCTAssertEqual(model.dailyBestDepth(dateHash: startHash), first)
        model.handleActionTag(.deathToTitle)

        model.dailyRun()
        pumpRunStart(model)
        let second = try moveAndKill(model, toDepth: 10)
        XCTAssertLessThan(second, first)
        XCTAssertEqual(model.dailyBestDepth(dateHash: startHash), first)
        model.handleActionTag(.deathToTitle)

        model.dailyRun()
        pumpRunStart(model)
        let third = try moveAndKill(model, toDepth: 50)
        XCTAssertGreaterThan(third, first)
        XCTAssertEqual(model.dailyBestDepth(dateHash: startHash), third)
    }

    func testReturnToTitleRecordsDeepestNotCurrent() throws {
        let model = makePumpedModel(settings: InMemorySettingsStorage(), date: start)

        model.dailyRun()
        pumpRunStart(model)
        let deepest = try moveCharacter(model, toDepth: 40)
        XCTAssertGreaterThan(deepest, 0)
        let current = try moveCharacter(model, toDepth: 10)
        XCTAssertLessThan(current, deepest)
        XCTAssertEqual(model.simulationWorker.readFront().outcome, .playing)
        XCTAssertEqual(model.dailyBestDepth(dateHash: startHash), 0, "nothing is recorded while the run lives")

        model.returnToTitle()

        XCTAssertEqual(model.dailyBestDepth(dateHash: startHash), deepest)
    }

    func testDeathThenTitleDoesNotRecordAgain() throws {
        let settings = InMemorySettingsStorage()
        let model = makePumpedModel(settings: settings, date: start)

        model.dailyRun()
        pumpRunStart(model)
        let depth = try moveAndKill(model, toDepth: 30)
        XCTAssertGreaterThan(depth, 0)
        XCTAssertEqual(model.dailyBestDepth(dateHash: startHash), depth)
        settings.set(0, forKey: "noirpx.dailyBest.\(startHash)")

        model.handleActionTag(.deathToTitle)

        XCTAssertEqual(model.dailyBestDepth(dateHash: startHash), 0)
    }

    func testRestartDuringDailyRunRecordsAndEndsDailyIdentity() throws {
        let model = makePumpedModel(settings: InMemorySettingsStorage(), date: start)

        model.dailyRun()
        pumpRunStart(model)
        let depth = try moveCharacter(model, toDepth: 30)
        XCTAssertGreaterThan(depth, 0)

        model.restart()

        XCTAssertEqual(model.dailyBestDepth(dateHash: startHash), depth)
        pumpRunStart(model)
        let later = try moveAndKill(model, toDepth: 60)
        XCTAssertGreaterThan(later, depth)
        XCTAssertEqual(model.dailyBestDepth(dateHash: startHash), depth, "the restarted run is not a daily run")
    }

    func testNormalNewRunRecordsNothing() throws {
        let model = makePumpedModel(settings: InMemorySettingsStorage(), date: start)

        model.newRun()
        pumpRunStart(model)
        _ = try moveAndKill(model, toDepth: 30)

        XCTAssertEqual(model.dailyBestDepth(dateHash: startHash), 0)
    }

    func testSeededRunWithDailySeedRecordsNothing() throws {
        let model = makePumpedModel(settings: InMemorySettingsStorage(), date: start)

        model.startTitleRun(seed: SimulationCore.DailySeed.seed(for: start))
        pumpRunStart(model)
        _ = try moveAndKill(model, toDepth: 30)
        model.handleActionTag(.deathToTitle)

        XCTAssertEqual(model.dailyBestDepth(dateHash: startHash), 0)
    }

    func testLoadedRunRecordsNothing() throws {
        let model = makePumpedModel(settings: InMemorySettingsStorage(), date: start)
        try writeCaveSave(seed: SimulationCore.DailySeed.seed(for: start), slot: 1)

        try load(model, slot: 1)
        _ = try moveAndKill(model, toDepth: 30)

        XCTAssertEqual(model.dailyBestDepth(dateHash: startHash), 0)
    }

    func testRunCrossingMidnightRecordsUnderStartDay() throws {
        // 2023-11-14 23:59 UTC, then two minutes later on 2023-11-15.
        let lateStart = Date(timeIntervalSince1970: 1_700_006_340)
        let next = lateStart.addingTimeInterval(120)
        let lateHash = GameModel.dateHash(for: lateStart)
        let nextHash = GameModel.dateHash(for: next)
        XCTAssertNotEqual(lateHash, nextHash)
        let model = makePumpedModel(settings: InMemorySettingsStorage(), date: lateStart)

        model.dailyRun()
        pumpRunStart(model)
        model.dailyDateProvider = { next }
        let depth = try moveAndKill(model, toDepth: 30)
        model.handleActionTag(.deathToTitle)

        XCTAssertGreaterThan(depth, 0)
        XCTAssertEqual(model.dailyBestDepth(dateHash: lateHash), depth)
        XCTAssertEqual(model.dailyBestDepth(dateHash: nextHash), 0)
        XCTAssertEqual(model.displayState?.dailyBestDepth, 0)
    }

    func testTitleStateShowsTodaysBest() throws {
        let model = makePumpedModel(settings: InMemorySettingsStorage(), date: start)

        model.dailyRun()
        pumpRunStart(model)
        let depth = try moveAndKill(model, toDepth: 30)
        XCTAssertGreaterThan(depth, 0)
        model.handleActionTag(.deathToTitle)

        XCTAssertEqual(model.appScreen, .title)
        XCTAssertEqual(model.displayState?.dailyBestDepth, depth)
    }
}
