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
        "CreatureDefensesTests/testDeterministicReplayGoldenDigest": 0xcc3b522d23dbfc2e,
        // Streamed run: state digest (snapshot + health + outcome + used sanctuaries + creature population), 100,000 HP script, terrain version 2 (sanctuary rooms), load/keep gaps 4/5, priority cap 8, simulated radius 4, focus clamped for a 509 x 509 view through GamePresentation StreamedRunCamera (FixtureViewport + ViewportTracker critical/high bands), phased schedule, workers-independent, digest v20.
        "StreamedRunReplayTests/testTwoRunsMatchFinalState": 0x1a557ff4eeabb9ed,
        // Priority-driven streamed world: terrain version 2, load/keep gaps 4/5, priority cap 8, simulated radius 4, view 509 × 286 through GamePresentation FixtureViewport + ViewportTracker (tracker band drift changes it: see testTrackerBandsMatchPriorityGaps), phased schedule, workers-independent, digest v20.
        "StreamedWorldPriorityReplayTests/testPriorityTwoRunsMatchEveryTick": 0x2100535f844e77ef,
        // Streamed world: terrain version 2, wanted/keep/simulated radii 6/8/4,
        // install cap 4, phased schedule, workers-independent, digest v20.
        "StreamedWorldReplayTests/testTwoRunsMatchEveryTick": 0xd8daadfde5e90e14,
        "WorldTests/testFixtureReplayAndGoldenDigest": 5_410_155_877_379_333_926,
    ]

    /// Phased-schedule replay trace digests (`assertPhasedReplayAgrees`): the
    /// eight replay-gate scenarios under `.phased(workers:)`, identical for
    /// workers 1, 2 and 4. The phased tests assert against this table directly,
    /// so it is the only copy of these values; after an intentional phased rule
    /// change, re-pin each value from the observed digest the failing test
    /// prints. scripts/regenerate-golden-digests.sh carries these lines through.
    static let phasedTable: [String: UInt64] = [
        "CaveRunTests/testPhasedReplayCrossSeed_256x128": 0x393e5acf60ddcaa1,
        "CaveRunTests/testPhasedReplayQuick_128x64": 0x641c054cac3e05fc,
        "CaveRunTests/testPhasedReplayWithHealth": 0x667f078f3c3e4466,
        "CaveSpawnReplayTests/testPhasedReplayRep_1_128x64": 0x6a8fa83062d9899f,
        "CaveSpawnReplayTests/testPhasedReplayRep_42_128x64": 0xa3e554436830cbcb,
        "CaveSpawnReplayTests/testPhasedReplayRep_64_128x64": 0x75c48d9f8c1bef94,
        "CreatureDefensesTests/testPhasedReplayGoldenDigest": 0x200a946b1a24cdba,
        "WorldTests/testPhasedReplayFixture": 0x106ffaa41eeb0b09,
    ]
}
