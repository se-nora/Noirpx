import XCTest
import GamePersistence
import GamePresentation
import InputAdapters
import SimulationCore
@testable import Noirpx

/// An adapter that returns scripted snapshots and records how `GameModel`
/// calls it. An empty script returns `.empty`.
@MainActor
private final class RecordingInputAdapter: InputAdapter {
    static let adapterID = "test-recording"
    static let displayName = "Test recording"

    var script: [InputSnapshot] = []
    private(set) var previousArgs: [InputSnapshot] = []
    private(set) var tickCount = 0
    private(set) var resetCount = 0

    init(bindings: BindingStore) {}

    func tick(previous: InputSnapshot) -> InputSnapshot {
        previousArgs.append(previous)
        tickCount += 1
        return script.isEmpty ? .empty : script.removeFirst()
    }

    func reset() {
        resetCount += 1
    }

    func updateBindings(_: BindingStore) {}
}

/// `GameModel` drives its `InputAdapter` once per playing frame, writes the
/// snapshot to the worker and dispatches its run control. Models run on
/// never-started workers (every tick and frame is the test's); a replay
/// recorder reads back the input the worker consumed.
@MainActor
final class GameModelInputAdapterTests: XCTestCase {

    private struct TickLine: Decodable {
        let tick: UInt64
        let input: InputSnapshot
    }

    private var tempDir: URL!
    private var replayDirectory: URL!
    private var savesDirectory: URL!

    override func setUp() {
        super.setUp()
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("noirpx_gmia_\(UUID().uuidString)")
        replayDirectory = tempDir.appendingPathComponent("replay")
        savesDirectory = tempDir.appendingPathComponent("saves")
        try? FileManager.default.createDirectory(at: replayDirectory, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: savesDirectory, withIntermediateDirectories: true)
        // A load must not reach the player's real saves.
        SaveStore.setSharedForTesting(SaveStore(directory: savesDirectory))
    }

    override func tearDown() {
        SaveStore.setSharedForTesting(nil)
        try? FileManager.default.removeItem(at: tempDir)
        tempDir = nil
        replayDirectory = nil
        savesDirectory = nil
        super.tearDown()
    }

    // MARK: - Helpers

    /// A model on a never-started worker with a replay recorder over a
    /// temporary folder; the default shim adapter when `adapter` is nil.
    private func makeModel(adapter: (any InputAdapter)? = nil) -> GameModel {
        let recorder = ReplayRecorder(directory: replayDirectory, sessionId: "session")
        return GameModel(settingsStorage: InMemorySettingsStorage(), startsSimulationThread: false,
                         replayRecorder: recorder, inputAdapter: adapter,
                         startingRunCache: hostTestStartingRunCache)
    }

    private func frame(_ model: GameModel) {
        model.update(at: ProcessInfo.processInfo.systemUptime)
    }

