import XCTest
import GamePersistence
import GamePresentation
import SandboxScenarios
import SimulationCore
@testable import Noirpx

/// Sandbox mode through `GameModel`: a model whose worker thread is never
/// started, driven by `simulationWorker.pump(steps:)` and `update(at:)`.
/// Playback ignores player input and run triggers, leaves no run state behind,
/// and Escape always returns to the title screen.
@MainActor
final class GameModelSandboxTests: XCTestCase {

    private var savesDirectory: URL?

    override func tearDown() {
        // The host app's own GameModel may read the shared store meanwhile;
        // it only ever sees the temporary directory.
        SaveStore.setSharedForTesting(nil)
        if let savesDirectory {
            try? FileManager.default.removeItem(at: savesDirectory)
        }
        savesDirectory = nil
        super.tearDown()
    }

    // MARK: - Helpers

    @discardableResult
    private func useTemporarySaveStore() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("noirpx_gmsandbox_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        savesDirectory = directory
        SaveStore.setSharedForTesting(SaveStore(directory: directory))
        return directory
    }

    /// Model with a never-started worker and a temporary save store.
    private func makeModel(catalog: [SandboxScenario] = SandboxCatalog.appPlayable,
                           settings: InMemorySettingsStorage = InMemorySettingsStorage()) throws -> GameModel {
        if savesDirectory == nil {
            try useTemporarySaveStore()
        }
        return GameModel(settingsStorage: settings, sandboxCatalog: catalog,
                         startsSimulationThread: false)
    }

    /// Small valid scenario on a 32x32 world (floor at y 1...5, player at 10,6).
    private func fixture(id: String = "fixture", durationTicks: Int = 10,
                         spells: [String] = [], inputs: [SandboxInput] = []) -> SandboxScenario {
        SandboxScenario(id: id, title: "Fixture", summary: "A small valid scenario.",
                        durationTicks: durationTicks, durationRationale: "Covers the scripted inputs.",
                        worldWidth: 32, worldHeight: 32, seed: 1,
                        layout: SandboxLayout(shapes: [SandboxShape(.solid, SandboxRect(x: 1, y: 1, width: 30, height: 5))],
                                              player: CellPosition(x: 10, y: 6), creatures: [], spells: spells),
                        inputs: inputs,
                        camera: SandboxCamera(center: CellPosition(x: 16, y: 16), longEdgeCells: 32))
    }

    /// The player stands inside a lava pool and dies well within the time box.
    private func playerInLava() -> SandboxScenario {
        SandboxScenario(id: "player-in-lava", title: "Player in lava", summary: "The player burns in a lava pool.",
                        durationTicks: 200, durationRationale: "Lava kills the player in about 100 ticks.",
                        worldWidth: 32, worldHeight: 32, seed: 1,
                        layout: SandboxLayout(shapes: [SandboxShape(.solid, SandboxRect(x: 1, y: 1, width: 30, height: 5)),
                                                       SandboxShape(.lava, SandboxRect(x: 1, y: 6, width: 30, height: 14))],
                                              player: CellPosition(x: 10, y: 6), creatures: [], spells: []),
                        inputs: [],
                        camera: SandboxCamera(center: CellPosition(x: 16, y: 16), longEdgeCells: 32))
    }

    private func headless(_ scenario: SandboxScenario) throws -> SandboxRunner {
        var runner = try SandboxRunner(scenario: scenario)
        while !runner.isFinished {
            try runner.step()
        }
        return runner
    }

    /// Opens the list, plays catalog entry `id` and applies its start.
    @discardableResult
    private func startScenario(_ model: GameModel, id: String) throws -> SandboxScenario {
        let index = try XCTUnwrap(model.sandboxCatalog.firstIndex { $0.id == id }, "catalog has \(id)")
        model.handleActionTag(.titleSandbox)
        XCTAssertEqual(model.appScreen, .sandboxList)
        model.handleActionTag(.sandboxScenario(index))
        XCTAssertEqual(model.appScreen, .sandbox)
        model.simulationWorker.pump(steps: 0)
        model.update(at: 0)
        return model.sandboxCatalog[index]
    }

