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
        "CreatureDefensesTests/testDeterministicReplayGoldenDigest": 0x0701b53c10ec0728,
        // Streamed run: generator v1, wanted/keep/simulated radii 6/8/4,
        // install cap 4, scan schedule, digest v20, focus clamped for a
        // 509-cell view.
        "StreamedRunReplayTests/testTwoRunsMatchFinalState": 0x9cf2cc7aa49291f1,
        // Priority-driven streamed world: generator v1, load/keep gaps 4/5, priority cap 8, simulated radius 4, view 509 × 286 through GamePresentation FixtureViewport + ViewportTracker (tracker band drift changes it: see testTrackerBandsMatchPriorityGaps), scan schedule, digest v20.
        "StreamedWorldPriorityReplayTests/testPriorityTwoRunsMatchEveryTick": 0xc79720c253ae1a08,
        // Streamed world: generator v1, wanted/keep/simulated radii 6/8/4,
        // install cap 4, scan schedule, digest v20.
        "StreamedWorldReplayTests/testTwoRunsMatchEveryTick": 0xe689b61f6acdc41e,
        "WorldTests/testFixtureReplayAndGoldenDigest": 5_410_155_877_379_333_926,
    ]

    /// Phased-schedule replay trace digests (`assertPhasedReplayAgrees`): the
    /// eight replay-gate scenarios under `.phased(workers:)`, identical for
    /// workers 1, 2 and 4. The phased tests assert against this table directly,
    /// so it is the only copy of these values; after an intentional phased rule
    /// change, re-pin each value from the observed digest the failing test
    /// prints. scripts/regenerate-golden-digests.sh carries these lines through.
    static let phasedTable: [String: UInt64] = [
        "CaveRunTests/testPhasedReplayCrossSeed_256x128": 0x731004b00be68446,
        "CaveRunTests/testPhasedReplayQuick_128x64": 0x641c054cac3e05fc,
        "CaveRunTests/testPhasedReplayWithHealth": 0x667f078f3c3e4466,
        "CaveSpawnReplayTests/testPhasedReplayRep_1_128x64": 0x6a8fa83062d9899f,
        "CaveSpawnReplayTests/testPhasedReplayRep_42_128x64": 0xa3e554436830cbcb,
        "CaveSpawnReplayTests/testPhasedReplayRep_64_128x64": 0x75c48d9f8c1bef94,
        "CreatureDefensesTests/testPhasedReplayGoldenDigest": 0x888f9ca7988b81a4,
        "WorldTests/testPhasedReplayFixture": 0x106ffaa41eeb0b09,
    ]
}
