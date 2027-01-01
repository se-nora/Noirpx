import XCTest
import GamePersistence
import GamePresentation
import InputAdapters
@testable import SimulationCore
@testable import Noirpx

/// Streamed runs in the three save slots, on never-started workers (every
/// tick and frame is the test's) with a temporary shared `SaveStore`.
final class StreamedRunSaveSlotHostTests: XCTestCase {
    private static let residencySeed: UInt64 = DailyWorld.seeds[0]
    private static let caveSeed: UInt64 = DailyWorld.seeds[1]
    /// The descent that evicts the dug chunk; measured at 27 ticks (printed
    /// by the test), the cap leaves headroom for residency-radius changes.
    private static let descentTickCap = 900
    private static let lockstepTicks = 60
    /// A full-health character in a lava pocket dies on the 16th tick
    /// (100,000 thousandths at 6,390 a tick); the cap leaves headroom.
    private static let lavaDeathTickCap = 60
    private static let busyMessage = "Save failed: resume a moment, then retry"
    private static let caveMagic: [UInt8] = [0x4E, 0x52, 0x53, 0x56]

    // MARK: - Helpers

    /// Installs an empty temporary shared save store, removed on teardown.
    private func installTemporaryStore() {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("noirpx_streamed_slots_\(UUID().uuidString)")
        SaveStore.setSharedForTesting(SaveStore(directory: directory))
        addTeardownBlock {
            SaveStore.setSharedForTesting(nil)
            try? FileManager.default.removeItem(at: directory)
        }
    }

    private func dataURL(_ slot: Int) -> URL {
        SaveStore.effectiveShared.savesDirectory.appendingPathComponent("slot_\(slot).nrsv")
    }

    private func sidecarURL(_ slot: Int) -> URL {
        SaveStore.effectiveShared.savesDirectory.appendingPathComponent("slot_\(slot).meta.json")
    }

    /// A model on a never-started worker without the streamed-run setting.
    @MainActor
    private func makePumpedModel() -> GameModel {
        installTemporaryStore()
        return GameModel(settingsStorage: InMemorySettingsStorage(), startsSimulationThread: false)
    }

    /// One worker tick and one frame at a time until the loading screen is dismissed.
    @MainActor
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
    @MainActor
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

    /// Starts a streamed run from the title screen; returns the worker's run.
    @MainActor
    private func startStreamedRun(_ model: GameModel) throws -> StreamedRun {
        model.handleActionTag(.titleStreamedRun)
        pumpRunStart(model)
        XCTAssertNotNil(model.currentBundle?.residentChunks)
        return try XCTUnwrap(model.simulationWorker.streamedRunForTesting)
    }

    /// A streamed run saved to `slot` without quitting; returns the saved run.
    @MainActor
    private func streamedRunSaved(_ model: GameModel, slot: Int) throws -> StreamedRun {
        let run = try startStreamedRun(model)
        model.saveRun(slot: slot)
        XCTAssertEqual(pumpUntilSettled(model), .saveCompleted)
        return run
    }

    /// Writes a Cave Run of `seed` advanced by 10 ticks into `slot` of the
    /// shared store, as the worker does (copy of `writeValidSaveFile`).
    private func writeCaveSave(seed: UInt64, slot: Int) throws {
        var run = try CaveRun(seed: seed, width: 256, height: 128, level: 1)
        for _ in 0..<10 {
            try run.advance(horizontal: 0, jump: false)
        }
        let wand = run.wands[0]
        let wc = WandController(
            wand: wand,
            manaPool: ManaPool(maximum: wand.manaMax, regenerationPerTick: wand.manaRegenPerTick,
                               startingMana: wand.manaMax),
            seed: run.seed,
            wandIndex: 0
        )
        let bytes = try SaveCodec().encodeRun(try RunSavePreparation.saveState(run: run, wandController: wc))
        let metadata = SaveSlotMetadataExtraction().metadata(from: run, slot: slot, date: Date(),
                                                             fileSize: bytes.count)
        try SaveStore.effectiveShared.save(slot: slot, runBytes: bytes, metadata: metadata)
    }

    /// The sidecar of `slot` as a JSON object.
    private func sidecarObject(_ slot: Int) throws -> [String: Any] {
        let object = try JSONSerialization.jsonObject(with: Data(contentsOf: sidecarURL(slot)))
        return try XCTUnwrap(object as? [String: Any])
    }

    /// Starts a `residencySeed` streamed run at `start` on a never-started worker.
    private func startResidencyRun(_ worker: SimulationWorker, start: StreamedRun.Start) -> SnapshotBundle {
        worker.enqueueRunStart(.newStreamedRun(seed: Self.residencySeed, start: start))
        worker.pump(steps: 0)
        return worker.readFront()
    }

    /// One worker tick with `input`; returns the bundle it published.
    private func step(_ worker: SimulationWorker,
                      _ input: (horizontal: Int, jump: Bool, heldJump: Bool)) -> SnapshotBundle {
        worker.writeInput(InputSnapshot(
            horizontal: Int8(clamping: input.horizontal),
            heldJump: input.heldJump,
            jump: input.jump
        ))
        worker.pump(steps: 1)
        return worker.readFront()
    }

    // MARK: - A1: an evicted dig survives save and load