    /// Pumps in batches cycling 1, 4, 2, 3 (with a frame update after each)
    /// until the time box is used up; bounded, so a stuck worker fails.
    private func playToEnd(_ model: GameModel, beforeEachPump: () -> Void = {}) {
        let batches = [1, 4, 2, 3]
        var index = 0
        while model.simulationWorker.readFront().sandbox?.isFinished == false, index <= 20_000 {
            beforeEachPump()
            model.simulationWorker.pump(steps: batches[index % batches.count])
            model.update(at: Double(index) / 60)
            index += 1
        }
    }

    /// Runs the main run loop until `condition` holds or `timeout` passes
    /// (worker callbacks reach the model through main-actor tasks).
    private func spin(timeout: TimeInterval = hostTestHangLimit, until condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition(), Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
    }

    private func directoryContents(_ directory: URL) throws -> [String: Data] {
        var result: [String: Data] = [:]
        for name in try FileManager.default.contentsOfDirectory(atPath: directory.path) {
            result[name] = try Data(contentsOf: directory.appendingPathComponent(name))
        }
        return result
    }

    /// NRSV bytes that pass `SaveStore.load` but fail `SaveCodec.decodeRun`.
    private let corruptRunBytes: [UInt8] = [0x4E, 0x52, 0x53, 0x56, 1, 0, 0, 0, 0, 0, 0, 0,
                                            4, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 9, 9, 9, 9]

    private func writeSlotOne(_ directory: URL) throws {
        let metadata = SaveSlotMetadata(slotIndex: 1, seed: 99, level: 3, biomeName: "Caverns", depthY: 40,
                                        runGold: 12, playTimeTicks: 3_600,
                                        saveDate: Date(timeIntervalSince1970: 1_700_000_000),
                                        formatVersion: 1, fileSize: corruptRunBytes.count)
        try SaveStore(directory: directory).save(slot: 1, runBytes: corruptRunBytes, metadata: metadata)
    }

    /// Run triggers that must do nothing on both sandbox screens.
    private func triggerRunControls(_ model: GameModel) {
        model.pause()
        model.togglePause()
        model.resume()
        model.newRun()
        model.saveRun(slot: 1)
        for tag: DisplayActionTag in [.pauseGame, .pauseSaveQuit, .pauseNewRun, .titleNewRun, .newRun, .restart,
                                      .titleContinue, .titleDailyRun, .titleStreamedRun,
                                      .slotPickerSelect(1), .pauseResume] {
            model.handleActionTag(tag)
        }
    }

    // MARK: - A7 model input during playback

    func testModelInputDuringPlaybackKeepsHeadlessDigest() throws {
        let directory = try useTemporarySaveStore()
        let model = try makeModel()
        let scenario = try startScenario(model, id: "firebolt-oil-pool")
        let expected = try headless(scenario)
        let cell = CellPosition(x: 20, y: 10)

        playToEnd(model) {
            model.setHover(cell)
            model.paint(cell)
            model.setCastAim(cell)
            model.startCasting()
            model.setCastHeld(true)
            model.setPaintHeld(true, cell: cell)
            model.updatePaintHeldCell(cell)
            model.setKeyboard(GameplayControls(left: true, jump: true))
            model.cycleWandSlot(1)
            model.collectFluid()
            model.pourFluid()
            model.throwFlask()
            model.setBrushRadius(5)
            model.resetClock()
            model.saveRun(slot: 1)
            XCTAssertFalse(model.toggleCraftingGrid())
            model.toggleWorldMap()
            model.handleActionTag(.toggleWorldMap)
            model.handleActionTag(.toggleInventory)
            model.handleActionTag(.selectMaterial(.water))
        }

        let state = try XCTUnwrap(model.simulationWorker.sandboxStateForTesting)
        XCTAssertEqual(state.completedTicks, scenario.durationTicks)
        XCTAssertEqual(state.sessionDigest, expected.run.sessionDigest)
        let front = model.simulationWorker.readFront()
        XCTAssertEqual(front.totalSteps, UInt64(scenario.durationTicks))
        XCTAssertEqual(front.snapshot.digest, expected.run.simulation.snapshot.digest)
        XCTAssertEqual(model.appScreen, .sandbox)
        XCTAssertEqual(model.heldInput, HeldInput())
        XCTAssertEqual(model.brushRadius, 1)
        XCTAssertNil(model.castAim)
        XCTAssertFalse(model.showWorldMap)
        XCTAssertFalse(model.inventoryOpen)
        XCTAssertEqual(try directoryContents(directory), [:], "no slot file")
        XCTAssertEqual(model.displayState?.sandboxPlayback?.finished, true)
    }

