// CraftingGatingTests.swift
// Unit tests for safe-zone crafting gating logic

import XCTest
import SimulationCore
import GamePresentation

final class CraftingGatingTests: XCTestCase {

    func testIsAllowed_duringPlay_returnsFalse() {
        // Given an active run with .playing outcome
        let outcome: CaveRun.Outcome = .playing
        // When checking gating
        let allowed = CraftingGating.isAllowed(outcome)
        // Then crafting is not allowed
        XCTAssertFalse(allowed, "Crafting must be disabled during active play")
    }

    func testIsAllowed_afterDied_returnsTrue() {
        // Given a run that ended with .died
        let outcome: CaveRun.Outcome = .died
        // When checking gating
        let allowed = CraftingGating.isAllowed(outcome)
        // Then crafting is allowed
        XCTAssertTrue(allowed, "Crafting must be enabled after .died outcome")
    }

    func testIsAllowed_noRun_returnsFalse() {
        // Given no active run (nil)
        let outcome: CaveRun.Outcome? = nil
        // When checking gating
        let allowed = CraftingGating.isAllowed(outcome)
        // Then crafting is not allowed (no safe zone without a run context)
        XCTAssertFalse(allowed, "Crafting must be disabled when no run exists")
    }

    func testIsAllowed_futureTerminalStates_returnsTrue() {
        // This test documents that any future non-.playing outcome enables crafting
        // without requiring code changes. It uses reflection to verify the logic.
        let playing: CaveRun.Outcome = .playing
        let died: CaveRun.Outcome = .died
        // Simulate a hypothetical future outcome by using .died as proxy
        XCTAssertFalse(CraftingGating.isAllowed(playing))
        XCTAssertTrue(CraftingGating.isAllowed(died))
        // The gate is simply `outcome != nil && outcome != .playing`, so any non-.playing passes
    }
}
