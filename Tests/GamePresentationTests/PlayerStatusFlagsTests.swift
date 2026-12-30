import WorldTestSupport
import XCTest
@testable import GamePresentation
import SimulationCore

/// Tests for the player status visual flags in DisplayListState.
/// Verifies that the four boolean flags (burning, poisoned, frozen, stunned)
/// correctly reflect the player's active statuses from CaveRun.playerStatuses.
/// These tests use the test helper `makeDisplayState` to verify the flag logic
/// independently. Integration tests using HUDRender's production path are in
/// `HUDRenderTests/PlayerStatusFlagsIntegrationTests.swift`.
final class PlayerStatusFlagsTests: XCTestCase {

    // MARK: - Burning flag

    func testPlayerBurningFlagTrueWhenStatusActive() throws {
        var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        // Apply burning status with multi-tick duration
        let burningEffect = StatusEffect(status: .burning, remainingTicks: 10, source: .spell, potency: 5)
        XCTAssertTrue(run.applyPlayerStatus(burningEffect))

        // Build DisplayListState with flags derived from run.playerStatuses
        let state = makeDisplayState(from: run)

        // Verify flag is true when status is active
        XCTAssertTrue(state.playerBurning, "playerBurning should be true when burning status is active")
        XCTAssertFalse(state.playerPoisoned)
        XCTAssertFalse(state.playerFrozen)
        XCTAssertFalse(state.playerStunned)
    }

    func testPlayerBurningFlagFalseAfterExpiry() throws {
        var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        let burningEffect = StatusEffect(status: .burning, remainingTicks: 3, source: .spell, potency: 5)
        XCTAssertTrue(run.applyPlayerStatus(burningEffect))

        // Advance ticks until status expires (3 ticks)
        for _ in 0..<3 {
            try run.advance(horizontal: 0, jump: false)
        }

        let state = makeDisplayState(from: run)

        // Verify flag is false after status expires
        XCTAssertFalse(state.playerBurning, "playerBurning should be false after burning status expires")
    }

    // MARK: - Poisoned flag

    func testPlayerPoisonedFlagTrueWhenStatusActive() throws {
        var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        let poisonedEffect = StatusEffect(status: .poisoned, remainingTicks: 10, source: .contact, potency: 3)
        XCTAssertTrue(run.applyPlayerStatus(poisonedEffect))

        let state = makeDisplayState(from: run)

        XCTAssertTrue(state.playerPoisoned, "playerPoisoned should be true when poisoned status is active")
        XCTAssertFalse(state.playerBurning)
        XCTAssertFalse(state.playerFrozen)
        XCTAssertFalse(state.playerStunned)
    }

    func testPlayerPoisonedFlagFalseAfterExpiry() throws {
        var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        let poisonedEffect = StatusEffect(status: .poisoned, remainingTicks: 3, source: .contact, potency: 3)
        XCTAssertTrue(run.applyPlayerStatus(poisonedEffect))

        for _ in 0..<3 {
            try run.advance(horizontal: 0, jump: false)
        }

        let state = makeDisplayState(from: run)

        XCTAssertFalse(state.playerPoisoned, "playerPoisoned should be false after poisoned status expires")
    }

    // MARK: - Frozen flag

    func testPlayerFrozenFlagTrueWhenStatusActive() throws {
        var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        let frozenEffect = StatusEffect(status: .frozen, remainingTicks: 10, source: .materialIce, potency: 0)
        XCTAssertTrue(run.applyPlayerStatus(frozenEffect))

        let state = makeDisplayState(from: run)

        XCTAssertTrue(state.playerFrozen, "playerFrozen should be true when frozen status is active")
        XCTAssertFalse(state.playerBurning)
        XCTAssertFalse(state.playerPoisoned)
        XCTAssertFalse(state.playerStunned)
    }

    func testPlayerFrozenFlagFalseAfterExpiry() throws {
        var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        let frozenEffect = StatusEffect(status: .frozen, remainingTicks: 3, source: .materialIce, potency: 0)
        XCTAssertTrue(run.applyPlayerStatus(frozenEffect))

        for _ in 0..<3 {
            try run.advance(horizontal: 0, jump: false)
        }

        let state = makeDisplayState(from: run)

        XCTAssertFalse(state.playerFrozen, "playerFrozen should be false after frozen status expires")
    }

    // MARK: - Stunned flag

    func testPlayerStunnedFlagTrueWhenStatusActive() throws {
        var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        let stunnedEffect = StatusEffect(status: .stunned, remainingTicks: 10, source: .explosion, potency: 0)
        XCTAssertTrue(run.applyPlayerStatus(stunnedEffect))

        let state = makeDisplayState(from: run)

        XCTAssertTrue(state.playerStunned, "playerStunned should be true when stunned status is active")
        XCTAssertFalse(state.playerBurning)
        XCTAssertFalse(state.playerPoisoned)
        XCTAssertFalse(state.playerFrozen)
    }

