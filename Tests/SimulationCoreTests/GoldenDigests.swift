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
        "CreatureDefensesTests/testDeterministicReplayGoldenDigest": 0x26207239be62398a,
        // Streamed run: state digest (snapshot + health + outcome + used sanctuaries + creature population + debris state), 100,000 HP script, terrain version 8, load/keep gaps 4/5, priority cap 8, simulated radius 4, focus clamped for a 427 x 427 view through GamePresentation StreamedRunCamera (FixtureViewport + ViewportTracker critical/high bands), phased schedule, workers-independent, digest v24.
        "StreamedRunReplayTests/testTwoRunsMatchFinalState": 0xbc0b177eeb97c368,
        // Priority-driven streamed world: terrain version 8, load/keep gaps 4/5, priority cap 8, simulated radius 4, view 427 × 240 through GamePresentation FixtureViewport + ViewportTracker (tracker band drift changes it: see testTrackerBandsMatchPriorityGaps), phased schedule, workers-independent, digest v24.
        "StreamedWorldPriorityReplayTests/testPriorityTwoRunsMatchEveryTick": 0x1c31fd5caae099bf,
        // Streamed world: terrain version 8, wanted/keep/simulated radii 6/8/4,
        // install cap 4, phased schedule, workers-independent, digest v24.
        "StreamedWorldReplayTests/testTwoRunsMatchEveryTick": 0xe6c113b613d40381,
        "WorldTests/testFixtureReplayAndGoldenDigest": 10_974_040_555_745_620_570,
    ]

    /// Phased-schedule replay trace digests (`assertPhasedReplayAgrees`): the
    /// nine phased scenarios under `.phased(workers:)`, identical for
    /// workers 1, 2 and 4. Eight are replay-gate scenarios (default tier); one
    /// is slow-tier. The phased tests assert against this table directly,
    /// so it is the only copy of these values; after an intentional phased rule
    /// change, re-pin each value from the observed digest the failing test
    /// prints. scripts/regenerate-golden-digests.sh carries these lines through.
    static let phasedTable: [String: UInt64] = [
        "CaveRunTests/testCrossSeed42_256x128PhasedSlow": 0x5bbbdcf6e2d4acfa,
        "CaveRunTests/testPhasedReplayCrossSeed_256x128": 0xe5819d52deb898de,
        "CaveRunTests/testPhasedReplayQuick_128x64": 0x20efa3e6c4127c04,
        "CaveRunTests/testPhasedReplayWithHealth": 0x2be54d78eff42aae,
        "CaveSpawnReplayTests/testPhasedReplayRep_1_128x64": 0x1fae9492cb30251b,
        "CaveSpawnReplayTests/testPhasedReplayRep_42_128x64": 0x63000cc64a112c88,
        "CaveSpawnReplayTests/testPhasedReplayRep_64_128x64": 0xe1adc3ebcb2b1388,
        "CreatureDefensesTests/testPhasedReplayGoldenDigest": 0x4dd6f42ef138280b,
        "WorldTests/testPhasedReplayFixture": 0x8bb7ca5e6b9bb111,
    ]
}
