#!/bin/sh
# Self-test for scripts/run-unit-tests.py: runs it against a throwaway package
# and checks that it passes a clean suite, and fails closed on a failing test,
# a crashing test (rerunning the batch's unstarted tests), a test process that
# exits nonzero with no failed test, and a failing Swift Testing test, and that
# a passing test printing thousands of lines is not misread as a crash.
#
# usage: scripts/test-run-unit-tests.sh
set -eu

runner="$(cd "$(dirname "$0")" && pwd)/run-unit-tests.py"
work="$(mktemp -d "${TMPDIR:-/tmp}/run-unit-tests-selftest.XXXXXX")"
trap 'rm -rf "$work"' EXIT
pkg="$work/Fixture"
mkdir -p "$pkg/Sources/Fixture" "$pkg/Tests/FixtureTests"

cat > "$pkg/Package.swift" <<'EOF'
// swift-tools-version: 6.0
import PackageDescription
let package = Package(
    name: "Fixture",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "Fixture"),
        .testTarget(name: "FixtureTests", dependencies: ["Fixture"]),
    ]
)
EOF
echo 'public func answer() -> Int { 42 }' > "$pkg/Sources/Fixture/Fixture.swift"

# Each mode switches on FIXTURE_MODE at run time, so one build serves all cases.
cat > "$pkg/Tests/FixtureTests/FixtureTests.swift" <<'EOF'
import Fixture
import Foundation
import Testing
import XCTest

private let mode = ProcessInfo.processInfo.environment["FIXTURE_MODE"] ?? "pass"

final class AlphaTests: XCTestCase {
    func testOne() { XCTAssertEqual(answer(), 42) }
    func testTwo() { XCTAssertEqual(answer(), 42) }
    func testFails() { if mode == "fail" { XCTFail("deliberate failure") } }
    func testSkipped() throws { throw XCTSkip("deliberately skipped") }
}

final class BetaTests: XCTestCase {
    func testCrashes() { if mode == "crash" { fatalError("deliberate crash") } }
    func testZAfterCrash() { XCTAssertEqual(answer(), 42) }
}

final class GammaTests: XCTestCase {
    func testChatty() { if mode == "chatty" { for i in 0..<5000 { print("chatty line \(i)") } } }
    func testExitsNonzero() { if mode == "exit" { atexit { _exit(3) } } }
}

@Test func swiftTestingCase() { #expect(mode != "swift-testing-fail") }
EOF

expect() {  # expect <name> <exit code> <grep pattern>...
    name="$1"; want="$2"; shift 2
    rc=0
    (cd "$pkg" && FIXTURE_MODE="$name" python3 "$runner" --jobs 2 \
        --timings "$work/timings-$name.tsv" --report "$work/report-$name.tsv") \
        > "$work/out-$name.txt" 2>&1 || rc=$?
    if [ "$rc" != "$want" ]; then
        echo "FAIL $name: exit $rc, expected $want"; cat "$work/out-$name.txt"; exit 1
    fi
    for pattern in "$@"; do
        if ! grep -Eq "$pattern" "$work/out-$name.txt" "$work/report-$name.tsv"; then
            echo "FAIL $name: no match for '$pattern'"; cat "$work/out-$name.txt"; exit 1
        fi
    done
    echo "ok   $name"
}

expect pass 0 "7 passed, 1 skipped" "swift-testing: 1 tests passed"
expect chatty 0 "7 passed, 1 skipped"
expect fail 1 "failed	FixtureTests.AlphaTests/testFails" "failed: FixtureTests.AlphaTests/testFails"
# Pin a crash test and its neighbour into one batch so the rerun path runs.
printf '0.010\tFixtureTests.BetaTests/testCrashes\n0.010\tFixtureTests.BetaTests/testZAfterCrash\n' \
    > "$work/timings-crash.tsv"
expect crash 1 "crashed	FixtureTests.BetaTests/testCrashes" \
    "passed	FixtureTests.BetaTests/testZAfterCrash" "rerunning 1 unstarted"
expect exit 1 "exited 3 with no failed test"
expect swift-testing-fail 1 "swift-testing: 1 tests FAILED"
echo "all run-unit-tests self-tests passed"
