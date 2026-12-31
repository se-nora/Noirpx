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

    /// The day's seed: every cave of one day is the same. Nothing may kill the
    /// character on the way down the dug shaft, which `reachLatch` asserts.
    private static let seed: UInt64 = DailyWorld.seed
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

    private func makeModel(startingRunCache: StartingRunCache? = hostTestStartingRunCache) -> GameModel {
        let engine = AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()),
                                 engineStartMode: .skipped)
        return GameModel(settingsStorage: InMemorySettingsStorage(), audioEngine: engine,
                         startsSimulationThread: false, startingRunCache: startingRunCache)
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
        guard case .inSanctuary(let visit) = model.sanctuaryState else {
            XCTFail("expected the sanctuary, got \(model.sanctuaryState)", file: file, line: line)
            return
        }
        XCTAssertEqual(visit.level, expected, file: file, line: line)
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
        guard case .inSanctuary(let visit) = model.sanctuaryState else {
            return try XCTUnwrap(nil as SanctuaryShopInventory?, "not in the sanctuary", file: file, line: line)
        }
        return visit.shopInventory
    }

    private func panelShown(_ model: GameModel) throws -> Bool {
        SanctuaryPanelComponent.isShown(for: try XCTUnwrap(model.displayState))
    }

    /// Takes every queued command, whatever tick it targets.
    private func takeCommands(_ model: GameModel) -> [Noirpx.SimulationCommand] {
        model.simulationWorker.drainTestCommands(upToTick: .max)
    }

    /// Runs `request`, then steps the worker and the model until the request
    /// settles (or the hang limit passes) and returns how it settled.
    private func settle(_ model: GameModel,
                        after request: () throws -> Void) rethrows -> GameModel.RunRequestEvent? {
        var settled: GameModel.RunRequestEvent?
        model.onRunRequestSettled = { settled = $0 }
        defer { model.onRunRequestSettled = nil }
        try request()
        let deadline = Date().addingTimeInterval(hostTestHangLimit)
        while settled == nil, Date() < deadline {
            step(model, 0)
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        step(model, 0)
        return settled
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
        let wandIndex = try XCTUnwrap(stocked.offers.firstIndex { $0.item.kind == .wand })
        let soldWand = stocked.offers[wandIndex]
        guard case .wand(let wand) = soldWand.item else { return XCTFail(soldWand.id) }

        // Too little gold buys nothing.
        let dearestIndex = try XCTUnwrap(stocked.offers.indices.max { stocked.offers[$0].price < stocked.offers[$1].price })
        let gold = try XCTUnwrap(model.currentBundle).runGold
        XCTAssertLessThan(gold, stocked.offers[dearestIndex].price)
        model.handleActionTag(.buySanctuaryOffer(dearestIndex))
        step(model, 1)
        XCTAssertEqual(model.currentBundle?.runGold, gold)
        XCTAssertEqual(try shopInventory(model), stocked)

        XCTAssertTrue(model.grantHeadlessGold(1000))
        step(model, 0)
        var funds = gold + 1000
        XCTAssertEqual(model.currentBundle?.runGold, funds)

        // The wand first, so the spells bought next go into it.
        model.handleActionTag(.buySanctuaryOffer(wandIndex))
        step(model, 0)
        funds -= soldWand.price
        XCTAssertEqual(model.currentBundle?.runGold, funds)
        XCTAssertEqual(model.currentBundle?.activeWand.slots, wand.slots)
        XCTAssertFalse(try shopInventory(model).offers.contains { $0.id == soldWand.id })

        for commit in [false, true] {
            let spellIndex = try XCTUnwrap(shopInventory(model).offers.firstIndex { $0.item.kind == .spell })
            let offer = try shopInventory(model).offers[spellIndex]
            guard case .spell(let spell) = offer.item else { return XCTFail(offer.id) }
            model.handleActionTag(.buySanctuaryOffer(spellIndex))
            step(model, 0)
            funds -= offer.price
            XCTAssertEqual(model.currentBundle?.runGold, funds)
            XCTAssertFalse(try shopInventory(model).offers.contains { $0.id == offer.id })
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

    func testIndexedBuyTagBuysEachKind() throws {
        let model = makeModel()
        try enterFirstSanctuary(model)
        XCTAssertTrue(model.grantHeadlessGold(1000))
        step(model, 0)
        var funds = try XCTUnwrap(model.currentBundle).runGold

        /// Buys the first offer of `kind` by its index in the current inventory.
        func buyFirst(_ kind: SanctuaryShopItem.Kind) throws -> SanctuaryShopOffer {
            let inventory = try shopInventory(model)
            let index = try XCTUnwrap(inventory.offers.firstIndex { $0.item.kind == kind }, "\(kind)")
            let offer = inventory.offers[index]
            model.handleActionTag(.buySanctuaryOffer(index))
            step(model, 0)
            funds -= offer.price
            XCTAssertEqual(model.currentBundle?.runGold, funds, "\(kind)")
            XCTAssertFalse(try shopInventory(model).offers.contains { $0.id == offer.id }, "\(kind): offer gone")
            XCTAssertEqual(try shopInventory(model).offers.count, inventory.offers.count - 1, "\(kind)")
            return offer
        }

        let soldWand = try buyFirst(.wand)
        guard case .wand(let wand) = soldWand.item else { return XCTFail(soldWand.id) }
        XCTAssertEqual(model.currentBundle?.activeWand.slots, wand.slots, "the wand is carried")

        let soldSpell = try buyFirst(.spell)
        guard case .spell(let spell) = soldSpell.item else { return XCTFail(soldSpell.id) }
        XCTAssertTrue(try XCTUnwrap(model.currentBundle).activeWand.slots.contains(spell), "the spell is slotted")

        let flaskOffer = try buyFirst(.flaskFill)
        guard case .flaskFill(let fill) = flaskOffer.item else { return XCTFail(flaskOffer.id) }
        let flask = try XCTUnwrap(model.currentBundle).flask
        XCTAssertEqual(flask.contents, [fill.material: min(fill.cells, flask.capacity)], "the flask is filled")

        let perkOffer = try buyFirst(.perk)
        guard case .perk(let perk) = perkOffer.item else { return XCTFail(perkOffer.id) }
        XCTAssertTrue(try XCTUnwrap(model.currentBundle).activePerks.contains(perk), "the perk is active")
    }

    func testOutOfRangeBuyTagIgnored() throws {
        let model = makeModel()
        try enterFirstSanctuary(model)
        XCTAssertTrue(model.grantHeadlessGold(1000))
        step(model, 0)
        let stocked = try shopInventory(model)
        let bundle = try XCTUnwrap(model.currentBundle)
        _ = takeCommands(model)

        for index in [-1, stocked.offers.count, Int.max] {
            model.handleActionTag(.buySanctuaryOffer(index))
            XCTAssertEqual(takeCommands(model), [], "index \(index) sends nothing")
            step(model, 1)
            XCTAssertEqual(model.currentBundle?.runGold, bundle.runGold, "index \(index)")
            XCTAssertEqual(try shopInventory(model), stocked, "index \(index)")
            XCTAssertEqual(model.currentBundle?.activeWand.slots, bundle.activeWand.slots, "index \(index)")
        }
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

        let offer = try XCTUnwrap(shopInventory(model).offers.first)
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
        let offerCount = try shopInventory(model).offers.count
        var tags: [DisplayActionTag] = (0..<offerCount).map { .buySanctuaryOffer($0) }
        tags += [.enterWandEdit, .discardWandEdit, .exitSanctuary]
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
            var animationTracking = CreatureAnimationTracking()
            let incremental = SnapshotBundle.fromIncremental(
                run,
                wandController: wandController,
                snapshot: run.simulation.snapshot,
                incrementalSnapshot: run.incrementalSnapshot,
                totalSteps: 0,
                simulatedToWallRatio: 1.0,
                worldBounds: nil,
                previousSnapshot: nil,
                animationTracking: &animationTracking
            )
            let full = SnapshotBundle.from(
                &run,
                wandController: wandController,
                totalSteps: 0,
                simulatedToWallRatio: 1.0,
                worldBounds: nil,
                previousSnapshot: nil,
                animationTracking: &animationTracking,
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
        var animationTracking = CreatureAnimationTracking()
        let streamed = SnapshotBundle.from(
            streamed: try StreamedRun(seed: Self.seed) { camera.residency(focus: $0) },
            wandController: wandController,
            totalSteps: 0,
            simulatedToWallRatio: 1.0,
            animationTracking: &animationTracking,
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

    func testSaveInSanctuaryWritesSlotWithNextLevel() throws {
        let model = makeModel()
        startRun(model)
        try reachLatch(model)
        finishLevel(model)
        assertInSanctuary(model, level: 2)
        let sanctuary = try XCTUnwrap(model.currentBundle)

        XCTAssertEqual(settle(model) { model.saveRun(slot: 1) }, .saveCompleted)
        XCTAssertNil(model.saveError)
        guard case .success(let data, let metadata) = try SaveStore.effectiveShared.load(slot: 1) else {
            XCTFail("a sanctuary save must fill the slot")
            return
        }
        XCTAssertFalse(data.isEmpty)
        XCTAssertEqual(metadata.sanctuaryNextLevel, 2, "the sanctuary of level 1 leads to level 2")
        XCTAssertEqual(metadata.seed, sanctuary.seed)
        assertInSanctuary(model, level: 2)
        XCTAssertEqual(model.currentBundle?.seed, sanctuary.seed)
        XCTAssertEqual(model.currentBundle?.runGeneration, sanctuary.runGeneration)
    }

    func testLevelTransitionsKeepRunIdentity() throws {
        let model = makeModel()
        func save(_ slot: Int, file: StaticString = #filePath, line: UInt = #line) throws -> UUID? {
            var settled: GameModel.RunRequestEvent?
            model.onRunRequestSettled = { settled = $0 }
            defer { model.onRunRequestSettled = nil }
            model.saveRun(slot: slot)
            let deadline = Date().addingTimeInterval(hostTestHangLimit)
            while settled == nil, Date() < deadline {
                step(model, 0)
                RunLoop.main.run(until: Date().addingTimeInterval(0.01))
            }
            XCTAssertEqual(settled, .saveCompleted, file: file, line: line)
            guard case .success(_, let metadata) = try SaveStore.effectiveShared.load(slot: slot) else {
                XCTFail("slot \(slot) holds no save", file: file, line: line)
                return nil
            }
            return metadata.runIdentity
        }
        startRun(model)
        let levelOne = try XCTUnwrap(try save(1))
        try reachLatch(model)
        finishLevel(model)
        assertInSanctuary(model, level: 2)
        model.handleActionTag(.exitSanctuary)
        step(model, 0)
        XCTAssertEqual(model.currentBundle?.level, 2)
        XCTAssertEqual(try save(2), levelOne, "the next level and the sanctuary are the same run")
    }

    #if os(macOS)
    func testSaveAndQuitInSanctuaryLoadsBackAndExits() throws {
        let model = makeModel()
        try enterFirstSanctuary(model)
        let stocked = try shopInventory(model)
        XCTAssertTrue(model.grantHeadlessGold(1000))
        step(model, 0)

        // A purchase before saving: the bought offer must stay gone.
        let spellIndex = try XCTUnwrap(stocked.offers.firstIndex { $0.item.kind == .spell })
        let bought = stocked.offers[spellIndex]
        model.handleActionTag(.buySanctuaryOffer(spellIndex))
        step(model, 0)
        let before = try XCTUnwrap(model.currentBundle)
        let offersBefore = try shopInventory(model)
        XCTAssertFalse(offersBefore.offers.contains { $0.id == bought.id })
        XCTAssertEqual(offersBefore.offers.count, stocked.offers.count - 1)
        XCTAssertTrue(offersBefore.offers.contains { $0.item.kind == .wand })
        let rowsBefore = SanctuaryPanelComponent.rows(inventory: offersBefore, gold: before.runGold)

        // The pause menu's Save & Quit opens the save picker in the sanctuary.
        model.pause()
        model.handleActionTag(.pauseSaveQuit)
        step(model, 0)
        XCTAssertEqual(model.slotPicker, .save)
        XCTAssertEqual(model.appScreen, .paused)
        XCTAssertEqual(settle(model) { model.handleActionTag(.slotPickerSelect(1)) }, .saveCompleted)
        XCTAssertEqual(model.appScreen, .title)
        XCTAssertNil(model.slotPicker)
        guard case .success(_, let metadata) = try SaveStore.effectiveShared.load(slot: 1) else {
            XCTFail("Save & Quit in the sanctuary must fill the slot")
            return
        }
        XCTAssertEqual(metadata.sanctuaryNextLevel, 2)

        // Loading the slot, as the title's Continue does, returns to the sanctuary.
        XCTAssertEqual(try settle(model) { try model.loadRun(slot: 1) }, .loadCompleted)
        assertInSanctuary(model, level: 2)
        let loaded = try XCTUnwrap(model.currentBundle)
        let offersLoaded = try shopInventory(model)
        XCTAssertEqual(offersLoaded.offers, offersBefore.offers, "ids, prices, wand slots and every payload")
        XCTAssertFalse(offersLoaded.offers.contains { $0.id == bought.id }, "a bought offer stays gone")
        XCTAssertEqual(loaded.runGold, before.runGold)
        XCTAssertEqual(loaded.activeWand.slots, before.activeWand.slots)
        XCTAssertTrue(try panelShown(model), "the sanctuary panel shows after the load")
        XCTAssertEqual(SanctuaryPanelComponent.rows(inventory: offersLoaded, gold: loaded.runGold), rowsBefore)

        // Leaving the loaded sanctuary reaches the next level with the same kit.
        model.handleActionTag(.exitSanctuary)
        step(model, 0)
        let next = try XCTUnwrap(model.currentBundle)
        XCTAssertEqual(next.level, 2)
        XCTAssertEqual(next.sanctuaryState, .notInSanctuary)
        XCTAssertNotEqual(next.biomeName, CaveRun.sanctuaryBiomeName)
        XCTAssertEqual(next.activeWand.slots, before.activeWand.slots)
        XCTAssertEqual(next.activeWand.capacity, before.activeWand.capacity)
        XCTAssertEqual(next.secondaryWand?.slots, before.secondaryWand?.slots)
        XCTAssertEqual(next.health, before.health)
        XCTAssertEqual(next.maxHealth, before.maxHealth)
        XCTAssertEqual(next.activePerks, before.activePerks)
        XCTAssertEqual(next.runGold, before.runGold)
        XCTAssertGreaterThanOrEqual(model.playTimeTicks, metadata.playTimeTicks)
    }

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
        XCTAssertEqual(digWork(in: takeCommands(model)), [])
    }

    func testDigToExitLeavesNoPaintForLevelTwo() throws {
        let model = makeModel()
        startRun(model)
        XCTAssertTrue(model.digToExit())
        try assertReachesSanctuary(model, "seed \(Self.seed) from the spawn")
    }

    /// Main-thread stalls around a dig: none, just past one second of ticks, and
    /// long enough for any fall from the spawn to finish within it.
    private static let stalls = [0, 40, 200]
    /// The app-sized viewport the headless route runs with; it decides the
    /// active chunks the worker simulates.
    private static let appViewport = FixtureViewport(drawableWidth: 1343, drawableHeight: 767)

    /// The exit band's top row: completion latches once the body's bottom row
    /// reaches it.
    private func bandTop(of bundle: SnapshotBundle) throws -> Int {
        let bounds = try XCTUnwrap(bundle.worldBounds)
        return bounds.y.lowerBound + bundle.worldSize.height / CaveRun.completionBandFraction
    }

    /// The main thread stalls `ticks` ticks: the worker runs on and publishes, no
    /// frame update runs, and the main thread still holds the frame it saw last.
    private func stall(_ model: GameModel, ticks: Int,
                       file: StaticString = #filePath, line: UInt = #line) throws {
        let seen = try XCTUnwrap(model.currentBundle, file: file, line: line)
        model.simulationWorker.pump(steps: ticks)
        XCTAssertEqual(model.currentBundle?.totalSteps, seen.totalSteps + UInt64(ticks),
                       "the worker ran on", file: file, line: line)
        model.simulationWorker.publishForTesting(seen)
        XCTAssertEqual(model.currentBundle?.totalSteps, seen.totalSteps, file: file, line: line)
    }

    /// Digs as the headless route does on a main thread that stalls `ticks` ticks
    /// on both sides of the dig: the dig reads a frame that many ticks behind the
    /// worker, and the worker runs that many more before the next frame update.
    private func digStalled(_ model: GameModel, stall ticks: Int, _ cell: String,
                            file: StaticString = #filePath, line: UInt = #line) throws {
        try stall(model, ticks: ticks, file: file, line: line)
        XCTAssertTrue(model.digToExit(), cell, file: file, line: line)
        model.simulationWorker.pump(steps: ticks)
    }

    /// Steps until the sanctuary, an end of the run or 2000 ticks, then checks the
    /// character reached the sanctuary alive and unhurt, with nothing queued to
    /// paint the sanctuary or level 2. `cell` names the case in failure messages.
    private func assertReachesSanctuary(_ model: GameModel, _ cell: String,
                                        file: StaticString = #filePath, line: UInt = #line) throws {
        let start = try XCTUnwrap(model.currentBundle, file: file, line: line)
        let band = try bandTop(of: start)
        var lowestHealth = start.health
        for _ in 0..<2000 {
            if case .inSanctuary = model.sanctuaryState { break }
            if model.currentBundle?.outcome != .playing { break }
            step(model, 1)
            if case .notInSanctuary = model.sanctuaryState, let health = model.currentBundle?.health {
                lowestHealth = min(lowestHealth, health)
            }
        }
        let end = try XCTUnwrap(model.currentBundle, file: file, line: line)
        guard case .inSanctuary(let visit) = model.sanctuaryState else {
            let outcome = end.outcome == .playing
                ? "never reached the sanctuary within 2000 ticks"
                : "ended \(end.outcome), cause \(end.causeOfDeath.map { "\($0)" } ?? "none")"
            XCTFail("\(cell): \(outcome) at \(end.character.position) (band top \(band)),"
                    + " grounded \(end.character.grounded), health \(end.health)/\(end.maxHealth),"
                    + " lowest \(lowestHealth)", file: file, line: line)
            return
        }
        XCTAssertEqual(visit.level, 2, cell, file: file, line: line)
        XCTAssertEqual(model.appScreen, .playing, cell, file: file, line: line)
        XCTAssertNil(end.causeOfDeath, cell, file: file, line: line)
        XCTAssertEqual(lowestHealth, start.health, "\(cell): hurt on the way down", file: file, line: line)
        XCTAssertEqual(digWork(in: takeCommands(model)), [], "\(cell): queued in the sanctuary",
                       file: file, line: line)
        XCTAssertEqual(model.simulationWorker.caveRunForTesting?.simulation.hasPendingBrushWork, false,
                       "\(cell): brush work queued in the sanctuary", file: file, line: line)
        XCTAssertNil(model.simulationWorker.exitShaftGenerationForTesting, "\(cell): the exit shaft job outlived the level",
                     file: file, line: line)

        model.handleActionTag(.exitSanctuary)
        step(model, 0)
        XCTAssertEqual(model.currentBundle?.level, 2, cell, file: file, line: line)
        XCTAssertEqual(digWork(in: takeCommands(model)), [], "\(cell): queued for level 2", file: file, line: line)
    }

    /// The paints and exit-shaft requests among `commands`.
    private func digWork(in commands: [Noirpx.SimulationCommand]) -> [Noirpx.SimulationCommand] {
        commands.filter {
            switch $0 {
            case .paint, .clearExitShaft: return true
            default: return false
            }
        }
    }

    /// The headless route digs after a wall-clock wait, so on a loaded machine it
    /// digs early in the run, while loose ice still pours into the shaft
    /// (with an app-sized viewport), and its main thread can stall around the dig.
    /// The dig must reach the sanctuary alive from any run tick and stall, with
    /// nothing left queued to paint the sanctuary or the next level.
    func testDigToExitReachesTheSanctuaryWhateverTickItDigsOn() throws {
        for digTick in [0, 40, 70, 80, 200] {
            for stallTicks in Self.stalls {
                let cell = "seed \(DailyWorld.seed) dig tick \(digTick) stall \(stallTicks)"
                let model = makeModel()
                model.startTitleRun(seed: DailyWorld.seed)
                step(model, 0)
                model.setViewport(try XCTUnwrap(Self.appViewport))
                step(model, digTick)
                try digStalled(model, stall: stallTicks, cell)
                try assertReachesSanctuary(model, cell)
            }
        }
    }

    /// Lowers the character onto a solid floor `height - 1` rows above the exit
    /// band's top row, in drops too short to hurt, so it stands `height` cells
    /// above the band. Returns false, after a failure, when it does not get there.
    private func stand(_ model: GameModel, cellsAboveTheBand height: Int, _ cell: String,
                       file: StaticString = #filePath, line: UInt = #line) throws -> Bool {
        let band = try bandTop(of: try XCTUnwrap(model.currentBundle, file: file, line: line))
        for _ in 0..<100 {
            let character = try XCTUnwrap(model.currentBundle, file: file, line: line).character
            let position = character.position
            if position.y == band + height, character.grounded { return true }
            guard position.y > band + height - 1 else {
                XCTFail("\(cell): the character is at \(position), under \(height) above the band top \(band)",
                        file: file, line: line)
                return false
            }
            let floor = max(band + height - 1, position.y - 17)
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
        XCTFail("\(cell): the character never stood \(height) cells above the exit band", file: file, line: line)
        return false
    }

    /// The dig reaches the sanctuary from any fall height, the shortest of which
    /// latches within a tick or two, whatever the main thread's stall around it.
    func testDigToExitFromEveryHeightAboveTheBand() throws {
        for height in [1, 2, 3, 4, 5, 8, 13, 20, 40] {
            for stallTicks in Self.stalls {
                let cell = "seed \(Self.seed) height \(height) stall \(stallTicks)"
                let model = makeModel()
                startRun(model)
                model.setViewport(try XCTUnwrap(Self.appViewport))
                guard try stand(model, cellsAboveTheBand: height, cell) else { continue }
                try digStalled(model, stall: stallTicks, cell)
                try assertReachesSanctuary(model, cell)
            }
        }
    }

    /// Checks the worker runs of `model` and `reference` are in the same state:
    /// character, and world, vitals and creatures by the session digest.
    private func assertSameRun(_ model: GameModel, as reference: GameModel, _ cell: String,
                               file: StaticString = #filePath, line: UInt = #line) throws {
        let run = try XCTUnwrap(model.simulationWorker.caveRunForTesting, cell, file: file, line: line)
        let expected = try XCTUnwrap(reference.simulationWorker.caveRunForTesting, cell, file: file, line: line)
        XCTAssertEqual(run.character.position, expected.character.position, cell, file: file, line: line)
        XCTAssertEqual(run.character.grounded, expected.character.grounded, cell, file: file, line: line)
        XCTAssertEqual(run.sessionDigest, expected.sessionDigest, "\(cell): the runs differ", file: file, line: line)
    }

    /// The exit-shaft job belongs to the run it was asked for. A restart drained
    /// before the request, a restart mid-fall or a stale request leaves the run as
    /// one never dug in, and the job ends for good once the exit latches.
    func testExitShaftEndsWithItsRunGeneration() throws {
        // No starting run cache: `assertSameRun` compares two runs of the same inputs.
        // The restart drains first, so the request names a replaced run.
        let restartedFirst = makeModel(startingRunCache: nil)
        let restartedOnly = makeModel(startingRunCache: nil)
        for model in [restartedFirst, restartedOnly] {
            startRun(model)
            _ = model.simulationWorker.enqueueRunStart(.restart(newSeed: false))
        }
        XCTAssertTrue(restartedFirst.digToExit())
        for model in [restartedFirst, restartedOnly] {
            model.simulationWorker.pump(steps: 1)
        }
        XCTAssertNil(restartedFirst.simulationWorker.exitShaftGenerationForTesting)
        XCTAssertEqual(restartedFirst.simulationWorker.caveRunForTesting?.simulation.hasPendingBrushWork, false)
        for model in [restartedFirst, restartedOnly] {
            model.simulationWorker.pump(steps: 60)
        }
        XCTAssertEqual(restartedFirst.simulationWorker.caveRunForTesting?.character.grounded, true)
        try assertSameRun(restartedFirst, as: restartedOnly, "restart before the request")

        // A restart once the character has started to fall ends the job.
        let restartedMidFall = makeModel(startingRunCache: nil)
        let restartedLater = makeModel(startingRunCache: nil)
        for model in [restartedMidFall, restartedLater] {
            startRun(model)
        }
        XCTAssertTrue(restartedMidFall.digToExit())
        let worker = restartedMidFall.simulationWorker
        for model in [restartedMidFall, restartedLater] {
            model.simulationWorker.pump(steps: 1)
        }
        XCTAssertEqual(worker.exitShaftGenerationForTesting, worker.runGenerationForTesting)
        for model in [restartedMidFall, restartedLater] {
            _ = model.simulationWorker.enqueueRunStart(.restart(newSeed: false))
            model.simulationWorker.pump(steps: 60)
        }
        XCTAssertNil(worker.exitShaftGenerationForTesting)
        try assertSameRun(restartedMidFall, as: restartedLater, "restart mid-fall")

        // A request for an earlier generation starts nothing.
        let stale = makeModel(startingRunCache: nil)
        let unasked = makeModel(startingRunCache: nil)
        for model in [stale, unasked] {
            startRun(model)
        }
        stale.simulationWorker.enqueueCommand(
            .clearExitShaft(runGeneration: stale.simulationWorker.runGenerationForTesting &- 1), targetTick: 0)
        for model in [stale, unasked] {
            model.simulationWorker.pump(steps: 1)
        }
        XCTAssertNil(stale.simulationWorker.exitShaftGenerationForTesting)
        try assertSameRun(stale, as: unasked, "stale request")

        // Arrival ends the job, and level 2 stays untouched.
        let arrived = makeModel(startingRunCache: nil)
        startRun(arrived)
        XCTAssertTrue(arrived.digToExit())
        try assertReachesSanctuary(arrived, "seed \(Self.seed) arrival")
        step(arrived, 5)
        XCTAssertNil(arrived.simulationWorker.exitShaftGenerationForTesting)
        XCTAssertEqual(arrived.currentBundle?.level, 2)
        XCTAssertEqual(digWork(in: takeCommands(arrived)), [])
    }

    /// Only the headless dig asks for an exit shaft: no sanctuary panel key or
    /// display action sends one.
    func testExitShaftClearHasNoPlayerPath() throws {
        let model = makeModel()
        startRun(model)
        try reachLatch(model)
        finishLevel(model)
        assertInSanctuary(model, level: 2)
        _ = takeCommands(model)

        let keys: [SanctuaryPanelKey] = [.continueRun, .editWand] + (0..<6).map { .buy(row: $0) }
        for key in keys {
            _ = model.handleSanctuaryPanelKey(key, fire: true)
            model.discardWandEdit()
        }
        let offerCount = try shopInventory(model).offers.count
        var tags: [DisplayActionTag] = (0..<offerCount).map { .buySanctuaryOffer($0) }
        tags += [.enterWandEdit, .discardWandEdit, .exitSanctuary]
        for tag in tags {
            model.handleActionTag(tag)
        }
        let commands = takeCommands(model)
        XCTAssertTrue(commands.contains(.exitSanctuary))
        XCTAssertFalse(commands.contains {
            if case .clearExitShaft = $0 { return true }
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
