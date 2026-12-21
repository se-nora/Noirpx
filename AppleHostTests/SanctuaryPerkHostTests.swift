import GamePersistence
import GamePresentation
import XCTest
@testable import Noirpx
@testable import SimulationCore

/// The sanctuary's free perk choice through the host: a take tag reaches the
/// worker as a command, applies on the worker's run and rebuilds the wand
/// controller. Runs are driven through the unstarted worker, as in
/// `LevelCompleteTransitionTests`.
@MainActor
final class SanctuaryPerkHostTests: XCTestCase {

    private static let seed: UInt64 = 1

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

    /// The perk the sanctuary offers first.
    private func firstOffer(_ model: GameModel,
                            file: StaticString = #filePath, line: UInt = #line) throws -> PerkType {
        try XCTUnwrap(try visit(model, file: file, line: line).perkChoice.offers.first,
                      "the sanctuary offered no perk", file: file, line: line)
    }

    /// Replaces the open choice of the worker's sanctuary with `offers`.
    private func offer(_ offers: [PerkType], in model: GameModel,
                       file: StaticString = #filePath, line: UInt = #line) throws {
        var run = try XCTUnwrap(model.simulationWorker.caveRunForTesting, file: file, line: line)
        guard case .inSanctuary(var visit) = run.sanctuaryState else {
            XCTFail("not in the sanctuary", file: file, line: line)
            return
        }
        visit.perkChoice = SanctuaryPerkChoice(offers: offers, taken: nil)
        run.sanctuaryState = .inSanctuary(visit)
        model.simulationWorker.caveRunForTesting = run
        step(model, 1)
        XCTAssertEqual(try self.visit(model, file: file, line: line).perkChoice.offers, offers,
                       file: file, line: line)
    }

    /// Whether `commands` holds a perk take.
    private func holdsTake(_ commands: [Noirpx.SimulationCommand]) -> Bool {
        commands.contains { if case .takeSanctuaryPerk = $0 { true } else { false } }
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

    /// Leaves the sanctuary and steps the worker and the model until the run
    /// is on its next level (or the hang limit passes).
    private func exitSanctuary(_ model: GameModel,
                               file: StaticString = #filePath, line: UInt = #line) {
        model.handleActionTag(.exitSanctuary)
        let deadline = Date().addingTimeInterval(hostTestHangLimit)
        step(model, 0)
        while model.sanctuaryState != .notInSanctuary, Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
            step(model, 0)
        }
        XCTAssertEqual(model.sanctuaryState, .notInSanctuary, "the sanctuary exit never applied",
                       file: file, line: line)
    }

    /// Latches the worker's level complete and enters the next sanctuary.
    private func advanceToSanctuary(_ model: GameModel,
                                    file: StaticString = #filePath, line: UInt = #line) throws {
        var run = try XCTUnwrap(model.simulationWorker.caveRunForTesting, file: file, line: line)
        XCTAssertTrue(run.requestLevelComplete(), file: file, line: line)
        model.simulationWorker.caveRunForTesting = run
        model.simulationWorker.enqueueCommand(.nextLevel, targetTick: 0)
        step(model, 0)
        _ = try visit(model, file: file, line: line)
    }

    /// Replaces the open choice with `perk` and takes it.
    private func take(_ perk: PerkType, in model: GameModel,
                      file: StaticString = #filePath, line: UInt = #line) throws {
        try offer([perk], in: model, file: file, line: line)
        model.handleActionTag(.takeSanctuaryPerk(perk))
        step(model, 0)
        XCTAssertTrue(model.activePerks.contains(perk), "\(perk)", file: file, line: line)
    }

