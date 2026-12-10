import GamePersistence
import SimulationCore
import XCTest
@testable import Noirpx

/// A Cave Run stands still once it latches completion at the exit band, so the
/// host has to ask for the next level. Runs are driven through the unstarted
/// worker: every tick and every frame update is one the test makes.
@MainActor
final class LevelCompleteTransitionTests: XCTestCase {

    /// A fixed seed keeps the cave the same on every run; on this one nothing
    /// kills the character on the way down the dug shaft, which `reachLatch`
    /// asserts.
    private static let seed: UInt64 = 1
    /// The core drops commands past this many in one tick.
    private static let paintsPerTick = Simulation.maxSpellCommandsPerTick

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

    private func makeModel() -> GameModel {
        let engine = AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()),
                                 engineStartMode: .skipped)
        return GameModel(settingsStorage: InMemorySettingsStorage(), audioEngine: engine,
                         startsSimulationThread: false)
    }

    private func step(_ model: GameModel, _ steps: Int) {
        model.simulationWorker.pump(steps: steps)
        model.update(at: 0)
    }

    /// Empties a shaft from under the character to a few rows below the exit
    /// band, so completion latches mid-fall and no landing can kill first.
    private func digShaft(_ model: GameModel) throws {
        let bundle = try XCTUnwrap(model.currentBundle)
        let bounds = try XCTUnwrap(bundle.worldBounds)
        let bandY = bounds.y.lowerBound + bundle.worldSize.height / CaveRun.completionBandFraction
        // `position` is the body's lowest, leftmost cell.
        let position = bundle.character.position
        var cells: [CellPosition] = []
        for y in stride(from: position.y - 1, through: bandY - 4, by: -1) {
            for x in (position.x - 1)...(position.x + FixtureCharacter.width) {
                cells.append(CellPosition(x: x, y: y))
            }
        }
        XCTAssertFalse(cells.isEmpty, "the character must start above the exit band")
        for start in stride(from: 0, to: cells.count, by: Self.paintsPerTick) {
            for cell in cells[start..<min(start + Self.paintsPerTick, cells.count)] {
                model.simulationWorker.enqueueCommand(.paint(at: cell, material: .empty), targetTick: 0)
            }
            model.simulationWorker.pump(steps: 1)
        }
    }

    /// Falls until the worker publishes the completion latch. The model has not
    /// updated on that frame yet.
    @discardableResult
    private func reachLatch(_ model: GameModel,
                            file: StaticString = #filePath, line: UInt = #line) throws -> SnapshotBundle {
        try digShaft(model)
        for _ in 0..<600 {
            if model.currentBundle?.isLevelComplete == true { break }
            model.simulationWorker.pump(steps: 1)
            if model.currentBundle?.isLevelComplete != true { model.update(at: 0) }
        }
        let bundle = try XCTUnwrap(model.currentBundle, file: file, line: line)
        XCTAssertTrue(bundle.isLevelComplete, "the exit band was not reached", file: file, line: line)
        XCTAssertEqual(bundle.outcome, .playing, file: file, line: line)
        XCTAssertFalse(bundle.character.grounded, file: file, line: line)
        return bundle
    }

    /// Takes the queued commands, so the worker does not see them until `requeue`.
    private func drain(_ model: GameModel) -> (nextLevelCount: Int, commands: [Noirpx.SimulationCommand]) {
        let commands = model.simulationWorker.drainTestCommands(upToTick: 0)
        return (commands.filter { $0 == .nextLevel }.count, commands)
    }

    private func requeue(_ model: GameModel, _ commands: [Noirpx.SimulationCommand]) {
        for command in commands {
            model.simulationWorker.enqueueCommand(command, targetTick: 0)
        }
    }

    /// Updates on the latch frame and lets the worker apply what was asked.
    private func finishLevel(_ model: GameModel,
                             file: StaticString = #filePath, line: UInt = #line) {
        model.update(at: 0)
        let drained = drain(model)
        XCTAssertEqual(drained.nextLevelCount, 1, file: file, line: line)
        requeue(model, drained.commands)
        step(model, 0)
    }

    private func startRun(_ model: GameModel) {
        model.startTitleRun(seed: Self.seed)
        step(model, 0)
    }

    private func assertInSanctuary(_ model: GameModel, level expected: Int,
                                   file: StaticString = #filePath, line: UInt = #line) {
        guard case .inSanctuary(let level, _, _) = model.sanctuaryState else {
            XCTFail("expected the sanctuary, got \(model.sanctuaryState)", file: file, line: line)
            return
        }
        XCTAssertEqual(level, expected, file: file, line: line)
        XCTAssertEqual(model.appScreen, .playing, file: file, line: line)
    }

    // MARK: - Tests

    func testCompletionSendsOneNextLevelThenSanctuaryThenLevelTwo() throws {
        let model = makeModel()
        startRun(model)
        let latched = try reachLatch(model)
        model.update(at: 0)
        for _ in 0..<3 { model.update(at: 0) }
        let drained = drain(model)
        XCTAssertEqual(drained.nextLevelCount, 1)

        step(model, 3)
        XCTAssertEqual(model.currentBundle?.tick, latched.tick, "a latched run must stand still")

        requeue(model, drained.commands)
        step(model, 0)
        assertInSanctuary(model, level: 2)

        model.handleActionTag(.exitSanctuary)
        step(model, 0)
        let levelTwo = try XCTUnwrap(model.currentBundle)
        XCTAssertEqual(levelTwo.level, 2)
        XCTAssertEqual(levelTwo.sanctuaryState, .notInSanctuary)
        step(model, 5)
        XCTAssertGreaterThan(try XCTUnwrap(model.currentBundle).tick, levelTwo.tick)
    }

    func testNoSanctuaryStartsLevelTwoDirectly() throws {
        let model = makeModel()
        model.newRun(seed: Self.seed, modifiers: .noSanctuary)
        step(model, 0)
        try reachLatch(model)
        finishLevel(model)
        let levelTwo = try XCTUnwrap(model.currentBundle)
        XCTAssertEqual(levelTwo.level, 2)
        XCTAssertEqual(levelTwo.sanctuaryState, .notInSanctuary)
        step(model, 5)
        XCTAssertGreaterThan(try XCTUnwrap(model.currentBundle).tick, levelTwo.tick)
    }

    func testPausedLatchSendsNothingUntilResume() throws {
        let model = makeModel()
        startRun(model)
        try reachLatch(model)
        model.pause()
        model.update(at: 0)
        model.update(at: 0)
        let paused = drain(model)
        XCTAssertEqual(paused.nextLevelCount, 0)
        requeue(model, paused.commands)
        model.resume()
        model.update(at: 0)
        XCTAssertEqual(drain(model).nextLevelCount, 1)
    }

    func testTriggerRearmsForLevelTwoLatch() throws {
        let model = makeModel()
        startRun(model)
        try reachLatch(model)
        finishLevel(model)
        model.handleActionTag(.exitSanctuary)
        step(model, 0)
        XCTAssertEqual(model.currentBundle?.level, 2)
        try reachLatch(model)
        finishLevel(model)
        assertInSanctuary(model, level: 3)
    }

    func testNewRunAfterLatchRearms() throws {
        let model = makeModel()
        startRun(model)
        try reachLatch(model)
        model.update(at: 0)
        XCTAssertEqual(drain(model).nextLevelCount, 1)
        model.newRun(seed: Self.seed)
        step(model, 0)
        try reachLatch(model)
        model.update(at: 0)
        XCTAssertEqual(drain(model).nextLevelCount, 1)
    }

    func testSaveInSanctuaryKeepsRun() throws {
        let model = makeModel()
        startRun(model)
        try reachLatch(model)
        finishLevel(model)
        assertInSanctuary(model, level: 2)
        let seed = try XCTUnwrap(model.currentBundle).seed
        model.saveRun(slot: 1)
        step(model, 0)
        guard case .empty = try SaveStore.effectiveShared.load(slot: 1) else {
            XCTFail("a sanctuary cannot be saved, so the slot must stay empty")
            return
        }
        assertInSanctuary(model, level: 2)
        XCTAssertEqual(model.currentBundle?.seed, seed)
    }

    func testSaveAndQuitInSanctuaryLeavesTheRunAndTheSlot() async throws {
        let model = makeModel()
        startRun(model)
        try reachLatch(model)
        finishLevel(model)
        assertInSanctuary(model, level: 2)
        let sanctuary = try XCTUnwrap(model.currentBundle)

        // The pause menu's Save & Quit does not open the save picker here.
        model.pause()
        model.handleActionTag(.pauseSaveQuit)
        step(model, 0)
        XCTAssertNil(model.slotPicker)
        XCTAssertEqual(model.appScreen, .paused)
        model.resume()

        // A save that gets through anyway is refused and does not quit.
        let refused = expectation(description: "save refused")
        model.onRunRequestSettled = { event in
            XCTAssertEqual(event, .saveFailed)
            refused.fulfill()
        }
        model.saveRun(slot: 1, quitOnSuccess: true)
        step(model, 0)
        await fulfillment(of: [refused], timeout: 30)
        model.onRunRequestSettled = nil
        step(model, 0)

        XCTAssertNotNil(model.saveError)
        assertInSanctuary(model, level: 2)
        XCTAssertEqual(model.currentBundle?.seed, sanctuary.seed)
        XCTAssertEqual(model.currentBundle?.runGeneration, sanctuary.runGeneration)
        guard case .empty = try SaveStore.effectiveShared.load(slot: 1) else {
            XCTFail("a refused save must leave the slot empty")
            return
        }
    }

    #if os(macOS)
    func testDigToExitRefusesTitlePausedAndSanctuary() throws {
        let model = makeModel()
        XCTAssertEqual(model.appScreen, .title)
        XCTAssertFalse(model.digToExit())

        startRun(model)
        model.pause()
        XCTAssertFalse(model.digToExit())
        model.resume()

        try reachLatch(model)
        finishLevel(model)
        assertInSanctuary(model, level: 2)
        XCTAssertFalse(model.digToExit())
        XCTAssertFalse(model.simulationWorker.drainTestCommands(upToTick: .max).contains {
            if case .paint = $0 { return true }
            return false
        })
    }

    func testDigToExitLeavesNoPaintForLevelTwo() throws {
        let model = makeModel()
        startRun(model)
        XCTAssertTrue(model.digToExit())
        for _ in 0..<2000 {
            if case .inSanctuary = model.sanctuaryState { break }
            step(model, 1)
        }
        assertInSanctuary(model, level: 2)

        model.handleActionTag(.exitSanctuary)
        step(model, 0)
        XCTAssertEqual(model.currentBundle?.level, 2)
        XCTAssertFalse(model.simulationWorker.drainTestCommands(upToTick: .max).contains {
            if case .paint = $0 { return true }
            return false
        })
    }
    #endif

    func testTwoContinueTapsEnterLevelTwoOnce() throws {
        let model = makeModel()
        startRun(model)
        try reachLatch(model)
        finishLevel(model)
        assertInSanctuary(model, level: 2)
        let sanctuaryGeneration = try XCTUnwrap(model.currentBundle).runGeneration

        // Both taps land while the sanctuary frame is still the published one.
        model.handleActionTag(.exitSanctuary)
        model.handleActionTag(.exitSanctuary)
        step(model, 0)

        let levelTwo = try XCTUnwrap(model.currentBundle)
        XCTAssertEqual(levelTwo.level, 2)
        XCTAssertEqual(levelTwo.sanctuaryState, .notInSanctuary)
        XCTAssertEqual(levelTwo.runGeneration, sanctuaryGeneration &+ 1)
        step(model, 5)
        let later = try XCTUnwrap(model.currentBundle)
        XCTAssertEqual(later.level, 2)
        XCTAssertEqual(later.runGeneration, levelTwo.runGeneration)
        XCTAssertGreaterThan(later.tick, levelTwo.tick)
    }
}
