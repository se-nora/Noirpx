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
}