    func testSavedStreamedRunWithEvictedDigResumesLikeUninterrupted() throws {
        installTemporaryStore()
        let workerA = SimulationWorker()
        _ = startResidencyRun(workerA, start: .corridor(depth: 2_048))
        let startRun = try XCTUnwrap(workerA.streamedRunForTesting)

        // The resident chunk farthest above the focus in its column; four of
        // its solid cells whose neighbours are solid too, so nothing flows in.
        let focusChunk = ChunkPosition(cell: startRun.focus)
        let dugChunk = try XCTUnwrap(startRun.residentChunks.filter { $0.x == focusChunk.x }.max { $0.y < $1.y })
        var dugCells: [CellPosition] = []
        for localY in 1..<63 where dugCells.count < 4 {
            for localX in 1..<63 where dugCells.count < 4 {
                let cell = CellPosition(x: dugChunk.x * 64 + localX, y: dugChunk.y * 64 + localY)
                let around = [cell, CellPosition(x: cell.x - 1, y: cell.y), CellPosition(x: cell.x + 1, y: cell.y),
                              CellPosition(x: cell.x, y: cell.y - 1), CellPosition(x: cell.x, y: cell.y + 1)]
                if try around.allSatisfy({ try startRun.snapshot.material(at: $0) == .solid }) {
                    dugCells.append(cell)
                }
            }
        }
        XCTAssertEqual(dugCells.count, 4, "No four enclosed solid cells in \(dugChunk)")
        for cell in dugCells {
            workerA.enqueueCommand(.paint(at: cell, material: .empty), targetTick: 0)
        }
        _ = step(workerA, (0, false, false))
        let dugRun = try XCTUnwrap(workerA.streamedRunForTesting)
        for cell in dugCells {
            XCTAssertEqual(try dugRun.snapshot.material(at: cell), .empty, "\(cell) not dug")
        }

        var driver = DescentController(generator: StreamedWorldGenerator(seed: Self.residencySeed))
        var descentTicks = 0
        while try XCTUnwrap(workerA.streamedRunForTesting).residentChunks.contains(dugChunk) {
            guard descentTicks < Self.descentTickCap else {
                XCTFail("\(dugChunk) still resident after \(Self.descentTickCap) descent ticks")
                return
            }
            let input = driver.input(for: try XCTUnwrap(workerA.streamedRunForTesting).character)
            _ = step(workerA, input)
            descentTicks += 1
        }
        print("StreamedRunSaveSlotHostTests: \(dugChunk) evicted after \(descentTicks) descent ticks")
        let savedRun = try XCTUnwrap(workerA.streamedRunForTesting)
        let stored = try XCTUnwrap(savedRun.world.store.chunk(at: dugChunk), "\(dugChunk) not in the store")
        for cell in dugCells {
            let local = (cell.y - dugChunk.y * 64) * 64 + (cell.x - dugChunk.x * 64)
            XCTAssertEqual(stored.cells[local], .empty, "\(cell) not stored as dug")
        }

        var savedFileSize: Int?
        workerA.onSaveCompleted = { _, _, metadata in savedFileSize = metadata.fileSize }
        workerA.onSaveFailed = { _, _, error in XCTFail("Save failed: \(error)") }
        workerA.enqueueCommand(.saveRun(slot: 1, request: 1), targetTick: 0)
        let saveStarted = ProcessInfo.processInfo.systemUptime
        workerA.pump(steps: 0)
        let saveSeconds = ProcessInfo.processInfo.systemUptime - saveStarted
        let fileSize = try XCTUnwrap(savedFileSize, "Save never completed")
        print("StreamedRunSaveSlotHostTests: saved \(fileSize) bytes in "
              + String(format: "%.1f", saveSeconds * 1_000) + " ms")

        guard case .success(let data, let metadata) = try SaveStore.effectiveShared.load(slot: 1) else {
            return XCTFail("Slot 1 does not load")
        }
        XCTAssertEqual(metadata.runKind, .streamed)
        XCTAssertEqual(data.count, fileSize)
        let workerB = SimulationWorker()
        var loadedStart: StreamedRun.Start?
        workerB.onLoadCompleted = { _, _, start in loadedStart = start }
        workerB.onLoadFailed = { _, _, error in XCTFail("Load failed: \(error)") }
        workerB.enqueueRunStart(.loadRun(slot: 1, bytes: [UInt8](data), runIdentity: nil, request: 1))
        workerB.pump(steps: 0)
        XCTAssertEqual(loadedStart, .corridor(depth: 2_048))
        let loadedRun = try XCTUnwrap(workerB.streamedRunForTesting)
        XCTAssertEqual(loadedRun.character, savedRun.character)
        XCTAssertEqual(loadedRun.currentTick, savedRun.currentTick)
        XCTAssertEqual(loadedRun.world.store, savedRun.world.store)
        XCTAssertFalse(loadedRun.residentChunks.contains(dugChunk))
        let published = workerB.readFront()
        XCTAssertEqual(published.character, savedRun.character)
        XCTAssertEqual(published.tick, savedRun.currentTick)

        for tick in 0..<Self.lockstepTicks {
            let input = driver.input(for: try XCTUnwrap(workerA.streamedRunForTesting).character)
            _ = step(workerA, input)
            _ = step(workerB, input)
            let runA = try XCTUnwrap(workerA.streamedRunForTesting)
            let runB = try XCTUnwrap(workerB.streamedRunForTesting)
            XCTAssertEqual(runB.currentTick, runA.currentTick, "lockstep tick \(tick)")
            XCTAssertEqual(runB.snapshot.digest, runA.snapshot.digest, "lockstep tick \(tick)")
            XCTAssertEqual(runB.character, runA.character, "lockstep tick \(tick)")
            XCTAssertEqual(runB.vitals, runA.vitals, "lockstep tick \(tick)")
        }
    }

