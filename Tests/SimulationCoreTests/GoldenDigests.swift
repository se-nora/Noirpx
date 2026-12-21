// Golden replay digests for the deterministic-replay CI gate.
// One entry per replay test that pins an absolute digest.
//
// Tests that only assert same-seed determinism (no absolute golden) are not
// listed here; they are covered by the gate's pass/fail check.
//
// Regenerate after an intentional sim-rules change:
//   scripts/regenerate-golden-digests.sh <worktree>
//
// Do not edit by hand — values must match the literals asserted in the test
// sources exactly, otherwise scripts/replay-gate.sh --cross-check-only fails.
// Exception: phasedTable lines are pinned by hand from the digests the phased
// tests print; this script carries them through unchanged.
import Foundation

internal struct GoldenDigests {
    static let table: [String: UInt64] = [
        "CreatureDefensesTests/testDeterministicReplayGoldenDigest": 0x1525737ea00921a4,
        // Streamed run: state digest (snapshot + health + outcome + used sanctuaries + creature population), 100,000 HP script, terrain version 2 (sanctuary rooms), load/keep gaps 4/5, priority cap 8, simulated radius 4, focus clamped for a 509 x 509 view through GamePresentation StreamedRunCamera (FixtureViewport + ViewportTracker critical/high bands), phased schedule, workers-independent, digest v21.
        "StreamedRunReplayTests/testTwoRunsMatchFinalState": 0x048b7a85e041f854,
        // Priority-driven streamed world: terrain version 2, load/keep gaps 4/5, priority cap 8, simulated radius 4, view 509 × 286 through GamePresentation FixtureViewport + ViewportTracker (tracker band drift changes it: see testTrackerBandsMatchPriorityGaps), phased schedule, workers-independent, digest v21.
        "StreamedWorldPriorityReplayTests/testPriorityTwoRunsMatchEveryTick": 0x8707a15c47cc995e,
        // Streamed world: terrain version 2, wanted/keep/simulated radii 6/8/4,
        // install cap 4, phased schedule, workers-independent, digest v21.
        "StreamedWorldReplayTests/testTwoRunsMatchEveryTick": 0x38d840f404a221a1,
        "WorldTests/testFixtureReplayAndGoldenDigest": 11_479_316_946_710_106_229,
    ]

    /// Phased-schedule replay trace digests (`assertPhasedReplayAgrees`): the
    /// nine phased scenarios under `.phased(workers:)`, identical for
    /// workers 1, 2 and 4. Eight are replay-gate scenarios (default tier); one
    /// is slow-tier. The phased tests assert against this table directly,
    /// so it is the only copy of these values; after an intentional phased rule
    /// change, re-pin each value from the observed digest the failing test
    /// prints. scripts/regenerate-golden-digests.sh carries these lines through.
    static let phasedTable: [String: UInt64] = [
        // Re-recorded for rulesVersion 32 (lava spends heat boiling water): 0xe2e6c93aee08935a -> 0x44cfc46d1c4c414f.
        "CaveRunTests/testCrossSeed42_256x128PhasedSlow": 0x44cfc46d1c4c414f,
        "CaveRunTests/testPhasedReplayCrossSeed_256x128": 0xbc8186f61672b51d,
        "CaveRunTests/testPhasedReplayQuick_128x64": 0x38dd233474d0d475,
        "CaveRunTests/testPhasedReplayWithHealth": 0x4061328a4867733e,
        "CaveSpawnReplayTests/testPhasedReplayRep_1_128x64": 0x591852c12887d249,
        // Seed 42 re-recorded for rulesVersion 32 (lava spends heat boiling water): 0x48ec1ffb9dea2031 -> 0xa892719c3890e383.
        "CaveSpawnReplayTests/testPhasedReplayRep_42_128x64": 0xa892719c3890e383,
        "CaveSpawnReplayTests/testPhasedReplayRep_64_128x64": 0x8d0911932286f90a,
        "CreatureDefensesTests/testPhasedReplayGoldenDigest": 0xeb932ca88d6f031d,
        "WorldTests/testPhasedReplayFixture": 0xd17b9575354e303f,
    ]
}
