#!/bin/sh
# Self-test for scripts/footprint-run.py: runs it against a fake headless app
# (footprint-run-fake-app.py) and checks that a good run writes its samples and
# summary, that each bad `state` reply fails with its message, that a hung app,
# a refused route, a signal and the safety ceiling fail the run, that a used
# --out is refused, that bad arguments exit 64, and that no case leaves the app
# running.
#
# usage: scripts/test-footprint-run.sh
set -eu

here="$(cd "$(dirname "$0")" && pwd)"
work="$(mktemp -d "${TMPDIR:-/tmp}/footprint-run-selftest.XXXXXX")"
trap 'rm -rf "$work"' EXIT
fake="$work/fake-app"
printf '#!/bin/sh\nexec python3 "%s" "$@"\n' "$here/footprint-run-fake-app.py" > "$fake"
chmod +x "$fake"

fail() {
    echo "FAIL: $1" >&2
    [ ! -f "$work/err" ] || cat "$work/err" >&2
    exit 1
}

# check_gone <case> <out>
check_gone() {
    pid="$(cat "$2/fake.pid")" || fail "$1: the fake app never started"
    [ -z "$(ps -o pid= -p "$pid")" ] || fail "$1: pid $pid is still running"
}

# run_case <mode> <expected exit> <expected stderr text> [more arguments]
run_case() {
    mode="$1"
    expected="$2"
    text="$3"
    shift 3
    out="$work/$mode"
    rc=0
    FAKE_MODE="$mode" python3 "$here/footprint-run.py" cave-run --out "$out" --app "$fake" \
        --seconds 3 --interval 1 "$@" >"$work/stdout" 2>"$work/err" || rc=$?
    [ "$rc" -eq "$expected" ] || fail "$mode: exit $rc, expected $expected"
    [ -z "$text" ] || grep -qF -- "$text" "$work/err" || fail "$mode: stderr lacks '$text'"
    check_gone "$mode" "$out"
    echo "ok: $mode"
}

# signal_case <signal name> <number>: the signal arrives after the first sample.
signal_case() {
    out="$work/signal-$1"
    FAKE_MODE=good python3 "$here/footprint-run.py" cave-run --out "$out" --app "$fake" \
        --seconds 20 --interval 1 >"$work/stdout" 2>"$work/err" &
    runner=$!
    tries=0
    while [ ! -s "$out/footprint.jsonl" ]; do
        tries=$((tries + 1))
        if [ "$tries" -gt 300 ]; then
            kill "$runner"
            fail "SIG$1: no sample within 30 s"
        fi
        sleep 0.1
    done
    kill -"$1" "$runner"
    rc=0
    wait "$runner" || rc=$?
    [ "$rc" -eq 1 ] || fail "SIG$1: exit $rc, expected 1"
    grep -qF -- "interrupted by signal $2" "$work/err" || fail "SIG$1: stderr lacks the signal"
    check_gone "SIG$1" "$out"
    echo "ok: SIG$1 while measuring"
}

run_case good 0 ""
[ "$(wc -l < "$work/good/footprint.jsonl")" -ge 3 ] || fail "good: fewer than 3 samples"
head -n 1 "$work/good/footprint.jsonl" | grep -qF '"label": "start"' || fail "good: the first sample is not start"
tail -n 1 "$work/good/footprint.jsonl" | grep -qF '"label": "end"' || fail "good: the last sample is not end"
[ "$(wc -l < "$work/stdout")" -eq 1 ] || fail "good: stdout is not one line"
grep -qF '"materialTag": "selectMaterial:3"' "$work/good/footprint-summary.json" || fail "good: summary lacks the material"
grep -qF '"underLimit": true' "$work/good/footprint-summary.json" || fail "good: summary lacks underLimit"

run_case zero 1 "sample 1 (start): footprintBytes is 0"
run_case missing-peak 1 "sample 1 (start): footprintPeakBytes is None"
run_case title-after-2 1 "sample 3 (sample): screen is 'title'"
run_case tick-stall 1 "sample 2 (sample): tick 60 did not advance"
run_case seed-change 1 "sample 2 (sample): seed is '43'"
run_case sand-after-paint 0 ""
grep -qF '"materialTag": "selectMaterial:2"' "$work/sand-after-paint/footprint-summary.json" || fail "sand-after-paint: summary lacks sand"
run_case no-material 1 "no water or sand discovered"
run_case route-fail 1 "failed: no such tag"
run_case ceiling 1 "sample 2 (sample): run stopped above the safety ceiling of 500000001 bytes: footprintBytes is 500000002" \
    --ceiling-bytes 500000001
[ "$(wc -l < "$work/ceiling/footprint.jsonl")" -eq 2 ] || fail "ceiling: the last sample is not in footprint.jsonl"

# A hung app must not hang the script: the request and then `quit` time out.
export NOIRPX_HEADLESS_QUIT_TIMEOUT=1
began="$(date +%s)"
run_case hang-after-2 1 '`state`: timed out' --request-timeout 2
# Without the `quit` timeout this takes over 60 s (until the fake gives up).
[ "$(($(date +%s) - began))" -lt 55 ] || fail "hang-after-2: took 55 s or more"
grep -qF "quit not delivered" "$work/err" || fail "hang-after-2: quit did not time out"
unset NOIRPX_HEADLESS_QUIT_TIMEOUT

# Nor may a route command that gets no reply while `goto` runs.
began="$(date +%s)"
run_case hang-route 1 "goto cave-run did not finish within 10 s" --goto-timeout 10
# Without the `goto` timeout this takes over 60 s.
[ "$(($(date +%s) - began))" -lt 55 ] || fail "hang-route: took 55 s or more"

signal_case TERM 15
signal_case INT 2

mkdir "$work/used"
: > "$work/used/trace.jsonl"
rc=0
FAKE_MODE=good python3 "$here/footprint-run.py" cave-run --out "$work/used" --app "$fake" 2>"$work/err" || rc=$?
[ "$rc" -eq 1 ] || fail "used --out: exit $rc, expected 1"
grep -qF "already holds a run" "$work/err" || fail "used --out: stderr lacks the refusal"
[ "$(ls "$work/used")" = "trace.jsonl" ] || fail "used --out: started a run"
echo "ok: used --out is refused"

for arguments in "title-run" "cave-run --interval 0" "cave-run --interval 31"; do
    rc=0
    # The words of one case are separate arguments.
    python3 "$here/footprint-run.py" $arguments --out "$work/usage" --app "$fake" 2>"$work/err" || rc=$?
    [ "$rc" -eq 64 ] || fail "$arguments: exit $rc, expected 64"
    [ ! -e "$work/usage" ] || fail "$arguments: started a run"
    echo "ok: $arguments exits 64"
done

echo "footprint-run self-test passed"