    // MARK: - The player's path: pause Save & Quit, then title Continue

    @MainActor
    func testPauseSaveQuitThenTitleContinueResumesStreamedRun() throws {
        let model = makePumpedModel()
        _ = try startStreamedRun(model)
        model.simulationWorker.pump(steps: 5)
        let saved = try XCTUnwrap(model.simulationWorker.streamedRunForTesting)

        model.handleActionTag(.pauseGame)
        model.handleActionTag(.pauseSaveQuit)
        model.handleActionTag(.slotPickerSelect(1))
        XCTAssertEqual(pumpUntilSettled(model), .saveCompleted)
        XCTAssertEqual(model.appScreen, .title)
        XCTAssertEqual(model.saveSlotStatuses[0].metadata?.runKind, .streamed)

        model.handleActionTag(.titleContinue)
        model.handleActionTag(.slotPickerSelect(1))
        XCTAssertEqual(pumpUntilSettled(model), .loadCompleted)
        XCTAssertEqual(model.appScreen, .playing)
        let loaded = try XCTUnwrap(model.currentBundle)
        XCTAssertNotNil(loaded.residentChunks)
        XCTAssertEqual(loaded.seed, saved.seed)
        XCTAssertEqual(loaded.tick, saved.currentTick)
        XCTAssertEqual(loaded.character, saved.character)
    }

    /// Walks the daily worlds until one plans a second creature near the
    /// start, which shows that the load rebuilds creatures there at all.
    @MainActor
    func testKilledCreatureStaysDeadAfterSaveQuitAndContinue() throws {
        for seed in DailyWorld.seeds {
            if try checkKilledCreatureStaysDead(seed: seed) { return }
        }
        XCTFail("no world of \(DailyWorld.seeds) plans two creatures near the spawn pad")
    }

    /// Kills one of the planned creatures `seed` lists after its first step,
    /// saves, quits and continues. Returns whether another one came back.
    @MainActor
    private func checkKilledCreatureStaysDead(seed: UInt64) throws -> Bool {
        let model = makePumpedModel()
        _ = try startStreamedRun(model)
        // The title action draws a random seed.
        model.newRun(seed: seed)
        pumpRunStart(model)
        let worker = model.simulationWorker
        worker.pump(steps: 1)
        var run = try XCTUnwrap(worker.streamedRunForTesting)
        XCTAssertEqual(run.seed, seed)
        let listed = listedIdentities(run)
        // A creature can die in its first step, so the victim is one still
        // alive.
        guard let killed = listed.first(where: { !run.creaturePopulation.isKilled($0) }),
              let victim = run.creatures.first(where: { run.creaturePopulation.identity(of: $0.id) == killed })
        else { return false }
        run.testKillCreature(id: victim.id)
        worker.streamedRunForTesting = run
        worker.pump(steps: 1)
        // A save waits for queued blasts.
        for _ in 0..<10 where worker.streamedRunForTesting?.creaturePopulation.queuedBlastCount != 0 {
            worker.pump(steps: 1)
        }
        let saved = try XCTUnwrap(worker.streamedRunForTesting)
        XCTAssertTrue(saved.creaturePopulation.isKilled(killed), "seed \(seed): the death is recorded")
        for identity in listed {
            let spawn = saved.world.generator.creatureSpawns(in: identity.chunk)[identity.index]
            let species = species(for: spawn.kind)
            let body = SimulationCore.CellRect(minX: spawn.cell.x, minY: spawn.cell.y,
                                               maxX: spawn.cell.x + species.width - 1,
                                               maxY: spawn.cell.y + species.height - 1)
            XCTAssertGreaterThan(StartExclusion.gap(body, saved.character.bodyRect),
                                 StreamedWorldGenerator.creatureSafeDistance,
                                 "seed \(seed): the load does not skip \(identity)")
        }

        model.handleActionTag(.pauseGame)
        model.handleActionTag(.pauseSaveQuit)
        model.handleActionTag(.slotPickerSelect(1))
        XCTAssertEqual(pumpUntilSettled(model), .saveCompleted)
        XCTAssertEqual(model.appScreen, .title)
        model.handleActionTag(.titleContinue)
        model.handleActionTag(.slotPickerSelect(1))
        XCTAssertEqual(pumpUntilSettled(model), .loadCompleted)
        XCTAssertEqual(model.appScreen, .playing)
        worker.pump(steps: 1)

        let loaded = try XCTUnwrap(worker.streamedRunForTesting)
        XCTAssertEqual(loaded.currentTick, saved.currentTick + 1, "seed \(seed)")
        XCTAssertTrue(loaded.creaturePopulation.isKilled(killed), "seed \(seed)")
        XCTAssertLessThanOrEqual(loaded.runGold, saved.runGold, "seed \(seed)")
        let survivors = listed.filter { !saved.creaturePopulation.isKilled($0) }
        XCTAssertEqual(listedIdentities(loaded), survivors, "seed \(seed)")
        return !survivors.isEmpty
    }

    /// The planned identities of the run's listed creatures, in ascending order.
    private func listedIdentities(_ run: StreamedRun) -> [StreamedCreatures.SpawnIdentity] {
        run.creatures.compactMap { run.creaturePopulation.identity(of: $0.id) }.sorted()
    }

    // MARK: - The wand: what a save holds, and what a new start resets