    /// One worker tick and one frame at a time until the loading screen is dismissed.
    private func pumpRunStart(_ model: GameModel) {
        let deadline = Date().addingTimeInterval(hostTestHangLimit)
        while model.loadingProgress != nil, Date() < deadline {
            model.simulationWorker.pump(steps: 1)
            frame(model)
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        XCTAssertNil(model.loadingProgress, "Loading screen never dismissed")
    }

    /// Starts a cave run from the title screen and pumps it to a playing frame
    /// with no run start pending.
    private func startPlaying(_ model: GameModel, modifiers: RunModifiers = .none) {
        model.pendingRunModifiers = modifiers
        model.startTitleRun(seed: DailyWorld.seed)
        pumpRunStart(model)
        XCTAssertEqual(model.appScreen, .playing)
    }

    /// The ticks in the newest recording, oldest first.
    private func recordedTicks() throws -> [TickLine] {
        let urls = try FileManager.default.contentsOfDirectory(at: replayDirectory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "jsonl" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        let url = try XCTUnwrap(urls.last, "no recording")
        return try String(contentsOf: url, encoding: .utf8)
            .split(separator: "\n", omittingEmptySubsequences: true)
            .dropFirst()
            .map { try JSONDecoder().decode(TickLine.self, from: Data($0.utf8)) }
    }

    /// Steps the worker one tick and returns the input it consumed.
    private func consumedInput(_ model: GameModel,
                               file: StaticString = #filePath, line: UInt = #line) throws -> InputSnapshot {
        let before = try recordedTicks().count
        model.simulationWorker.pump(steps: 1)
        let after = try recordedTicks()
        XCTAssertEqual(after.count, before + 1, "the tick was recorded", file: file, line: line)
        return try XCTUnwrap(after.last, file: file, line: line).input
    }

    private func writeSlotOne() throws {
        let bytes: [UInt8] = [0x4E, 0x52, 0x53, 0x56, 1, 0, 0, 0, 0, 0, 0, 0,
                              4, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 9, 9, 9, 9]
        let metadata = SaveSlotMetadata(slotIndex: 1, seed: 99, level: 3, biomeName: "Caverns", depthY: 40,
                                        runGold: 12, playTimeTicks: 3_600,
                                        saveDate: Date(timeIntervalSince1970: 1_700_000_000),
                                        formatVersion: 1, fileSize: bytes.count)
        try SaveStore(directory: savesDirectory).save(slot: 1, runBytes: bytes, metadata: metadata)
    }

    private func nextLevelCount(_ commands: [Noirpx.SimulationCommand]) -> Int {
        commands.filter { if case .nextLevel = $0 { return true } else { return false } }.count
    }

    private func purchaseIds(_ commands: [Noirpx.SimulationCommand]) -> [String] {
        commands.compactMap { if case .purchaseSanctuaryOffer(let id) = $0 { return id } else { return nil } }
    }

    private func exitSanctuaryCount(_ commands: [Noirpx.SimulationCommand]) -> Int {
        commands.filter { if case .exitSanctuary = $0 { return true } else { return false } }.count
    }

    /// Holds left, paint and cast on the default shim and checks they are held.
    private func holdEverything(_ model: GameModel) {
        model.setKeyboard(GameplayControls(left: true))
        model.setPaintHeld(true, cell: CellPosition(x: 5, y: 6))
        model.setCastHeld(true)
        XCTAssertTrue(model.heldInput.paintHeld)
        XCTAssertTrue(model.heldInput.castHeld)
    }

    /// After a frame, paint and cast are released and the keyboard still moves left.
    private func assertPaintAndCastReleasedKeyboardKept(_ model: GameModel, _ context: String,
                                                        file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertFalse(model.heldInput.paintHeld, "\(context): paint released", file: file, line: line)
        XCTAssertFalse(model.heldInput.castHeld, "\(context): cast released", file: file, line: line)
        frame(model)
        XCTAssertFalse(model.lastInputSnapshot.paintHeld, "\(context): paint not written", file: file, line: line)
        XCTAssertFalse(model.lastInputSnapshot.castHeld, "\(context): cast not written", file: file, line: line)
        XCTAssertEqual(model.lastInputSnapshot.horizontal, -1, "\(context): keyboard kept", file: file, line: line)
    }

    // MARK: - The tick contract

    func testOneAdapterTickPerPlayingUpdate() {
        let stub = RecordingInputAdapter(bindings: .defaults)
        let model = makeModel(adapter: stub)
        startPlaying(model)

        let base = stub.tickCount
        for frames in 1...3 {
            frame(model)
            XCTAssertEqual(stub.tickCount, base + frames)
        }
    }

    func testNoTickOffThePlayingPath() {
        let stub = RecordingInputAdapter(bindings: .defaults)
        let model = makeModel(adapter: stub)
        frame(model)
        frame(model)
        XCTAssertEqual(stub.tickCount, 0, "title screen")

        startPlaying(model)
        let base = stub.tickCount
        model.pause()
        XCTAssertEqual(model.appScreen, .paused)
        frame(model)
        XCTAssertEqual(stub.tickCount, base, "paused screen")

        model.resume()
        frame(model)
        XCTAssertEqual(stub.tickCount, base + 1, "resumed")

        for screen in [AppScreen.settings, .died, .sandboxList] {
            model.appScreen = screen
            frame(model)
            XCTAssertEqual(stub.tickCount, base + 1, "\(screen) screen")
        }

        model.appScreen = .playing
        model.isPaused = true
        frame(model)
        XCTAssertEqual(stub.tickCount, base + 1, "paused flag on the playing screen")
        XCTAssertEqual(model.lastInputSnapshot, .empty)
        model.isPaused = false
    }

    func testPreviousIsTheLastReturnedSnapshotWithoutItsRunControl() {
        let stub = RecordingInputAdapter(bindings: .defaults)
        let model = makeModel(adapter: stub)
        startPlaying(model)

        let first = InputSnapshot(horizontal: 1, jump: true)
        let second = InputSnapshot(heldJump: true, runControl: .purchaseSanctuaryOffer(offerId: "offer"))
        var secondStored = second
        secondStored.runControl = nil
        let third = InputSnapshot(horizontal: -1)
        stub.script = [first, second, third]
        let base = stub.tickCount
        for _ in 0..<3 { frame(model) }

        XCTAssertEqual(Array(stub.previousArgs.dropFirst(base)), [.empty, first, secondStored])
        XCTAssertEqual(model.lastInputSnapshot, third)
    }

    func testTheSnapshotReachesTheWorker() throws {
        let stub = RecordingInputAdapter(bindings: .defaults)
        let model = makeModel(adapter: stub)
        startPlaying(model)

        let scripted = InputSnapshot(horizontal: -1, heldJump: true, brushRadius: 3,
                                     selectedMaterial: .water, jump: true)
        stub.script = [scripted]
        frame(model)

        XCTAssertEqual(try consumedInput(model), scripted)
    }

    // MARK: - Run control

    func testRunControlIsDispatchedOnceAndNotForwardedToTheWorker() throws {
        let stub = RecordingInputAdapter(bindings: .defaults)
        let model = makeModel(adapter: stub)
        startPlaying(model)
        _ = model.simulationWorker.drainTestCommands(upToTick: .max)

        stub.script = [InputSnapshot(jump: true, runControl: .purchaseSanctuaryOffer(offerId: "offer-1"))]
        frame(model)
        frame(model)

        XCTAssertEqual(purchaseIds(model.simulationWorker.drainTestCommands(upToTick: .max)), ["offer-1"],
                       "the request was dispatched once")
        let consumed = try consumedInput(model)
        XCTAssertTrue(consumed.jump, "the rest of the snapshot is forwarded")
        XCTAssertNil(consumed.runControl, "the run control is not")
    }

    func testNextLevelRunControlEnqueuesOneNextLevel() {
        let stub = RecordingInputAdapter(bindings: .defaults)
        let model = makeModel(adapter: stub)
        startPlaying(model)
        _ = model.simulationWorker.drainTestCommands(upToTick: .max)

        stub.script = [InputSnapshot(runControl: .nextLevel)]
        frame(model)
        frame(model)

        XCTAssertEqual(nextLevelCount(model.simulationWorker.drainTestCommands(upToTick: .max)), 1)
    }

    func testRestartRunControlRestartsOnce() {
        let stub = RecordingInputAdapter(bindings: .defaults)
        let model = makeModel(adapter: stub)
        startPlaying(model)
        let enqueued = model.simulationWorker.runStartsEnqueuedCount()
        let resets = stub.resetCount

        stub.script = [InputSnapshot(horizontal: 1, runControl: .restart(newSeed: false))]
        frame(model)

        XCTAssertEqual(model.simulationWorker.runStartsEnqueuedCount(), enqueued + 1)
        XCTAssertEqual(stub.resetCount, resets + 1, "the run reset the adapter")
        XCTAssertEqual(model.lastInputSnapshot, .empty)
    }

    func testLatchAndRunControlNextLevelInOneFrameApplyOnce() throws {
        let stub = RecordingInputAdapter(bindings: .defaults)
        let model = makeModel(adapter: stub)
        startPlaying(model, modifiers: .noSanctuary)
        XCTAssertEqual(model.level, 1)

        let worker = model.simulationWorker
        var run = try XCTUnwrap(worker.caveRunForTesting)
        XCTAssertTrue(run.requestLevelComplete())
        worker.caveRunForTesting = run
        worker.pump(steps: 1)
        XCTAssertTrue(model.isLevelComplete, "this frame's latch requests the next level too")

        stub.script = [InputSnapshot(runControl: .nextLevel)]
        frame(model)
        worker.pump(steps: 1)
        frame(model)
        XCTAssertEqual(worker.caveRunForTesting?.level, 2)
        XCTAssertEqual(model.level, 2)

        worker.pump(steps: 3)
        frame(model)
        XCTAssertEqual(worker.caveRunForTesting?.level, 2, "the second request did not apply")
        XCTAssertEqual(model.level, 2)
    }

    func testRunControlDuringPendingRunStartIsDropped() {
        let stub = RecordingInputAdapter(bindings: .defaults)
        let model = makeModel(adapter: stub)
        model.startTitleRun(seed: DailyWorld.seeds[0])
        XCTAssertEqual(model.appScreen, .playing)
        XCTAssertEqual(model.simulationWorker.runStartsEnqueuedCount(), 1)

        stub.script = [InputSnapshot(runControl: .newRun(seed: DailyWorld.seeds[1], modifiers: .none)),
                       InputSnapshot(runControl: .restart(newSeed: true))]
        frame(model)
        frame(model)

        XCTAssertEqual(stub.tickCount, 2, "the dispatch was reached both times")
        XCTAssertEqual(model.simulationWorker.runStartsEnqueuedCount(), 1)
    }

    func testRunControlDuringPendingLoadIsDropped() throws {
        let stub = RecordingInputAdapter(bindings: .defaults)
        let model = makeModel(adapter: stub)
        startPlaying(model)
        try writeSlotOne()

        try model.loadRun(slot: 1)
        XCTAssertTrue(model.isRunLoadPending)
        let enqueued = model.simulationWorker.runStartsEnqueuedCount()
        let base = stub.tickCount

        stub.script = [InputSnapshot(runControl: .newRun(seed: DailyWorld.seed, modifiers: .none)),
                       InputSnapshot(runControl: .nextLevel)]
        frame(model)
        frame(model)

        XCTAssertEqual(stub.tickCount, base + 2, "the dispatch was reached both times")
        XCTAssertEqual(model.simulationWorker.runStartsEnqueuedCount(), enqueued)
        XCTAssertEqual(nextLevelCount(model.simulationWorker.drainTestCommands(upToTick: .max)), 0)
    }

    func testExitSanctuaryRunControlEnqueuesOneExit() {
        let stub = RecordingInputAdapter(bindings: .defaults)
        let model = makeModel(adapter: stub)
        startPlaying(model)
        _ = model.simulationWorker.drainTestCommands(upToTick: .max)

        stub.script = [InputSnapshot(runControl: .exitSanctuary)]
        frame(model)
        frame(model)

        XCTAssertEqual(exitSanctuaryCount(model.simulationWorker.drainTestCommands(upToTick: .max)), 1)
    }

    func testNewRunRunControlStartsARunWhenNothingIsPending() {
        let stub = RecordingInputAdapter(bindings: .defaults)
        let model = makeModel(adapter: stub)
        startPlaying(model)
        let enqueued = model.simulationWorker.runStartsEnqueuedCount()

        stub.script = [InputSnapshot(runControl: .newRun(seed: DailyWorld.seed, modifiers: .none))]
        frame(model)

        XCTAssertEqual(model.simulationWorker.runStartsEnqueuedCount(), enqueued + 1)
        XCTAssertEqual(model.appScreen, .playing)
    }

    func testRestartClearsTheLastInputSnapshot() {
        let stub = RecordingInputAdapter(bindings: .defaults)
        let model = makeModel(adapter: stub)
        startPlaying(model)
        stub.script = [InputSnapshot(horizontal: 1)]
        frame(model)
        XCTAssertEqual(model.lastInputSnapshot.horizontal, 1)

        model.restart()

        XCTAssertEqual(model.lastInputSnapshot, .empty)
    }

    // MARK: - The shim behind the legacy setters

    func testDefaultAdapterIsTheShim() {
        let model = makeModel()
        XCTAssertTrue(model.inputAdapter is ShimInputAdapter)
        XCTAssertEqual(type(of: model.inputAdapter).adapterID, ShimInputAdapter.adapterID)
    }

    func testLegacySettersAreIgnoredByAnotherAdapter() {
        let stub = RecordingInputAdapter(bindings: .defaults)
        let model = makeModel(adapter: stub)
        XCTAssertTrue(model.inputAdapter === stub)
        startPlaying(model)

        model.setKeyboard(GameplayControls(left: true))
        model.setPaintHeld(true, cell: CellPosition(x: 1, y: 2))
        model.setCastHeld(true)
        frame(model)

        XCTAssertEqual(model.heldInput, HeldInput())
        XCTAssertEqual(model.lastInputSnapshot, .empty)
    }

    func testShimSettersYieldTheLegacySnapshot() {
        let model = makeModel()
        startPlaying(model)

        model.setKeyboard(GameplayControls(left: true, jump: true))
        frame(model)
        XCTAssertEqual(model.lastInputSnapshot.horizontal, -1)
        XCTAssertTrue(model.lastInputSnapshot.heldJump)
        XCTAssertTrue(model.lastInputSnapshot.jump)

        model.setKeyboard(GameplayControls())
        model.setTouch(.right, pressed: true)
        frame(model)
        XCTAssertEqual(model.lastInputSnapshot.horizontal, 1)
        XCTAssertFalse(model.lastInputSnapshot.jump, "the jump press applies once")

        model.setTouch(.right, pressed: false)
        model.activateControl(.jump)
        frame(model)
        XCTAssertEqual(model.lastInputSnapshot.horizontal, 0)
        XCTAssertTrue(model.lastInputSnapshot.jump)

        let cell = CellPosition(x: 5, y: 6)
        let moved = CellPosition(x: 7, y: 6)
        model.setPaintHeld(true, cell: cell)
        model.updatePaintHeldCell(moved)
        model.setCastHeld(true)
        model.setBrushRadius(3)
        frame(model)
        let snapshot = model.lastInputSnapshot
        XCTAssertTrue(snapshot.paintHeld)
        XCTAssertEqual(snapshot.paintCell, moved)
        XCTAssertTrue(snapshot.paintPressed)
        XCTAssertEqual(snapshot.paintPressCell, cell)
        XCTAssertTrue(snapshot.castHeld)
        XCTAssertTrue(snapshot.castPressed)
        XCTAssertEqual(snapshot.brushRadius, 3)
    }

    func testAQuickPaintTapStillYieldsOnePressEdge() throws {
        let model = makeModel()
        startPlaying(model)
        let cell = CellPosition(x: 5, y: 6)

        model.setPaintHeld(true, cell: cell)
        model.setPaintHeld(false, cell: nil)
        frame(model)
        XCTAssertTrue(model.lastInputSnapshot.paintPressed)
        XCTAssertEqual(model.lastInputSnapshot.paintPressCell, cell)
        XCTAssertFalse(model.lastInputSnapshot.paintHeld, "released before the frame")
        let consumed = try consumedInput(model)
        XCTAssertTrue(consumed.paintPressed)
        XCTAssertEqual(consumed.paintPressCell, cell)

        frame(model)
        XCTAssertFalse(model.lastInputSnapshot.paintPressed, "the edge is delivered once")
        XCTAssertNil(model.lastInputSnapshot.paintPressCell)
        XCTAssertFalse(try consumedInput(model).paintPressed)
    }

    func testRoutedSnapshotEqualsLegacyPayload() throws {
        let model = makeModel()
        startPlaying(model)
        let paint = CellPosition(x: 5, y: 6)
        let moved = CellPosition(x: 8, y: 9)
        let aim = CellPosition(x: 30, y: 20)

        model.setKeyboard(GameplayControls(left: true, jump: true))
        model.setPaintHeld(true, cell: paint)
        model.updatePaintHeldCell(moved)
        model.setCastHeld(true)
        model.setBrushRadius(4)
        model.setCastAim(aim)
        model.selectedMaterial = .water

        var legacyControls = GameplayInput()
        legacyControls.setKeyboard(GameplayControls(left: true, jump: true))
        var legacyHeld = HeldInput()
        legacyHeld.setPaintHeld(true, cell: paint)
        legacyHeld.updatePaintCell(moved)
        legacyHeld.setCastHeld(true)
        legacyHeld.setBrushRadius(4)
        func legacySnapshot() -> InputSnapshot {
            let controls = legacyControls.consumeTick()
            return InputSnapshot(
                horizontal: Int8(clamping: controls.horizontal),
                heldJump: controls.heldJump,
                paintHeld: legacyHeld.paintHeld,
                paintCell: legacyHeld.paintCell,
                castHeld: legacyHeld.castHeld,
                castAim: aim,
                brushRadius: UInt8(clamping: legacyHeld.brushRadius),
                selectedMaterial: .water,
                explosionBrushSelected: false,
                jump: controls.jump,
                paintPressed: legacyHeld.paintPressed,
                paintPressCell: legacyHeld.paintPressCell,
                castPressed: legacyHeld.castPressed
            )
        }

        frame(model)
        XCTAssertEqual(try consumedInput(model), legacySnapshot())

        // The old update cleared the presses it had just written.
        legacyHeld.clearCastPress()
        legacyHeld.clearPaintPress()
        frame(model)
        XCTAssertEqual(try consumedInput(model), legacySnapshot())
    }

    // MARK: - Held input across pause and run changes

    func testHeldKeyboardSurvivesPauseAndRestartClearsIt() throws {
        let model = makeModel()
        startPlaying(model)

        model.setKeyboard(GameplayControls(left: true))
        model.pause()
        frame(model)
        model.resume()
        frame(model)
        XCTAssertEqual(try consumedInput(model).horizontal, -1)

        model.restart()
        pumpRunStart(model)
        frame(model)
        XCTAssertEqual(try consumedInput(model).horizontal, 0)
    }

    func testSelectedMaterialSurvivesRestart() throws {
        let model = makeModel()
        startPlaying(model)
        model.selectedMaterial = .water
        model.setBrushRadius(5)
        model.handleActionTag(.selectExplosion)
        XCTAssertTrue(model.explosionBrushSelected)

        model.restart()
        XCTAssertEqual(model.brushRadius, 1)
        XCTAssertFalse(model.explosionBrushSelected)
        pumpRunStart(model)
        frame(model)

        let consumed = try consumedInput(model)
        XCTAssertEqual(consumed.selectedMaterial, .water)
        XCTAssertEqual(consumed.brushRadius, 1)
        XCTAssertFalse(consumed.explosionBrushSelected)
    }

    func testPauseReleasesPaintAndCastButKeepsTheKeyboard() throws {
        let model = makeModel()
        startPlaying(model)
        holdEverything(model)

        model.pause()
        XCTAssertFalse(model.heldInput.paintHeld)
        XCTAssertFalse(model.heldInput.castHeld)
        model.resume()
        frame(model)

        let consumed = try consumedInput(model)
        XCTAssertEqual(consumed.horizontal, -1, "the held key survives the pause")
        XCTAssertFalse(consumed.paintHeld)
        XCTAssertFalse(consumed.castHeld)
        XCTAssertFalse(consumed.paintPressed)
        XCTAssertFalse(consumed.castPressed)
    }

    func testPauseResetsAnotherAdapterOncePerPause() {
        let stub = RecordingInputAdapter(bindings: .defaults)
        let model = makeModel(adapter: stub)
        startPlaying(model)
        stub.script = [InputSnapshot(horizontal: 1)]
        frame(model)
        XCTAssertEqual(model.lastInputSnapshot.horizontal, 1)
        let base = stub.resetCount

        model.pause()
        XCTAssertEqual(stub.resetCount, base + 1)
        XCTAssertEqual(model.lastInputSnapshot, .empty)
        frame(model)
        frame(model)
        XCTAssertEqual(stub.resetCount, base + 1, "paused frames do not reset it again")

        model.resume()
        model.pause()
        XCTAssertEqual(stub.resetCount, base + 2)
        XCTAssertEqual(model.heldInput, HeldInput(), "the legacy state stays empty")
    }

    func testSaveRunReleasesPaintAndCastButKeepsTheKeyboard() {
        let model = makeModel()
        startPlaying(model)
        holdEverything(model)

        model.saveRun(slot: 1)

        assertPaintAndCastReleasedKeyboardKept(model, "save")
    }

    func testLoadRunReleasesPaintAndCastButKeepsTheKeyboard() throws {
        let model = makeModel()
        startPlaying(model)
        try writeSlotOne()
        holdEverything(model)

        try model.loadRun(slot: 1)

        XCTAssertTrue(model.isRunLoadPending)
        assertPaintAndCastReleasedKeyboardKept(model, "load")
    }

    func testExitSanctuaryReleasesPaintAndCastButKeepsTheKeyboard() {
        let model = makeModel()
        startPlaying(model)
        holdEverything(model)

        model.exitSanctuary()

        assertPaintAndCastReleasedKeyboardKept(model, "exit sanctuary")
    }

    func testNextLevelReleasesPaintAndCastButKeepsTheKeyboard() throws {
        let model = makeModel()
        startPlaying(model, modifiers: .noSanctuary)
        let worker = model.simulationWorker
        var run = try XCTUnwrap(worker.caveRunForTesting)
        XCTAssertTrue(run.requestLevelComplete())
        worker.caveRunForTesting = run
        worker.pump(steps: 1)
        _ = worker.drainTestCommands(upToTick: .max)
        holdEverything(model)

        frame(model)

        XCTAssertEqual(nextLevelCount(worker.drainTestCommands(upToTick: .max)), 1, "the latch requested it")
        assertPaintAndCastReleasedKeyboardKept(model, "next level")
    }

    func testLoadRunResetsAnotherAdapterOnce() throws {
        let stub = RecordingInputAdapter(bindings: .defaults)
        let model = makeModel(adapter: stub)
        startPlaying(model)
        try writeSlotOne()

        let base = stub.resetCount
        try model.loadRun(slot: 1)

        XCTAssertTrue(model.isRunLoadPending)
        XCTAssertEqual(stub.resetCount, base + 1)
        XCTAssertEqual(model.lastInputSnapshot, .empty)
    }

    func testSaveExitSanctuaryAndNextLevelResetAnotherAdapterOnce() {
        let stub = RecordingInputAdapter(bindings: .defaults)
        let model = makeModel(adapter: stub)
        startPlaying(model)

        var base = stub.resetCount
        model.saveRun(slot: 1)
        XCTAssertEqual(stub.resetCount, base + 1, "save")
        XCTAssertEqual(model.lastInputSnapshot, .empty)

        base = stub.resetCount
        model.exitSanctuary()
        XCTAssertEqual(stub.resetCount, base + 1, "exit sanctuary")
        XCTAssertEqual(model.lastInputSnapshot, .empty)

        base = stub.resetCount
        stub.script = [InputSnapshot(horizontal: 1, runControl: .nextLevel)]
        frame(model)
        XCTAssertEqual(stub.resetCount, base + 1, "next level")
        XCTAssertEqual(model.lastInputSnapshot, .empty)
    }

    func testResetClockClearsPaintCastAndTheKeyboard() {
        let model = makeModel()
        startPlaying(model)
        holdEverything(model)

        model.resetClock()
        XCTAssertEqual(model.heldInput, HeldInput())
        XCTAssertEqual(model.lastInputSnapshot, .empty)
        frame(model)

        XCTAssertEqual(model.lastInputSnapshot.horizontal, 0, "the keyboard is cleared too")
        XCTAssertFalse(model.lastInputSnapshot.paintHeld)
        XCTAssertFalse(model.lastInputSnapshot.castHeld)
    }

    func testResignActiveReleasesHeldMovementJumpAndCast() throws {
        let model = makeModel()
        startPlaying(model)
        model.setTouch(.left, pressed: true)
        model.setTouch(.jump, pressed: true)
        model.setCastHeld(true)
        frame(model)
        let held = try consumedInput(model)
        XCTAssertEqual(held.horizontal, -1)
        XCTAssertTrue(held.heldJump)
        XCTAssertTrue(held.castHeld)
        frame(model)

        model.resignActive()
        model.resume()
        // The worker may tick before the next frame writes its input.
        let released = try consumedInput(model)

        XCTAssertEqual(released.horizontal, 0)
        XCTAssertFalse(released.heldJump)
        XCTAssertFalse(released.castHeld)
    }

    func testResignActiveDropsAPressNoTickConsumed() throws {
        let model = makeModel()
        startPlaying(model)
        pressLeftJumpAndCast(model)

        model.resignActive()
        model.resume()

        try assertNothingPressedOrHeld(consumedInput(model))
    }

    func testResignActiveDropsAPressMadeWhileANewRunIsPending() throws {
        let model = makeModel()
        startPlaying(model)
        model.newRun(seed: DailyWorld.seed)
        pressLeftJumpAndCast(model)

        model.resignActive()
        // The run installs, and its recording starts, under the pause menu.
        model.simulationWorker.pump(steps: 0)
        model.resume()

        try assertNothingPressedOrHeld(consumedInput(model))
    }

    /// One frame writes the press edges; no tick consumes them.
    private func pressLeftJumpAndCast(_ model: GameModel) {
        model.setTouch(.left, pressed: true)
        model.setTouch(.jump, pressed: true)
        model.setCastHeld(true)
        frame(model)
        XCTAssertTrue(model.lastInputSnapshot.jump)
        XCTAssertTrue(model.lastInputSnapshot.castPressed)
    }

    private func assertNothingPressedOrHeld(_ input: InputSnapshot,
                                            file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertFalse(input.jump, "jump", file: file, line: line)
        XCTAssertFalse(input.castPressed, "cast press", file: file, line: line)
        XCTAssertFalse(input.heldJump, "held jump", file: file, line: line)
        XCTAssertFalse(input.castHeld, "held cast", file: file, line: line)
        XCTAssertEqual(input.horizontal, 0, "movement", file: file, line: line)
    }

    func testResetClockResetsAnotherAdapterOnce() {
        let stub = RecordingInputAdapter(bindings: .defaults)
        let model = makeModel(adapter: stub)
        startPlaying(model)
        stub.script = [InputSnapshot(horizontal: 1)]
        frame(model)
        let base = stub.resetCount

        model.resetClock()

        XCTAssertEqual(stub.resetCount, base + 1)
        XCTAssertEqual(model.lastInputSnapshot, .empty)
    }

    func testLeavingTheSandboxClearsTheKeyboardAndResetsAnotherAdapter() throws {
        let model = makeModel()
        let shim = try XCTUnwrap(model.inputAdapter as? ShimInputAdapter)
        model.setKeyboard(GameplayControls(left: true))
        XCTAssertEqual(shim.tick(previous: .empty).horizontal, -1)
        model.openSandboxList()
        XCTAssertEqual(model.appScreen, .sandboxList)

        model.handleActionTag(.sandboxBack)

        XCTAssertEqual(model.appScreen, .title)
        XCTAssertEqual(shim.tick(previous: .empty).horizontal, 0, "the keyboard was cleared")

        let stub = RecordingInputAdapter(bindings: .defaults)
        let other = makeModel(adapter: stub)
        other.openSandboxList()
        let base = stub.resetCount
        other.handleActionTag(.sandboxBack)
        XCTAssertEqual(stub.resetCount, base + 1)
        XCTAssertEqual(other.lastInputSnapshot, .empty)
    }
}
