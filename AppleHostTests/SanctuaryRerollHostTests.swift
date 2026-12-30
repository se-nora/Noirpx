import GamePersistence
import GamePresentation
import InputAdapters
import XCTest
@testable import Noirpx
@testable import SimulationCore

/// The sanctuary shop's one paid reroll through the host: the reroll tag
/// reaches the worker as a command only while the panel could press it, and
/// applies on the worker's run. Runs are driven through the unstarted worker,
/// as in `LevelCompleteTransitionTests`.
@MainActor
final class SanctuaryRerollHostTests: XCTestCase {

    private static let seed: UInt64 = DailyWorld.seed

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

    private func startRun(_ model: GameModel) {
        model.startTitleRun(seed: Self.seed)
        step(model, 0)
    }

    /// Latches the level complete on the worker's run and leaves it for the sanctuary.
    private func enterSanctuary(_ model: GameModel,
                                file: StaticString = #filePath, line: UInt = #line) throws {
        startRun(model)
        var run = try XCTUnwrap(model.simulationWorker.caveRunForTesting, file: file, line: line)
        XCTAssertTrue(run.requestLevelComplete(), file: file, line: line)
        model.simulationWorker.caveRunForTesting = run
        model.simulationWorker.enqueueCommand(.nextLevel, targetTick: 0)
        step(model, 0)
        _ = try visit(model, file: file, line: line)
    }

    private func visit(_ model: GameModel,
                       file: StaticString = #filePath, line: UInt = #line) throws -> SanctuaryVisit {
        guard case .inSanctuary(let visit) = model.sanctuaryState else {
            return try XCTUnwrap(nil as SanctuaryVisit?, "not in the sanctuary", file: file, line: line)
        }
        return visit
    }

    /// Adds gold to the sanctuary run until it holds exactly `gold` (at most the grant limit).
    private func setGold(_ gold: Int, in model: GameModel,
                         file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertLessThanOrEqual(model.runGold, gold, "the run starts below the wanted gold", file: file, line: line)
        if gold > model.runGold {
            XCTAssertTrue(model.grantHeadlessGold(gold - model.runGold), file: file, line: line)
            step(model, 0)
        }
        XCTAssertEqual(model.runGold, gold, file: file, line: line)
    }

    /// Whether `commands` holds a shop reroll.
    private func holdsReroll(_ commands: [Noirpx.SimulationCommand]) -> Bool {
        commands.contains { if case .rerollSanctuaryShop = $0 { true } else { false } }
    }

    // MARK: - Tests

    func testRerollTagInSanctuaryChangesOffersAndGold() throws {
        let model = makeModel()
        try enterSanctuary(model)
        setGold(100, in: model)
        let before = try visit(model)
        XCTAssertFalse(before.isRerollUsed)

        model.handleActionTag(.rerollSanctuaryShop)
        step(model, 0)

        let after = try visit(model)
        XCTAssertEqual(model.runGold, 100 - SanctuaryVisit.rerollPrice)
        XCTAssertEqual(after.rerollIndex, 1)
        XCTAssertEqual(after.shopInventory.offers.map(\.item.kind), before.shopInventory.offers.map(\.item.kind),
                       "the same kinds in the same order")
        XCTAssertNotEqual(after.shopInventory.offers, before.shopInventory.offers)
        XCTAssertEqual(after.perkChoice, before.perkChoice, "the free perk choice stays")
    }

    func testRerollTagOutsideSanctuaryIsIgnored() throws {
        let model = makeModel()
        model.handleActionTag(.rerollSanctuaryShop)
        XCTAssertFalse(holdsReroll(model.simulationWorker.drainTestCommands(upToTick: .max)), "title")

        startRun(model)
        XCTAssertEqual(model.sanctuaryState, .notInSanctuary)
        model.handleActionTag(.rerollSanctuaryShop)
        XCTAssertFalse(holdsReroll(model.simulationWorker.drainTestCommands(upToTick: .max)), "a level")
        step(model, 0)

        XCTAssertEqual(model.sanctuaryState, .notInSanctuary)
        XCTAssertEqual(model.runGold, 0)
    }