    /// The run's wand as the player left it: slot 0 holds Lava Lob partway
    /// through its cooldown, slot 1 is empty, slot 2 is active, over half
    /// the mana is spent, and a recharge is running.
    private func editedWand(from start: WandController) throws -> WandController {
        let lavaLob = try XCTUnwrap(RecipeRegistry.blueprintById["lava_lob"])
        XCTAssertGreaterThan(lavaLob.cooldownTicks, 0)
        var edited = start
        edited.setSpell(Spell(blueprint: lavaLob), at: 0)
        edited.wand.slots[0]?.cooldownRemaining = lavaLob.cooldownTicks - 1
        edited.clearSlot(1)
        edited.cycleActiveSlot(2 - edited.wand.activeSlotIndex)
        XCTAssertTrue(edited.manaPool.spend(edited.manaPool.current / 2 + 1))
        edited.castState = .recharging(remaining: 5)
        edited.nextSlotIndex = 1
        XCTAssertNotEqual(WandSaveState(fromWand: edited.wand), WandSaveState(fromWand: start.wand))
        XCTAssertNotEqual(edited.wand.activeSlotIndex, start.wand.activeSlotIndex)
        XCTAssertNotEqual(edited.manaPool.current, start.manaPool.current)
        return edited
    }

    /// The worker's wand is the starting wand of `seed` with full mana.
    private func assertStartingWand(_ worker: SimulationWorker, seed: UInt64, _ message: String) throws {
        let wand = try XCTUnwrap(worker.wandControllerForTesting, message)
        let expected = WandController.streamedRunStart(seed: seed)
        XCTAssertEqual(WandSaveState(fromWand: wand.wand), WandSaveState(fromWand: expected.wand), message)
        XCTAssertEqual(wand.wand, expected.wand, message)
        XCTAssertEqual(wand.manaPool, expected.manaPool, message)
        XCTAssertEqual(wand.manaPool.current, wand.wand.manaMax, message)
    }

    @MainActor
    func testEditedWandSurvivesSaveQuitContinue() throws {
        let model = makePumpedModel()
        let run = try startStreamedRun(model)
        let worker = model.simulationWorker
        let edited = try editedWand(from: try XCTUnwrap(worker.wandControllerForTesting))
        worker.wandControllerForTesting = edited

        model.handleActionTag(.pauseGame)
        model.handleActionTag(.pauseSaveQuit)
        model.handleActionTag(.slotPickerSelect(1))
        XCTAssertEqual(pumpUntilSettled(model), .saveCompleted)
        XCTAssertEqual(model.appScreen, .title)
        // Only the loaded save can bring the edited wand back.
        worker.wandControllerForTesting = .streamedRunStart(seed: run.seed)

        model.handleActionTag(.titleContinue)
        model.handleActionTag(.slotPickerSelect(1))
        XCTAssertEqual(pumpUntilSettled(model), .loadCompleted)
        XCTAssertEqual(model.appScreen, .playing)
        let loaded = try XCTUnwrap(worker.wandControllerForTesting)
        XCTAssertEqual(WandSaveState(fromWand: loaded.wand), WandSaveState(fromWand: edited.wand))
        XCTAssertEqual(loaded.wand, edited.wand)
        XCTAssertEqual(loaded.wand.activeSlotIndex, 2)
        XCTAssertNil(loaded.wand.slots[1])
        XCTAssertEqual(loaded.wand.slots[0]?.cooldownRemaining, edited.wand.slots[0]?.cooldownRemaining)
        XCTAssertEqual(loaded.manaPool, edited.manaPool)
        // The cast in progress is not saved: the loaded wand is idle.
        XCTAssertEqual(loaded.castState, .idle)
        XCTAssertEqual(loaded.nextSlotIndex, 0)
        let bundle = try XCTUnwrap(model.currentBundle)
        XCTAssertEqual(bundle.activeWand, edited.wand)
        XCTAssertEqual(bundle.mana, Int(edited.manaPool.current))
    }

    /// Restart and New Run after a Continue of an edited wand each start
    /// with the new run's starting wand at full mana, not the loaded one.
    @MainActor
    func testRestartAndNewRunAfterWandBearingContinueGiveStartingWand() throws {
        let model = makePumpedModel()
        let run = try startStreamedRun(model)
        let worker = model.simulationWorker
        let edited = try editedWand(from: try XCTUnwrap(worker.wandControllerForTesting))
        worker.wandControllerForTesting = edited
        model.saveRun(slot: 1, quitOnSuccess: true)
        XCTAssertEqual(pumpUntilSettled(model), .saveCompleted)

        try model.loadRun(slot: 1)
        XCTAssertEqual(pumpUntilSettled(model), .loadCompleted)
        XCTAssertEqual(worker.wandControllerForTesting?.wand, edited.wand, "the save carried the edited wand")
        model.restart()
        pumpRunStart(model)
        let restarted = try XCTUnwrap(worker.streamedRunForTesting)
        XCTAssertEqual(restarted.seed, run.seed)
        try assertStartingWand(worker, seed: restarted.seed, "Restart")

        try model.loadRun(slot: 1)
        XCTAssertEqual(pumpUntilSettled(model), .loadCompleted)
        XCTAssertEqual(worker.wandControllerForTesting?.wand, edited.wand, "the save carried the edited wand")
        model.newRun()
        pumpRunStart(model)
        let renewed = try XCTUnwrap(worker.streamedRunForTesting)
        XCTAssertNotEqual(renewed.seed, run.seed)
        try assertStartingWand(worker, seed: renewed.seed, "New Run")
    }