    func testPlayerStunnedFlagFalseAfterExpiry() throws {
        var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        let stunnedEffect = StatusEffect(status: .stunned, remainingTicks: 3, source: .explosion, potency: 0)
        XCTAssertTrue(run.applyPlayerStatus(stunnedEffect))

        for _ in 0..<3 {
            try run.advance(horizontal: 0, jump: false)
        }

        let state = makeDisplayState(from: run)

        XCTAssertFalse(state.playerStunned, "playerStunned should be false after stunned status expires")
    }

    // MARK: - Multiple statuses simultaneously

    func testMultipleStatusesAllReflected() throws {
        var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        XCTAssertTrue(run.applyPlayerStatus(StatusEffect(status: .burning, remainingTicks: 10, source: .spell, potency: 5)))
        XCTAssertTrue(run.applyPlayerStatus(StatusEffect(status: .poisoned, remainingTicks: 10, source: .contact, potency: 3)))
        XCTAssertTrue(run.applyPlayerStatus(StatusEffect(status: .frozen, remainingTicks: 10, source: .materialIce, potency: 0)))
        XCTAssertTrue(run.applyPlayerStatus(StatusEffect(status: .stunned, remainingTicks: 10, source: .explosion, potency: 0)))

        let state = makeDisplayState(from: run)

        XCTAssertTrue(state.playerBurning)
        XCTAssertTrue(state.playerPoisoned)
        XCTAssertTrue(state.playerFrozen)
        XCTAssertTrue(state.playerStunned)
    }

    /// Verifies that DisplayListState.empty has all status flags false.
    func testDisplayListStateEmptyHasAllFlagsFalse() {
        let state = DisplayListState.empty

        XCTAssertFalse(state.playerBurning)
        XCTAssertFalse(state.playerPoisoned)
        XCTAssertFalse(state.playerFrozen)
        XCTAssertFalse(state.playerStunned)
    }

    // MARK: - Helper

    private func makeDisplayState(from run: CaveRun) -> DisplayListState {
        DisplayListState(
            version: "test",
            worldKind: .cave,
            seed: run.seed,
            worldWidth: run.size.width,
            worldHeight: run.size.height,
            position: run.character.position,
            tick: run.currentTick,
            depth: run.world.spawn.y - run.character.position.y,
            cellsToExit: max(0, run.cellsToExitBand),
            level: run.level,
            biomeName: run.biomeName,
            outcome: .playing,
            health: run.health,
            maxHealth: run.maxHealth,
            energy: run.character.levitationEnergy,
            maxEnergy: FixtureCharacter.maxLevitationEnergy,
            runGold: run.runGold,
            flaskContents: run.flask.contents,
            flaskCapacity: run.flask.capacity,
            kills: run.runKills,
            playTimeTicks: 0,
            causeOfDeath: nil,
            sessionBestLevel: 0,
            sessionBestDepth: 0,
            collectedBeacons: 0,
            warden: nil,
            selectedMaterial: .sand,
            brushRadius: 1,
            explosionBrushSelected: false,
            discoveredMaterials: [],
            wand: run.wands.first ?? Wand(),
            nextWandSlot: 0,
            secondaryWand: run.wands.count > 1 ? run.wands[1] : nil,
            manaPool: ManaPool(),
            showCraftingGrid: false,
            craftingAllowed: false,
            craftingGrid: CraftingGrid(),
            worldMap: nil,
            framesPerSecond: 60,
            renderedChunks: 0,
            errorMessage: nil,
            statusError: nil,
            worldMapOpen: false,
            inventoryOpen: false,
            materialPickerOpen: false,
            debugPanelOpen: false,
            hoverLabel: nil,
            touchControls: false,
            minimumTouchTarget: 44,
            sanctuaryState: run.sanctuaryState,
            wandEditMode: false,
            wandEditBuffer: [],
            wandEditSourceSlot: nil,
            pauseOpen: false,
            titleScreen: false,
            versionString: "test",
            saveSlotStatuses: [],
            slotPicker: nil,
            slotConfirmation: nil,
            seedEntryOpen: false,
            seedEntryValue: "",
            pendingRunModifiers: [],
            settingsOpen: false,
            settingsTab: .audio,
            masterVolume: 1.0,
            sfxVolume: 1.0,
            musicVolume: 1.0,
            isMuted: false,
            textScale: 1.0,
            reducedMotion: false,
            highContrast: false,
            colorblindMode: "none",
            viewportWidth: 480,
            viewportHeight: 270,
            safeAreaInsets: .zero,
            playerBurning: run.playerStatuses[.burning] != nil,
            playerPoisoned: run.playerStatuses[.poisoned] != nil,
            playerFrozen: run.playerStatuses[.frozen] != nil,
            playerStunned: run.playerStatuses[.stunned] != nil
        )
    }
}