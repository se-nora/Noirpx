import XCTest
import GamePresentation
@testable import SimulationCore
@testable import Noirpx

/// Production data flow tests for player status visual flags.
/// Verifies that SnapshotBundle factories and GameModel.displayState
/// correctly propagate player status flags through the rendering pipeline.
final class PlayerStatusFlagsProductionTests: XCTestCase {

    // MARK: - SnapshotBundle.from tests

    /// Verifies that SnapshotBundle.from propagates playerStatuses from CaveRun.
    func testSnapshotBundleFromPropagatesPlayerStatuses() throws {
        var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        let burningEffect = StatusEffect(status: .burning, remainingTicks: 10, source: .spell, potency: 5)
        XCTAssertTrue(run.applyPlayerStatus(burningEffect))

        let wandController = WandController()
        var animationTracking = CreatureAnimationTracking()
        let bundle = SnapshotBundle.from(
            &run,
            wandController: wandController,
            totalSteps: run.currentTick,
            simulatedToWallRatio: 1.0,
            worldBounds: nil,
            previousSnapshot: nil,
            animationTracking: &animationTracking,
            runGeneration: 1
        )

        // Verify playerStatuses was copied from run
        XCTAssertTrue(bundle.playerStatuses[.burning] != nil, "SnapshotBundle.playerStatuses should contain burning status")
        XCTAssertFalse(bundle.playerStatuses[.poisoned] != nil)
        XCTAssertFalse(bundle.playerStatuses[.frozen] != nil)
        XCTAssertFalse(bundle.playerStatuses[.stunned] != nil)
    }

    /// Verifies that SnapshotBundle.fromIncremental propagates playerStatuses from CaveRun.
    func testSnapshotBundleFromIncrementalPropagatesPlayerStatuses() throws {
        var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        let poisonedEffect = StatusEffect(status: .poisoned, remainingTicks: 10, source: .contact, potency: 3)
        XCTAssertTrue(run.applyPlayerStatus(poisonedEffect))

        let wandController = WandController()
        var animationTracking = CreatureAnimationTracking()
        let bundle = SnapshotBundle.fromIncremental(
            run,
            wandController: wandController,
            snapshot: run.simulation.snapshot,
            incrementalSnapshot: run.incrementalSnapshot,
            totalSteps: run.currentTick,
            simulatedToWallRatio: 1.0,
            worldBounds: nil,
            previousSnapshot: nil,
            animationTracking: &animationTracking
        )

        // Verify playerStatuses was copied from run
        XCTAssertTrue(bundle.playerStatuses[.poisoned] != nil, "SnapshotBundle.playerStatuses should contain poisoned status")
        XCTAssertFalse(bundle.playerStatuses[.burning] != nil)
        XCTAssertFalse(bundle.playerStatuses[.frozen] != nil)
        XCTAssertFalse(bundle.playerStatuses[.stunned] != nil)
    }

    /// Verifies that SnapshotBundle.empty has empty playerStatuses.
    func testSnapshotBundleEmptyHasNoPlayerStatuses() {
        let bundle = SnapshotBundle.empty

        XCTAssertEqual(bundle.playerStatuses.count, 0, "SnapshotBundle.empty should have empty playerStatuses")
        XCTAssertFalse(bundle.playerStatuses[.burning] != nil)
        XCTAssertFalse(bundle.playerStatuses[.poisoned] != nil)
        XCTAssertFalse(bundle.playerStatuses[.frozen] != nil)
        XCTAssertFalse(bundle.playerStatuses[.stunned] != nil)
    }

    /// Verifies that SnapshotBundle.from(streamed:) has empty playerStatuses.
    func testSnapshotBundleFromStreamedHasNoPlayerStatuses() throws {
        var camera = StreamedRunCamera()
        let run = try StreamedRun(seed: DailyWorld.seed, start: .spawnPad, workers: 1, residency: { camera.residency(focus: $0) })
        let wandController = WandController()

        var animationTracking = CreatureAnimationTracking()
        let bundle = SnapshotBundle.from(
            streamed: run,
            wandController: wandController,
            totalSteps: 0,
            simulatedToWallRatio: 1.0,
            animationTracking: &animationTracking,
            runGeneration: 1
        )

        XCTAssertEqual(bundle.playerStatuses.count, 0, "Streamed run SnapshotBundle should have empty playerStatuses")
        XCTAssertFalse(bundle.playerStatuses[.burning] != nil)
        XCTAssertFalse(bundle.playerStatuses[.poisoned] != nil)
        XCTAssertFalse(bundle.playerStatuses[.frozen] != nil)
        XCTAssertFalse(bundle.playerStatuses[.stunned] != nil)
    }

    // MARK: - GameModel.displayState tests