    // MARK: - A8 restart

    func testRestartReplaysPlaybackFromTickZero() throws {
        let model = try makeModel()
        let scenario = try startScenario(model, id: "firebolt-oil-pool")
        let expected = try headless(scenario)
        XCTAssertEqual(model.simulationWorker.runStartsApplied(), 1)
        XCTAssertNil(model.loadingProgress)

        // Mid-run.
        model.simulationWorker.pump(steps: 7)
        model.update(at: 0)
        XCTAssertEqual(model.simulationWorker.readFront().sandbox?.completedTicks, 7)
        model.restart()
        XCTAssertEqual(model.appScreen, .sandbox)
        XCTAssertNotNil(model.loadingProgress)
        model.simulationWorker.pump(steps: 0)
        model.update(at: 0)
        XCTAssertEqual(model.simulationWorker.runStartsApplied(), 2)
        XCTAssertEqual(model.simulationWorker.readFront().sandbox?.completedTicks, 0)
        XCTAssertNil(model.loadingProgress)

        // After the time box: the Restart button replays the same session.
        playToEnd(model)
        XCTAssertEqual(model.displayState?.sandboxPlayback?.finished, true)
        model.handleActionTag(.sandboxRestart)
        XCTAssertEqual(model.displayState?.sandboxPlayback?.finished, false, "a pending restart is not finished")
        model.simulationWorker.pump(steps: 0)
        model.update(at: 0)
        XCTAssertEqual(model.simulationWorker.runStartsApplied(), 3)
        XCTAssertEqual(model.simulationWorker.readFront().sandbox?.completedTicks, 0)
        playToEnd(model)
        XCTAssertEqual(model.simulationWorker.sandboxStateForTesting?.sessionDigest, expected.run.sessionDigest)
    }

    func testRestartIsIgnoredOnTheList() throws {
        let model = try makeModel()
        model.handleActionTag(.titleSandbox)
        model.restart()
        model.simulationWorker.pump(steps: 4)
        model.update(at: 0)
        XCTAssertEqual(model.appScreen, .sandboxList)
        XCTAssertEqual(model.simulationWorker.runStartsApplied(), 0)
        XCTAssertNil(model.loadingProgress)
        XCTAssertEqual(model.simulationWorker.readFront().seed, 0)
    }

    // MARK: - A9 isolation

    func testSandboxLeavesRunStateUntouched() throws {
        let directory = try useTemporarySaveStore()
        try writeSlotOne(directory)
        let dateHash = GameModel.dateHash(for: Date())
        let settings = InMemorySettingsStorage()
        settings.set(17, forKey: "noirpx.dailyBest.\(dateHash)")

        let model = try makeModel(settings: settings)
        XCTAssertEqual(model.dailyBestDepth(dateHash: dateHash), 17)
        model.pendingRunModifiers = .hardcore
        model.titleSeed = 4_242
        let files = try directoryContents(directory)
        let slots = SaveStore.effectiveShared.slotStatuses()
        XCTAssertEqual(slots.compactMap(\.metadata).count, 1)
        XCTAssertEqual(model.saveSlotStatuses, slots)
        let discovered = model.materialDiscovery.discovered
        let bestLevel = model.sessionBestLevel
        let bestDepth = model.sessionBestDepth
        let sessionSeed = model.simulationWorker.sessionSeedForTesting

        try startScenario(model, id: "lava-meets-water")
        playToEnd(model)
        model.restart()
        model.simulationWorker.pump(steps: 0)
        model.update(at: 0)
        model.simulationWorker.pump(steps: 25)
        model.update(at: 0)
        model.handleActionTag(.sandboxToTitle)
        model.simulationWorker.pump(steps: 4)
        model.update(at: 0)

        XCTAssertEqual(model.appScreen, .title)
        XCTAssertEqual(try directoryContents(directory), files)
        XCTAssertEqual(SaveStore.effectiveShared.slotStatuses(), slots)
        XCTAssertEqual(model.saveSlotStatuses, slots)
        XCTAssertEqual(model.dailyBestDepth(dateHash: dateHash), 17)
        XCTAssertEqual(model.materialDiscovery.discovered, discovered)
        XCTAssertEqual(model.sessionBestLevel, bestLevel)
        XCTAssertEqual(model.sessionBestDepth, bestDepth)
        XCTAssertEqual(model.pendingRunModifiers, .hardcore)
        XCTAssertEqual(model.titleSeed, 4_242)
        XCTAssertEqual(model.simulationWorker.sessionSeedForTesting, sessionSeed)
        XCTAssertNil(model.snapshot)
        XCTAssertNil(model.renderFrame)
    }

