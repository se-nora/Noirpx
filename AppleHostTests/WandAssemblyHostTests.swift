import GamePersistence
import GamePresentation
import SimulationCore
import XCTest
@testable import Noirpx

/// Wand assembly through the real tags and worker. The worker is unstarted:
/// every tick and every frame update is one the test makes.
@MainActor
final class WandAssemblyHostTests: XCTestCase {

    private static let seed: UInt64 = DailyWorld.seed
    private static let assemblyTags: [DisplayActionTag] =
        WandPartType.allCases.map { .cycleWandAssemblyPart($0) } + [.confirmWandAssembly, .cancelWandAssembly]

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
                         startsSimulationThread: false, startingRunCache: hostTestStartingRunCache)
    }

    private func step(_ model: GameModel, _ steps: Int) {
        model.simulationWorker.pump(steps: steps)
        model.update(at: 0)
    }

    private func startRun(_ model: GameModel) {
        model.startTitleRun(seed: Self.seed)
        step(model, 0)
    }

    private func isInSanctuary(_ model: GameModel) -> Bool {
        guard case .inSanctuary = model.currentBundle?.sanctuaryState else { return false }
        return true
    }

    /// Clears level one and carries the headless wand parts in its sanctuary.
    private func enterSanctuaryWithParts(_ model: GameModel,
                                         file: StaticString = #filePath, line: UInt = #line) throws {
        startRun(model)
        XCTAssertTrue(model.digToExit(), file: file, line: line)
        for _ in 0..<2_000 where !isInSanctuary(model) {
            step(model, 1)
        }
        XCTAssertTrue(isInSanctuary(model), "the sanctuary was not reached", file: file, line: line)
        XCTAssertTrue(model.grantHeadlessWandParts(), file: file, line: line)
        step(model, 0)
        let carried = try XCTUnwrap(model.currentBundle, file: file, line: line).carriedParts.map(\.partId)
        XCTAssertTrue(Set(CaveRun.headlessWandPartGrant.map(\.partId)).isSubset(of: carried),
                      file: file, line: line)
        _ = takeCommands(model)
    }

    private func takeCommands(_ model: GameModel) -> [Noirpx.SimulationCommand] {
        model.simulationWorker.drainTestCommands(upToTick: .max)
    }

    private func state(_ model: GameModel) throws -> DisplayListState {
        try XCTUnwrap(model.displayState)
    }

    private func assemblyShown(_ model: GameModel) throws -> Bool {
        WandAssemblyPanelComponent.isShown(for: try state(model))
    }

    private func previewPlan(_ model: GameModel,
                             file: StaticString = #filePath, line: UInt = #line) throws -> WandAssemblyPlan {
        let display = try XCTUnwrap(state(model).wandAssembly, file: file, line: line)
        guard case .ready(let plan) = display.preview else {
            return try XCTUnwrap(nil as WandAssemblyPlan?, "preview is \(display.preview)", file: file, line: line)
        }
        return plan
    }

    /// Taps Assemble and lets the worker apply what was asked.
    private func confirm(_ model: GameModel) -> [Noirpx.SimulationCommand] {
        model.handleActionTag(.confirmWandAssembly)
        let commands = takeCommands(model)
        for command in commands {
            model.simulationWorker.enqueueCommand(command, targetTick: 0)
        }
        step(model, 0)
        return commands
    }

    private func run(_ model: GameModel,
                     file: StaticString = #filePath, line: UInt = #line) throws -> CaveRun {
        try XCTUnwrap(model.simulationWorker.caveRunForTesting, file: file, line: line)
    }

    private func assertRunUnchanged(_ model: GameModel, from before: CaveRun,
                                    file: StaticString = #filePath, line: UInt = #line) throws {
        let after = try run(model)
        XCTAssertEqual(after.wands, before.wands, file: file, line: line)
        XCTAssertEqual(after.carriedParts, before.carriedParts, file: file, line: line)
    }

    // MARK: - Tests

    func testAssembleThroughTagsAndWorker() throws {
        let model = makeModel()
        try enterSanctuaryWithParts(model)
        let before = try run(model)

        model.handleActionTag(.openWandAssembly)
        XCTAssertTrue(try assemblyShown(model))
        XCTAssertFalse(SanctuaryPanelComponent.isShown(for: try state(model)))
        XCTAssertEqual(model.wandAssembly?.selection[.core], "grant-core-b")
        model.handleActionTag(.cycleWandAssemblyPart(.core))
        XCTAssertEqual(model.wandAssembly?.selection[.core], "grant-core-a")

        let plan = try previewPlan(model)
        let commands = confirm(model)
        XCTAssertEqual(commands, [.assembleWand(coreId: "grant-core-a", gripId: plan.consumedPartIds[1],
                                                emitterId: plan.consumedPartIds[2])])
        XCTAssertNil(model.wandAssembly)

        let wand = try XCTUnwrap(try run(model).wands.first)
        XCTAssertNotEqual(wand, before.wands[0])
        XCTAssertEqual(try run(model).carriedParts,
                       before.carriedParts.filter { !plan.consumedPartIds.contains($0.partId) })
        let controller = try XCTUnwrap(model.simulationWorker.wandControllerForTesting)
        XCTAssertEqual(controller.wand, wand)
        XCTAssertEqual(controller.wand.slots.count, wand.capacity)
        XCTAssertEqual(controller.manaPool.maximum, wand.manaMax)
        XCTAssertEqual(controller.manaPool.current, wand.manaMax)
        XCTAssertEqual(controller.manaPool.regenerationPerTick, wand.manaRegenPerTick)
        XCTAssertTrue(controller.isIdle)
        let bundle = try XCTUnwrap(model.currentBundle)
        XCTAssertEqual(bundle.activeWand, wand)
        XCTAssertEqual(bundle.maxMana, Int(wand.manaMax))
        XCTAssertEqual(bundle.mana, Int(wand.manaMax))
        XCTAssertTrue(SanctuaryPanelComponent.isShown(for: try state(model)))

        model.handleActionTag(.exitSanctuary)
        step(model, 0)
        XCTAssertFalse(isInSanctuary(model))
        XCTAssertEqual(try run(model).wands.first, wand)
        XCTAssertEqual(model.currentBundle?.activeWand, wand)
    }

    func testPanelKeyPOpensAssembly() throws {
        let model = makeModel()
        try enterSanctuaryWithParts(model)
        let key = try XCTUnwrap(SanctuaryPanelKey(character: "p"))

        XCTAssertTrue(model.handleSanctuaryPanelKey(key, fire: true))

        XCTAssertNotNil(model.wandAssembly)
        XCTAssertTrue(try assemblyShown(model))
    }

    func testPreviewEqualsResultingWand() throws {
        let model = makeModel()
        try enterSanctuaryWithParts(model)
        model.handleActionTag(.openWandAssembly)
        for type in WandPartType.allCases {
            model.handleActionTag(.cycleWandAssemblyPart(type))
        }
        let plan = try previewPlan(model)
        _ = confirm(model)
        XCTAssertEqual(model.currentBundle?.activeWand, plan.wand)
        XCTAssertEqual(try run(model).wands.first, plan.wand)
    }

    func testTagsAreNoOpsOutsideSanctuary() throws {
        let model = makeModel()
        func assertNoOp(_ place: String, file: StaticString = #filePath, line: UInt = #line) {
            for tag in [.openWandAssembly] + Self.assemblyTags {
                model.handleActionTag(tag)
                XCTAssertNil(model.wandAssembly, place, file: file, line: line)
            }
            XCTAssertEqual(takeCommands(model), [], place, file: file, line: line)
        }
        assertNoOp("title")
        startRun(model)
        _ = takeCommands(model)
        assertNoOp("level 1")

        try enterSanctuaryWithParts(model)
        model.handleActionTag(.openWandAssembly)
        XCTAssertNotNil(model.wandAssembly)
        model.handleActionTag(.exitSanctuary)
        XCTAssertNil(model.wandAssembly, "Continue closes the panel")
        step(model, 0)
        _ = takeCommands(model)
        assertNoOp("level 2")
    }

    func testNewRunClosesAssembly() throws {
        let model = makeModel()
        try enterSanctuaryWithParts(model)
        model.handleActionTag(.openWandAssembly)
        model.restart()
        step(model, 0)
        XCTAssertNil(model.wandAssembly)
    }

    func testWorkerIgnoresRefusedAssembly() throws {
        let model = makeModel()
        try enterSanctuaryWithParts(model)
        let before = try run(model)
        model.simulationWorker.enqueueCommand(
            .assembleWand(coreId: "grant-core-a", gripId: "grant-core-b", emitterId: "gone"), targetTick: 0)
        step(model, 0)
        try assertRunUnchanged(model, from: before)
    }

    func testCancelAndEscapeChangeNothing() throws {
        let model = makeModel()
        try enterSanctuaryWithParts(model)
        let before = try run(model)

        model.handleActionTag(.openWandAssembly)
        model.enterWandEdit()
        XCTAssertFalse(model.wandEditMode, "wand edit stays shut while assembling")
        model.handleActionTag(.cancelWandAssembly)
        XCTAssertNil(model.wandAssembly)

        model.handleActionTag(.openWandAssembly)
        model.handleEscape()
        XCTAssertNil(model.wandAssembly)
        XCTAssertEqual(model.appScreen, .playing)

        XCTAssertEqual(takeCommands(model), [])
        try assertRunUnchanged(model, from: before)
    }

    func testSanctuaryPanelKeysDoNothingWhileAssemblyOpen() throws {
        let model = makeModel()
        try enterSanctuaryWithParts(model)
        model.handleActionTag(.openWandAssembly)
        let open = try XCTUnwrap(model.wandAssembly)

        for key: SanctuaryPanelKey in [.continueRun, .editWand, .assembleWand, .buy(row: 0)] {
            XCTAssertFalse(model.handleSanctuaryPanelKey(key, fire: true), "\(key)")
        }

        XCTAssertEqual(model.wandAssembly, open)
        XCTAssertFalse(model.wandEditMode)
        XCTAssertEqual(takeCommands(model), [])
    }

    func testAssembleWithAMissingPartSendsNothingAndStaysOpen() throws {
        let model = makeModel()
        startRun(model)
        XCTAssertTrue(model.digToExit())
        for _ in 0..<2_000 where !isInSanctuary(model) {
            step(model, 1)
        }
        XCTAssertTrue(isInSanctuary(model), "the sanctuary was not reached")
        _ = takeCommands(model)

        model.handleActionTag(.openWandAssembly)
        let preview = try XCTUnwrap(state(model).wandAssembly).preview
        guard case .missing = preview else { return XCTFail("\(preview)") }
        model.handleActionTag(.confirmWandAssembly)

        XCTAssertNotNil(model.wandAssembly)
        XCTAssertEqual(takeCommands(model), [])
    }

    func testCraftAnywhereDoesNotOpenAssemblyOutsideSanctuary() throws {
        let engine = AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()),
                                 engineStartMode: .skipped)
        let model = GameModel(settingsStorage: InMemorySettingsStorage(), audioEngine: engine,
                              startsSimulationThread: false, craftAnywhere: true,
                              startingRunCache: hostTestStartingRunCache)
        startRun(model)
        XCTAssertTrue(try run(model).activePerks.contains(.craftAnywhere))
        _ = takeCommands(model)

        model.handleActionTag(.openWandAssembly)

        XCTAssertNil(model.wandAssembly)
        XCTAssertEqual(takeCommands(model), [])
    }

    func testEscapeWhilePausedResumesAndKeepsAssemblyOpen() throws {
        let model = makeModel()
        try enterSanctuaryWithParts(model)
        let before = try run(model)
        model.handleActionTag(.openWandAssembly)
        model.togglePause()
        XCTAssertEqual(model.appScreen, .paused)

        model.handleEscape()
        XCTAssertEqual(model.appScreen, .playing)
        XCTAssertNotNil(model.wandAssembly)
        XCTAssertTrue(try assemblyShown(model))

        model.handleEscape()
        XCTAssertNil(model.wandAssembly)
        XCTAssertEqual(model.appScreen, .playing)
        step(model, 0)
        try assertRunUnchanged(model, from: before)
    }

    func testHiddenPanelTagsDoNothing() throws {
        let model = makeModel()
        try enterSanctuaryWithParts(model)
        model.handleActionTag(.openWandAssembly)
        let open = try XCTUnwrap(model.wandAssembly)
        model.togglePause()
        _ = takeCommands(model)
        XCTAssertFalse(try assemblyShown(model))

        for tag in Self.assemblyTags {
            model.handleActionTag(tag)
        }
        XCTAssertEqual(model.wandAssembly, open)
        XCTAssertEqual(takeCommands(model), [])
    }
}
