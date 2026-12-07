import XCTest
import GamePresentation
import SimulationCore
@testable import Noirpx

/// Tests for GameModel.dailyRun() daily challenge command path.
@MainActor
final class DailyRunTests: XCTestCase {

    private func makeModel() -> GameModel {
        GameModel(settingsStorage: InMemorySettingsStorage())
    }

    func testDailyRunEnqueuesCorrectSeed() throws {
        let model = makeModel()

        // Keep the worker from consuming the command before the test reads it.
        // Restarted on exit because GameModel.deinit stops it again.
        model.simulationWorker.stop()
        defer { model.simulationWorker.start() }

        // Verify initial state
        XCTAssertEqual(model.appScreen, .title)

        // Call dailyRun
        model.dailyRun()

        // Verify state changes
        XCTAssertEqual(model.appScreen, .playing)
        XCTAssertEqual(model.titleSeed, SimulationCore.DailySeed.seed(for: Date()))

        // Verify the enqueued command has the correct seed
        let commands = model.simulationWorker.drainTestCommands(upToTick: 0)
        let newRunCommands = commands.compactMap { cmd -> UInt64? in
            if case let .newRun(seed: seed?, modifiers: .none) = cmd {
                return seed
            }
            return nil
        }
        XCTAssertEqual(newRunCommands.count, 1, "Exactly one newRun command should be enqueued")
        XCTAssertEqual(newRunCommands.first, SimulationCore.DailySeed.seed(for: Date()))
    }

    func testDailyRunSetsTitleSeedToDailySeed() throws {
        let model = makeModel()
        let expectedSeed = SimulationCore.DailySeed.seed(for: Date())

        model.dailyRun()

        XCTAssertEqual(model.titleSeed, expectedSeed, "titleSeed must be set to today's daily seed")
    }

    func testDailyRunResetsStateLikeNewRun() throws {
        let model = makeModel()

        // Set some state that should be reset
        model.brushRadius = 5
        model.isPaused = true

        model.dailyRun()

        // newRun resets these to defaults
        XCTAssertEqual(model.brushRadius, 1)
        XCTAssertFalse(model.isPaused)
    }

    func testHandleActionTagRoutesTitleDailyRunToDailyRun() throws {
        let model = makeModel()
        
        // Keep the worker from consuming the command before the test reads it.
        // Restarted on exit because GameModel.deinit stops it again.
        model.simulationWorker.stop()
        defer { model.simulationWorker.start() }

        // Inject a fixed date provider for deterministic testing
        let fixedDate = Date(timeIntervalSince1970: 1_700_000_000) // 2023-11-14
        model.dailyDateProvider = { fixedDate }
        let expectedSeed = SimulationCore.DailySeed.seed(for: fixedDate)

        // Call handleActionTag with .titleDailyRun
        model.handleActionTag(.titleDailyRun)

        // Verify state changes match dailyRun()
        XCTAssertEqual(model.appScreen, .playing)
        XCTAssertEqual(model.titleSeed, expectedSeed)

        // Verify the enqueued command has the correct seed
        let commands = model.simulationWorker.drainTestCommands(upToTick: 0)
        let newRunCommands = commands.compactMap { cmd -> UInt64? in
            if case let .newRun(seed: seed?, modifiers: .none) = cmd {
                return seed
            }
            return nil
        }
        XCTAssertEqual(newRunCommands.count, 1, "Exactly one newRun command should be enqueued")
        XCTAssertEqual(newRunCommands.first, expectedSeed)
    }
}
