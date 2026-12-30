import XCTest
import GamePersistence
import GamePresentation
import SimulationCore
@testable import Noirpx

/// Wand commands through the app path: a `SimulationWorker` whose thread is
/// never started, driven by `pump(steps:)`. `CaveRun.wands[0]` owns the active
/// wand's slots and selected slot; the worker mirrors them into its
/// `WandController`, so they survive a save and load.
final class WorkerWandOwnershipTests: XCTestCase {

    private var savesDirectory: URL?

    override func tearDown() {
        // The host app's own GameModel may read the shared store meanwhile;
        // it only ever sees an empty temporary directory.
        SaveStore.setSharedForTesting(nil)
        if let savesDirectory {
            try? FileManager.default.removeItem(at: savesDirectory)
        }
        savesDirectory = nil
        super.tearDown()
    }

    // MARK: - Helpers

    private func useTemporarySaveStore() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("noirpx_wand_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        savesDirectory = directory
        SaveStore.setSharedForTesting(SaveStore(directory: directory))
        return directory
    }

    /// Never-started worker with a fresh cave run, advanced one tick so the
    /// front buffer holds its bundle. `craftAnywhere` grants the perk that
    /// allows crafting outside the sanctuary.
    private func startedWorker(craftAnywhere: Bool = false) -> SimulationWorker {
        let worker = SimulationWorker()
        if craftAnywhere {
            worker.grantCraftAnywhere()
        }
        worker.enqueueRunStart(.newRun(seed: DailyWorld.seed, modifiers: .none))
        worker.pump(steps: 1)
        return worker
    }

    /// Applies `command` and advances one tick (`pump(steps: 0)` publishes nothing).
    private func apply(_ command: Noirpx.SimulationCommand, to worker: SimulationWorker) {
        worker.enqueueCommand(command, targetTick: 0)
        worker.pump(steps: 1)
    }

    /// Saves the run to slot 1 and loads it back into the same worker.
    private func saveAndLoad(_ worker: SimulationWorker, directory: URL,
                             file: StaticString = #filePath, line: UInt = #line) throws {
        var savesCompleted = 0
        worker.onSaveCompleted = { _, _, _ in savesCompleted += 1 }
        worker.onSaveFailed = { _, _, error in XCTFail("save failed: \(error)", file: file, line: line) }
        apply(.saveRun(slot: 1, request: 1), to: worker)
        XCTAssertEqual(savesCompleted, 1, file: file, line: line)

        guard case .success(let data, _) = try SaveStore(directory: directory).load(slot: 1) else {
            XCTFail("slot 1 holds no save", file: file, line: line)
            return
        }
        worker.enqueueRunStart(.loadRun(slot: 1, bytes: [UInt8](data), runIdentity: nil, request: 2))
        worker.pump(steps: 1)
        XCTAssertEqual(worker.runStartsApplied(), 2, file: file, line: line)
    }

    // MARK: - Tests

    func testCycledSlotSurvivesSaveAndLoad() throws {
        let directory = try useTemporarySaveStore()
        let worker = startedWorker()
        XCTAssertEqual(worker.readFront().activeWand.activeSlotIndex, 0)

        apply(.cycleWandSlot(1), to: worker)
        XCTAssertEqual(worker.readFront().activeWand.activeSlotIndex, 1)
        XCTAssertEqual(worker.runActiveWandForTesting?.activeSlotIndex, 1)

        try saveAndLoad(worker, directory: directory)
        XCTAssertEqual(worker.readFront().activeWand.activeSlotIndex, 1)
    }

    func testDiscardIgnoresPayloadAndKeepsRunWand() throws {
        let worker = startedWorker()
        let pre = worker.readFront().activeWand
        var payload = pre
        payload.slots = pre.slots.reversed()
        payload.activeSlotIndex = 2
        XCTAssertNotEqual(payload, pre)

        apply(.discardWandEdit(preEditWand: payload), to: worker)
        XCTAssertEqual(worker.runActiveWandForTesting, pre)
        XCTAssertEqual(worker.readFront().activeWand, pre)
    }

    func testCommittedBufferSurvivesSaveAndLoadAndWrongLengthIsRefused() throws {
        let directory = try useTemporarySaveStore()
        let worker = startedWorker()
        let pre = worker.readFront().activeWand
        let buffer: [Spell?] = pre.slots.reversed()
        XCTAssertNotEqual(buffer, pre.slots)

        apply(.commitWandEdit(buffer: buffer), to: worker)
        XCTAssertEqual(worker.readFront().activeWand.slots, buffer)
        XCTAssertEqual(worker.runActiveWandForTesting?.slots, buffer)

        try saveAndLoad(worker, directory: directory)
        XCTAssertEqual(worker.readFront().activeWand.slots, buffer)

        let loaded = worker.readFront().activeWand
        let loadedRunWand = try XCTUnwrap(worker.runActiveWandForTesting)
        apply(.commitWandEdit(buffer: buffer + [nil]), to: worker)
        XCTAssertEqual(worker.readFront().activeWand, loaded)
        XCTAssertEqual(worker.runActiveWandForTesting, loadedRunWand)
    }

