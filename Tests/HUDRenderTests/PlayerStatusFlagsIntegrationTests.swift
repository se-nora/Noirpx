import WorldTestSupport
import XCTest
import SimulationCore
@testable import HUDRender
@testable import GamePresentation

/// Integration tests verifying that HUDRender's production code path correctly
/// reads player status flags from CaveRun.playerStatuses and reflects them in
/// DisplayListState. These tests use the internal test seam that accepts a
/// pre-configured CaveRun.
final class PlayerStatusFlagsIntegrationTests: XCTestCase {

    // MARK: - Headless HUD integration tests

    /// Verifies that HUDRender.buildState reads player status flags from the
    /// CaveRun.playerStatuses directly (without test injection) and reflects
    /// all four flags correctly in the resulting DisplayListState.
    func testHUDRenderBuildStateReadsFromCaveRunDirectly() throws {
        guard let canvas = HUDCanvas(destinationWidth: 480, destinationHeight: 270) else {
            XCTFail("Failed to create HUDCanvas")
            return
        }

        var scene = HUDRender.RunScene()
        scene.seed = DailyWorld.seed
        scene.tick = 5
        // No injection - buildState reads from generated CaveRun

        let state = try HUDRender.buildState(scene, canvas: canvas)

        // By default, a fresh CaveRun has no statuses
        XCTAssertFalse(state.playerBurning)
        XCTAssertFalse(state.playerPoisoned)
        XCTAssertFalse(state.playerFrozen)
        XCTAssertFalse(state.playerStunned)
    }

    /// Verifies that HUDRender.buildState does not mutate the source
    /// CaveRun's playerStatuses dictionary. The simulation core must remain
    /// independent of the HUD rendering layer.
    func testHUDRenderBuildStateDoesNotMutateCaveRun() throws {
        guard let canvas = HUDCanvas(destinationWidth: 480, destinationHeight: 270) else {
            XCTFail("Failed to create HUDCanvas")
            return
        }

        var scene = HUDRender.RunScene()
        scene.seed = DailyWorld.seed
        scene.tick = 5

        // Create a run and apply all four statuses
        var run = try CaveRun(seed: scene.seed, width: 256, height: 128)
        for _ in 0..<scene.tick {
            try run.advance(horizontal: 0, jump: false)
        }

        XCTAssertTrue(run.applyPlayerStatus(StatusEffect(status: .burning, remainingTicks: 10, source: .spell, potency: 5)))
        XCTAssertTrue(run.applyPlayerStatus(StatusEffect(status: .poisoned, remainingTicks: 10, source: .contact, potency: 3)))
        XCTAssertTrue(run.applyPlayerStatus(StatusEffect(status: .frozen, remainingTicks: 10, source: .materialIce, potency: 0)))
        XCTAssertTrue(run.applyPlayerStatus(StatusEffect(status: .stunned, remainingTicks: 10, source: .explosion, potency: 0)))

        // Capture the source run's playerStatuses dictionary BEFORE calling buildState
        let statusesBefore = run.playerStatuses
        let burningBefore = run.playerStatuses[.burning]
        let poisonedBefore = run.playerStatuses[.poisoned]
        let frozenBefore = run.playerStatuses[.frozen]
        let stunnedBefore = run.playerStatuses[.stunned]

        // Call HUDRender.buildState using the internal test seam with the pre-configured run
        _ = try HUDRender.buildState(from: run, scene: scene, canvas: canvas)

        // Assert the source run's playerStatuses is UNCHANGED after the call
        XCTAssertEqual(run.playerStatuses, statusesBefore, "CaveRun.playerStatuses must not be mutated by HUDRender.buildState")
        XCTAssertEqual(run.playerStatuses[.burning], burningBefore, "burning status must not be mutated")
        XCTAssertEqual(run.playerStatuses[.poisoned], poisonedBefore, "poisoned status must not be mutated")
        XCTAssertEqual(run.playerStatuses[.frozen], frozenBefore, "frozen status must not be mutated")
        XCTAssertEqual(run.playerStatuses[.stunned], stunnedBefore, "stunned status must not be mutated")
    }

    // MARK: - Tests using production path with pre-configured run

