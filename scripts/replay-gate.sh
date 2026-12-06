#!/bin/sh
# scripts/replay-gate.sh <worktree-path> [--cross-check-only]
#
# CI gate for deterministic replay digests.
#
# Default mode: runs the fixed set of 8 default-tier seeded replay tests in
# Release (-c release --parallel --filter) and exits non-zero on any failure.
# Cross-check-only mode (--cross-check-only): parses
# Tests/SimulationCoreTests/GoldenDigests.swift and cross-checks its three
# absolute digest entries against the hardcoded literals in the corresponding
# test source files; exits 1 on mismatch or parse failure (fail-closed).
#
# Env override (negative test only):
#   GOLDEN_DIGEST_OVERRIDE=<path>   alternate golden table file
#                                   ("TestClass/testMethod 0x<hex>" per line)
#
set -eu

wt="${1:?usage: $0 <worktree-path> [--cross-check-only]}"
shift || true
cross_check_only=0
for arg in "$@"; do
  case "$arg" in
    --cross-check-only) cross_check_only=1 ;;
    *) echo "error: unknown argument: $arg" >&2; exit 2 ;;
  esac
done

[ -d "$wt" ] || { echo "error: worktree not found: $wt" >&2; exit 1; }

cd "$wt"

SCRATCH=".build"
GOLDEN_TABLE="Tests/SimulationCoreTests/GoldenDigests.swift"

# Exactly the 8 gated default-tier tests, anchored to avoid prefix collisions
# with slow-tier siblings (e.g. testLiveReplayRep_*_256x128).
FILTERS="
  SimulationCoreTests.CaveSpawnReplayTests/testLiveReplayRep_1_128x64
  SimulationCoreTests.CaveSpawnReplayTests/testLiveReplayRep_42_128x64
  SimulationCoreTests.CaveSpawnReplayTests/testLiveReplayRep_64_128x64
  SimulationCoreTests.CaveRunTests/testDeterministicReplayQuick_128x64
  SimulationCoreTests.CaveRunTests/testDeterministicReplayCrossSeed_256x128
  SimulationCoreTests.CaveRunTests/testDeterministicReplayWithHealth
  SimulationCoreTests.WorldTests/testFixtureReplayAndGoldenDigest
  SimulationCoreTests.CreatureDefensesTests/testDeterministicReplayGoldenDigest
"

filter_regex() {
  printf '%s' "$FILTERS" | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//' | sed '/^$/d' | tr '\n' '|' | sed 's/|$//'
}

