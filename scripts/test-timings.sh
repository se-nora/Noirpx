#!/bin/sh
# scripts/test-timings.sh
# Runs the unit tests through scripts/run-unit-tests.py (Release) and prints a
# per-test timing table, slowest first, plus total wall time.
# Usage: ./scripts/test-timings.sh [--slow] [--scratch-path DIR]
#
# Each time is the test's own wall time inside its batch process, measured
# while the other batches run on the remaining cores, so load inflates it; the
# ranking is the useful part. `swift test --parallel --xunit-output` is not
# used: it reports the time of each output batch, not of each test.

set -eu

SLOW=0
SCRATCH=".build"
while [ $# -gt 0 ]; do
    case "$1" in
        --slow) SLOW=1; shift ;;
        --scratch-path) SCRATCH="${2:?--scratch-path needs a directory}"; shift 2 ;;
        *) echo "Unknown arg: $1" >&2; exit 1 ;;
    esac
done

REPORT="${TMPDIR:-/tmp}/noirpx-timings.$$.tsv"
trap 'rm -f "$REPORT"' EXIT

echo "=== Running scripts/run-unit-tests.py -c release (slow=$SLOW) ==="
START=$(date +%s)
STATUS=0
if [ $SLOW -eq 1 ]; then
    NOIRPX_SLOW_TESTS=1 python3 scripts/run-unit-tests.py -c release \
        --scratch-path "$SCRATCH" --report "$REPORT" || STATUS=$?
else
    python3 scripts/run-unit-tests.py -c release \
        --scratch-path "$SCRATCH" --report "$REPORT" || STATUS=$?
fi
ELAPSED=$(( $(date +%s) - START ))

if [ ! -s "$REPORT" ]; then
    echo "ERROR: the runner wrote no per-test report" >&2
    [ "$STATUS" -ne 0 ] || STATUS=1
    exit "$STATUS"
fi

echo
echo "=== Per-test timing table (descending) ==="
awk -F '\t' '{ printf "%8.3f  %-9s %s\n", $1, $2, $3 }' "$REPORT"
echo
echo "Total wall time: ${ELAPSED}s"

exit "$STATUS"
