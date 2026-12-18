#!/bin/sh
# Self-test of scripts/legacy-input-check.sh on a small fixture repository: the
# clean fixture passes, a new unlisted file or a raised count fails naming the
# file, a lowered count or a vanished file passes with a note, lowercase and
# partial identifiers do not match, a missing baseline fails closed, and
# `--print` reproduces the baseline and resolves a relative BASELINE against the
# caller's directory.
#
# usage: sh scripts/test-legacy-input-check.sh
set -eu

here="$(cd "$(dirname "$0")" && pwd)"
work="$(mktemp -d "${TMPDIR:-/tmp}/legacy-input-selftest.XXXXXX")"
trap 'rm -rf "$work"' EXIT
trap 'exit 1' INT TERM
failures=0

fresh() {
    rm -rf "$work/repo"
    mkdir -p "$work/repo/Sources/A" "$work/repo/Tests/T"
    printf 'let a = HeldInput()\n' > "$work/repo/Sources/A/One.swift"
    printf 'let c = GameplayControls()\nlet d = GameplayControl.left\n' \
        > "$work/repo/Tests/T/TwoTests.swift"
    printf 'Sources/A/One.swift\t1\nTests/T/TwoTests.swift\t2\n' \
        > "$work/repo/Tests/LegacyInputBaseline.txt"
}

# expect <label> <want-rc> [substring the output must contain]
expect() {
    label="$1"; want="$2"; needle="${3:-}"
    out="$work/out.txt"
    rc=0
    sh "$here/legacy-input-check.sh" "$work/repo" > "$out" 2>&1 || rc=$?
    if [ "$rc" -ne "$want" ]; then
        echo "FAIL $label: expected exit $want, got $rc"; cat "$out"
        failures=$((failures + 1)); return
    fi
    if [ -n "$needle" ] && ! grep -q -F -- "$needle" "$out"; then
        echo "FAIL $label: output lacks '$needle'"; cat "$out"
        failures=$((failures + 1)); return
    fi
    echo "ok   $label"
}

fresh
expect "clean fixture passes" 0 "=== legacy-input: PASS ==="

fresh
mkdir "$work/repo/AppleHost"
printf 'var h: HeldInput?\n' > "$work/repo/AppleHost/New.swift"
expect "new unlisted file fails" 1 "AppleHost/New.swift"

fresh
printf 'let s = ShimInputAdapter(bindings: b)\n' >> "$work/repo/Sources/A/One.swift"
expect "raised count fails" 1 "Sources/A/One.swift has 2"

fresh
printf 'let c = GameplayControls()\n' > "$work/repo/Tests/T/TwoTests.swift"
expect "lowered count passes with a note" 0 "can be lowered"

fresh
rm "$work/repo/Tests/T/TwoTests.swift"
expect "vanished file passes with a note" 0 "Tests/T/TwoTests.swift has no legacy input line"

fresh
printf 'var heldInput = 0\nfunc releaseHeldInput() {}\nlet gameplayControls = 1\nstruct MyGameplayInput {}\nlet x: [HeldInputs] = []\n' \
    > "$work/repo/Sources/A/Lower.swift"
expect "lowercase and partial identifiers do not match" 0

fresh
printf '// HeldInput is legacy\n' > "$work/repo/Sources/A/Comment.swift"
expect "a comment naming a legacy type counts" 1 "Sources/A/Comment.swift has 1"

fresh
rm "$work/repo/Tests/LegacyInputBaseline.txt"
expect "missing baseline fails closed" 2 "missing"

fresh
printf 'Sources/A/One.swift\t1\nSources/A/One.swift\t1\nTests/T/TwoTests.swift\t2\n' \
    > "$work/repo/Tests/LegacyInputBaseline.txt"
expect "duplicate baseline path fails closed" 2 "Tests/LegacyInputBaseline.txt:2"

fresh
printf 'Sources/A/One.swift\t0\nTests/T/TwoTests.swift\t2\n' \
    > "$work/repo/Tests/LegacyInputBaseline.txt"
expect "zero count in the baseline fails closed" 2 "Tests/LegacyInputBaseline.txt:1"

fresh
rc=0
sh "$here/legacy-input-check.sh" --print "$work/repo" > "$work/printed.txt" 2>&1 || rc=$?
if [ "$rc" -ne 0 ] || ! cmp -s "$work/printed.txt" "$work/repo/Tests/LegacyInputBaseline.txt"; then
    echo "FAIL --print round trip: exit $rc, output differs from the baseline"
    cat "$work/printed.txt"; failures=$((failures + 1))
else
    echo "ok   --print round trip"
fi

fresh
cp "$work/repo/Tests/LegacyInputBaseline.txt" "$work/relative-baseline.txt"
rc=0
(cd "$work" && sh "$here/legacy-input-check.sh" --print repo relative-baseline.txt) \
    > "$work/printed.txt" 2>&1 || rc=$?
if [ "$rc" -ne 0 ] || ! cmp -s "$work/printed.txt" "$work/repo/Tests/LegacyInputBaseline.txt"; then
    echo "FAIL --print with a relative BASELINE: exit $rc, output differs"
    cat "$work/printed.txt"; failures=$((failures + 1))
else
    echo "ok   --print with a relative BASELINE"
fi
rc=0
(cd "$work" && sh "$here/legacy-input-check.sh" repo relative-baseline.txt) \
    > "$work/out.txt" 2>&1 || rc=$?
if [ "$rc" -ne 0 ]; then
    echo "FAIL relative BASELINE is read from the caller's directory: exit $rc"
    cat "$work/out.txt"; failures=$((failures + 1))
else
    echo "ok   relative BASELINE is read from the caller's directory"
fi

if [ "$failures" -ne 0 ]; then
    echo "test-legacy-input-check: $failures failure(s)"
    exit 1
fi
echo "test-legacy-input-check: all cases passed"
