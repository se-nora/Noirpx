#!/bin/sh
# Self-test for the instructions commands of scripts/measure-audio-sink-cost.py:
# runs them against a fake benchmark (measure-audio-sink-cost-fake-benchmark.py)
# and checks that a resolved run is summarised per scene (resolved, anomalous,
# optimize), that unresolved, too-few-pairs and zero-cost runs exit 3, that a
# zero, missing, non-digit, signed or non-ASCII-digit INSTRUCTIONS, a changed
# digest and a failing benchmark exit 1 without a ledger row, that four-worker
# resolution decides the exit code while one-worker rows never do, that a ledger
# row with a zero or non-numeric instruction value, a malformed ledger row and an
# empty directory are refused without a traceback, and that `instructions-pair` never touches the load gate, the
# priority read or a sleep.
#
# usage: scripts/test-measure-audio-sink-cost.sh
set -eu

here="$(cd "$(dirname "$0")" && pwd)"
tool="$here/measure-audio-sink-cost.py"
work="$(mktemp -d "${TMPDIR:-/tmp}/measure-audio-sink-cost-selftest.XXXXXX")"
trap 'rm -rf "$work"' EXIT

fail() {
    echo "FAIL: $1" >&2
    [ ! -f "$work/err" ] || cat "$work/err" >&2
    exit 1
}

# make_wrapper <case> [mode]: $work/<case>/benchmark runs the fake in that mode
# (default: the case name) and keeps its call log in $work/<case>/state.
make_wrapper() {
    mkdir -p "$work/$1"
    printf '#!/bin/sh\nFAKE_MODE="%s" FAKE_STATE="%s" exec python3 "%s" "$@"\n' \
        "${2:-$1}" "$work/$1/state" "$here/measure-audio-sink-cost-fake-benchmark.py" > "$work/$1/benchmark"
    chmod +x "$work/$1/benchmark"
}

# pair_case <mode> <expected exit> <expected stderr text>: one pair in a fresh --out.
pair_case() {
    make_wrapper "$1"
    rc=0
    python3 "$tool" instructions-pair --out "$work/$1/out" --binary "$work/$1/benchmark" \
        >"$work/stdout" 2>"$work/err" || rc=$?
    [ "$rc" -eq "$2" ] || fail "$1: exit $rc, expected $2"
    grep -qF -- "error:" "$work/err" || fail "$1: stderr lacks 'error:'"
    grep -qF -- "$3" "$work/err" || fail "$1: stderr lacks '$3'"
    [ ! -s "$work/$1/out/instructions-ledger.tsv" ] || fail "$1: a row was recorded"
    echo "ok: $1"
}

# summary_case <mode> <pairs> <expected exit> <expected stdout text>
summary_case() {
    make_wrapper "$1"
    n=0
    while [ "$n" -lt "$2" ]; do
        python3 "$tool" instructions-pair --out "$work/$1/out" --binary "$work/$1/benchmark" \
            >"$work/stdout" 2>"$work/err" || fail "$1: pair $((n + 1)) failed"
        n=$((n + 1))
    done
    rc=0
    python3 "$tool" instructions-summary --out "$work/$1/out" >"$work/summary" 2>"$work/err" || rc=$?
    [ "$rc" -eq "$3" ] || fail "$1: summary exit $rc, expected $3"
    grep -qF -- "$4" "$work/summary" || fail "$1: summary lacks '$4'"
    echo "ok: $1"
}

summary_case resolved 3 0 "RESULT workers=4 resolved=3/3 optimize=water_oil_pool anomalous=fire_oil_burn"
printf 'plain\nsink\nsink\nplain\nplain\nsink\n' > "$work/expected-log"
cmp -s "$work/expected-log" "$work/resolved/state/invocations.log" || fail "resolved: invocations.log is not plain sink sink plain plain sink"
grep -qF '## 4 workers (required)' "$work/summary" || fail "resolved: no 4-workers heading"
grep -qF '## 1 worker (supplementary)' "$work/summary" || fail "resolved: no 1-worker heading"
grep -F '| sand_avalanche |' "$work/summary" | grep -qF 'resolved | no |' || fail "resolved: sand is not resolved, no optimize"
grep -F '| water_oil_pool |' "$work/summary" | grep -qF 'resolved | yes |' || fail "resolved: water is not resolved, optimize"
grep -F '| fire_oil_burn |' "$work/summary" | grep -qF 'resolved, anomalous' || fail "resolved: fire is not anomalous"
grep -qF 'RESULT workers=4 resolved=3/3' "$work/summary" || fail "resolved: no RESULT line"
[ "$(tail -n 1 "$work/summary" | cut -c1-8)" = "RESULT w" ] || fail "resolved: RESULT is not the last line"

