// CraftingGating.swift
// Pure gating rules for crafting and wand editing, shared by the UI and the worker

import Foundation
import SimulationCore

public enum CraftingGating {
    /// Returns true when a spell may be crafted: the run is playing and either
    /// stands in a sanctuary or holds `.craftAnywhere`. False without a run and
    /// after it ended.
    public static func isAllowed(outcome: CaveRun.Outcome?,
                                 sanctuaryState: SanctuaryState,
                                 perks: some Sequence<PerkType>) -> Bool {
        outcome == .playing
            && (isAllowedInSanctuary(sanctuaryState) || perks.contains(.craftAnywhere))
    }

    /// Returns true when wand editing is allowed in the sanctuary.
    /// Only true when sanctuaryState is .inSanctuary(...).
    public static func isAllowedInSanctuary(_ sanctuaryState: SanctuaryState) -> Bool {
        if case .inSanctuary = sanctuaryState {
            return true
        }
        return false
    }
}
