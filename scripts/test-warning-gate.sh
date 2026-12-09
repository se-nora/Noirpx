#!/bin/sh
# Self-test of scripts/warning-gate.py against hand-written logs. The gate
# only reads the logs of builds that already ran; this test runs no build.
set -eu

gate="$(cd "$(dirname "$0")" && pwd)/warning-gate.py"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
root="$(pwd -P)"
mkdir Tests
: > Package.swift

fail() { echo "FAIL: $*" >&2; cat out >&2; exit 1; }

{
    printf '%s/A.swift:3:9: warning: unused x [#NoUsage]\n' "$root"
    printf '\033[1m%s/A.swift:3:9: \033[0mwarning: unused x\n' "$root"
    printf '  |   `- warning: unused x\n'
    printf '%s/A.swift:8:9: warning: unused x\n' "$root"
    printf '2026-01-01 tool[1:2] warning: no metadata\n'
} > two.log
sed 's/:8:9:/:20:9:/' two.log > moved.log
grep -v ':8:9:' two.log > one.log
{ cat two.log; printf '%s/B.swift:1:1: warning: new one\n' "$root"; } > more.log

python3 "$gate" --logs two.log > out 2>&1 && fail "a missing baseline passed"
python3 "$gate" --print --logs two.log > Tests/WarningBaseline.txt
printf '1\t-\tno metadata\n2\tA.swift\tunused x\n' | cmp -s - Tests/WarningBaseline.txt \
    || { cp Tests/WarningBaseline.txt out; fail "wrong fingerprints"; }
python3 "$gate" --logs moved.log > out 2>&1 || fail "moved lines failed"
python3 "$gate" --logs more.log > out 2>&1 && fail "a new warning passed"
grep -q 'B.swift:1:1: new one' out || fail "the new warning is not named"
python3 "$gate" --update --logs more.log > out 2>&1 && fail "--update was accepted"
grep -q 'B.swift' Tests/WarningBaseline.txt && fail "--update changed the baseline"
# An incremental build does not repeat a warning whose step did not run.
python3 "$gate" --logs one.log > out 2>&1 || fail "a log omitting a baselined place failed"
grep -q 'PASS, 2 warning(s) in 1 log(s), all baselined (1 baselined not reported' out \
    || fail "wrong PASS line"
printf 'Build complete!\n' > quiet.log
python3 "$gate" --logs quiet.log > out 2>&1 || fail "a log without warnings failed"
# Linker warnings fail and are named.
printf "%s/Package.swift: P-product: ld: warning: search path '/x' not found\n" "$root" > linker.log
python3 "$gate" --logs linker.log > out 2>&1 && fail "a linker warning passed"
grep -qF "search path '/x' not found" out || fail "the linker warning is not named"
printf 'ld: warning: y\n' > ld.log
python3 "$gate" --logs ld.log > out 2>&1 && fail "a bare ld warning passed"
grep -qF -- '-:0:0: y' out || fail "the bare ld warning is not named"
# A Swift warning made an error is the build's failure, not a gate entry.
printf '%s/A.swift:1:5: error: never used\n' "$root" > error.log
python3 "$gate" --print --logs error.log > out
[ ! -s out ] || fail "a Swift error was read as a warning"
# Every log must exist and hold output.
python3 "$gate" --logs one.log absent.log > out 2>&1 && fail "a missing log passed"
grep -q 'error: build log absent.log is missing' out || fail "the missing log is not named"
: > empty.log
python3 "$gate" --logs one.log empty.log > out 2>&1 && fail "an empty log passed"
grep -q 'error: build log empty.log is empty' out || fail "the empty log is not named"
python3 "$gate" > out 2>&1 && fail "a run without --logs passed"
# The repository's AppIntents entry matches the tool's real output, whatever its pid.
mkdir -p intents/Tests
: > intents/Package.swift
cp "$(dirname "$gate")/../Tests/WarningBaseline.txt" intents/Tests/
{
    printf '2026-12-09 14:17:20.250 appintentsmetadataprocessor[81831:204089344] warning: Metadata extraction skipped, no AppIntents.framework dependency found\n'
    printf '2026-12-09 14:17:21.034 appintentsmetadataprocessor[81907:204091022] warning: Metadata extraction skipped, no AppIntents.framework dependency found\n'
} > intents/build.log
(cd intents && python3 "$gate" --logs build.log) > out 2>&1 || fail "the AppIntents warning failed"
grep -q 'PASS, 1 warning(s) in 1 log(s)' out || fail "the AppIntents lines count as more than one"
# Progress output that overwrites the end of the group link stays out.
printf '%s/D.swift:1:1: warning: unused y [#\033]8;;https://x.invalid\033\\NoUsage\033]8;;[2 / 3] D\n' \
    "$root" > cut.log
python3 "$gate" --print --logs cut.log > out
printf '1\tD.swift\tunused y\n' | cmp -s - out || fail "progress text kept in a message"
# A tool message that names a line must not depend on it.
printf 'note: warning: %s/C.swift:3:8 ignoring import\n' "$root" > tool.log
python3 "$gate" --print --logs tool.log > out
printf '1\t-\tC.swift ignoring import\n' | cmp -s - out || fail "position kept in a message"

# exits <code> <log> <what>: the gate's exit code on one log. 1 is a warning in
# the log, 3 a fault of the baseline alone.
exits() {
    rc=0
    python3 "$gate" --logs "$2" > out 2>&1 || rc=$?
    [ "$rc" -eq "$1" ] || fail "$3: exit $rc, not $1"
}
exits 1 more.log "a new warning"
mv Tests/WarningBaseline.txt kept-baseline
exits 1 two.log "warnings with no baseline anywhere"
printf 'not a baseline\n' > Tests/WarningBaseline.txt
exits 3 quiet.log "a malformed baseline and a quiet log"
exits 1 two.log "a malformed baseline and warnings"
mv kept-baseline Tests/WarningBaseline.txt

# A branch cannot add entries to the baseline it took from main.
git init -q -b main
git add Tests/WarningBaseline.txt
git -c user.name=test -c user.email=test@test.invalid commit -qm base
git checkout -q -b topic
python3 "$gate" --print --logs more.log > Tests/WarningBaseline.txt
python3 "$gate" --logs more.log > out 2>&1 && fail "a grown baseline passed"
WARNING_GATE_ALLOW_GROWTH=1 python3 "$gate" --logs more.log > out 2>&1 \
    || fail "the owner override did not work"
# A grown or malformed baseline hides no warning the fork point's lacks.
git checkout -q Tests/WarningBaseline.txt
printf '1\t-\tbranch only\n' >> Tests/WarningBaseline.txt
exits 3 two.log "a grown baseline and baselined warnings"
grep -q 'FAIL, Tests/WarningBaseline.txt has entries main does not' out \
    || fail "the growth is not named"
exits 1 more.log "a grown baseline and a new warning"
grep -q 'B.swift:1:1: new one' out || fail "the new warning is not named beside the growth"
WARNING_GATE_ALLOW_GROWTH=1 python3 "$gate" --logs two.log > out 2>&1 \
    || fail "the owner override did not accept a grown baseline"
printf 'not a baseline\n' > Tests/WarningBaseline.txt
exits 3 two.log "a malformed baseline on a branch and baselined warnings"
exits 1 more.log "a malformed baseline on a branch and a new warning"
echo "test-warning-gate: PASS"