    /// Asserts the live wand controller follows `perk` exactly as the run's
    /// perks say, and that only `perk`'s wand effect is on.
    private func assertWandPerk(_ perk: PerkType, preRegen: UInt8, in model: GameModel, _ phase: String,
                                file: StaticString = #filePath, line: UInt = #line) throws {
        let run = try XCTUnwrap(model.simulationWorker.caveRunForTesting, file: file, line: line)
        let controller = try XCTUnwrap(model.simulationWorker.wandControllerForTesting, file: file, line: line)
        let label = "\(perk) \(phase)"
        XCTAssertEqual(controller.perkValues, run.wandPerkValues, label, file: file, line: line)
        XCTAssertEqual(controller.manaPool.regenerationPerTick, run.wands[0].manaRegenPerTick, label,
                       file: file, line: line)
        XCTAssertEqual(controller.wand.manaRegenPerTick, run.wands[0].manaRegenPerTick, label,
                       file: file, line: line)
        let values = controller.perkValues
        switch perk {
        case .fasterManaRegen:
            let base = try XCTUnwrap(run.baseWandManaRegen.first, label, file: file, line: line)
            XCTAssertEqual(base, preRegen, "\(label): the baseline is the unboosted regen (stacking bug)",
                           file: file, line: line)
            XCTAssertEqual(controller.wand.manaRegenPerTick, FasterManaRegenEffect.boostedRegen(base), label,
                           file: file, line: line)
            XCTAssertGreaterThan(controller.wand.manaRegenPerTick, preRegen, label, file: file, line: line)
            XCTAssertEqual(values.manaCost(15), 15, label, file: file, line: line)
            XCTAssertEqual(values.rechargeTicks(20), 20, label, file: file, line: line)
        case .spellEfficiency:
            XCTAssertEqual(values.manaCost(15), 12, label, file: file, line: line)
            XCTAssertEqual(values.rechargeTicks(20), 20, label, file: file, line: line)
            XCTAssertEqual(controller.wand.manaRegenPerTick, preRegen, label, file: file, line: line)
        case .quickHands:
            XCTAssertEqual(values.manaCost(15), 15, label, file: file, line: line)
            XCTAssertEqual(values.rechargeTicks(20), 15, label, file: file, line: line)
            XCTAssertEqual(controller.wand.manaRegenPerTick, preRegen, label, file: file, line: line)
        case .fireImmunity, .extraLevitation, .maxHealth, .explosionImmunity, .goldMagnet,
             .craftAnywhere, .meleeImmunity, .levitationMaster, .bloodMoney, .glassCannon:
            XCTFail("not a wand perk: \(perk)", file: file, line: line)
        }
    }

    /// Asserts the bundle's character and the HUD's maximum both say `expected`.
    private func assertLevitationMaximum(_ expected: Int, in model: GameModel, _ phase: String,
                                         file: StaticString = #filePath, line: UInt = #line) throws {
        let bundle = try XCTUnwrap(model.currentBundle, phase, file: file, line: line)
        XCTAssertEqual(bundle.character.effectiveMaxLevitationEnergy, expected, phase, file: file, line: line)
        XCTAssertEqual(model.displayState?.maxEnergy, expected, phase, file: file, line: line)
    }

    // MARK: - Tests

    func testTakeTagInSanctuaryPublishesActivePerk() throws {
        let model = makeModel()
        try enterSanctuary(model)
        let perk = try firstOffer(model)
        XCTAssertTrue(try visit(model).perkChoice.isOpen)
        XCTAssertFalse(model.activePerks.contains(perk))

        model.handleActionTag(.takeSanctuaryPerk(perk))
        step(model, 0)

        XCTAssertTrue(model.activePerks.contains(perk))
        XCTAssertEqual(try visit(model).perkChoice.taken, perk)
        XCTAssertFalse(try visit(model).perkChoice.isOpen)
    }

    func testTakeTagOfAPerkNotOfferedSendsNothing() throws {
        let model = makeModel()
        try enterSanctuary(model)
        try offer([.fireImmunity], in: model)
        let before = model.activePerks

        model.handleActionTag(.takeSanctuaryPerk(.maxHealth))
        XCTAssertFalse(holdsTake(model.simulationWorker.drainTestCommands(upToTick: .max)))
        step(model, 0)

        XCTAssertEqual(model.activePerks, before)
        XCTAssertNil(try visit(model).perkChoice.taken)
    }

    func testTakeTagIgnoredOnALevel() throws {
        let model = makeModel()
        startRun(model)
        XCTAssertEqual(model.sanctuaryState, .notInSanctuary)
        let before = model.activePerks

        model.handleActionTag(.takeSanctuaryPerk(.fireImmunity))
        XCTAssertFalse(holdsTake(model.simulationWorker.drainTestCommands(upToTick: .max)),
                       "a take tag on a level sends no command")
        step(model, 0)

        XCTAssertEqual(model.activePerks, before)
        XCTAssertEqual(model.sanctuaryState, .notInSanctuary)
    }

    func testTakeTagIgnoredOnTitle() {
        let model = makeModel()
        XCTAssertEqual(model.appScreen, .title)

        model.handleActionTag(.takeSanctuaryPerk(.fireImmunity))

        XCTAssertFalse(holdsTake(model.simulationWorker.drainTestCommands(upToTick: .max)))
        XCTAssertEqual(model.sanctuaryState, .notInSanctuary)
        XCTAssertTrue(model.activePerks.isEmpty)
    }

