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
        "CreatureDefensesTests/testDeterministicReplayGoldenDigest": 0x4672be5c403cffa5,
        // Streamed run: state digest (snapshot + health + outcome + used sanctuaries + creature population), 100,000 HP script, terrain version 3 (band blend zones), load/keep gaps 4/5, priority cap 8, simulated radius 4, focus clamped for a 509 x 509 view through GamePresentation StreamedRunCamera (FixtureViewport + ViewportTracker critical/high bands), phased schedule, workers-independent, digest v22.
        "StreamedRunReplayTests/testTwoRunsMatchFinalState": 0xf43478d7c565a2bf,
        // Priority-driven streamed world: terrain version 3, load/keep gaps 4/5, priority cap 8, simulated radius 4, view 509 × 286 through GamePresentation FixtureViewport + ViewportTracker (tracker band drift changes it: see testTrackerBandsMatchPriorityGaps), phased schedule, workers-independent, digest v22.
        "StreamedWorldPriorityReplayTests/testPriorityTwoRunsMatchEveryTick": 0x799b0b75163e2e99,
        // Streamed world: terrain version 3, wanted/keep/simulated radii 6/8/4,
        // install cap 4, phased schedule, workers-independent, digest v22.
        "StreamedWorldReplayTests/testTwoRunsMatchEveryTick": 0xa6a1986d1eefa3f6,
        "WorldTests/testFixtureReplayAndGoldenDigest": 9_375_193_269_120_532_386,
    ]

    /// Phased-schedule replay trace digests (`assertPhasedReplayAgrees`): the
    /// nine phased scenarios under `.phased(workers:)`, identical for
    /// workers 1, 2 and 4. Eight are replay-gate scenarios (default tier); one
    /// is slow-tier. The phased tests assert against this table directly,
    /// so it is the only copy of these values; after an intentional phased rule
    /// change, re-pin each value from the observed digest the failing test
    /// prints. scripts/regenerate-golden-digests.sh carries these lines through.
    static let phasedTable: [String: UInt64] = [
        "CaveRunTests/testCrossSeed42_256x128PhasedSlow": 0xaea752722808401f,
        "CaveRunTests/testPhasedReplayCrossSeed_256x128": 0x954f8e1046b3863d,
        "CaveRunTests/testPhasedReplayQuick_128x64": 0x97a1d0b2f1c31add,
        "CaveRunTests/testPhasedReplayWithHealth": 0xec1662af642462ca,
        "CaveSpawnReplayTests/testPhasedReplayRep_1_128x64": 0x9a8e5e39c2df3843,
        "CaveSpawnReplayTests/testPhasedReplayRep_42_128x64": 0xade29cb0d45b9a3b,
        "CaveSpawnReplayTests/testPhasedReplayRep_64_128x64": 0x3148b199ee4c3154,
        "CreatureDefensesTests/testPhasedReplayGoldenDigest": 0x81b0b2a0cb05f103,
        "WorldTests/testPhasedReplayFixture": 0x1315d58e346c2209,
    ]
}