    /// Verifies that all four status flags are correctly reflected when using
    /// the production mapping logic with a pre-configured run.
    func testMultipleStatusesAllReflectedViaProductionPath() throws {
        guard let canvas = HUDCanvas(destinationWidth: 480, destinationHeight: 270) else {
            XCTFail("Failed to create HUDCanvas")
            return
        }

        var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        XCTAssertTrue(run.applyPlayerStatus(StatusEffect(status: .burning, remainingTicks: 10, source: .spell, potency: 5)))
        XCTAssertTrue(run.applyPlayerStatus(StatusEffect(status: .poisoned, remainingTicks: 10, source: .contact, potency: 3)))
        XCTAssertTrue(run.applyPlayerStatus(StatusEffect(status: .frozen, remainingTicks: 10, source: .materialIce, potency: 0)))
        XCTAssertTrue(run.applyPlayerStatus(StatusEffect(status: .stunned, remainingTicks: 10, source: .explosion, potency: 0)))

        var scene = HUDRender.RunScene()
        scene.seed = run.seed
        scene.tick = run.currentTick

        let state = try HUDRender.buildState(from: run, scene: scene, canvas: canvas)

        XCTAssertTrue(state.playerBurning)
        XCTAssertTrue(state.playerPoisoned)
        XCTAssertTrue(state.playerFrozen)
        XCTAssertTrue(state.playerStunned)
    }

    /// Verifies that the burning flag is true when status is active via production path.
    func testPlayerBurningFlagTrueWhenStatusActiveViaProductionPath() throws {
        guard let canvas = HUDCanvas(destinationWidth: 480, destinationHeight: 270) else {
            XCTFail("Failed to create HUDCanvas")
            return
        }

        var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        let burningEffect = StatusEffect(status: .burning, remainingTicks: 10, source: .spell, potency: 5)
        XCTAssertTrue(run.applyPlayerStatus(burningEffect))

        var scene = HUDRender.RunScene()
        scene.seed = run.seed
        scene.tick = run.currentTick

        let state = try HUDRender.buildState(from: run, scene: scene, canvas: canvas)

        XCTAssertTrue(state.playerBurning, "playerBurning should be true when burning status is active")
        XCTAssertFalse(state.playerPoisoned)
        XCTAssertFalse(state.playerFrozen)
        XCTAssertFalse(state.playerStunned)
    }

    /// Verifies that the burning flag is false after expiry via production path.
    func testPlayerBurningFlagFalseAfterExpiryViaProductionPath() throws {
        guard let canvas = HUDCanvas(destinationWidth: 480, destinationHeight: 270) else {
            XCTFail("Failed to create HUDCanvas")
            return
        }

        var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        let burningEffect = StatusEffect(status: .burning, remainingTicks: 3, source: .spell, potency: 5)
        XCTAssertTrue(run.applyPlayerStatus(burningEffect))

        // Advance ticks until status expires (3 ticks)
        for _ in 0..<3 {
            try run.advance(horizontal: 0, jump: false)
        }

        var scene = HUDRender.RunScene()
        scene.seed = run.seed
        scene.tick = run.currentTick

        let state = try HUDRender.buildState(from: run, scene: scene, canvas: canvas)

        XCTAssertFalse(state.playerBurning, "playerBurning should be false after burning status expires")
    }

    /// Verifies that the poisoned flag is true when status is active via production path.
    func testPlayerPoisonedFlagTrueWhenStatusActiveViaProductionPath() throws {
        guard let canvas = HUDCanvas(destinationWidth: 480, destinationHeight: 270) else {
            XCTFail("Failed to create HUDCanvas")
            return
        }

        var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        let poisonedEffect = StatusEffect(status: .poisoned, remainingTicks: 10, source: .contact, potency: 3)
        XCTAssertTrue(run.applyPlayerStatus(poisonedEffect))

        var scene = HUDRender.RunScene()
        scene.seed = run.seed
        scene.tick = run.currentTick

        let state = try HUDRender.buildState(from: run, scene: scene, canvas: canvas)

        XCTAssertTrue(state.playerPoisoned, "playerPoisoned should be true when poisoned status is active")
        XCTAssertFalse(state.playerBurning)
        XCTAssertFalse(state.playerFrozen)
        XCTAssertFalse(state.playerStunned)
    }