    func testRerollTagStringRoundTripsThroughModel() throws {
        let model = makeModel()
        try enterSanctuary(model)
        setGold(50, in: model)
        let before = try visit(model).shopInventory

        let decoded = try XCTUnwrap(DisplayActionTag.from(json: DisplayActionTag.rerollSanctuaryShop.jsonString))
        XCTAssertEqual(decoded, .rerollSanctuaryShop)
        model.handleActionTag(decoded)
        step(model, 0)

        XCTAssertEqual(try visit(model).rerollIndex, 1)
        XCTAssertNotEqual(try visit(model).shopInventory, before)
        XCTAssertEqual(model.runGold, 50 - SanctuaryVisit.rerollPrice)
    }

    func testSecondRerollTagDoesNothing() throws {
        let model = makeModel()
        try enterSanctuary(model)
        setGold(100, in: model)
        model.handleActionTag(.rerollSanctuaryShop)
        step(model, 0)
        let state = model.sanctuaryState
        let gold = model.runGold
        XCTAssertEqual(gold, 100 - SanctuaryVisit.rerollPrice)

        model.handleActionTag(.rerollSanctuaryShop)
        XCTAssertFalse(holdsReroll(model.simulationWorker.drainTestCommands(upToTick: .max)),
                       "a used reroll sends no command")
        step(model, 0)

        XCTAssertEqual(model.sanctuaryState, state)
        XCTAssertEqual(model.runGold, gold)
    }

    func testRerollTagWithInsufficientGoldDoesNothing() throws {
        let model = makeModel()
        try enterSanctuary(model)
        setGold(SanctuaryVisit.rerollPrice - 1, in: model)
        let state = model.sanctuaryState

        model.handleActionTag(.rerollSanctuaryShop)
        XCTAssertFalse(holdsReroll(model.simulationWorker.drainTestCommands(upToTick: .max)),
                       "nine gold sends no command")
        step(model, 0)

        XCTAssertEqual(model.sanctuaryState, state)
        XCTAssertEqual(model.runGold, SanctuaryVisit.rerollPrice - 1)
        XCTAssertFalse(try visit(model).isRerollUsed)
    }

    func testRerollDoesNotRotateReplayRecording() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("noirpx_replay_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let recorder = ReplayRecorder(directory: directory, sessionId: "session")
        let worker = SimulationWorker(replayRecorder: recorder)
        worker.enqueueRunStart(.newRun(seed: Self.seed, modifiers: .none))
        worker.pump(steps: 0)
        var run = try XCTUnwrap(worker.caveRunForTesting)
        XCTAssertTrue(run.requestLevelComplete())
        worker.caveRunForTesting = run
        worker.enqueueCommand(.nextLevel, targetTick: 0)
        worker.pump(steps: 2)
        worker.enqueueCommand(.grantGold(100), targetTick: 0)
        worker.pump(steps: 2)
        worker.enqueueCommand(.rerollSanctuaryShop, targetTick: 0)
        worker.pump(steps: 2)

        run = try XCTUnwrap(worker.caveRunForTesting)
        guard case .inSanctuary(let visit) = run.sanctuaryState else { return XCTFail("expected the sanctuary") }
        XCTAssertEqual(visit.rerollIndex, 1, "the reroll applied")
        XCTAssertEqual(run.runGold, 100 - SanctuaryVisit.rerollPrice)
        XCTAssertTrue(recorder.isRecording)

        let urls = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "jsonl" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        XCTAssertEqual(urls.count, 2, "the level file and the sanctuary file")
        let lines = try String(contentsOf: urls[1], encoding: .utf8)
            .split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
        let header = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(try XCTUnwrap(lines.first).utf8)) as? [String: Any])
        XCTAssertEqual(header["biome"] as? String, "sanctuary")
        let ticks = try lines.dropFirst().map {
            try XCTUnwrap((JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any])?["tick"] as? Int)
        }
        XCTAssertEqual(ticks, [1, 2, 3, 4, 5, 6])
    }
}