    // MARK: - A2: Restart and New Run keep the loaded run's kind

    @MainActor
    func testRestartAndNewRunStayStreamedAfterStreamedLoad() throws {
        let model = makePumpedModel()
        // Another model writes the save with a non-default start, so only the
        // loaded save can give `model` that start.
        let storage = InMemorySettingsStorage()
        storage.set("corridor:2048", forKey: "noirpx.settings.debug.streamedRun")
        let writer = GameModel(settingsStorage: storage, startsSimulationThread: false)
        let run = try startStreamedRun(writer)
        writer.saveRun(slot: 1, quitOnSuccess: true)
        XCTAssertEqual(pumpUntilSettled(writer), .saveCompleted)
        XCTAssertEqual(writer.appScreen, .title)

        try model.loadRun(slot: 1)
        XCTAssertEqual(pumpUntilSettled(model), .loadCompleted)
        XCTAssertEqual(model.appScreen, .playing)
        let loaded = try XCTUnwrap(model.currentBundle)
        XCTAssertNotNil(loaded.residentChunks)
        XCTAssertEqual(loaded.seed, run.seed)
        XCTAssertEqual(loaded.character.position, run.character.position)

        model.restart()
        pumpRunStart(model)
        let restarted = try XCTUnwrap(model.currentBundle)
        XCTAssertNotNil(restarted.residentChunks, "Restart left the streamed world")
        XCTAssertEqual(restarted.seed, run.seed)
        XCTAssertEqual(model.simulationWorker.streamedRunForTesting?.start, .corridor(depth: 2_048))

        model.newRun()
        pumpRunStart(model)
        XCTAssertNotNil(try XCTUnwrap(model.currentBundle).residentChunks, "New Run left the streamed world")
        XCTAssertEqual(model.simulationWorker.streamedRunForTesting?.start, .corridor(depth: 2_048))
    }

    @MainActor
    func testRestartAndNewRunStayCaveAfterCaveLoad() throws {
        let model = makePumpedModel()
        model.startTitleRun(seed: Self.caveSeed)
        pumpRunStart(model)
        XCTAssertNil(try XCTUnwrap(model.currentBundle).residentChunks)
        let caveRun = try XCTUnwrap(model.simulationWorker.caveRunForTesting)
        let wandController = try XCTUnwrap(model.simulationWorker.wandControllerForTesting)
        let expected = try SaveCodec().encodeRun(
            try RunSavePreparation.saveState(run: caveRun, wandController: wandController)
        )
        model.saveRun(slot: 1, quitOnSuccess: true)
        XCTAssertEqual(pumpUntilSettled(model), .saveCompleted)
        XCTAssertEqual(try Data(contentsOf: dataURL(1)), Data(expected), "Cave save bytes changed")
        XCTAssertNil(try sidecarObject(1)["runKind"])

        try model.loadRun(slot: 1)
        XCTAssertEqual(pumpUntilSettled(model), .loadCompleted)
        let loaded = try XCTUnwrap(model.currentBundle)
        XCTAssertNil(loaded.residentChunks)
        XCTAssertEqual(loaded.seed, Self.caveSeed)

        model.restart()
        pumpRunStart(model)
        XCTAssertNil(try XCTUnwrap(model.currentBundle).residentChunks, "Restart left the Cave Run")

        model.newRun()
        pumpRunStart(model)
        XCTAssertNil(try XCTUnwrap(model.currentBundle).residentChunks, "New Run left the Cave Run")
    }

    // MARK: - A4: refused loads change nothing

    @MainActor
    func testDamagedStreamedSaveIsRefusedAndMarkedDamaged() throws {
        try assertRefusedLoad(message: "Slot 1: save is damaged", marksDamaged: true) { bytes in
            bytes[32] = 0xFF
        }
    }

    @MainActor
    func testStreamedSaveFromOtherTerrainIsRefusedWithoutDamageMark() throws {
        try assertRefusedLoad(message: "Slot 1: save is from another game version", marksDamaged: false) { bytes in
            let terrainVersion = (UInt16(bytes[6]) | UInt16(bytes[7]) << 8) &+ 1
            bytes[6] = UInt8(terrainVersion & 0xFF)
            bytes[7] = UInt8(terrainVersion >> 8)
        }
    }

    /// A file of format version 1, from before vitals were saved, with a
    /// sidecar naming that version as the store requires.
    @MainActor
    func testStreamedSaveOfFormatOneIsRefusedWithoutDamageMark() throws {
        try assertRefusedLoad(message: "Slot 1: save is from another game version", marksDamaged: false,
                              sidecarPatch: { $0["formatVersion"] = 1 }) { bytes in
            bytes[4] = 1
            bytes[5] = 0
        }
    }

    /// A file of format version 4, the last from before the wand was saved,
    /// with a sidecar naming that version: the codec refuses the version
    /// rather than the store refusing a header and sidecar that disagree.
    @MainActor
    func testStreamedSaveOfFormatFourIsRefusedWithoutDamageMark() throws {
        try assertRefusedLoad(message: "Slot 1: save is from another game version", marksDamaged: false,
                              sidecarPatch: { $0["formatVersion"] = 4 }) { bytes in
            bytes[4] = 4
            bytes[5] = 0
        }
    }

    /// A file of format version 8, the last from before the focus clamp of
    /// the 427-cell view, with a sidecar naming that version.
    @MainActor
    func testStreamedSaveOfFormatEightIsRefusedWithoutDamageMark() throws {
        try assertRefusedLoad(message: "Slot 1: save is from another game version", marksDamaged: false,
                              sidecarPatch: { $0["formatVersion"] = 8 }) { bytes in
            bytes[4] = 8
            bytes[5] = 0
        }
    }