    func testPlayerDeathInScenarioOpensNoDeathScreen() throws {
        let scenario = playerInLava()
        XCTAssertNoThrow(try SandboxCatalog.validate([scenario]))
        XCTAssertEqual(try headless(scenario).run.outcome, .died, "the synthetic scenario kills the player")

        let model = try makeModel(catalog: [scenario])
        try startScenario(model, id: scenario.id)
        playToEnd(model)

        let front = model.simulationWorker.readFront()
        XCTAssertEqual(front.outcome, .died)
        XCTAssertEqual(front.sandbox?.isFinished, true)
        XCTAssertEqual(model.appScreen, .sandbox)
        XCTAssertNil(model.snapshot)
        XCTAssertNil(model.renderFrame)
        XCTAssertNotNil(model.displayState?.sandboxPlayback)

        // Even the normal-run frame path treats a scenario bundle as empty.
        model.appScreen = .playing
        model.update(at: 0)
        XCTAssertNotEqual(model.appScreen, .died)
        XCTAssertNil(model.snapshot)
    }

    // MARK: - A10 ignored triggers, catalog errors, runner failure

    func testRunControlsAreIgnoredDuringPlayback() throws {
        let directory = try useTemporarySaveStore()
        let model = try makeModel()
        try startScenario(model, id: "firebolt-oil-pool")
        model.simulationWorker.pump(steps: 3)
        model.update(at: 0)
        let generation = model.simulationWorker.readFront().runGeneration

        triggerRunControls(model)
        model.simulationWorker.pump(steps: 2)
        model.update(at: 0)

        XCTAssertEqual(model.appScreen, .sandbox)
        XCTAssertFalse(model.isPaused)
        XCTAssertNil(model.loadingProgress)
        XCTAssertEqual(model.simulationWorker.runStartsApplied(), 1)
        let front = model.simulationWorker.readFront()
        XCTAssertEqual(front.runGeneration, generation)
        XCTAssertEqual(front.sandbox?.completedTicks, 5)
        XCTAssertEqual(try directoryContents(directory), [:], "no slot file")
    }

    func testRunControlsAreIgnoredOnTheList() throws {
        let directory = try useTemporarySaveStore()
        let model = try makeModel()
        model.handleActionTag(.titleSandbox)

        triggerRunControls(model)
        model.simulationWorker.pump(steps: 2)
        model.update(at: 0)

        XCTAssertEqual(model.appScreen, .sandboxList)
        XCTAssertFalse(model.isPaused)
        XCTAssertNil(model.loadingProgress)
        XCTAssertEqual(model.simulationWorker.runStartsApplied(), 0)
        XCTAssertEqual(model.simulationWorker.readFront().seed, 0)
        XCTAssertEqual(try directoryContents(directory), [:], "no slot file")
        XCTAssertEqual(model.displayState?.pauseOpen, false)
    }

