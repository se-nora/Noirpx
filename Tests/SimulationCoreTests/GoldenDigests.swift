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
        "CreatureDefensesTests/testDeterministicReplayGoldenDigest": 0xa3425633f58d0bb8,
        // Streamed run: state digest (snapshot + health + outcome + used sanctuaries + creature population + debris state), 100,000 HP script, terrain version 3 (band blend zones), load/keep gaps 4/5, priority cap 8, simulated radius 4, focus clamped for a 509 x 509 view through GamePresentation StreamedRunCamera (FixtureViewport + ViewportTracker critical/high bands), phased schedule, workers-independent, digest v23.
        "StreamedRunReplayTests/testTwoRunsMatchFinalState": 0xd568e7051e22f57e,
        // Priority-driven streamed world: terrain version 3, load/keep gaps 4/5, priority cap 8, simulated radius 4, view 509 × 286 through GamePresentation FixtureViewport + ViewportTracker (tracker band drift changes it: see testTrackerBandsMatchPriorityGaps), phased schedule, workers-independent, digest v23.
        "StreamedWorldPriorityReplayTests/testPriorityTwoRunsMatchEveryTick": 0xe4661f5274be07c8,
        // Streamed world: terrain version 3, wanted/keep/simulated radii 6/8/4,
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
        "CaveRunTests/testCrossSeed42_256x128PhasedSlow": 0x35715544d63efb27,
        "CaveRunTests/testPhasedReplayCrossSeed_256x128": 0xb31a2677f282b601,
        "CaveRunTests/testPhasedReplayQuick_128x64": 0x9f9371bf5ee4190d,
        "CaveRunTests/testPhasedReplayWithHealth": 0x9d1929e0d2c415df,
        "CaveSpawnReplayTests/testPhasedReplayRep_1_128x64": 0x867cb7d091334365,
        "CaveSpawnReplayTests/testPhasedReplayRep_42_128x64": 0xb6b369743c7d62b3,
        "CaveSpawnReplayTests/testPhasedReplayRep_64_128x64": 0xa77a7ad3a84481c2,
        "CreatureDefensesTests/testPhasedReplayGoldenDigest": 0xf1a33562c10bb1ca,
        "WorldTests/testPhasedReplayFixture": 0xbeaaf314569477db,
    ]
}
