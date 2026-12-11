import GamePersistence
import GamePresentation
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

    /// Pumps one tick at a time and lets the main actor run the hop each publish
    /// queues. That hop holds the published bundle and the model, so a run of
    /// synchronous pumps keeps every bundle alive until the test returns.
    private func pumpYielding(_ model: GameModel, _ steps: Int) async {
        for _ in 0..<steps {
            model.simulationWorker.pump(steps: 1)
            await Task.yield()
        }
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

    /// Starts a run and clears its first level, so the sanctuary frame is published.
    private func enterFirstSanctuary(_ model: GameModel,
                                     file: StaticString = #filePath, line: UInt = #line) throws {
        startRun(model)
        try reachLatch(model, file: file, line: line)
        finishLevel(model, file: file, line: line)
        assertInSanctuary(model, level: 2, file: file, line: line)
    }

    private func shopInventory(_ model: GameModel,
                               file: StaticString = #filePath,
                               line: UInt = #line) throws -> SanctuaryShopInventory {
        guard case .inSanctuary(_, let inventory, _) = model.sanctuaryState else {
            return try XCTUnwrap(nil as SanctuaryShopInventory?, "not in the sanctuary", file: file, line: line)
        }
        return inventory
    }

    private func panelShown(_ model: GameModel) throws -> Bool {
        SanctuaryPanelComponent.isShown(for: try XCTUnwrap(model.displayState))
    }

    /// Takes every queued command, whatever tick it targets.
    private func takeCommands(_ model: GameModel) -> [Noirpx.SimulationCommand] {
        model.simulationWorker.drainTestCommands(upToTick: .max)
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
        let sanctuary = try XCTUnwrap(model.currentBundle)
        XCTAssertEqual(sanctuary.health, sanctuary.maxHealth, "the sanctuary heals in full")

        model.handleActionTag(.exitSanctuary)
        step(model, 0)
        let levelTwo = try XCTUnwrap(model.currentBundle)
        XCTAssertEqual(levelTwo.level, 2)
        XCTAssertEqual(levelTwo.sanctuaryState, .notInSanctuary)
        XCTAssertEqual(levelTwo.runGold, latched.runGold)
        XCTAssertEqual(levelTwo.runKills, latched.runKills)
        XCTAssertEqual(levelTwo.activePerks, latched.activePerks)
        XCTAssertEqual(levelTwo.flask, latched.flask)
        XCTAssertEqual(levelTwo.activeWand, latched.activeWand)
        XCTAssertEqual(levelTwo.secondaryWand, latched.secondaryWand)
        XCTAssertEqual(levelTwo.health, sanctuary.health)
        step(model, 5)
        XCTAssertGreaterThan(try XCTUnwrap(model.currentBundle).tick, levelTwo.tick)
    }

    func testNoSanctuaryStartsLevelTwoDirectly() throws {
        let model = makeModel()
        model.newRun(seed: Self.seed, modifiers: .noSanctuary)
        step(model, 0)
        try reachLatch(model)
        XCTAssertFalse(try panelShown(model))
        let latchedPlayTime = model.playTimeTicks
        XCTAssertGreaterThan(latchedPlayTime, 0)
        finishLevel(model)
        let levelTwo = try XCTUnwrap(model.currentBundle)
        XCTAssertEqual(levelTwo.level, 2)
        XCTAssertEqual(levelTwo.sanctuaryState, .notInSanctuary)
        XCTAssertFalse(try panelShown(model))
        let levelTwoPlayTime = model.playTimeTicks
        XCTAssertGreaterThanOrEqual(levelTwoPlayTime, latchedPlayTime)
        step(model, 5)
        XCTAssertGreaterThan(try XCTUnwrap(model.currentBundle).tick, levelTwo.tick)
        XCTAssertFalse(try panelShown(model))
        XCTAssertGreaterThan(model.playTimeTicks, levelTwoPlayTime)
    }

    func testPlayTimeNeverDropsThroughSanctuaryAndLevelTwo() throws {
        let model = makeModel()
        var last: UInt64 = 0
        func sample(file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertGreaterThanOrEqual(model.playTimeTicks, last, file: file, line: line)
            last = model.playTimeTicks
        }
        func stepAndSample(_ count: Int) {
            for _ in 0..<count {
                step(model, 1)
                sample()
            }
        }
        startRun(model)
        sample()
        stepAndSample(5)
        try reachLatch(model)
        sample()
        finishLevel(model)
        assertInSanctuary(model, level: 2)
        sample()
        XCTAssertGreaterThan(last, 0)
        stepAndSample(5)
        model.handleActionTag(.exitSanctuary)
        step(model, 0)
        XCTAssertEqual(model.currentBundle?.level, 2)
        sample()
        for _ in 0..<5 {
            let before = last
            stepAndSample(1)
            XCTAssertGreaterThan(last, before)
        }
    }

    #if os(macOS)
    func testBuySpellAndWandShowInEditAndCarryToLevelTwo() throws {
        let model = makeModel()
        try enterFirstSanctuary(model)
        let stocked = try shopInventory(model)
        let wandOffer = try XCTUnwrap(stocked.wandOffer)
        let wand = try XCTUnwrap(wandOffer.wand)

        // Too little gold buys nothing.
        var offers: [(price: Int, tag: DisplayActionTag)] = stocked.spellOffers.enumerated().map {
            (price: $0.element.price, tag: DisplayActionTag.buySanctuarySpell($0.offset))
        }
        offers.append((price: wandOffer.price, tag: .buySanctuaryWand))
        let dearest = try XCTUnwrap(offers.max { $0.price < $1.price })
        let gold = try XCTUnwrap(model.currentBundle).runGold
        XCTAssertLessThan(gold, dearest.price)
        model.handleActionTag(dearest.tag)
        step(model, 1)
        XCTAssertEqual(model.currentBundle?.runGold, gold)
        XCTAssertEqual(try shopInventory(model), stocked)

        XCTAssertTrue(model.grantHeadlessGold(1000))
        step(model, 0)
        var funds = gold + 1000
        XCTAssertEqual(model.currentBundle?.runGold, funds)

        // The wand first, so the spells bought next go into it.
        model.handleActionTag(.buySanctuaryWand)
        step(model, 0)
        funds -= wandOffer.price
        XCTAssertEqual(model.currentBundle?.runGold, funds)
        XCTAssertEqual(model.currentBundle?.activeWand.slots, wand.slots)
        XCTAssertNil(try shopInventory(model).wandOffer)

        for commit in [false, true] {
            let offer = try XCTUnwrap(shopInventory(model).spellOffers.first)
            let spell = try XCTUnwrap(offer.spell)
            model.handleActionTag(.buySanctuarySpell(0))
            step(model, 0)
            funds -= offer.price
            XCTAssertEqual(model.currentBundle?.runGold, funds)
            XCTAssertFalse(try shopInventory(model).spellOffers.contains { $0.id == offer.id })
            XCTAssertTrue(try XCTUnwrap(model.currentBundle).activeWand.slots.contains(spell),
                          "the frame a purchase publishes already holds the new wand")

            step(model, 1)
            model.enterWandEdit()
            XCTAssertTrue(model.wandEditBuffer.contains(spell))
            XCTAssertFalse(try panelShown(model))
            if commit {
                model.commitWandEdit()
            } else {
                model.discardWandEdit()
            }
            step(model, 1)
            XCTAssertTrue(try panelShown(model))
            XCTAssertTrue(try XCTUnwrap(model.currentBundle).activeWand.slots.contains(spell))
        }

        let carried = try XCTUnwrap(model.currentBundle).activeWand.slots
        model.handleActionTag(.exitSanctuary)
        step(model, 0)
        XCTAssertEqual(model.currentBundle?.level, 2)
        XCTAssertEqual(model.currentBundle?.activeWand.slots, carried)
        XCTAssertEqual(model.currentBundle?.activeWand.capacity, wand.capacity)
        XCTAssertEqual(model.currentBundle?.runGold, funds)
    }

    func testPanelKeysActOnlyWhilePanelShown() throws {
        let model = makeModel()
        startRun(model)
        func assertUnclaimed(_ place: String, file: StaticString = #filePath, line: UInt = #line) {
            for key in [SanctuaryPanelKey.continueRun, .editWand, .buy(row: 0)] {
                XCTAssertFalse(model.handleSanctuaryPanelKey(key, fire: true), place, file: file, line: line)
            }
            XCTAssertEqual(takeCommands(model), [], place, file: file, line: line)
        }
        _ = takeCommands(model)
        assertUnclaimed("level 1")
        XCTAssertFalse(model.wandEditMode)

        try reachLatch(model)
        finishLevel(model)
        assertInSanctuary(model, level: 2)
        XCTAssertTrue(model.grantHeadlessGold(1000))
        step(model, 0)
        _ = takeCommands(model)

        model.pause()
        assertUnclaimed("paused")
        XCTAssertFalse(model.wandEditMode)
        model.resume()
        _ = takeCommands(model)

        XCTAssertTrue(model.handleSanctuaryPanelKey(.buy(row: 0), fire: false))
        XCTAssertEqual(takeCommands(model), [])

        XCTAssertTrue(model.handleSanctuaryPanelKey(.editWand, fire: true))
        XCTAssertTrue(model.wandEditMode)
        assertUnclaimed("wand edit")
        model.discardWandEdit()
        _ = takeCommands(model)

        model.selectedMaterial = .empty
        model.selectMaterialShortcut("1")
        XCTAssertEqual(model.selectedMaterial, MaterialBrush.material(forShortcut: "1"))

        let offer = try XCTUnwrap(shopInventory(model).spellOffers.first)
        XCTAssertTrue(model.handleSanctuaryPanelKey(.buy(row: 0), fire: true))
        XCTAssertEqual(takeCommands(model), [.purchaseSanctuaryOffer(offerId: offer.id)])

        XCTAssertTrue(model.handleSanctuaryPanelKey(.continueRun, fire: true))
        XCTAssertEqual(takeCommands(model).filter { $0 == .exitSanctuary }.count, 1)
    }

    func testGoldGrantHasNoPlayerPath() throws {
        let model = makeModel()
        XCTAssertFalse(model.grantHeadlessGold(100), "title")
        startRun(model)
        XCTAssertFalse(model.grantHeadlessGold(100), "level 1")
        try reachLatch(model)
        finishLevel(model)
        assertInSanctuary(model, level: 2)
        model.pause()
        XCTAssertFalse(model.grantHeadlessGold(100), "paused")
        model.resume()
        _ = takeCommands(model)

        let keys: [SanctuaryPanelKey] = [.continueRun, .editWand] + (0..<6).map { .buy(row: $0) }
        for key in keys {
            _ = model.handleSanctuaryPanelKey(key, fire: true)
            model.discardWandEdit()
        }
        let spellCount = try shopInventory(model).spellOffers.count
        var tags: [DisplayActionTag] = (0..<spellCount).map { .buySanctuarySpell($0) }
        tags += [.buySanctuaryWand, .enterWandEdit, .discardWandEdit, .exitSanctuary]
        for tag in tags {
            model.handleActionTag(tag)
        }
        let commands = takeCommands(model)
        XCTAssertTrue(commands.contains(.exitSanctuary))
        XCTAssertFalse(commands.contains {
            if case .grantGold = $0 { return true }
            return false
        })
    }
    #endif

    func testExitReadoutFallsAndHidesInSanctuary() throws {
        let model = makeModel()
        XCTAssertNil(try XCTUnwrap(model.displayState).cellsToExit)
        startRun(model)
        let start = try XCTUnwrap(model.currentBundle?.cellsToExit)
        XCTAssertEqual(model.displayState?.cellsToExit, start)

        try digShaft(model)
        step(model, 5)
        XCTAssertLessThan(try XCTUnwrap(model.currentBundle?.cellsToExit), start)

        try reachLatch(model)
        XCTAssertEqual(model.currentBundle?.cellsToExit, 0)
        finishLevel(model)
        assertInSanctuary(model, level: 2)
        XCTAssertNil(model.currentBundle?.cellsToExit)
        XCTAssertNil(try XCTUnwrap(model.displayState).cellsToExit)

        model.handleActionTag(.exitSanctuary)
        step(model, 0)
        XCTAssertNotNil(model.currentBundle?.cellsToExit)
    }

    /// Both Cave Run publish paths put the run's exit boundary row (4 in a
    /// 72-row authored world) on the render frame and drop it once completion
    /// latches; a streamed run's frame has none.
    func testRenderFrameCarriesExitBoundaryRowOnFullAndIncrementalPaths() throws {
        var floor: [CellPosition: Material] = [:]
        for x in 1...126 {
            for y in 1...10 { floor[CellPosition(x: x, y: y)] = .solid }
        }
        var run = try CaveRun.authored(seed: Self.seed, width: 128, height: 72,
                                       cells: floor, playerPosition: CellPosition(x: 60, y: 11))
        for _ in 0..<2 { try run.advance(horizontal: 0, jump: false) }
        let wand = WandFactory.startingWand(seed: Self.seed)
        let wandController = WandController(
            wand: wand,
            manaPool: ManaPool(maximum: wand.manaMax, regenerationPerTick: wand.manaRegenPerTick,
                               startingMana: wand.manaMax),
            seed: Self.seed,
            wandIndex: 0
        )

        /// The exit rows of the incremental and the full bundle, in that order.
        func publishedRows(_ run: inout CaveRun) throws -> (incremental: Int?, full: Int?) {
            let incremental = SnapshotBundle.fromIncremental(
                run,
                wandController: wandController,
                snapshot: run.simulation.snapshot,
                incrementalSnapshot: run.incrementalSnapshot,
                tickTimeUs: 0,
                publishTimeUs: 0,
                totalSteps: 0,
                simulatedToWallRatio: 1.0,
                worldBounds: nil,
                previousSnapshot: nil
            )
            let full = SnapshotBundle.from(
                &run,
                wandController: wandController,
                tickTimeUs: 0,
                publishTimeUs: 0,
                totalSteps: 0,
                simulatedToWallRatio: 1.0,
                worldBounds: nil,
                previousSnapshot: nil,
                runGeneration: 0
            )
            return (try XCTUnwrap(incremental.renderFrame).exitBoundaryRow,
                    try XCTUnwrap(full.renderFrame).exitBoundaryRow)
        }

        XCTAssertEqual(run.exitBoundaryRow, 4)
        let playing = try publishedRows(&run)
        XCTAssertEqual(playing.incremental, run.exitBoundaryRow)
        XCTAssertEqual(playing.full, run.exitBoundaryRow)

        XCTAssertTrue(run.requestLevelComplete())
        XCTAssertNil(run.exitBoundaryRow)
        let latched = try publishedRows(&run)
        XCTAssertNil(latched.incremental, "no exit row once completion latched")
        XCTAssertNil(latched.full, "no exit row once completion latched")

        var camera = StreamedRunCamera()
        let streamed = SnapshotBundle.from(
            streamed: try StreamedRun(seed: Self.seed) { camera.residency(focus: $0) },
            wandController: wandController,
            tickTimeUs: 0,
            publishTimeUs: 0,
            totalSteps: 0,
            simulatedToWallRatio: 1.0,
            runGeneration: 0
        )
        XCTAssertNil(try XCTUnwrap(streamed.renderFrame).exitBoundaryRow)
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
        await fulfillment(of: [refused], timeout: 600)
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

    /// The headless route digs after a wall-clock wait, so on a loaded machine it
    /// digs early in the run, while loose ice still pours into the shaft (seed 42
    /// with an app-sized viewport). The dig must reach the sanctuary alive from any
    /// run tick, with nothing left queued to paint the sanctuary or the next level.
    func testDigToExitReachesTheSanctuaryWhateverTickItDigsOn() async throws {
        for digTick in [0, 40, 70, 80, 200] {
            let model = makeModel()
            model.startTitleRun(seed: 42)
            step(model, 0)
            model.setViewport(try XCTUnwrap(FixtureViewport(drawableWidth: 1343, drawableHeight: 767)))
            await pumpYielding(model, digTick)
            model.update(at: 0)
            XCTAssertTrue(model.digToExit(), "dig tick \(digTick)")
            for _ in 0..<2000 {
                if case .inSanctuary = model.sanctuaryState { break }
                if model.currentBundle?.outcome != .playing { break }
                await pumpYielding(model, 1)
                model.update(at: 0)
            }
            XCTAssertNil(model.currentBundle?.causeOfDeath, "dig tick \(digTick)")
            assertInSanctuary(model, level: 2)
            XCTAssertFalse(model.simulationWorker.drainTestCommands(upToTick: .max).contains {
                if case .paint = $0 { return true }
                return false
            }, "dig tick \(digTick)")
        }
    }

    /// Lowers the character onto a solid floor on the exit band's top row, in
    /// drops too short to hurt, so it stands one cell above the band.
    private func standOneCellAboveTheBand(_ model: GameModel) throws {
        let start = try XCTUnwrap(model.currentBundle)
        let bounds = try XCTUnwrap(start.worldBounds)
        let bandTop = bounds.y.lowerBound + start.worldSize.height / CaveRun.completionBandFraction
        for _ in 0..<100 {
            let character = try XCTUnwrap(model.currentBundle).character
            let position = character.position
            if position.y == bandTop + 1, character.grounded { return }
            let floor = max(bandTop, position.y - 17)
            for x in (position.x - 1)...(position.x + FixtureCharacter.width) {
                model.simulationWorker.enqueueCommand(
                    .paint(at: CellPosition(x: x, y: floor), material: .solid), targetTick: 0)
                for y in (floor + 1)..<position.y {
                    model.simulationWorker.enqueueCommand(
                        .paint(at: CellPosition(x: x, y: y), material: .empty), targetTick: 0)
                }
            }
            step(model, 40)
        }
        XCTFail("the character never stood one cell above the exit band")
    }

    /// The shortest fall latches within a few ticks, so a refill batch too many
    /// is still queued when the next level restarts the tick count, and would
    /// clear cells in the sanctuary.
    func testDigToExitFromOneCellAboveTheBandLeavesNoPaintQueued() throws {
        let model = makeModel()
        startRun(model)
        try standOneCellAboveTheBand(model)
        XCTAssertTrue(model.digToExit())
        for _ in 0..<2000 {
            if case .inSanctuary = model.sanctuaryState { break }
            if model.currentBundle?.outcome != .playing { break }
            step(model, 1)
        }
        XCTAssertNil(model.currentBundle?.causeOfDeath)
        assertInSanctuary(model, level: 2)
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