    func testSecondTakeTagChangesNothing() throws {
        let model = makeModel()
        try enterSanctuary(model)
        let offers = try visit(model).perkChoice.offers
        XCTAssertGreaterThanOrEqual(offers.count, 2)
        model.handleActionTag(.takeSanctuaryPerk(offers[0]))
        step(model, 0)
        let perks = model.activePerks
        let state = model.sanctuaryState
        XCTAssertTrue(perks.contains(offers[0]))

        model.handleActionTag(.takeSanctuaryPerk(offers[1]))
        model.handleActionTag(.takeSanctuaryPerk(offers[0]))
        XCTAssertFalse(holdsTake(model.simulationWorker.drainTestCommands(upToTick: .max)),
                       "a closed choice sends no command")
        step(model, 0)

        XCTAssertEqual(model.activePerks, perks)
        XCTAssertEqual(model.sanctuaryState, state)
    }

    #if os(macOS)
    func testSaveAndQuitAfterTakeLoadsTakenChoice() throws {
        let model = makeModel()
        try enterSanctuary(model)
        try offer([.quickHands, .fireImmunity, .maxHealth], in: model)
        let perk = try firstOffer(model)
        XCTAssertEqual(perk, .quickHands)
        model.handleActionTag(.takeSanctuaryPerk(perk))
        step(model, 0)
        let before = try visit(model)
        XCTAssertEqual(before.perkChoice.taken, perk)

        model.pause()
        model.handleActionTag(.pauseSaveQuit)
        step(model, 0)
        XCTAssertEqual(settle(model) { model.handleActionTag(.slotPickerSelect(1)) }, .saveCompleted)
        XCTAssertEqual(model.appScreen, .title)

        XCTAssertEqual(try settle(model) { try model.loadRun(slot: 1) }, .loadCompleted)
        let after = try visit(model)
        XCTAssertEqual(after.perkChoice, before.perkChoice)
        XCTAssertEqual(after.perkChoice.taken, perk)
        XCTAssertTrue(model.activePerks.contains(perk))
        let run = try XCTUnwrap(model.simulationWorker.caveRunForTesting)
        let controller = try XCTUnwrap(model.simulationWorker.wandControllerForTesting)
        XCTAssertEqual(controller.perkValues, run.wandPerkValues)
        XCTAssertTrue(controller.perkValues.quickHands)

        let other = try XCTUnwrap(after.perkChoice.offers.first { $0 != perk })
        model.handleActionTag(.takeSanctuaryPerk(other))
        XCTAssertFalse(holdsTake(model.simulationWorker.drainTestCommands(upToTick: .max)),
                       "the loaded choice stays closed")
    }
    #endif

    func testWandPerkAppliesAfterTake() throws {
        let wandPerks: [PerkType] = [.fasterManaRegen, .quickHands, .spellEfficiency]
        for perk in wandPerks {
            let model = makeModel()
            try enterSanctuary(model)
            try offer(wandPerks, in: model)
            let before = try XCTUnwrap(model.simulationWorker.wandControllerForTesting)
            XCTAssertEqual(before.perkValues, .none, "\(perk)")

            model.handleActionTag(.takeSanctuaryPerk(perk))
            step(model, 0)

            let run = try XCTUnwrap(model.simulationWorker.caveRunForTesting)
            let controller = try XCTUnwrap(model.simulationWorker.wandControllerForTesting)
            XCTAssertTrue(run.activePerks.contains(perk), "\(perk)")
            XCTAssertEqual(controller.perkValues, run.wandPerkValues, "\(perk)")
            XCTAssertEqual(controller.manaPool.regenerationPerTick, run.wands[0].manaRegenPerTick, "\(perk)")
            switch perk {
            case .fasterManaRegen:
                XCTAssertGreaterThan(controller.manaPool.regenerationPerTick,
                                     before.manaPool.regenerationPerTick)
                XCTAssertEqual(controller.perkValues, .none)
            case .quickHands:
                XCTAssertTrue(controller.perkValues.quickHands)
                XCTAssertFalse(controller.perkValues.spellEfficiency)
            case .spellEfficiency:
                XCTAssertTrue(controller.perkValues.spellEfficiency)
                XCTAssertFalse(controller.perkValues.quickHands)
            case .fireImmunity, .extraLevitation, .maxHealth, .explosionImmunity, .goldMagnet,
                 .craftAnywhere, .meleeImmunity, .levitationMaster, .bloodMoney, .glassCannon:
                XCTFail("not a wand perk: \(perk)")
            }
        }
    }