    func testDefaultCatalogIsTheCaveRunListInOrder() throws {
        let model = try makeModel()
        XCTAssertEqual(model.sandboxCatalog.map(\.id), [
            "lava-meets-water", "firebolt-oil-pool", "creatures-lava-trench", "lava-through-fire",
            "explosion-flash", "explosion-blast-shape", "braked-fall", "creature-palette-lineup",
            "level-transition-showcase", "corpse-burn-loot", "wand-part-salvage", "timer-payload-bomb",
            "light-through-liquids", "explosion-brush-craters", "turretmoth-bolt-hits-player",
            "hazard-damage-ticks", "painted-blast-creature-reach", "player-hazard-statuses",
            "level-exit-band", "water-glint", "perk-glass-cannon-melee-immunity", "emissive-self-light",
            "bomb-crater", "creature-underpass-chase", "explosion-propagation", "player-status-effects",
            "jump-buffer-landing", "liquid-current-carry", "draw-many-volley",
            "wand-part-flags", "nested-payload-chain", "payload-speed-up", "creature-faction-brawl",
            "hexmage-volley", "liquid-impact-splash", "audio-engine-foundation", "boss-facet-regent",
            "creature-species-gallery", "player-body-splash", "witch-walk-step-jump", "witch-hat-blown-off",
        ])
        XCTAssertFalse(model.sandboxCatalog.map(\.id).contains("guide-corridor-descent"))
    }

    func testInvalidCatalogShowsErrorAndNoEntries() throws {
        let model = try makeModel(catalog: [fixture(id: "too-short", durationTicks: 0)])
        model.handleActionTag(.titleSandbox)

        XCTAssertEqual(model.appScreen, .sandboxList)
        XCTAssertEqual(model.sandboxError, String(describing: SandboxError.durationOutOfRange(0)))
        let list = try XCTUnwrap(model.displayState?.sandboxList)
        XCTAssertEqual(list.titles, [])
        XCTAssertEqual(list.error, model.sandboxError)

        model.handleActionTag(.sandboxScenario(0))
        model.simulationWorker.pump(steps: 0)
        XCTAssertEqual(model.appScreen, .sandboxList)
        XCTAssertEqual(model.simulationWorker.runStartsApplied(), 0)

        model.handleEscape()
        XCTAssertEqual(model.appScreen, .title)
        XCTAssertNil(model.sandboxError)
    }

    func testRunnerFailureIsShownAndRestartClearsIt() throws {
        let center = CellPosition(x: 10 + FixtureCharacter.width / 2, y: 6 + FixtureCharacter.height / 2)
        let failing = fixture(id: "failing", spells: ["firebolt"],
                              inputs: [SandboxInput(tick: 0, action: .cast(spell: "firebolt", aim: center))])
        let model = try makeModel(catalog: [failing])
        try startScenario(model, id: failing.id)
        XCTAssertNil(model.sandboxError)

        model.simulationWorker.pump(steps: 1)
        let message = String(describing: SandboxError.castFailed(tick: 0, spell: "firebolt"))
        spin { model.sandboxError != nil }
        XCTAssertEqual(model.sandboxError, message)
        XCTAssertEqual(model.displayState?.sandboxPlayback?.error, message)
        XCTAssertNil(model.errorMessage)
        XCTAssertNil(model.loadingProgress)
        XCTAssertEqual(model.appScreen, .sandbox)

        model.simulationWorker.pump(steps: 4)
        model.update(at: 0)
        XCTAssertEqual(model.simulationWorker.readFront().sandbox?.completedTicks, 0, "a failed run holds")

        model.handleActionTag(.sandboxRestart)
        XCTAssertNil(model.sandboxError)
        model.simulationWorker.pump(steps: 0)
        model.update(at: 0)
        XCTAssertEqual(model.simulationWorker.runStartsApplied(), 2)
        XCTAssertNil(model.loadingProgress)
    }

    // MARK: - Leaving (Escape, Back, To Title)