cross_check_only() {
  local golden_file="$GOLDEN_TABLE"
  if [ -n "${GOLDEN_DIGEST_OVERRIDE:-}" ]; then
    golden_file="$GOLDEN_DIGEST_OVERRIDE"
  fi

  [ -f "$golden_file" ] || { echo "error: golden table not found: $golden_file" >&2; exit 1; }

  # Parse table entries: "TestClass/testMethod 0x<hex>" per line (override format)
  # or Swift dictionary literals (checked-in format).
  parse_table_entry() {
    local test_key="$1"
    # Try override format first: "key 0xhex"
    local val
    val=$(grep -E "^${test_key}[[:space:]]+0x[0-9a-fA-F]+" "$golden_file" 2>/dev/null | head -1 | awk '{print $2}') || true
    if [ -n "$val" ]; then
      printf '%s' "$val"
      return 0
    fi
    # Try Swift dict format: "key": 0xhex,  or "key": 123_456,
    val=$(grep -E "\"${test_key}\"[[:space:]]*:[[:space:]]*(0x[0-9a-fA-F]+|[0-9_]+)" "$golden_file" 2>/dev/null | head -1 | sed -E 's/.*:[[:space:]]*//; s/,.*//') || true
    if [ -n "$val" ]; then
      printf '%s' "$val"
      return 0
    fi
    return 1
  }

  # Extract literal from test source using per-test patterns.
  extract_literal() {
    local test_file="$1" pattern="$2"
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
    val=$(grep -oE "$pattern" "$test_file" | sed -E 's/.*([0-9_]+|0x[0-9a-fA-F]+)$/\1/')
    printf '%s' "$val"
  }

  # WorldTests: inline literal in XCTAssertEqual(first.snapshot.digest, NNN)
  world_val=$(extract_literal "Tests/SimulationCoreTests/WorldTests.swift" \
    'XCTAssertEqual\([^)]*\.snapshot\.digest,\s*[0-9_]+\)' | grep -oE '[0-9_]+') || true
  # CreatureDefenses: named constant let expectedGolden: UInt64 = 0x...
  creature_val=$(extract_literal "Tests/SimulationCoreTests/CreatureDefensesTests.swift" \
    'let expectedGolden:\s*UInt64\s*=\s*0x[0-9a-fA-F]+' | grep -oE '0x[0-9a-fA-F]+') || true
  # StreamedWorldReplayTests: named constant let expectedStreamedGolden: UInt64 = 0x...
  streamed_val=$(extract_literal "Tests/SimulationCoreTests/StreamedWorldReplayTests.swift" \
    'let expectedStreamedGolden:\s*UInt64\s*=\s*0x[0-9a-fA-F_]+' | grep -oE '0x[0-9a-fA-F_]+') || true

  table_world=$(parse_table_entry "WorldTests/testFixtureReplayAndGoldenDigest") || true
  table_creature=$(parse_table_entry "CreatureDefensesTests/testDeterministicReplayGoldenDigest") || true
  table_streamed=$(parse_table_entry "StreamedWorldReplayTests/testTwoRunsMatchEveryTick") || true

  local rc=0

  if [ -z "$table_world" ]; then
    echo "MISMATCH: WorldTests/testFixtureReplayAndGoldenDigest missing from golden table" >&2
    rc=1
  elif [ "$table_world" != "$world_val" ]; then
    echo "MISMATCH: WorldTests/testFixtureReplayAndGoldenDigest expected ${world_val} got ${table_world}" >&2
    rc=1
  else
    echo "OK: WorldTests/testFixtureReplayAndGoldenDigest digest ${world_val} matches golden table"
  fi

  if [ -z "$table_creature" ]; then
    echo "MISMATCH: CreatureDefensesTests/testDeterministicReplayGoldenDigest missing from golden table" >&2
    rc=1
  elif [ "$table_creature" != "$creature_val" ]; then
    echo "MISMATCH: CreatureDefensesTests/testDeterministicReplayGoldenDigest expected ${creature_val} got ${table_creature}" >&2
    rc=1
  else
    echo "OK: CreatureDefensesTests/testDeterministicReplayGoldenDigest digest ${creature_val} matches golden table"
  fi

  if [ -z "$table_streamed" ]; then
    echo "MISMATCH: StreamedWorldReplayTests/testTwoRunsMatchEveryTick missing from golden table" >&2
    rc=1
  elif [ "$table_streamed" != "$streamed_val" ]; then
    echo "MISMATCH: StreamedWorldReplayTests/testTwoRunsMatchEveryTick expected ${streamed_val} got ${table_streamed}" >&2
    rc=1
  else
    echo "OK: StreamedWorldReplayTests/testTwoRunsMatchEveryTick digest ${streamed_val} matches golden table"
  fi

  return "$rc"
}

if [ "$cross_check_only" -eq 1 ]; then
  cross_check_only
  exit $?
fi

# Default mode: run the 8 gated tests in Release.
regex="$(filter_regex)"
start="$(date +%s)"
swift test -c release --scratch-path "$SCRATCH" --filter "$regex"
rc=$?
elapsed="$(( $(date +%s) - start ))"
printf 'replay-gate elapsed %ss\n' "$elapsed"

if [ "$rc" -ne 0 ]; then
  echo "replay-gate: one or more of the 8 gated tests failed (exit $rc)" >&2
  exit 1
fi

echo "replay-gate: all 8 gated tests passed"
exit 0
