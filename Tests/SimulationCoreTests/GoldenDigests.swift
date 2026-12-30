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
        "CreatureDefensesTests/testDeterministicReplayGoldenDigest": 0x5fd0f22b2b53729b,
        // Streamed run: state digest (snapshot + health + outcome + used sanctuaries + creature population + debris state), 100,000 HP script, terrain version 5, load/keep gaps 4/5, priority cap 8, simulated radius 4, focus clamped for a 427 x 427 view through GamePresentation StreamedRunCamera (FixtureViewport + ViewportTracker critical/high bands), phased schedule, workers-independent, digest v23.
        "StreamedRunReplayTests/testTwoRunsMatchFinalState": 0x900c0a471cdf41dd,
        // Priority-driven streamed world: terrain version 5, load/keep gaps 4/5, priority cap 8, simulated radius 4, view 427 × 240 through GamePresentation FixtureViewport + ViewportTracker (tracker band drift changes it: see testTrackerBandsMatchPriorityGaps), phased schedule, workers-independent, digest v23.
        "StreamedWorldPriorityReplayTests/testPriorityTwoRunsMatchEveryTick": 0xddec5c50d525b1fd,
        // Streamed world: terrain version 5, wanted/keep/simulated radii 6/8/4,
        // install cap 4, phased schedule, workers-independent, digest v23.
        "StreamedWorldReplayTests/testTwoRunsMatchEveryTick": 0xf551d77c3cd5e808,
        "WorldTests/testFixtureReplayAndGoldenDigest": 10_457_135_789_498_093_187,
    ]

    /// Phased-schedule replay trace digests (`assertPhasedReplayAgrees`): the
    /// nine phased scenarios under `.phased(workers:)`, identical for
    /// workers 1, 2 and 4. Eight are replay-gate scenarios (default tier); one
    /// is slow-tier. The phased tests assert against this table directly,
    /// so it is the only copy of these values; after an intentional phased rule
    /// change, re-pin each value from the observed digest the failing test
    /// prints. scripts/regenerate-golden-digests.sh carries these lines through.
    static let phasedTable: [String: UInt64] = [
        "CaveRunTests/testCrossSeed42_256x128PhasedSlow": 0x3cbfaa6ef40758c6,
        "CaveRunTests/testPhasedReplayCrossSeed_256x128": 0xf2ab4cd20609ad4c,
        "CaveRunTests/testPhasedReplayQuick_128x64": 0x135215a3bd2e2480,
        "CaveRunTests/testPhasedReplayWithHealth": 0xdb89b46328da9afa,
        "CaveSpawnReplayTests/testPhasedReplayRep_1_128x64": 0xcc81ef45ac5cec61,
        "CaveSpawnReplayTests/testPhasedReplayRep_42_128x64": 0xa17bbf6441b7f404,
        "CaveSpawnReplayTests/testPhasedReplayRep_64_128x64": 0xb56dad49659337b6,
        "CreatureDefensesTests/testPhasedReplayGoldenDigest": 0xb22aae398b459a05,
        "WorldTests/testPhasedReplayFixture": 0xbeaaf314569477db,
    ]
}