    func testLeavingSandboxThenEscapeAndResumeNeverTicksSandbox() throws {
        for finishFirst in [false, true] {
            let model = try makeModel()
            model.titleSeed = 777
            let discovered = model.materialDiscovery.discovered
            let bestLevel = model.sessionBestLevel
            let bestDepth = model.sessionBestDepth
            try startScenario(model, id: "lava-meets-water")
            if finishFirst {
                playToEnd(model)
            } else {
                model.simulationWorker.pump(steps: 6)
                model.update(at: 0)
            }

            model.handleActionTag(.sandboxToTitle)
            model.handleEscape()
            model.handleEscape()
            for _ in 0..<3 {
                model.simulationWorker.pump(steps: 4)
            }
            model.update(at: 0)

            let label = finishFirst ? "after the time box" : "mid-run"
            XCTAssertEqual(model.appScreen, .title, label)
            XCTAssertFalse(model.isPaused, label)
            let front = model.simulationWorker.readFront()
            XCTAssertNil(front.sandbox, label)
            XCTAssertEqual(front.seed, 0, label)
            XCTAssertNil(model.simulationWorker.sandboxStateForTesting, label)
            XCTAssertEqual(model.materialDiscovery.discovered, discovered, label)
            XCTAssertEqual(model.sessionBestLevel, bestLevel, label)
            XCTAssertEqual(model.sessionBestDepth, bestDepth, label)
            XCTAssertEqual(model.titleSeed, 777, label)
            XCTAssertNil(model.sandboxScenario, label)
        }
    }

    func testSettingsFromTitleEscapeReturnsToTitleAfterSandbox() throws {
        let model = try makeModel()
        try startScenario(model, id: "lava-meets-water")
        model.simulationWorker.pump(steps: 3)
        model.handleActionTag(.sandboxBack)

        model.handleActionTag(.titleSettings)
        XCTAssertEqual(model.appScreen, .settings)
        // Escape from settings returns to the previous screen (title)
        model.handleEscape()
        XCTAssertEqual(model.appScreen, .title, "Escape from settings over title returns to title")
        // Second Escape on title stays on title
        model.handleEscape()
        XCTAssertEqual(model.appScreen, .title, "Escape on title stays on title")
        for _ in 0..<3 {
            model.simulationWorker.pump(steps: 4)
            model.update(at: 0)
            XCTAssertEqual(model.appScreen, .title)
        }

        XCTAssertFalse(model.isPaused)
        XCTAssertNil(model.simulationWorker.readFront().sandbox)
        XCTAssertNil(model.simulationWorker.sandboxStateForTesting)
    }

    func testEscapeLeavesPlaybackAndList() throws {
        let model = try makeModel()
        model.handleActionTag(.titleSandbox)
        XCTAssertEqual(model.appScreen, .sandboxList)
        model.handleEscape()
        XCTAssertEqual(model.appScreen, .title)

        try startScenario(model, id: "firebolt-oil-pool")
        model.simulationWorker.pump(steps: 2)
        model.update(at: 0)
        model.handleEscape()
        XCTAssertEqual(model.appScreen, .title)
        XCTAssertNil(model.sandboxScenario)
        model.simulationWorker.pump(steps: 4)
        XCTAssertNil(model.simulationWorker.readFront().sandbox)
        XCTAssertNil(model.simulationWorker.sandboxStateForTesting)

        model.handleEscape()
        XCTAssertEqual(model.appScreen, .title, "Escape on the title screen stays there")
    }

    func testListAfterPauseQuitShowsNoPauseOverlay() throws {
        let model = try makeModel()
        model.newRun()
        model.simulationWorker.pump(steps: 0)
        model.update(at: 0)
        model.handleActionTag(.pauseGame)
        XCTAssertEqual(model.appScreen, .paused)
        model.handleActionTag(.pauseQuitMenu)
        XCTAssertEqual(model.appScreen, .title)

        model.handleActionTag(.titleSandbox)
        XCTAssertEqual(model.appScreen, .sandboxList)
        let state = try XCTUnwrap(model.displayState)
        XCTAssertFalse(state.pauseOpen)
        XCTAssertNotNil(state.sandboxList)
    }

    func testLeaveWhileStartPendingLeavesEmptyBuffer() throws {
        let model = try makeModel()
        model.handleActionTag(.titleSandbox)
        model.handleActionTag(.sandboxScenario(0))
        XCTAssertNotNil(model.loadingProgress)
        model.handleActionTag(.sandboxBack)

        model.simulationWorker.pump(steps: 0)
        model.simulationWorker.pump(steps: 4)
        model.update(at: 0)

        let front = model.simulationWorker.readFront()
        XCTAssertEqual(front.seed, 0)
        XCTAssertNil(front.sandbox)
        XCTAssertNil(model.simulationWorker.sandboxStateForTesting)
        XCTAssertNil(model.loadingProgress)
        XCTAssertEqual(model.appScreen, .title)
    }

