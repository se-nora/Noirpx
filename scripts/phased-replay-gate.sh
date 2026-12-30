#!/bin/sh
# sh scripts/phased-replay-gate.sh <worktree-path> [--tsan|--tsan-build]
#
# Gate for the phased-schedule replay verification.
#
# Default mode: runs the 8 testPhasedReplay* tests in Release
# (-c release --filter /testPhasedReplay). Each test replays one replay-gate
# scenario under .phased(workers:) for workers 1, 2 and 4 and prints one
# "phased-replay ... workers N rows R trace 0x..." line per worker count.
# Passes only if the 8 tests passed, all 24 trace lines were printed, and no
# test failed or was skipped; exits 1 otherwise (fail-closed).
# The slow-tier seed-42 test (testCrossSeed42_256x128PhasedSlow) is deliberately
# outside the filter, so the counts stay 8 tests / 24 lines.
# --tsan mode: runs the same tests plus PhasedScheduleTests,
# PhasedScheduleBoundaryTests, StreamedPregenerationTests and
# StartingRunCacheConcurrencyTests under
# ThreadSanitizer (--sanitize=thread) in the separate scratch path .build/tsan,
# so .build is not invalidated. Also requires every test of those four
# classes to pass and 0 ThreadSanitizer warnings.
# --tsan-build mode: only builds what --tsan runs, with the same options, so
# that a --tsan run after it compiles nothing. On failure it prints the errors
# and the end of its log.
#
# Env override:
#   PHASED_REPLAY_GATE_LOG=<path>   log file (default: <scratch>/phased-replay-gate[-tsan[-build]].log)
#
set -eu

wt="${1:?usage: sh scripts/phased-replay-gate.sh <worktree-path> [--tsan|--tsan-build]}"
shift || true
tsan=0
build_only=0
for arg in "$@"; do
  case "$arg" in
    --tsan) tsan=1 ;;
    --tsan-build) tsan=1; build_only=1 ;;
    *) echo "error: unknown argument: $arg" >&2; exit 2 ;;
  esac
done

[ -d "$wt" ] || { echo "error: worktree not found: $wt" >&2; exit 1; }

cd "$wt"

if [ "$tsan" -eq 1 ]; then
  SCRATCH=".build/tsan"
  filter='PhasedScheduleTests/|PhasedScheduleBoundaryTests/|StreamedPregenerationTests/|StartingRunCacheConcurrencyTests/|/testPhasedReplay'
  default_log="$SCRATCH/phased-replay-gate-tsan.log"
  [ "$build_only" -eq 0 ] || default_log="$SCRATCH/phased-replay-gate-tsan-build.log"
else
  SCRATCH=".build"
  filter='/testPhasedReplay'
  default_log="$SCRATCH/phased-replay-gate.log"
fi
log="${PHASED_REPLAY_GATE_LOG:-$default_log}"
mkdir -p "$(dirname "$log")"

if [ "$build_only" -eq 1 ]; then
  rc=0
  swift test list -c release --sanitize=thread --scratch-path "$SCRATCH" >"$log" 2>&1 || rc=$?
  if [ "$rc" -ne 0 ]; then
    grep 'error:' "$log" | head -40 || true
    echo "--- last 40 lines of $log ---"
    tail -n 40 "$log"
    echo "phased-replay-gate: tsan build FAILED, swift test list exited $rc (log: $log)" >&2
    exit 1
  fi
  echo "phased-replay-gate: tsan build done (log: $log)"
  exit 0
fi

start="$(date +%s)"
set +e
if [ "$tsan" -eq 1 ]; then
  swift test -c release --sanitize=thread --scratch-path "$SCRATCH" --filter "$filter" >"$log" 2>&1
else
  swift test -c release --scratch-path "$SCRATCH" --filter "$filter" >"$log" 2>&1
fi
rc=$?
set -e
elapsed="$(( $(date +%s) - start ))"

failed=""
note_failure() {
  echo "phased-replay-gate: check failed: $1" >&2
  failed="yes"
}

[ "$rc" -eq 0 ] || note_failure "swift test exited $rc"

passed_replay=$(grep -oE "Test Case '-\[SimulationCoreTests\.[A-Za-z]+ testPhasedReplay[A-Za-z0-9_]+\]' passed" "$log" | wc -l | tr -d ' ')
[ "$passed_replay" = 8 ] || note_failure "expected 8 passed testPhasedReplay tests, found $passed_replay"

trace_lines=$(grep -oE 'phased-replay [A-Za-z]+Tests/testPhasedReplay[A-Za-z0-9_]+ workers [124] rows [0-9]+ trace 0x[0-9a-f]{16}' "$log" | wc -l | tr -d ' ')
[ "$trace_lines" = 24 ] || note_failure "expected 24 phased-replay trace lines, found $trace_lines"

bad_cases=$(grep -cE "' (failed|skipped)" "$log" || true)
[ "$bad_cases" = 0 ] || note_failure "$bad_cases test cases failed or were skipped"

if [ "$tsan" -eq 1 ]; then
  for class in PhasedScheduleTests PhasedScheduleBoundaryTests StreamedPregenerationTests StartingRunCacheConcurrencyTests; do
    expected=$(grep -c '^    func test' "Tests/SimulationCoreTests/$class.swift" || true)
    passed=$(grep -oE "Test Case '-\[SimulationCoreTests\.$class test[A-Za-z0-9_]+\]' passed" "$log" | wc -l | tr -d ' ')
    if [ "$expected" = 0 ] || [ "$passed" != "$expected" ]; then
      note_failure "$class: expected $expected passed tests (source func count), found $passed"
    fi
  done
  warnings=$(grep -cE 'WARNING: ThreadSanitizer' "$log" || true)
  [ "$warnings" = 0 ] || note_failure "$warnings ThreadSanitizer warnings"
fi

printf 'phased-replay-gate elapsed %ss\n' "$elapsed"

if [ -n "$failed" ]; then
  grep -nE "' failed|WARNING: ThreadSanitizer" "$log" | head -40 || true
  echo "phased-replay-gate: FAILED (log: $log)" >&2
  exit 1
fi

if [ "$tsan" -eq 1 ]; then
  echo "phased-replay-gate: tsan: 8 replay tests, 24 trace lines, PhasedSchedule, StreamedPregeneration and StartingRunCacheConcurrency suites passed, 0 ThreadSanitizer warnings (log: $log)"
else
  echo "phased-replay-gate: 8 replay tests passed, 24 trace lines (log: $log)"
fi
exit 0
