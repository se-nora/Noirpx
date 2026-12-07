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
import Foundation

internal struct GoldenDigests {
    static let table: [String: UInt64] = [
        "CreatureDefensesTests/testDeterministicReplayGoldenDigest": 0x2e197167ec5bd37c,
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
}