    /// A file of format version 11, the last from before the killed record was
    /// saved, with a sidecar naming that version.
    @MainActor
    func testStreamedSaveOfFormatElevenIsRefusedWithoutDamageMark() throws {
        try assertRefusedLoad(message: "Slot 1: save is from another game version", marksDamaged: false,
                              sidecarPatch: { $0["formatVersion"] = 11 }) { bytes in
            bytes[4] = 11
            bytes[5] = 0
        }
    }

    /// Saves a streamed run to slot 1, patches its data file with `patch`
    /// and its sidecar with `sidecarPatch`, edits the worker's wand away from
    /// the saved one, and loads it: the load fails with `message`, both files,
    /// the current run and its wand stay as they were, and only `marksDamaged`
    /// lists the slot as corrupted.
    @MainActor
    private func assertRefusedLoad(message: String, marksDamaged: Bool,
                                   sidecarPatch: ((inout [String: Any]) -> Void)? = nil,
                                   patch: (inout [UInt8]) -> Void) throws {
        let model = makePumpedModel()
        _ = try streamedRunSaved(model, slot: 1)
        var bytes = try [UInt8](Data(contentsOf: dataURL(1)))
        patch(&bytes)
        try Data(bytes).write(to: dataURL(1))
        if let sidecarPatch {
            var sidecar = try sidecarObject(1)
            sidecarPatch(&sidecar)
            try JSONSerialization.data(withJSONObject: sidecar).write(to: sidecarURL(1))
            model.refreshSaveSlots()
        }
        let dataBefore = try Data(contentsOf: dataURL(1))
        let sidecarBefore = try Data(contentsOf: sidecarURL(1))
        let worker = model.simulationWorker
        let runBefore = try XCTUnwrap(worker.streamedRunForTesting)
        let generationBefore = worker.runGenerationForTesting
        let wandBefore = try editedWand(from: try XCTUnwrap(worker.wandControllerForTesting))
        worker.wandControllerForTesting = wandBefore

        try model.loadRun(slot: 1)
        XCTAssertEqual(pumpUntilSettled(model), .loadFailed)

        XCTAssertEqual(model.saveError, message)
        if marksDamaged {
            XCTAssertEqual(model.saveSlotStatuses[0], .corrupted)
        } else {
            XCTAssertNotNil(model.saveSlotStatuses[0].metadata, "Slot 1 not listed as occupied")
        }
        XCTAssertEqual(try Data(contentsOf: dataURL(1)), dataBefore)
        XCTAssertEqual(try Data(contentsOf: sidecarURL(1)), sidecarBefore)
        let runAfter = try XCTUnwrap(worker.streamedRunForTesting)
        XCTAssertEqual(runAfter.seed, runBefore.seed)
        XCTAssertEqual(runAfter.currentTick, runBefore.currentTick)
        XCTAssertEqual(runAfter.snapshot.digest, runBefore.snapshot.digest)
        XCTAssertEqual(runAfter.character, runBefore.character)
        XCTAssertEqual(worker.runGenerationForTesting, generationBefore)
        let wandAfter = try XCTUnwrap(worker.wandControllerForTesting)
        XCTAssertEqual(WandSaveState(fromWand: wandAfter.wand), WandSaveState(fromWand: wandBefore.wand))
        XCTAssertEqual(wandAfter.manaPool, wandBefore.manaPool)
    }

    // MARK: - A5: an unknown run kind

    @MainActor
    func testUnknownSidecarRunKindListsCorruptedAndStartsNoRun() throws {
        let model = makePumpedModel()
        _ = try streamedRunSaved(model, slot: 1)
        var sidecar = try sidecarObject(1)
        XCTAssertEqual(sidecar["runKind"] as? String, "streamed")
        sidecar["runKind"] = "dungeon"
        try JSONSerialization.data(withJSONObject: sidecar).write(to: sidecarURL(1))
        let worker = model.simulationWorker
        let runStartsBefore = worker.runStartsApplied()
        let generationBefore = worker.runGenerationForTesting

        model.refreshSaveSlots()
        XCTAssertEqual(model.saveSlotStatuses[0], .corrupted)
        XCTAssertThrowsError(try model.loadRun(slot: 1))
        worker.pump(steps: 0)
        XCTAssertEqual(worker.runStartsApplied(), runStartsBefore)
        XCTAssertEqual(worker.runGenerationForTesting, generationBefore)
    }

    // MARK: - A7: a save with queued brush work is refused

    @MainActor
    func testSaveWithBrushWorkAboveLimitIsRefusedThenSucceeds() throws {
        let model = makePumpedModel()
        let run = try startStreamedRun(model)
        let worker = model.simulationWorker
        let center = run.character.position
        let from = CellPosition(x: center.x - 2_048, y: center.y)
        let to = CellPosition(x: center.x + 2_048, y: center.y)
        for _ in 0..<3 {
            worker.enqueueCommand(.paintStroke(from: from, to: to, radius: 128, material: .empty), targetTick: 0)
        }
        model.saveRun(slot: 1, quitOnSuccess: true)
        XCTAssertEqual(pumpUntilSettled(model), .saveFailed)

        XCTAssertEqual(model.saveError, Self.busyMessage)
        XCTAssertEqual(model.appScreen, .playing, "A refused Save & Quit left the run")
        XCTAssertFalse(FileManager.default.fileExists(atPath: dataURL(1).path))
        XCTAssertEqual(model.saveSlotStatuses[0], .empty)
        let refused = try XCTUnwrap(worker.streamedRunForTesting)
        XCTAssertEqual(refused.currentTick, run.currentTick)
        XCTAssertEqual(refused.snapshot.digest, run.snapshot.digest)
        XCTAssertEqual(refused.character, run.character)

        worker.pump(steps: 1)
        model.saveRun(slot: 1, quitOnSuccess: true)
        XCTAssertEqual(pumpUntilSettled(model), .saveCompleted)
        XCTAssertTrue(try Data(contentsOf: dataURL(1)).starts(with: StreamedRunCodec.magic))
        XCTAssertEqual(model.appScreen, .title)
    }

