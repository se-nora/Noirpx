#!/bin/sh
# Self-test for scripts/run-unit-tests.py: runs it against a throwaway package
# and checks that it passes a clean suite, and fails closed on a failing test,
# a crashing test (rerunning the batch's unstarted tests), a test process that
# exits nonzero with no failed test, and a failing Swift Testing test, and that
# a passing test printing thousands of lines is not misread as a crash. A hung
# test (looping XCTest, class setUp or Swift Testing test: CPU limit; blocked
# test: wall limit) must be stopped and named with exit 124, and neither that nor a SIGTERM of the runner may leave a process behind,
# a test's own child process included. --filter runs only the matching tests.
# With NOIRPX_SLOT_WRAPPER set the runner takes one heavy slot, arguments and
# exit status unchanged.
#
# usage: scripts/test-run-unit-tests.sh
set -eu
# The cases below must not queue for, or inherit, a real slot.
unset NOIRPX_SLOT_SELF NOIRPX_SLOT_WAIT_MARK NOIRPX_HEAVY_SLOT_HELD
export NOIRPX_SLOT_WRAPPER=

runner="$(cd "$(dirname "$0")" && pwd)/run-unit-tests.py"
work="$(mktemp -d "${TMPDIR:-/tmp}/run-unit-tests-selftest.XXXXXX")"
work="$(cd "$work" && pwd)"
case $work in *[!A-Za-z0-9/._-]*) echo "FAIL: work dir $work has pgrep regex characters"; exit 1;; esac
child="$work/hang-child"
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

// Calls itself: Release compiles this to a jump-to-self that burns a core.
private func spin() { spin() }

final class DeltaTests: XCTestCase {
    func testBlocks() {
        if mode == "blocked" { sleep(600) }
        if mode == "slow-wait" { sleep(8) }
    }

    override class func setUp() { if mode == "hang-setup" { spin() } }
    func testHangs() {
        guard mode == "hang" || mode == "signal" else { return }
        guard let marker = ProcessInfo.processInfo.environment["FIXTURE_CHILD"] else { fatalError("FIXTURE_CHILD unset") }
        var pid = pid_t()
        var arguments = [strdup(marker), strdup("3217"), nil]
        precondition(posix_spawn(&pid, "/bin/sleep", nil, nil, &arguments, nil) == 0)
        spin()
    }
}

final class GammaTests: XCTestCase {
    func testChatty() { if mode == "chatty" { for i in 0..<5000 { print("chatty line \(i)") } } }
    func testExitsNonzero() { if mode == "exit" { atexit { _exit(3) } } }
}

@Test func swiftTestingCase() {
    if mode == "swift-testing-hang" { spin() }
    #expect(mode != "swift-testing-fail")
}
EOF

run() {  # run <mode> [runner args]...; the runner replaces the subshell
    name="$1"; shift
    cd "$pkg" && FIXTURE_MODE="$name" FIXTURE_CHILD="$child" exec python3 "$runner" --jobs 2 \
        --timings "$work/timings-$name.tsv" --report "$work/report-$name.tsv" "$@"
}

# Every process the fixture starts, including the hang-child sleep (argv[0]
# `$work/hang-child`), names this run's normalized work dir in its command line,
# so the pattern matches only this run.
no_survivors() {
    sleep 1
    if pgrep -fl "$work"; then
        echo "FAIL $1: processes survived"; pkill -9 -f "$work"; exit 1
    fi
}

expect() {  # expect <name> <exit code> <grep pattern>...
    name="$1"; want="$2"; shift 2
    rc=0
    # shellcheck disable=SC2086
    (run "$name" ${args:-}) > "$work/out-$name.txt" 2>&1 || rc=$?
    if [ "$rc" != "$want" ]; then
        echo "FAIL $name: exit $rc, expected $want"; cat "$work/out-$name.txt"; exit 1
    fi
    for pattern in "$@"; do
        if ! cat "$work/out-$name.txt" "$work/report-$name.tsv" 2>/dev/null | grep -Eq "$pattern"; then
            echo "FAIL $name: no match for '$pattern'"; cat "$work/out-$name.txt"; exit 1
        fi
    done
    echo "ok   $name"
}

expect pass 0 "9 passed, 1 skipped" "swift-testing: 1 tests passed"
expect chatty 0 "9 passed, 1 skipped"
expect fail 1 "failed	FixtureTests.AlphaTests/testFails" "failed: FixtureTests.AlphaTests/testFails"
# Pin a crash test and its neighbour into one batch so the rerun path runs.
printf '1.500\tFixtureTests.BetaTests/testCrashes\n1.500\tFixtureTests.BetaTests/testZAfterCrash\n' \
    > "$work/timings-crash.tsv"
expect crash 1 "crashed	FixtureTests.BetaTests/testCrashes" \
    "passed	FixtureTests.BetaTests/testZAfterCrash" "rerunning 1 unstarted"
expect exit 1 "exited 3 with no failed test"
expect swift-testing-fail 1 "swift-testing: 1 tests FAILED"
args="--test-cpu-limit 5"
expect hang 124 "TIMEOUT \(CPU limit of 5s\): test FixtureTests.DeltaTests/testHangs"
no_survivors hang
expect hang-setup 124 "TIMEOUT \(CPU limit of 5s\): no test running in the FixtureTests batch.*DeltaTests/testHangs"
no_survivors hang-setup
expect swift-testing-hang 124 "TIMEOUT \(CPU limit of 5s\): Swift Testing pass, unfinished: swiftTestingCase"
no_survivors swift-testing-hang