    /// Pins that the live wand follows the perk after the sanctuary is left
    /// (the exit rebuilds the run and the controller) and, on macOS, after a
    /// save from the level and a load.
    func testWandPerkPersistsAfterExitAndLoad() throws {
        let wandPerks: [PerkType] = [.fasterManaRegen, .quickHands, .spellEfficiency]
        for (index, perk) in wandPerks.enumerated() {
            let model = makeModel()
            try enterSanctuary(model)
            try offer(wandPerks, in: model)
            let preRegen = try XCTUnwrap(model.simulationWorker.wandControllerForTesting)
                .wand.manaRegenPerTick

            model.handleActionTag(.takeSanctuaryPerk(perk))
            step(model, 0)
            try assertWandPerk(perk, preRegen: preRegen, in: model, "after take")

            exitSanctuary(model)
            try assertWandPerk(perk, preRegen: preRegen, in: model, "after exit")

            // One save store serves the whole test method: a fresh slot per
            // iteration avoids the overwrite confirmation.
            let slot = index + 1
            XCTAssertLessThanOrEqual(slot, SaveStore.slotCount)
            #if os(macOS)
            model.pause()
            model.handleActionTag(.pauseSaveQuit)
            step(model, 0)
            XCTAssertEqual(settle(model) { model.handleActionTag(.slotPickerSelect(slot)) }, .saveCompleted,
                           "\(perk)")
            XCTAssertEqual(model.appScreen, .title, "\(perk)")
            XCTAssertEqual(try settle(model) { try model.loadRun(slot: slot) }, .loadCompleted, "\(perk)")
            XCTAssertEqual(model.sanctuaryState, .notInSanctuary, "\(perk)")
            try assertWandPerk(perk, preRegen: preRegen, in: model, "after load")
            #endif
        }
    }

    func testLevitationMasterPublishesEffectiveMaximum() throws {
        let model = makeModel()
        try enterSanctuary(model)
        try assertLevitationMaximum(180, in: model, "before the take")

        try take(.levitationMaster, in: model)

        try assertLevitationMaximum(270, in: model, "after the take")
        exitSanctuary(model)
        try assertLevitationMaximum(270, in: model, "after exit")
    }

    func testNoLevitationPerkPublishesBaseMaximum() throws {
        let model = makeModel()
        try enterSanctuary(model)
        try assertLevitationMaximum(180, in: model, "fresh")

        try take(.maxHealth, in: model)

        try assertLevitationMaximum(180, in: model, "after maxHealth")
        exitSanctuary(model)
        try assertLevitationMaximum(180, in: model, "after exit")
    }

    func testBothLevitationPerksPublishCombinedMaximumAcrossLevelAndLoad() throws {
        let model = makeModel()
        try enterSanctuary(model)
        try take(.extraLevitation, in: model)
        try assertLevitationMaximum(270, in: model, "extra levitation")
        exitSanctuary(model)

        try advanceToSanctuary(model)
        try take(.levitationMaster, in: model)
        try assertLevitationMaximum(405, in: model, "both perks in the sanctuary")
        exitSanctuary(model)
        try assertLevitationMaximum(405, in: model, "both perks on the level")
        XCTAssertEqual(model.currentBundle?.levitationEnergy, 405)

        #if os(macOS)
        model.pause()
        model.handleActionTag(.pauseSaveQuit)
        step(model, 0)
        XCTAssertEqual(settle(model) { model.handleActionTag(.slotPickerSelect(1)) }, .saveCompleted)
        XCTAssertEqual(try settle(model) { try model.loadRun(slot: 1) }, .loadCompleted)
        try assertLevitationMaximum(405, in: model, "both perks after load")
        #endif
    }

    #if os(macOS)
    func testLoadedLevitationMasterRunPublishesEffectiveMaximum() throws {
        let model = makeModel()
        try enterSanctuary(model)
        // The shop may sell the perk this test replaces the free choice with;
        // a save refuses that state, so the test's shop sells no perk.
        var run = try XCTUnwrap(model.simulationWorker.caveRunForTesting)
        guard case .inSanctuary(var visit) = run.sanctuaryState else {
            return XCTFail("not in the sanctuary")
        }
        visit.shopInventory.offers.removeAll { $0.item.kind == .perk }
        run.sanctuaryState = .inSanctuary(visit)
        model.simulationWorker.caveRunForTesting = run
        step(model, 1)

        try take(.levitationMaster, in: model)
        try assertLevitationMaximum(270, in: model, "after the take")

        model.pause()
        model.handleActionTag(.pauseSaveQuit)
        step(model, 0)
        XCTAssertEqual(settle(model) { model.handleActionTag(.slotPickerSelect(1)) }, .saveCompleted)
        XCTAssertEqual(try settle(model) { try model.loadRun(slot: 1) }, .loadCompleted)

        try assertLevitationMaximum(270, in: model, "after load")
    }
    #endif
}