    // MARK: - Vitals: a hurt run keeps its health, a dead run is not saved

    /// Paints, for the worker's next tick, lava into the character's 7 × 16 body
    /// (112 cells, 112 × 142 thousandths a tick) and a solid ring around it. The
    /// 162 cells exceed the `Simulation.maxSpellCommandsPerTick` that every tick
    /// after the first applies, so there the ring stays partly open; a test that
    /// measures the damage paints the ring a tick ahead.
    private func paintLavaPocket(_ worker: SimulationWorker, around character: FixtureCharacter) {
        paintLavaBody(worker, of: character)
        paintSolidRing(worker, around: character)
    }

    private func paintLavaBody(_ worker: SimulationWorker, of character: FixtureCharacter) {
        let origin = character.position
        for y in origin.y..<(origin.y + FixtureCharacter.height) {
            for x in origin.x..<(origin.x + FixtureCharacter.width) {
                worker.enqueueCommand(.paint(at: CellPosition(x: x, y: y), material: .lava), targetTick: 0)
            }
        }
    }

    private func paintSolidRing(_ worker: SimulationWorker, around character: FixtureCharacter) {
        let origin = character.position
        for y in (origin.y - 1)...(origin.y + FixtureCharacter.height) {
            for x in (origin.x - 1)...(origin.x + FixtureCharacter.width) {
                let cell = CellPosition(x: x, y: y)
                guard !character.contains(cell) else { continue }
                worker.enqueueCommand(.paint(at: cell, material: .solid), targetTick: 0)
            }
        }
    }

    @MainActor
    func testHurtStreamedRunKeepsVitalsThroughSaveAndQuitAndRestartHeals() throws {
        let seeds = DailyWorld.seedsThroughStartCreatures
        for seed in seeds {
            try checkHurtRunKeepsVitalsAndRestartHeals(seed: seed, expectsCreatures: seed == seeds.last)
        }
    }

    @MainActor
    private func checkHurtRunKeepsVitalsAndRestartHeals(seed: UInt64, expectsCreatures: Bool) throws {
        let model = makePumpedModel()
        _ = try startStreamedRun(model)
        // The title action draws a random seed.
        model.newRun(seed: seed)
        pumpRunStart(model)
        let worker = model.simulationWorker
        let run = try XCTUnwrap(worker.streamedRunForTesting)
        XCTAssertEqual(run.seed, seed)
        paintSolidRing(worker, around: run.character)
        worker.pump(steps: 1)
        paintLavaBody(worker, of: run.character)
        worker.pump(steps: 1)
        let hurt = try XCTUnwrap(worker.streamedRunForTesting)
        XCTAssertEqual(hurt.vitals.healthThousandths, PlayerVitals.baseMaxHealth * 1_000 - 112 * 142)
        XCTAssertEqual(hurt.vitals.outcome, .playing)
        XCTAssertEqual(hurt.vitals.lastDamageCause, .lava)

        model.saveRun(slot: 1, quitOnSuccess: true)
        XCTAssertEqual(pumpUntilSettled(model), .saveCompleted)
        XCTAssertEqual(model.appScreen, .title)

        try model.loadRun(slot: 1)
        XCTAssertEqual(pumpUntilSettled(model), .loadCompleted)
        let loaded = try XCTUnwrap(worker.streamedRunForTesting)
        XCTAssertEqual(loaded.vitals, hurt.vitals)
        XCTAssertEqual(loaded.currentTick, hurt.currentTick)
        XCTAssertEqual(loaded.character, hurt.character)
        // A save drops the creature population (save-format.md, "Resume
        // claim"), so `stateDigest`, which includes it, differs; the snapshot
        // digest does not.
        XCTAssertEqual(loaded.snapshot.digest, hurt.snapshot.digest)
        XCTAssertEqual(!hurt.creatures.isEmpty, expectsCreatures, "seed \(seed): creatures planned near the spawn pad")
        XCTAssertTrue(loaded.creatures.isEmpty)
        XCTAssertEqual(worker.readFront().creatures.count, 0, "the baseline bundle, as a new run's")

        // The first step repopulates the same chunks from the plan and publishes them.
        worker.pump(steps: 1)
        let repopulated = try XCTUnwrap(worker.streamedRunForTesting)
        XCTAssertEqual(repopulated.creatures.map(\.id), hurt.creatures.map(\.id))
        XCTAssertEqual(repopulated.creatures.map(\.kind), hurt.creatures.map(\.kind))
        XCTAssertEqual(worker.readFront().creatures.map(\.id), repopulated.creatures.map(\.id))

        model.restart()
        pumpRunStart(model)
        let restarted = try XCTUnwrap(worker.streamedRunForTesting)
        XCTAssertEqual(restarted.vitals.healthThousandths, PlayerVitals.baseMaxHealth * 1_000)
        XCTAssertEqual(restarted.vitals.outcome, .playing)
        XCTAssertNil(restarted.vitals.lastDamageCause)

        model.newRun()
        pumpRunStart(model)
        let renewed = try XCTUnwrap(worker.streamedRunForTesting)
        XCTAssertEqual(renewed.vitals.healthThousandths, PlayerVitals.baseMaxHealth * 1_000)
        XCTAssertEqual(renewed.vitals.outcome, .playing)
    }