# A test that is blocked uses no CPU; only the wall limit stops it.
args="--test-cpu-limit 5 --test-wall-limit 20"
expect blocked 124 "TIMEOUT \(wall-clock limit of 20s\): test FixtureTests.DeltaTests/testBlocks"
no_survivors blocked
# Waiting longer than the CPU limit is not a hang while no CPU is used.
args="--test-cpu-limit 2"
expect slow-wait 0 "9 passed, 1 skipped"
args=""

(run signal) > "$work/out-signal.txt" 2>&1 &
pid=$!
waited=0
until pgrep -f "$child" > /dev/null; do
    [ "$waited" -lt 600 ] || { echo "FAIL signal: the hang never started"; exit 1; }
    sleep 1; waited=$((waited + 1))
done
kill -TERM "$pid"
rc=0; wait "$pid" || rc=$?
[ "$rc" = 143 ] || { echo "FAIL signal: exit $rc, expected 143"; cat "$work/out-signal.txt"; exit 1; }
no_survivors signal
echo "ok   signal"

args="--filter AlphaTests"
expect filter 0 "3 passed, 1 skipped in" "swift-testing: 0 tests passed"
args="--filter swiftTestingCase"
expect filter-swift 0 "swift-testing: 1 tests passed"
args="--filter NoSuchTest"
expect filter-none 1 "matches no test"
# The fake wrapper records its request and execs the command.
mkdir -p "$work/slot wrapper"
cat > "$work/slot wrapper/with-slot" <<'EOF'
#!/bin/sh
echo "$1 $2" >> "$SLOT_CALLS"
shift 2
exec "$@"
EOF
chmod +x "$work/slot wrapper/with-slot"
export SLOT_CALLS="$work/slot-calls"
export NOIRPX_SLOT_WRAPPER="$work/slot wrapper/with-slot"
args="--filter swiftTestingCase"
expect filter-swift 0 "swift-testing: 1 tests passed"
[ "$(cat "$SLOT_CALLS")" = "heavy 2" ] || { echo "FAIL slot: not one request for heavy 2"; exit 1; }
echo "ok   slot"
rm -f "$SLOT_CALLS"
rc=0
(cd "$pkg" && exec python3 "$runner" --filter NoSuchTest --timings "$work/slot wrapper/t.tsv") \
    > "$work/out-slot-args.txt" 2>&1 || rc=$?
[ "$rc" = 1 ] && grep -q "'NoSuchTest' matches no test" "$work/out-slot-args.txt" \
    && [ "$(cat "$SLOT_CALLS")" = "heavy 2" ] \
    || { echo "FAIL slot-args: arguments or exit status changed (exit $rc)"; cat "$work/out-slot-args.txt"; exit 1; }
echo "ok   slot-args"
rm -f "$SLOT_CALLS"
args="--jobs 0"
expect slot-usage 2 "at least 1"
[ ! -e "$SLOT_CALLS" ] || { echo "FAIL slot-usage: a usage error took a slot"; exit 1; }
args=""
# With the variable unset, the loop's installed wrapper under HOME is used. This
# one only records the request, so no test runs.
installed="$work/home/.config/opencode/skills/noirpx-loop-v2/scripts"
mkdir -p "$installed"
printf '#!/bin/sh\necho "$1 $2" >> "$SLOT_CALLS"\n' > "$installed/with-slot.sh"
chmod +x "$installed/with-slot.sh"
rm -f "$SLOT_CALLS"
(unset NOIRPX_SLOT_WRAPPER; cd "$pkg" && HOME="$work/home" python3 "$runner") \
    > "$work/out-slot-installed.txt" 2>&1 \
    && [ "$(cat "$SLOT_CALLS")" = "heavy 2" ] \
    || { echo "FAIL slot-installed: no request to the installed wrapper"; cat "$work/out-slot-installed.txt"; exit 1; }
echo "ok   slot-installed"
export NOIRPX_SLOT_WRAPPER=
unset SLOT_CALLS

# Time spent queued for a build slot does not count against the wall limit: a
# child that keeps touching its wait mark for longer than the limit completes,
# one that does not is stopped.
slot_wait() {
    python3 - "$runner" "$1" <<'PY'
import importlib.util, sys
spec = importlib.util.spec_from_file_location("rut", sys.argv[1])
rut = importlib.util.module_from_spec(spec); spec.loader.exec_module(rut)
script = sys.argv[2]
result = rut.run_limited(["sh", "-c", script], ".", lambda *_: "slot-wait fixture", wall_limit=4)
sys.exit(result.returncode)
PY
}
rc=0; slot_wait 'i=0; while [ $i -lt 14 ]; do : > "$NOIRPX_SLOT_WAIT_MARK"; sleep 0.5; i=$((i+1)); done' > "$work/out-wait.txt" 2>&1 || rc=$?
[ "$rc" = 0 ] || { echo "FAIL slot-wait: queued child stopped (exit $rc)"; cat "$work/out-wait.txt"; exit 1; }
echo "ok   slot-wait"
rc=0; slot_wait 'sleep 30' > "$work/out-nowait.txt" 2>&1 || rc=$?
[ "$rc" = 124 ] || { echo "FAIL slot-wait: a silent child was not stopped (exit $rc)"; cat "$work/out-nowait.txt"; exit 1; }
echo "ok   slot-wait-silent"
# The wall limit applies again once the child stops waiting.
rc=0; slot_wait 'i=0; while [ $i -lt 4 ]; do : > "$NOIRPX_SLOT_WAIT_MARK"; sleep 0.5; i=$((i+1)); done; sleep 30' > "$work/out-after.txt" 2>&1 || rc=$?
[ "$rc" = 124 ] || { echo "FAIL slot-wait: a child silent after waiting was not stopped (exit $rc)"; cat "$work/out-after.txt"; exit 1; }
echo "ok   slot-wait-then-silent"

echo "all run-unit-tests self-tests passed"
