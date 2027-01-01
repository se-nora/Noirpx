import AppKit
import GamePersistence
import GamePresentation
import SimulationCore
import SwiftUI
import XCTest
@testable import Noirpx

/// Leaving active pauses a run: the window resigning key (through the real
/// `HostView`) and the scene phase leaving active reach
/// `GameModel.resignActive()`. Models run on never-started workers, so every
/// tick is the test's.
@MainActor
final class PauseOnFocusLossTests: XCTestCase {

    private enum RunKind: CaseIterable {
        case cave, streamed
    }

    private var savesDirectory: URL!

    override func setUp() {
        super.setUp()
        savesDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("noirpx_pause_\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: savesDirectory, withIntermediateDirectories: true)
        SaveStore.setSharedForTesting(SaveStore(directory: savesDirectory))
    }

    override func tearDown() {
        SaveStore.setSharedForTesting(nil)
        try? FileManager.default.removeItem(at: savesDirectory)
        savesDirectory = nil
        super.tearDown()
    }

    // MARK: - The two triggers

    func testTheWindowResigningKeyPausesARunAndAnotherWindowDoesNot() throws {
        for kind in RunKind.allCases {
            let model = makeModel()
            let window = try hostWindow(model)
            defer { window.contentView = nil }
            try startPlaying(model, kind)

            let otherWindow = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 64, height: 64),
                                       styleMask: [.titled], backing: .buffered, defer: false)
            otherWindow.isReleasedWhenClosed = false
            NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: otherWindow)
            XCTAssertEqual(model.appScreen, .playing, "\(kind): another window")

            NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: window)
            try assertPausedAndStill(model, "\(kind)")
            try assertResumeContinues(model, "\(kind)")
        }
    }

    func testTheSceneLeavingActivePausesARunAndBecomingActiveDoesNotResume() throws {
        for kind in RunKind.allCases {
            for left in [ScenePhase.inactive, .background] {
                let model = makeModel()
                try startPlaying(model, kind)

                HostView.handleScenePhaseChange(from: .active, to: left, model: model)
                try assertPausedAndStill(model, "\(kind) to \(left)")

                HostView.handleScenePhaseChange(from: left, to: .active, model: model)
                try assertPausedAndStill(model, "\(kind) back from \(left)")
                try assertResumeContinues(model, "\(kind) \(left)")
            }
        }
    }

    func testOnlyActiveToNotActiveLeavesActive() throws {
        let phases: [ScenePhase] = [.active, .inactive, .background]
        let model = makeModel()
        try startPlaying(model, .cave)
        var leaving: [[ScenePhase]] = []
        for old in phases {
            for new in phases {
                if HostView.leavesActive(from: old, to: new) {
                    leaving.append([old, new])
                } else {
                    // Includes the pairs of an app that never was active.
                    HostView.handleScenePhaseChange(from: old, to: new, model: model)
                    XCTAssertEqual(model.appScreen, .playing, "\(old) to \(new)")
                }
            }
        }
        XCTAssertEqual(leaving, [[.active, .inactive], [.active, .background]])
    }

    // MARK: - Screens that stay

    func testOtherScreensStayAsTheyAre() throws {
        _ = try writeSave(.cave)
        let model = makeModel()
        func assertStays(_ screen: AppScreen, picker: SlotPickerMode? = nil,
                         file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertEqual(model.appScreen, screen, "before", file: file, line: line)
            XCTAssertEqual(model.slotPicker, picker, "before", file: file, line: line)
            model.resignActive()
            XCTAssertEqual(model.appScreen, screen, file: file, line: line)
            XCTAssertEqual(model.slotPicker, picker, file: file, line: line)
        }

        assertStays(.title)
        model.handleActionTag(.titleContinue)
        assertStays(.title, picker: .load)
        model.handleEscape()
        model.openSettings()
        assertStays(.settings)
        model.closeSettings()
        model.openSandboxList()
        assertStays(.sandboxList)
        model.startSandbox(index: 0)
        assertStays(.sandbox)
        model.handleEscape()

        try startPlaying(model, .cave)
        model.pause()
        assertStays(.paused)
        model.handleActionTag(.pauseSaveQuit)
        assertStays(.paused, picker: .save)
        model.handleEscape()
        model.openSettings()
        assertStays(.settings)
        model.closeSettings()
        XCTAssertEqual(model.appScreen, .paused)

        model.appScreen = .died
        assertStays(.died)
    }

    func testAPendingSaveAndQuitStillCompletes() throws {
        let model = makeModel()
        try startPlaying(model, .cave)
        model.pause()
        model.saveRun(slot: 1, quitOnSuccess: true)

        model.resignActive()

        XCTAssertEqual(settle(model), .saveCompleted)
        XCTAssertEqual(model.appScreen, .title)
    }

    func testOpenPanelsAreStillOpenAfterResume() throws {
        let model = makeModel()
        try startPlaying(model, .cave)
        let panels: [(name: String, toggle: () -> Void, isOpen: () -> Bool)] = [
            ("inventory", { model.toggleInventory() }, { model.inventoryOpen }),
            ("map", { model.toggleWorldMap() }, { model.showWorldMap }),
            ("crafting grid", { _ = model.toggleCraftingGrid() }, { model.showCraftingGrid }),
            ("material picker", { model.toggleMaterialPicker() }, { model.materialPickerOpen }),
            ("debug panel", { model.toggleDebugPanel() }, { model.debugPanelOpen })
        ]
        for panel in panels {
            panel.toggle()
            XCTAssertTrue(panel.isOpen(), panel.name)

            model.resignActive()
            try assertPausedAndStill(model, panel.name)
            try assertResumeContinues(model, panel.name)

            XCTAssertTrue(panel.isOpen(), "\(panel.name) after Resume")
            panel.toggle()
        }
    }

    func testAWandEditInTheSanctuarySurvivesThePause() throws {
        let model = makeModel()
        try startPlaying(model, .cave)
        let worker = model.simulationWorker
        var run = try XCTUnwrap(worker.caveRunForTesting)
        XCTAssertTrue(run.requestLevelComplete())
        worker.caveRunForTesting = run
        worker.enqueueCommand(.nextLevel, targetTick: 0)
        worker.pump(steps: 0)
        model.update(at: ProcessInfo.processInfo.systemUptime)
        guard case .inSanctuary = model.sanctuaryState else {
            return XCTFail("not in the sanctuary: \(model.sanctuaryState)")
        }

        model.enterWandEdit()
        XCTAssertTrue(model.wandEditMode)
        model.moveWandSpell(from: 0, to: model.wandEditBuffer.count - 1)
        let edited = model.wandEditBuffer

        model.resignActive()
        try assertPausedAndStill(model, "sanctuary")
        try assertResumeContinues(model, "sanctuary")

        XCTAssertTrue(model.wandEditMode)
        XCTAssertEqual(model.wandEditBuffer, edited)
    }

    // MARK: - A run that is not on screen yet

    func testFocusLostWhileANewRunIsPendingPausesItAtItsFirstTick() throws {
        for kind in RunKind.allCases {
            for arrivesDuringRunStart in [false, true] {
                let context = "\(kind), during the run start: \(arrivesDuringRunStart)"
                let model = makeModel()
                // New Run keeps the kind of the run being played.
                if kind == .streamed { try startPlaying(model, .streamed) }
                let worker = model.simulationWorker

                model.newRun(seed: DailyWorld.seed)
                let publish = worker.onBundlePublished
                if arrivesDuringRunStart {
                    // The new run's baseline: the worker is still starting it.
                    worker.onBundlePublished = { bundle in
                        publish?(bundle)
                        MainActor.assumeIsolated { model.resignActive() }
                    }
                } else {
                    model.resignActive()
                }
                worker.pump(steps: 1)
                worker.onBundlePublished = publish

                // Ticks played since the start: a Cave Run starts past tick 0.
                let played = worker.caveRunForTesting?.playTimeTicks ?? worker.streamedRunForTesting?.currentTick
                XCTAssertEqual(played, 0, context)
                try assertPausedAndStill(model, context)
                try assertResumeContinues(model, context)
            }
        }
    }

    func testFocusLostWhileABatchBuildsANewRunHoldsItAtItsFirstTick() throws {
        for kind in RunKind.allCases {
            let model = makeModel()
            try startPlaying(model, kind)
            let worker = model.simulationWorker
            worker.pump(steps: 0)

            var publishes = 0
            let publish = worker.onBundlePublished
            worker.onBundlePublished = { bundle in
                publish?(bundle)
                publishes += 1
                MainActor.assumeIsolated {
                    // The first tick's publish, then the new run's baseline.
                    if publishes == 1 { model.newRun(seed: DailyWorld.seed) }
                    if publishes == 2 { model.resignActive() }
                }
            }
            worker.pump(steps: 3)
            worker.onBundlePublished = publish

            let played = worker.caveRunForTesting?.playTimeTicks ?? worker.streamedRunForTesting?.currentTick
            XCTAssertEqual(played, 0, "\(kind)")
            try assertPausedAndStill(model, "\(kind)")
            try assertResumeContinues(model, "\(kind)")
        }
    }

    func testFocusLostDuringABatchEndsItAfterTheRunningTick() throws {
        for kind in RunKind.allCases {
            let model = makeModel()
            try startPlaying(model, kind)
            let worker = model.simulationWorker
            worker.pump(steps: 0)
            let before = try XCTUnwrap(tick(of: worker), "\(kind)")

            let publish = worker.onBundlePublished
            worker.onBundlePublished = { bundle in
                publish?(bundle)
                MainActor.assumeIsolated { model.resignActive() }
            }
            worker.pump(steps: 3)
            worker.onBundlePublished = publish

            XCTAssertEqual(tick(of: worker), before + 1, "\(kind)")
            try assertPausedAndStill(model, "\(kind)")
            try assertResumeContinues(model, "\(kind)")
        }
    }

    func testFocusLostWhileALoadIsPendingEndsOnThePauseMenu() throws {
        for kind in RunKind.allCases {
            let savedTick = try writeSave(kind)
            let model = makeModel()
            var screens: [AppScreen] = []
            let observation = model.$appScreen.sink { screens.append($0) }
            defer { observation.cancel() }

            try model.loadRun(slot: 1)
            model.resignActive()
            XCTAssertEqual(model.appScreen, .title, "\(kind): the screen waits for the load")

            XCTAssertEqual(settle(model), .loadCompleted, "\(kind)")
            XCTAssertFalse(screens.contains(.playing), "\(kind): \(screens)")
            XCTAssertEqual(tick(of: model.simulationWorker), savedTick, "\(kind)")
            try assertPausedAndStill(model, "\(kind)")
            try assertResumeContinues(model, "\(kind)")
        }
    }

    func testAFailedLoadStaysPutAndLaterRunsStartUnpaused() throws {
        _ = try writeSave(.cave, slot: 1)
        let url = savesDirectory.appendingPathComponent("slot_1.nrsv")
        var data = try Data(contentsOf: url)
        for index in 24..<data.count { data[index] = 0xFF }
        try data.write(to: url)
        _ = try writeSave(.cave, slot: 2)

        for later in ["new run", "load"] {
            let model = makeModel()
            try model.loadRun(slot: 1)
            model.resignActive()
            XCTAssertEqual(settle(model), .loadFailed, later)
            XCTAssertEqual(model.appScreen, .title, later)

            if later == "new run" {
                model.startTitleRun(seed: DailyWorld.seed)
            } else {
                try model.loadRun(slot: 2)
                XCTAssertEqual(settle(model), .loadCompleted, later)
            }
            XCTAssertEqual(model.appScreen, .playing, later)
            XCTAssertFalse(model.isPaused, later)
        }
    }

    // MARK: - Commands sent around the event

    func testACommandSentAfterLeavingActiveAppliesAtTheFirstTickAfterResume() throws {
        for kind in RunKind.allCases {
            for sentAfterResume in [false, true] {
                let context = "\(kind), sent after Resume: \(sentAfterResume)"
                let model = makeModel()
                try startPlaying(model, kind)
                let worker = model.simulationWorker
                for _ in 0..<10 {
                    worker.pump(steps: 1)
                    model.update(at: ProcessInfo.processInfo.systemUptime)
                }

                model.resignActive()
                worker.pump(steps: 0)  // the clock reset drains
                let position = worker.readFront().character.position
                let cell = CellPosition(x: position.x, y: position.y + FixtureCharacter.height + 4)
                XCTAssertEqual(try worker.readFront().snapshot.material(at: cell), .empty, context)

                if sentAfterResume { model.resume() }
                model.selectedMaterial = .solid
                model.paint(cell)
                if !sentAfterResume { model.resume() }
                worker.pump(steps: 1)

                XCTAssertEqual(try worker.readFront().snapshot.material(at: cell), .solid, context)
            }
        }
    }

    // MARK: - Helpers

    private func makeModel() -> GameModel {
        GameModel(settingsStorage: InMemorySettingsStorage(), startsSimulationThread: false,
                  craftAnywhere: true, startingRunCache: hostTestStartingRunCache)
    }

    /// The real `HostView` around `model` in a window that is never ordered in.
    private func hostWindow(_ model: GameModel) throws -> NSWindow {
        var surfaceReady = false
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 360),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let hostingView = NSHostingView(rootView: HostView(model: model) { _, _ in surfaceReady = true })
        hostingView.sizingOptions = []
        window.contentView = hostingView
        let deadline = Date().addingTimeInterval(hostTestHangLimit)
        repeat {
            hostingView.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
        } while !surfaceReady && Date() < deadline
        XCTAssertTrue(surfaceReady, "no Metal view")
        return window
    }

    private func tick(of worker: SimulationWorker) -> UInt64? {
        worker.caveRunForTesting?.currentTick ?? worker.streamedRunForTesting?.currentTick
    }

    /// Writes a save of a run a few ticks old to `slot`; returns its tick.
    private func writeSave(_ kind: RunKind, slot: Int = 1) throws -> UInt64 {
        let worker = SimulationWorker(startingRunCache: hostTestStartingRunCache)
        switch kind {
        case .cave:
            worker.enqueueRunStart(.newRun(seed: DailyWorld.seed, modifiers: .none))
        case .streamed:
            worker.enqueueRunStart(.newStreamedRun(seed: DailyWorld.seed, start: .spawnPad))
        }
        worker.pump(steps: 3)
        var saved = false
        worker.onSaveCompleted = { _, _, _ in saved = true }
        worker.enqueueCommand(.saveRun(slot: slot, request: 1), targetTick: 0)
        worker.pump(steps: 0)
        XCTAssertTrue(saved, "\(kind) save never completed")
        let savedTick = try XCTUnwrap(tick(of: worker))
        XCTAssertGreaterThan(savedTick, 0)
        return savedTick
    }

    /// Starts a run of `kind` and pumps it to a playing frame. A Streamed Run
    /// is loaded from a save: the title button picks a random seed.
    private func startPlaying(_ model: GameModel, _ kind: RunKind) throws {
        switch kind {
        case .cave:
            model.startTitleRun(seed: DailyWorld.seed)
        case .streamed:
            _ = try writeSave(.streamed)
            try model.loadRun(slot: 1)
            XCTAssertEqual(settle(model), .loadCompleted)
        }
        let deadline = Date().addingTimeInterval(hostTestHangLimit)
        repeat {
            model.simulationWorker.pump(steps: 1)
            model.update(at: ProcessInfo.processInfo.systemUptime)
        } while model.loadingProgress != nil && Date() < deadline
        XCTAssertNil(model.loadingProgress, "Loading screen never dismissed")
        XCTAssertEqual(model.appScreen, .playing)
        XCTAssertEqual(model.simulationWorker.streamedRunForTesting != nil, kind == .streamed)
    }

    /// Steps the worker until it reports a load or save outcome.
    private func settle(_ model: GameModel) -> GameModel.RunRequestEvent? {
        var event: GameModel.RunRequestEvent?
        model.onRunRequestSettled = { event = $0 }
        let deadline = Date().addingTimeInterval(hostTestHangLimit)
        while event == nil, Date() < deadline {
            model.simulationWorker.pump(steps: 0)
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
        }
        model.onRunRequestSettled = nil
        return event
    }

    /// The pause menu is up and stepping the worker advances no tick.
    private func assertPausedAndStill(_ model: GameModel, _ context: String,
                                      file: StaticString = #filePath, line: UInt = #line) throws {
        XCTAssertEqual(model.appScreen, .paused, context, file: file, line: line)
        XCTAssertTrue(model.isPaused, context, file: file, line: line)
        let before = try XCTUnwrap(tick(of: model.simulationWorker), context, file: file, line: line)
        model.simulationWorker.pump(steps: 5)
        XCTAssertEqual(tick(of: model.simulationWorker), before, context, file: file, line: line)
    }

    private func assertResumeContinues(_ model: GameModel, _ context: String,
                                       file: StaticString = #filePath, line: UInt = #line) throws {
        model.resume()
        XCTAssertEqual(model.appScreen, .playing, context, file: file, line: line)
        let before = try XCTUnwrap(tick(of: model.simulationWorker), context, file: file, line: line)
        model.simulationWorker.pump(steps: 1)
        XCTAssertEqual(tick(of: model.simulationWorker), before + 1, context, file: file, line: line)
    }
}