    @MainActor
    func testStreamedDeathDeletesKnownSlotsAndRefusesSave() throws {
        let model = makePumpedModel()
        try writeCaveSave(seed: Self.caveSeed, slot: 3)
        let otherRunBytes = try Data(contentsOf: dataURL(3))
        let run = try streamedRunSaved(model, slot: 1)
        let worker = model.simulationWorker
        paintLavaPocket(worker, around: run.character)
        for _ in 0..<Self.lavaDeathTickCap where worker.streamedRunForTesting?.vitals.outcome != .died {
            worker.pump(steps: 1)
        }
        let dead = try XCTUnwrap(worker.streamedRunForTesting)
        XCTAssertEqual(dead.vitals.outcome, .died)
        XCTAssertEqual(dead.vitals.causeOfDeath, .lava)
        XCTAssertFalse(FileManager.default.fileExists(atPath: dataURL(1).path), "the death deleted slot 1")
        XCTAssertFalse(FileManager.default.fileExists(atPath: sidecarURL(1).path))

        model.saveRun(slot: 1, quitOnSuccess: true)
        XCTAssertEqual(pumpUntilSettled(model), .saveFailed)
        XCTAssertEqual(model.saveError, "Save failed: Run has ended")
        XCTAssertEqual(model.appScreen, .died, "A refused save leaves the death screen")
        XCTAssertFalse(FileManager.default.fileExists(atPath: dataURL(1).path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: sidecarURL(1).path))
        XCTAssertNil(model.saveSlotStatuses[0].metadata, "Slot 1 still lists the dead run's save")
        XCTAssertEqual(try Data(contentsOf: dataURL(3)), otherRunBytes, "slot 3 holds another run")
        XCTAssertNotNil(model.saveSlotStatuses[2].metadata)

        model.saveRun(slot: 2)
        XCTAssertEqual(pumpUntilSettled(model), .saveFailed)
        XCTAssertFalse(FileManager.default.fileExists(atPath: dataURL(2).path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: sidecarURL(2).path))
        XCTAssertEqual(worker.streamedRunForTesting?.vitals.outcome, .died)
    }

    // MARK: - R8: Continue across run kinds

    @MainActor
    func testContinueCaveSlotDuringStreamedRunThenSaveWritesNRSV() throws {
        let model = makePumpedModel()
        try writeCaveSave(seed: Self.caveSeed, slot: 2)
        _ = try startStreamedRun(model)

        try model.loadRun(slot: 2)
        XCTAssertEqual(pumpUntilSettled(model), .loadCompleted)
        let loaded = try XCTUnwrap(model.currentBundle)
        XCTAssertNil(loaded.residentChunks)
        XCTAssertEqual(loaded.seed, Self.caveSeed)

        model.saveRun(slot: 3)
        XCTAssertEqual(pumpUntilSettled(model), .saveCompleted)
        XCTAssertTrue(try Data(contentsOf: dataURL(3)).starts(with: Self.caveMagic))
        XCTAssertNil(try sidecarObject(3)["runKind"])
        guard case .success(_, let metadata) = try SaveStore.effectiveShared.load(slot: 3) else {
            return XCTFail("Slot 3 does not load")
        }
        XCTAssertEqual(metadata.runKind, .cave)

        model.restart()
        pumpRunStart(model)
        XCTAssertNil(try XCTUnwrap(model.currentBundle).residentChunks, "Restart left the loaded Cave Run")
    }

    @MainActor
    func testContinueStreamedSlotDuringCaveRunThenSaveWritesNRSW() throws {
        let model = makePumpedModel()
        let run = try startStreamedRun(model)
        model.saveRun(slot: 2, quitOnSuccess: true)
        XCTAssertEqual(pumpUntilSettled(model), .saveCompleted)
        XCTAssertEqual(model.appScreen, .title)
        model.startTitleRun(seed: Self.caveSeed)
        pumpRunStart(model)
        XCTAssertNil(try XCTUnwrap(model.currentBundle).residentChunks)

        try model.loadRun(slot: 2)
        XCTAssertEqual(pumpUntilSettled(model), .loadCompleted)
        let loaded = try XCTUnwrap(model.currentBundle)
        XCTAssertNotNil(loaded.residentChunks)
        XCTAssertEqual(loaded.seed, run.seed)
        XCTAssertEqual(loaded.character.position, run.character.position)

        model.saveRun(slot: 3)
        XCTAssertEqual(pumpUntilSettled(model), .saveCompleted)
        XCTAssertTrue(try Data(contentsOf: dataURL(3)).starts(with: StreamedRunCodec.magic))
        XCTAssertEqual(try sidecarObject(3)["runKind"] as? String, "streamed")
        guard case .success(_, let metadata) = try SaveStore.effectiveShared.load(slot: 3) else {
            return XCTFail("Slot 3 does not load")
        }
        XCTAssertEqual(metadata.runKind, .streamed)
    }
}
