#!/bin/sh
# Self-test of scripts/check-test-inventory.py on a small fixture repository:
# the clean fixture passes, and each kind of hole the inventory exists to close
# (an unlisted skip, a changed skip count, a stale list entry, a test file in
# no target, a test directory no gate runs, an uncalled test script) fails with
# a message naming it.
#
# usage: sh scripts/test-check-test-inventory.sh
set -eu

here="$(cd "$(dirname "$0")" && pwd)"
tool="$here/check-test-inventory.py"
work="$(mktemp -d "${TMPDIR:-/tmp}/inventory-selftest.XXXXXX")"
trap 'rm -rf "$work"' EXIT
failures=0

fresh() {
    rm -rf "$work/repo"
    mkdir -p "$work/repo/Tests/CoreTests" "$work/repo/AppleHostTests" \
        "$work/repo/iOSDeviceTests" "$work/repo/scripts" "$work/repo/Noirpx.xcodeproj"
    cat > "$work/repo/Package.swift" <<'EOF'
let package = Package(targets: [
    .testTarget(name: "CoreTests", dependencies: []),
])
EOF
    printf 'final class A: XCTestCase {}\n' > "$work/repo/Tests/CoreTests/ATests.swift"
    printf 'final class B: XCTestCase {}\n' > "$work/repo/AppleHostTests/BTests.swift"
    printf 'final class D: XCTestCase {}\n' > "$work/repo/iOSDeviceTests/DTests.swift"
    printf '\t\tA1 /* BTests.swift in Sources */ = {isa = PBXBuildFile; fileRef = A2; };\n' \
        > "$work/repo/Noirpx.xcodeproj/project.pbxproj"
    printf 'case "$mode" in\n  --full)\n    run_step x sh scripts/test-one.sh\n    ;;\nesac\n' \
        > "$work/repo/scripts/checks.sh"
    : > "$work/repo/scripts/test-one.sh"
    printf '# header\n' > "$work/repo/Tests/skip-list.tsv"
}

expect() {
    label="$1"; want="$2"; shift 2
    out="$work/out.txt"
    rc=0
    python3 "$tool" --root "$work/repo" > "$out" 2>&1 || rc=$?
    if [ "$want" = pass ]; then
        if [ "$rc" -ne 0 ]; then
            echo "FAIL $label: expected exit 0, got $rc"; cat "$out"; failures=$((failures + 1)); return
        fi
    else
        if [ "$rc" -ne 1 ] || ! grep -q -- "$want" "$out"; then
            echo "FAIL $label: expected exit 1 mentioning '$want', got $rc"; cat "$out"
            failures=$((failures + 1)); return
        fi
    fi
    echo "ok   $label"
}

fresh
expect "clean fixture passes" pass

fresh
printf 'func t() throws { throw XCTSkip("x") }\n' >> "$work/repo/Tests/CoreTests/ATests.swift"
expect "unlisted XCTSkip fails" "ATests.swift has 1 skip point"

fresh
printf 'func t() throws { try XCTSkipIf(true, "x") }\n' >> "$work/repo/AppleHostTests/BTests.swift"
expect "unlisted skip in the hosted target fails" "BTests.swift has 1 skip point"

fresh
printf '// throw XCTSkip("only a comment")\n' >> "$work/repo/Tests/CoreTests/ATests.swift"
expect "a skip named in a comment is not a skip point" pass

fresh
printf 'func t() throws { throw XCTSkip("x") }\n' >> "$work/repo/Tests/CoreTests/ATests.swift"
printf 'Tests/CoreTests/ATests.swift\t1\ta reason\n' >> "$work/repo/Tests/skip-list.tsv"
expect "listed XCTSkip passes" pass

fresh
printf 'func t() throws { throw XCTSkip("x"); throw XCTSkip("y") }\n' >> "$work/repo/Tests/CoreTests/ATests.swift"
printf 'Tests/CoreTests/ATests.swift\t1\ta reason\n' >> "$work/repo/Tests/skip-list.tsv"
expect "a second skip point in a listed file fails" "has 2 skip point(s) but Tests/skip-list.tsv says 1"

fresh
printf 'Tests/CoreTests/ATests.swift\t1\ta reason\n' >> "$work/repo/Tests/skip-list.tsv"
expect "stale list entry fails" "lists Tests/CoreTests/ATests.swift, which has no skip point"

fresh
printf 'func t() throws { throw XCTSkip("x") }\n' >> "$work/repo/Tests/CoreTests/ATests.swift"
printf 'Tests/CoreTests/ATests.swift\t1\t\n' >> "$work/repo/Tests/skip-list.tsv"
expect "list entry without a reason fails" "needs <path>"

fresh
mkdir "$work/repo/Tests/OtherTests"
printf 'final class C: XCTestCase {}\n' > "$work/repo/Tests/OtherTests/CTests.swift"
expect "test directory missing from Package.swift fails" "Tests/OtherTests holds Swift files but is not a testTarget"

fresh
printf 'final class E: XCTestCase {}\n' > "$work/repo/AppleHostTests/ETests.swift"
expect "hosted test file in no target fails" "AppleHostTests/ETests.swift is in no target"

fresh
mkdir "$work/repo/StrayTests"
expect "stray test directory fails" "StrayTests/ is a test directory that no gate step runs"

fresh
: > "$work/repo/scripts/test-two.sh"
expect "test script checks.sh never calls fails" "scripts/test-two.sh is a test or gate script"

fresh
: > "$work/repo/scripts/headless-smoke.sh"
expect "smoke script checks.sh never calls fails" "scripts/headless-smoke.sh is a test or gate script"

fresh
: > "$work/repo/scripts/replay-gate.sh"
: > "$work/repo/scripts/phased-replay-gate.sh"
printf 'case "$mode" in\n  --full)\n    run_step x sh scripts/test-one.sh\n    run_step y sh scripts/phased-replay-gate.sh\n    ;;\nesac\n' \
    > "$work/repo/scripts/checks.sh"
expect "a script named inside a longer called script name fails" "scripts/replay-gate.sh is a test or gate script"

fresh
: > "$work/repo/scripts/test-three.sh"
printf 'case "$mode" in\n  --full)\n    # scripts/test-three.sh is only named in a comment\n    run_step x sh scripts/test-one.sh\n    ;;\nesac\n' \
    > "$work/repo/scripts/checks.sh"
expect "a script only named in a comment fails" "scripts/test-three.sh is a test or gate script"

fresh
: > "$work/repo/scripts/test-two.sh"
printf 'case "$mode" in\n  --full|--merge)\n    run_step x sh scripts/test-one.sh\n    ;;\nesac\n' \
    > "$work/repo/scripts/checks.sh"
expect "a script the shared --full|--merge case never calls fails" "scripts/test-two.sh is a test or gate script"

if [ "$failures" -ne 0 ]; then
    echo "test-check-test-inventory: $failures failure(s)"
    exit 1
fi
echo "test-check-test-inventory: all cases passed"
