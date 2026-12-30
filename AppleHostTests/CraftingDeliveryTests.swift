import XCTest
import GamePersistence
import GamePresentation
import SimulationCore
@testable import Noirpx

/// Crafting through the app path: `GameModel` sends the crafted spell to a
/// never-started worker driven by `pump(steps:)`, and the published wand shows
/// it.
@MainActor
final class CraftingDeliveryTests: XCTestCase {

    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("noirpx_crafting_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        SaveStore.setSharedForTesting(SaveStore(directory: tempDir))
    }

    override func tearDown() {
        SaveStore.setSharedForTesting(nil)
        if let tempDir { try? FileManager.default.removeItem(at: tempDir) }
        tempDir = nil
        super.tearDown()
    }

    // MARK: - Helpers

    private func makeModel(craftAnywhere: Bool = true) -> GameModel {
        GameModel(settingsStorage: InMemorySettingsStorage(), startsSimulationThread: false,
                  craftAnywhere: craftAnywhere, startingRunCache: hostTestStartingRunCache)
    }

    /// Advances the worker and the model `frames` times, letting callbacks hop
    /// to the main actor.
    private func pump(_ model: GameModel, frames: Int = 3) {
        for _ in 0..<frames {
            model.simulationWorker.pump(steps: 1)
            model.update(at: ProcessInfo.processInfo.systemUptime)
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
    }

    private func pumpUntilLoaded(_ model: GameModel) {
        let deadline = Date().addingTimeInterval(hostTestHangLimit)
        while model.loadingProgress != nil, Date() < deadline {
            pump(model, frames: 1)
        }
        XCTAssertNil(model.loadingProgress, "Loading screen never dismissed")
        pump(model)
    }

    private func goldenTouchGrid() -> CraftingGrid {
        var grid = CraftingGrid()
        for index in 0...2 { _ = grid.setSlot(index, material: .gold, count: 1) }
        _ = grid.setSlot(4, material: .magicLiquid, count: 1)
        return grid
    }

    private func goldenTouchCount(_ wand: Wand) -> Int {
        wand.slots.compactMap { $0 }.filter { $0.blueprint.id == "golden_touch" }.count
    }

    private func assertCraftReachesTheWand(_ model: GameModel, file: StaticString = #filePath,
                                           line: UInt = #line) {
        let before = goldenTouchCount(model.activeWand)
        model.craftingGrid = goldenTouchGrid()
        model.tryCraft()
        pump(model)
        XCTAssertEqual(model.craftingGrid, CraftingGrid(), "ingredients consumed", file: file, line: line)
        XCTAssertEqual(goldenTouchCount(model.activeWand), before + 1,
                       "crafted spell is in the published wand", file: file, line: line)
    }

    // MARK: - Delivery

    func testCraftedSpellReachesTheCaveRunWand() {
        let model = makeModel()
        model.newRun(seed: DailyWorld.seed)
        pumpUntilLoaded(model)
        assertCraftReachesTheWand(model)
    }

    func testCraftedSpellReachesTheStreamedRunWand() {
        let model = makeModel()
        model.handleActionTag(.titleStreamedRun)
        pumpUntilLoaded(model)
        XCTAssertNotNil(model.currentBundle?.residentChunks, "streamed run")
        assertCraftReachesTheWand(model)
    }

    func testFullWandReplacesTheSelectedSlot() {
        let model = makeModel()
        model.newRun(seed: DailyWorld.seed)
        pumpUntilLoaded(model)
        let capacity = model.activeWand.capacity
        for _ in 0..<capacity {
            model.craftingGrid = goldenTouchGrid()
            model.tryCraft()
            pump(model)
        }
        XCTAssertFalse(model.activeWand.slots.contains(nil), "wand is full")

        model.simulationWorker.enqueueCommand(.cycleWandSlot(1), targetTick: 0)
        pump(model)
        let selected = model.activeWand.activeSlotIndex
        var expected = model.activeWand.slots.map { $0?.blueprint.id }
        expected[selected] = "firebolt"
        var grid = CraftingGrid()
        for index in 0...2 { _ = grid.setSlot(index, material: .fire, count: 1) }
        _ = grid.setSlot(4, material: .magicLiquid, count: 1)
        model.craftingGrid = grid
        model.tryCraft()
        pump(model)

        XCTAssertEqual(model.activeWand.slots.map { $0?.blueprint.id }, expected)
        XCTAssertEqual(model.craftingGrid, CraftingGrid())
    }

    func testFailedCraftLeavesGridAndWandUnchanged() {
        let model = makeModel()
        model.newRun(seed: DailyWorld.seed)
        pumpUntilLoaded(model)
        let wand = model.activeWand
        var grid = goldenTouchGrid()
        _ = grid.setSlot(8, material: .sand, count: 1)
        model.craftingGrid = grid

        model.tryCraft()
        pump(model)

        XCTAssertEqual(model.craftingGrid, grid)
        XCTAssertEqual(model.activeWand.slots, wand.slots)
    }

    func testDoesNotCraftWhileTheWandIsBeingEdited() {
        let model = makeModel()
        model.newRun(seed: DailyWorld.seed)
        pumpUntilLoaded(model)
        let wand = model.activeWand
        model.craftingGrid = goldenTouchGrid()
        model.wandEditMode = true

        model.tryCraft()
        pump(model)

        XCTAssertEqual(model.craftingGrid, goldenTouchGrid())
        XCTAssertEqual(model.activeWand.slots, wand.slots)
    }

    // MARK: - Gating

    func testCraftingIsRefusedDuringPlayWithoutThePerk() {
        let model = makeModel(craftAnywhere: false)
        model.newRun(seed: DailyWorld.seed)
        pumpUntilLoaded(model)
        let wand = model.activeWand
        model.craftingGrid = goldenTouchGrid()

        XCTAssertFalse(model.isCraftingAllowed)
        XCTAssertFalse(model.toggleCraftingGrid())
        model.tryCraft()
        pump(model)

        XCTAssertEqual(model.craftingGrid, goldenTouchGrid())
        XCTAssertEqual(model.activeWand.slots, wand.slots)
    }

    /// The worker applies the rule itself, so a command that reaches a run
    /// without the perk delivers nothing.
    func testWorkerRefusesACraftTheRunDoesNotAllow() {
        let worker = SimulationWorker(startingRunCache: hostTestStartingRunCache)
        var answers: [Bool] = []
        worker.onCraftSettled = { _, delivered in answers.append(delivered) }
        let spell = Spell(blueprint: RecipeRegistry.blueprintById["golden_touch"]!)

        worker.enqueueCommand(.tryCraft(spell: spell, request: 1), targetTick: 0)
        worker.pump(steps: 0)
        worker.enqueueRunStart(.newRun(seed: DailyWorld.seed, modifiers: .none))
        worker.pump(steps: 0)
        worker.enqueueCommand(.tryCraft(spell: spell, request: 2), targetTick: 0)
        worker.pump(steps: 1)

        XCTAssertEqual(answers, [false, false])
        XCTAssertEqual(goldenTouchCount(worker.readFront().activeWand), 0)
    }

    func testGrantedPerkSurvivesRestartAndStaysOffWithoutTheArgument() {
        let model = makeModel()
        model.newRun(seed: DailyWorld.seed)
        pumpUntilLoaded(model)
        model.restart()
        pumpUntilLoaded(model)
        XCTAssertTrue(model.activePerks.contains(.craftAnywhere))
        XCTAssertTrue(model.toggleCraftingGrid())

        let plain = makeModel(craftAnywhere: false)
        plain.newRun(seed: DailyWorld.seed)
        pumpUntilLoaded(plain)
        XCTAssertTrue(plain.activePerks.isEmpty)
    }
}
