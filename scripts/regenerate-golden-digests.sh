#!/bin/sh
# scripts/regenerate-golden-digests.sh <worktree-path>
#
# Regenerates Tests/SimulationCoreTests/GoldenDigests.swift from the absolute
# digest literals embedded in the five replay test source files:
#
#   WorldTests/testFixtureReplayAndGoldenDigest   -> inline literal in
#                                                     XCTAssertEqual(first.snapshot.digest, NNN)
#   CreatureDefensesTests/testDeterministicReplayGoldenDigest -> named constant
#                                                    let expectedGolden: UInt64 = 0x...
#   StreamedWorldReplayTests/testTwoRunsMatchEveryTick -> named constant
#                                                    let expectedStreamedGolden: UInt64 = 0x...
#   StreamedWorldPriorityReplayTests/testPriorityTwoRunsMatchEveryTick -> named constant
#                                                    let expectedPriorityGolden: UInt64 = 0x...
#   StreamedRunReplayTests/testTwoRunsMatchFinalState -> named constant
#                                                    let expectedStreamedRunGolden: UInt64 = 0x...
# phasedTable lines are copied verbatim from the current $OUT (exactly 9, else exit 1).
#
# Re-running with no source change produces a byte-identical file
# (sorted keys, no timestamps, deterministic formatting).
#
set -eu

wt="${1:?usage: $0 <worktree-path>}"
[ -d "$wt" ] || { echo "error: worktree not found: $wt" >&2; exit 1; }

cd "$wt"

OUT="Tests/SimulationCoreTests/GoldenDigests.swift"
TMP="$OUT.tmp.$$"
trap 'rm -f "$TMP"' EXIT

extract_literal() {
  local test_file="$1" pattern="$2" capture="$3"
  local count val
  count=$(grep -cE "$pattern" "$test_file" 2>/dev/null || true)
  if [ "$count" -eq 0 ]; then
    echo "error: extraction pattern matched 0 occurrences in $test_file" >&2
    return 1
  fi
  if [ "$count" -gt 1 ]; then
    echo "error: extraction pattern matched $count occurrences in $test_file (expected exactly 1)" >&2
    return 1
  fi
  val=$(grep -oE "$pattern" "$test_file" | grep -oE "$capture" || true)
  if [ -z "$val" ]; then
    echo "error: empty literal in $test_file" >&2
    return 1
  fi
  printf '%s' "$val"
}

world_val=$(extract_literal "Tests/SimulationCoreTests/WorldTests.swift" \
  'XCTAssertEqual\([^)]*\.snapshot\.digest,\s*[0-9_]+\)' '[0-9_]+') || exit 1
creature_val=$(extract_literal "Tests/SimulationCoreTests/CreatureDefensesTests.swift" \
  'let expectedGolden:\s*UInt64\s*=\s*0x[0-9a-fA-F]+' '0x[0-9a-fA-F]+') || exit 1
streamed_val=$(extract_literal "Tests/SimulationCoreTests/StreamedWorldReplayTests.swift" \
  'let expectedStreamedGolden:\s*UInt64\s*=\s*0x[0-9a-fA-F_]+' '0x[0-9a-fA-F_]+') || exit 1
priority_val=$(extract_literal "Tests/SimulationCoreTests/StreamedWorldPriorityReplayTests.swift" \
  'let expectedPriorityGolden:\s*UInt64\s*=\s*0x[0-9a-fA-F_]+' '0x[0-9a-fA-F_]+') || exit 1
run_val=$(extract_literal "Tests/SimulationCoreTests/StreamedRunReplayTests.swift" \
  'let expectedStreamedRunGolden:\s*UInt64\s*=\s*0x[0-9a-fA-F_]+' '0x[0-9a-fA-F_]+') || exit 1

PHASED_PATTERN='^        "[A-Za-z]+Tests/test[A-Za-z0-9_]*[Pp]hased[A-Za-z0-9_]*": 0x[0-9a-f]{16},$'
[ -f "$OUT" ] || { echo "error: $OUT not found; phasedTable lines are carried from it" >&2; exit 1; }
phased_count=$(grep -cE "$PHASED_PATTERN" "$OUT" || true)
[ "$phased_count" = 9 ] || { echo "error: expected exactly 9 phasedTable lines in $OUT, found ${phased_count:-0}" >&2; exit 1; }

cat > "$TMP" <<EOF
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
        "CreatureDefensesTests/testDeterministicReplayGoldenDigest": $creature_val,
        // Streamed run: state digest (snapshot + health + outcome + used sanctuaries + creature population + debris state), 100,000 HP script, terrain version 3 (band blend zones), load/keep gaps 4/5, priority cap 8, simulated radius 4, focus clamped for a 509 x 509 view through GamePresentation StreamedRunCamera (FixtureViewport + ViewportTracker critical/high bands), phased schedule, workers-independent, digest v23.
        "StreamedRunReplayTests/testTwoRunsMatchFinalState": $run_val,
        // Priority-driven streamed world: terrain version 3, load/keep gaps 4/5, priority cap 8, simulated radius 4, view 509 × 286 through GamePresentation FixtureViewport + ViewportTracker (tracker band drift changes it: see testTrackerBandsMatchPriorityGaps), phased schedule, workers-independent, digest v23.
        "StreamedWorldPriorityReplayTests/testPriorityTwoRunsMatchEveryTick": $priority_val,
        // Streamed world: terrain version 3, wanted/keep/simulated radii 6/8/4,
        // install cap 4, phased schedule, workers-independent, digest v23.
        "StreamedWorldReplayTests/testTwoRunsMatchEveryTick": $streamed_val,
        "WorldTests/testFixtureReplayAndGoldenDigest": $world_val,
    ]
EOF

cat >> "$TMP" <<'EOF'

    /// Phased-schedule replay trace digests (`assertPhasedReplayAgrees`): the
    /// nine phased scenarios under `.phased(workers:)`, identical for
    /// workers 1, 2 and 4. Eight are replay-gate scenarios (default tier); one
    /// is slow-tier. The phased tests assert against this table directly,
    /// so it is the only copy of these values; after an intentional phased rule
    /// change, re-pin each value from the observed digest the failing test
    /// prints. scripts/regenerate-golden-digests.sh carries these lines through.
    static let phasedTable: [String: UInt64] = [
EOF
grep -E "$PHASED_PATTERN" "$OUT" | LC_ALL=C sort >> "$TMP"
cat >> "$TMP" <<'EOF'
    ]
}
EOF

# Atomic replace
mv "$TMP" "$OUT"
echo "Regenerated $OUT"
echo "  CreatureDefensesTests/testDeterministicReplayGoldenDigest = $creature_val"
echo "  StreamedRunReplayTests/testTwoRunsMatchFinalState = $run_val"
echo "  StreamedWorldPriorityReplayTests/testPriorityTwoRunsMatchEveryTick = $priority_val"
echo "  StreamedWorldReplayTests/testTwoRunsMatchEveryTick = $streamed_val"
echo "  WorldTests/testFixtureReplayAndGoldenDigest = $world_val"
echo "  phasedTable: $phased_count lines carried through"