    /// Verifies that the poisoned flag is false after expiry via production path.
    func testPlayerPoisonedFlagFalseAfterExpiryViaProductionPath() throws {
        guard let canvas = HUDCanvas(destinationWidth: 480, destinationHeight: 270) else {
            XCTFail("Failed to create HUDCanvas")
            return
        }

        var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        let poisonedEffect = StatusEffect(status: .poisoned, remainingTicks: 3, source: .contact, potency: 3)
        XCTAssertTrue(run.applyPlayerStatus(poisonedEffect))

        for _ in 0..<3 {
            try run.advance(horizontal: 0, jump: false)
        }

        var scene = HUDRender.RunScene()
        scene.seed = run.seed
        scene.tick = run.currentTick

        let state = try HUDRender.buildState(from: run, scene: scene, canvas: canvas)

        XCTAssertFalse(state.playerPoisoned, "playerPoisoned should be false after poisoned status expires")
    }

    /// Verifies that the frozen flag is true when status is active via production path.
    func testPlayerFrozenFlagTrueWhenStatusActiveViaProductionPath() throws {
        guard let canvas = HUDCanvas(destinationWidth: 480, destinationHeight: 270) else {
            XCTFail("Failed to create HUDCanvas")
            return
        }

        var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        let frozenEffect = StatusEffect(status: .frozen, remainingTicks: 10, source: .materialIce, potency: 0)
        XCTAssertTrue(run.applyPlayerStatus(frozenEffect))

        var scene = HUDRender.RunScene()
        scene.seed = run.seed
        scene.tick = run.currentTick

        let state = try HUDRender.buildState(from: run, scene: scene, canvas: canvas)

        XCTAssertTrue(state.playerFrozen, "playerFrozen should be true when frozen status is active")
        XCTAssertFalse(state.playerBurning)
        XCTAssertFalse(state.playerPoisoned)
        XCTAssertFalse(state.playerStunned)
    }

    /// Verifies that the frozen flag is false after expiry via production path.
    func testPlayerFrozenFlagFalseAfterExpiryViaProductionPath() throws {
        guard let canvas = HUDCanvas(destinationWidth: 480, destinationHeight: 270) else {
            XCTFail("Failed to create HUDCanvas")
            return
        }

        var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        let frozenEffect = StatusEffect(status: .frozen, remainingTicks: 3, source: .materialIce, potency: 0)
        XCTAssertTrue(run.applyPlayerStatus(frozenEffect))

        for _ in 0..<3 {
            try run.advance(horizontal: 0, jump: false)
        }

        var scene = HUDRender.RunScene()
        scene.seed = run.seed
        scene.tick = run.currentTick

        let state = try HUDRender.buildState(from: run, scene: scene, canvas: canvas)

        XCTAssertFalse(state.playerFrozen, "playerFrozen should be false after frozen status expires")
    }

    /// Verifies that the stunned flag is true when status is active via production path.
    func testPlayerStunnedFlagTrueWhenStatusActiveViaProductionPath() throws {
        guard let canvas = HUDCanvas(destinationWidth: 480, destinationHeight: 270) else {
            XCTFail("Failed to create HUDCanvas")
            return
        }

        var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        let stunnedEffect = StatusEffect(status: .stunned, remainingTicks: 10, source: .explosion, potency: 0)
        XCTAssertTrue(run.applyPlayerStatus(stunnedEffect))

        var scene = HUDRender.RunScene()
        scene.seed = run.seed
        scene.tick = run.currentTick

        let state = try HUDRender.buildState(from: run, scene: scene, canvas: canvas)

        XCTAssertTrue(state.playerStunned, "playerStunned should be true when stunned status is active")
        XCTAssertFalse(state.playerBurning)
        XCTAssertFalse(state.playerPoisoned)
        XCTAssertFalse(state.playerFrozen)
    }

    /// Verifies that the stunned flag is false after expiry via production path.
    func testPlayerStunnedFlagFalseAfterExpiryViaProductionPath() throws {
        guard let canvas = HUDCanvas(destinationWidth: 480, destinationHeight: 270) else {
            XCTFail("Failed to create HUDCanvas")
            return
        }

        var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        let stunnedEffect = StatusEffect(status: .stunned, remainingTicks: 3, source: .explosion, potency: 0)
        XCTAssertTrue(run.applyPlayerStatus(stunnedEffect))

        for _ in 0..<3 {
            try run.advance(horizontal: 0, jump: false)
        }

        var scene = HUDRender.RunScene()
        scene.seed = run.seed
        scene.tick = run.currentTick

        let state = try HUDRender.buildState(from: run, scene: scene, canvas: canvas)

        XCTAssertFalse(state.playerStunned, "playerStunned should be false after stunned status expires")
    }
}