    /// Pumps the worker one step at a time until every enqueued run start is
    /// applied. Fails and returns false when `hostTestHangLimit` passes first.
    @MainActor
    private func pumpUntilRunStartApplied(_ model: GameModel, file: StaticString = #filePath,
                                          line: UInt = #line) -> Bool {
        let request = model.simulationWorker.runStartsEnqueuedCount()
        let deadline = Date().addingTimeInterval(hostTestHangLimit)
        while model.simulationWorker.runStartsApplied() < request {
            guard Date() < deadline else {
                XCTFail("run start \(request) never applied within \(Int(hostTestHangLimit)) s "
                        + "(\(model.simulationWorker.runStartsApplied()) applied)", file: file, line: line)
                return false
            }
            model.simulationWorker.pump(steps: 1)
        }
        return true
    }

    /// Verifies that GameModel.displayState maps bundle.playerStatuses to the four boolean flags.
    @MainActor
    func testGameModelDisplayStateMapsAllFourStatuses() throws {
        // Create GameModel without starting the simulation thread
        let model = GameModel(startsSimulationThread: false)
        
        // Start a cave run
        model.newRun(seed: DailyWorld.seed)
        
        // Wait for the run-start command to be processed
        guard pumpUntilRunStartApplied(model) else { return }
        
        // Get the cave run and apply statuses
        guard var run = model.simulationWorker.caveRunForTesting else {
            XCTFail("caveRunForTesting should not be nil after run start")
            return
        }
        
        XCTAssertTrue(run.applyPlayerStatus(StatusEffect(status: .burning, remainingTicks: 10, source: .spell, potency: 5)))
        XCTAssertTrue(run.applyPlayerStatus(StatusEffect(status: .poisoned, remainingTicks: 10, source: .contact, potency: 3)))
        XCTAssertTrue(run.applyPlayerStatus(StatusEffect(status: .frozen, remainingTicks: 10, source: .materialIce, potency: 0)))
        XCTAssertTrue(run.applyPlayerStatus(StatusEffect(status: .stunned, remainingTicks: 10, source: .explosion, potency: 0)))
        
        // Get the wand controller and publish a bundle with the updated run
        guard let wandController = model.simulationWorker.wandControllerForTesting else {
            XCTFail("wandControllerForTesting should not be nil")
            return
        }
        
        var animationTracking = CreatureAnimationTracking()
        let bundle = SnapshotBundle.from(
            &run,
            wandController: wandController,
            totalSteps: run.currentTick,
            simulatedToWallRatio: 1.0,
            worldBounds: nil,
            previousSnapshot: nil,
            animationTracking: &animationTracking,
            runGeneration: 1
        )
        
        // Publish the bundle through the worker's test accessor
        model.simulationWorker.publishForTesting(bundle)
        
        // Update the model's caveRunForTesting so future operations see the statuses
        model.simulationWorker.caveRunForTesting = run
        
        // Now call displayState and verify the four flags
        let displayState = model.displayState
        XCTAssertNotNil(displayState, "displayState should not be nil during active run")
        
        XCTAssertTrue(displayState?.playerBurning == true, "playerBurning should be true when burning status is active")
        XCTAssertTrue(displayState?.playerPoisoned == true, "playerPoisoned should be true when poisoned status is active")
        XCTAssertTrue(displayState?.playerFrozen == true, "playerFrozen should be true when frozen status is active")
        XCTAssertTrue(displayState?.playerStunned == true, "playerStunned should be true when stunned status is active")
    }

    /// Verifies that GameModel.displayState clears flags when statuses expire.
    @MainActor
    func testGameModelDisplayStateClearsExpiredStatuses() throws {
        // Create GameModel without starting the simulation thread
        let model = GameModel(startsSimulationThread: false)
        
        // Start a cave run
        model.newRun(seed: DailyWorld.seed)
        
        // Wait for the run-start command to be processed
        guard pumpUntilRunStartApplied(model) else { return }
        
        // Get the cave run and apply a short-duration burning status
        guard var run = model.simulationWorker.caveRunForTesting else {
            XCTFail("caveRunForTesting should not be nil after run start")
            return
        }
        
        let burningEffect = StatusEffect(status: .burning, remainingTicks: 3, source: .spell, potency: 5)
        XCTAssertTrue(run.applyPlayerStatus(burningEffect))
        
        // Get the wand controller
        guard let wandController = model.simulationWorker.wandControllerForTesting else {
            XCTFail("wandControllerForTesting should not be nil")
            return
        }
        
        // Advance ticks until status expires (3 ticks)
        for _ in 0..<3 {
            try run.advance(horizontal: 0, jump: false)
        }
        
        // Publish a bundle with the expired status removed
        var animationTracking = CreatureAnimationTracking()
        let bundle = SnapshotBundle.from(
            &run,
            wandController: wandController,
            totalSteps: run.currentTick,
            simulatedToWallRatio: 1.0,
            worldBounds: nil,
            previousSnapshot: nil,
            animationTracking: &animationTracking,
            runGeneration: 1
        )
        
        model.simulationWorker.publishForTesting(bundle)
        model.simulationWorker.caveRunForTesting = run
        
        // Call displayState and verify the flag is cleared
        let displayState = model.displayState
        XCTAssertNotNil(displayState, "displayState should not be nil during active run")
        
        XCTAssertFalse(displayState?.playerBurning == true, "playerBurning should be false after burning status expires")
    }
}