    func testFailedLoadAfterSandboxIsNeverTakenForARun() throws {
        let directory = try useTemporarySaveStore()
        try writeSlotOne(directory)

        // (a) A refused load leaves the scenario installed, and the run frame
        // path never takes its bundle for a run.
        do {
            let model = try makeModel()
            let discovered = model.materialDiscovery.discovered
            let bestLevel = model.sessionBestLevel
            let bestDepth = model.sessionBestDepth
            try startScenario(model, id: "firebolt-oil-pool")
            model.simulationWorker.pump(steps: 5)
            model.update(at: 0)
            XCTAssertNotNil(model.simulationWorker.readFront().sandbox)

            model.simulationWorker.enqueueRunStart(.loadRun(slot: 1, bytes: [1, 2, 3], runIdentity: nil, request: 1))
            model.simulationWorker.pump(steps: 0)
            // loadRun(slot:) does nothing on the sandbox screens; enter the
            // normal-run frame path directly.
            model.appScreen = .playing
            model.update(at: 0)

            XCTAssertNotNil(model.simulationWorker.readFront().sandbox, "direct load")
            XCTAssertNotNil(model.simulationWorker.sandboxStateForTesting, "direct load")
            XCTAssertNil(model.snapshot, "direct load")
            XCTAssertEqual(model.materialDiscovery.discovered, discovered, "direct load")
            XCTAssertEqual(model.sessionBestLevel, bestLevel, "direct load")
            XCTAssertEqual(model.sessionBestDepth, bestDepth, "direct load")
            XCTAssertNotEqual(model.appScreen, .died, "direct load")
        }

        // (b) UI order: leave, then Continue with a slot that fails to decode.
        do {
            let model = try makeModel()
            let discovered = model.materialDiscovery.discovered
            let bestLevel = model.sessionBestLevel
            let bestDepth = model.sessionBestDepth
            try startScenario(model, id: "firebolt-oil-pool")
            model.simulationWorker.pump(steps: 5)
            model.update(at: 0)
            model.handleActionTag(.sandboxToTitle)
            XCTAssertEqual(model.saveSlotStatuses.compactMap(\.metadata).count, 1)

            model.handleActionTag(.titleContinue)
            model.handleActionTag(.slotPickerSelect(1))
            // The screen changes only once the load succeeds.
            XCTAssertEqual(model.appScreen, .title)
            XCTAssertTrue(model.isRunLoadPending)
            model.simulationWorker.pump(steps: 0)
            spin { model.saveError != nil }
            XCTAssertNotNil(model.saveError, "the corrupt slot fails to load")
            XCTAssertFalse(model.isRunLoadPending)
            XCTAssertEqual(model.appScreen, .title, "a failed load stays on the title")
            model.update(at: 0)

            XCTAssertNil(model.simulationWorker.readFront().sandbox, "Continue")
            XCTAssertNil(model.simulationWorker.sandboxStateForTesting, "Continue")
            XCTAssertEqual(model.materialDiscovery.discovered, discovered, "Continue")
            XCTAssertEqual(model.sessionBestLevel, bestLevel, "Continue")
            XCTAssertEqual(model.sessionBestDepth, bestDepth, "Continue")
            XCTAssertNotEqual(model.appScreen, .died, "Continue")
            XCTAssertNil(model.snapshot, "Continue")
        }
    }

    func testSandboxListDoesNotOpenWhileLoadIsPending() throws {
        let directory = try useTemporarySaveStore()
        try writeSlotOne(directory)
        let model = try makeModel()

        model.handleActionTag(.titleContinue)
        model.handleActionTag(.slotPickerSelect(1))
        XCTAssertTrue(model.isRunLoadPending)
        model.handleActionTag(.titleSandbox)
        XCTAssertEqual(model.appScreen, .title, "no scenario can start while a load is pending")

        model.simulationWorker.pump(steps: 0)
        spin { !model.isRunLoadPending }
        XCTAssertFalse(model.isRunLoadPending)
        model.handleActionTag(.titleSandbox)
        XCTAssertEqual(model.appScreen, .sandboxList)
    }
}
