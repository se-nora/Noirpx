#!/bin/sh
# Self-test of scripts/warning-gate.py against hand-written logs (no build).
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
python3 "$gate" --update --logs more.log > out 2>&1 && fail "--update accepted a new warning"
grep -q 'B.swift' Tests/WarningBaseline.txt && fail "--update added an entry"
python3 "$gate" --logs one.log > out 2>&1 && fail "a stale baseline passed"
python3 "$gate" --update --logs one.log > out 2>&1 || fail "--update did not lower"
python3 "$gate" --logs one.log > out 2>&1 || fail "lowered baseline failed"
python3 "$gate" --logs two.log > out 2>&1 && fail "a fixed warning came back unnoticed"
# Progress output that overwrites the end of the group link stays out.
printf '%s/D.swift:1:1: warning: unused y [#\033]8;;https://x.invalid\033\\NoUsage\033]8;;[2 / 3] D\n' \
    "$root" > cut.log
python3 "$gate" --print --logs cut.log > out
printf '1\tD.swift\tunused y\n' | cmp -s - out || fail "progress text kept in a message"
# A tool message that names a line must not depend on it.
printf 'note: warning: %s/C.swift:3:8 ignoring import\n' "$root" > tool.log
python3 "$gate" --print --logs tool.log > out
printf '1\t-\tC.swift ignoring import\n' | cmp -s - out || fail "position kept in a message"

# A branch cannot add entries to the baseline it took from main.
git init -q -b main
git add Tests/WarningBaseline.txt
git -c user.name=test -c user.email=test@test.invalid commit -qm base
git checkout -q -b topic
python3 "$gate" --print --logs more.log > Tests/WarningBaseline.txt
python3 "$gate" --logs more.log > out 2>&1 && fail "a grown baseline passed"
WARNING_GATE_ALLOW_GROWTH=1 python3 "$gate" --logs more.log > out 2>&1 \
    || fail "the owner override did not work"
echo "test-warning-gate: PASS"