    func testCycleKeepsLiveSlotCooldowns() throws {
        let worker = startedWorker()
        var wc = try XCTUnwrap(worker.wandControllerForTesting)
        let occupied = wc.wand.slots.indices.filter { wc.wand.slots[$0] != nil }
        XCTAssertFalse(occupied.isEmpty, "the starting wand holds at least one spell")
        for index in occupied {
            var spell = try XCTUnwrap(wc.wand.slots[index])
            spell.cooldownRemaining = 500
            spell.modifierApplied = true
            wc.wand.slots[index] = spell
        }
        worker.wandControllerForTesting = wc
        let index0 = wc.wand.activeSlotIndex
        let capacity = wc.wand.capacity

        apply(.cycleWandSlot(1), to: worker)

        let published = worker.readFront().activeWand
        let runWand = try XCTUnwrap(worker.runActiveWandForTesting)
        XCTAssertEqual(published.activeSlotIndex, (index0 + 1) % capacity)
        XCTAssertEqual(runWand.activeSlotIndex, (index0 + 1) % capacity)
        for index in occupied {
            let spell = try XCTUnwrap(published.slots[index])
            // pump(steps: 1) ticks the controller once; one extra tick is allowed.
            XCTAssertLessThan(spell.cooldownRemaining, 500, "slot \(index)")
            XCTAssertGreaterThanOrEqual(spell.cooldownRemaining, 498, "slot \(index)")
            XCTAssertTrue(spell.modifierApplied, "slot \(index)")
        }
        XCTAssertEqual(published.slots.map { $0?.blueprint.id }, runWand.slots.map { $0?.blueprint.id })
    }

    func testCraftWritesTheRunFirstAndKeepsLiveCooldowns() throws {
        let directory = try useTemporarySaveStore()
        let worker = startedWorker(craftAnywhere: true)
        let capacity = worker.readFront().activeWand.capacity
        XCTAssertGreaterThanOrEqual(capacity, 3)
        var buffer: [Spell?] = [
            Spell(blueprint: try XCTUnwrap(RecipeRegistry.blueprintById["firebolt"])),
            nil,
            Spell(blueprint: try XCTUnwrap(RecipeRegistry.blueprintById["ice_shard"])),
        ]
        while buffer.count < capacity { buffer.append(nil) }
        apply(.commitWandEdit(buffer: buffer), to: worker)

        var wc = try XCTUnwrap(worker.wandControllerForTesting)
        for index in [0, 2] {
            var spell = try XCTUnwrap(wc.wand.slots[index])
            spell.cooldownRemaining = 500
            spell.modifierApplied = true
            wc.wand.slots[index] = spell
        }
        worker.wandControllerForTesting = wc
        let runBefore = try XCTUnwrap(worker.runActiveWandForTesting)

        var answers: [Bool] = []
        worker.onCraftSettled = { _, delivered in answers.append(delivered) }
        let goldenTouch = Spell(blueprint: try XCTUnwrap(RecipeRegistry.blueprintById["golden_touch"]))
        apply(.tryCraft(spell: goldenTouch, request: 1), to: worker)
        XCTAssertEqual(answers, [true])

        let runWand = try XCTUnwrap(worker.runActiveWandForTesting)
        let placed = try XCTUnwrap(runWand.slots[1])
        XCTAssertEqual(placed.blueprint.id, "golden_touch")
        XCTAssertEqual(placed.cooldownRemaining, 0)
        XCTAssertFalse(placed.modifierApplied)
        XCTAssertEqual(runWand.slots[0], runBefore.slots[0])
        XCTAssertEqual(runWand.slots[2], runBefore.slots[2])
        XCTAssertEqual(runWand.activeSlotIndex, runBefore.activeSlotIndex)

        let published = worker.readFront().activeWand
        XCTAssertEqual(published.slots[1]?.blueprint.id, "golden_touch")
        for index in [0, 2] {
            let spell = try XCTUnwrap(published.slots[index])
            // pump(steps: 1) ticks the controller once; one extra tick is allowed.
            XCTAssertLessThan(spell.cooldownRemaining, 500, "slot \(index)")
            XCTAssertGreaterThanOrEqual(spell.cooldownRemaining, 498, "slot \(index)")
            XCTAssertTrue(spell.modifierApplied, "slot \(index)")
        }
        XCTAssertEqual(published.slots.map { $0?.blueprint.id }, runWand.slots.map { $0?.blueprint.id })

        try saveAndLoad(worker, directory: directory)
        XCTAssertEqual(worker.readFront().activeWand.slots[1]?.blueprint.id, "golden_touch")
    }
}