summary_case zero-cost 3 3 "unresolved (spread)"
summary_case unresolved 3 3 "unresolved (spread)"
summary_case two-pairs 2 3 "unresolved (pairs 2 < 3)"
summary_case four-only 3 0 "RESULT workers=4 resolved=3/3"
summary_case one-only 3 3 "RESULT workers=4 resolved=0/3"

pair_case zero-instructions 1 "INSTRUCTIONS=0"
pair_case missing-instructions 1 "has no INSTRUCTIONS"
pair_case nondigit-instructions 1 "is not a whole number"
pair_case signed-instructions 1 "is not a whole number"
pair_case nonascii-instructions 1 "is not a whole number"
pair_case digest-differs 1 "SINK_CHANGED_DIGEST"
pair_case fails 1 "exited 1"
grep -qF "proc_pid_rusage reported 0" "$work/err" || fail "fails: stderr lacks the benchmark's message"

# The pair command must not read the load, the priority or sleep.
make_wrapper no-load-gate resolved
rc=0
python3 - "$tool" "$work/no-load-gate/out" "$work/no-load-gate/benchmark" >"$work/stdout" 2>"$work/err" <<'EOF' || rc=$?
import importlib.util
import sys
import types

tool, out, binary = sys.argv[1:]
spec = importlib.util.spec_from_file_location("measure_audio_sink_cost", tool)
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)


def forbidden(*arguments, **keywords):
    raise AssertionError("the instructions pair touched the load gate")


module.load_triple = forbidden
module.wait_for_quiet_machine = forbidden
module.own_priority = forbidden
module.time = types.SimpleNamespace(sleep=forbidden, monotonic=forbidden)
sys.exit(module.main(["instructions-pair", "--out", out, "--binary", binary]))
EOF
[ "$rc" -eq 0 ] || fail "no-load-gate: exit $rc, expected 0"
[ ! -e "$work/no-load-gate/out/load-samples.tsv" ] || fail "no-load-gate: load-samples.tsv was written"
[ -s "$work/no-load-gate/out/instructions-ledger.tsv" ] || fail "no-load-gate: no row recorded"
echo "ok: no-load-gate"

# A malformed ledger row is refused.
mkdir -p "$work/malformed-ledger"
printf 'PAIR\t1\tplain-sink\t0\n' > "$work/malformed-ledger/instructions-ledger.tsv"
rc=0
python3 "$tool" instructions-summary --out "$work/malformed-ledger" >"$work/stdout" 2>"$work/err" || rc=$?
[ "$rc" -eq 1 ] || fail "malformed-ledger: exit $rc, expected 1"
grep -qF "malformed" "$work/err" || fail "malformed-ledger: stderr lacks 'malformed'"
echo "ok: malformed-ledger"

# ledger_case <case> <value>: a recorded ledger whose first plain instruction
# column of the first row is replaced by <value> must end in `error:` and exit 1,
# never a traceback.
ledger_case() {
    make_wrapper "$1" resolved
    python3 "$tool" instructions-pair --out "$work/$1/out" --binary "$work/$1/benchmark" \
        >"$work/stdout" 2>"$work/err" || fail "$1: pair failed"
    python3 -c '
import sys

path, value = sys.argv[1:]
with open(path) as handle:
    columns = handle.read().rstrip("\n").split("\t")
columns[3] = value
with open(path, "w") as handle:
    handle.write("\t".join(columns) + "\n")
' "$work/$1/out/instructions-ledger.tsv" "$2"
    rc=0
    python3 "$tool" instructions-summary --out "$work/$1/out" >"$work/stdout" 2>"$work/err" || rc=$?
    [ "$rc" -eq 1 ] || fail "$1: exit $rc, expected 1"
    grep -qF -- "error:" "$work/err" || fail "$1: stderr lacks 'error:'"
    grep -qF -- "plain_instructions_sand_avalanche_w4" "$work/err" || fail "$1: stderr does not name the column"
    ! grep -qF "Traceback" "$work/err" "$work/stdout" || fail "$1: a traceback was printed"
    echo "ok: $1"
}

ledger_case ledger-zero-instructions 0
ledger_case ledger-non-numeric-instructions abc

mkdir -p "$work/empty"
rc=0
python3 "$tool" instructions-summary --out "$work/empty" >"$work/stdout" 2>"$work/err" || rc=$?
[ "$rc" -eq 1 ] || fail "empty: exit $rc, expected 1"
grep -qF "no PAIR rows" "$work/err" || fail "empty: stderr lacks 'no PAIR rows'"
echo "ok: empty"

echo "measure-audio-sink-cost self-test passed"
