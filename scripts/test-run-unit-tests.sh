#!/bin/sh
# Self-test for scripts/run-unit-tests.py: runs it against a throwaway package
# and checks that it passes a clean suite, and fails closed on a failing test,
# a crashing test (rerunning the batch's unstarted tests), a test process that
# exits nonzero with no failed test, and a failing Swift Testing test, and that
# a passing test printing thousands of lines is not misread as a crash. A hung
# test (looping XCTest, class setUp or Swift Testing test: CPU limit; blocked
# test: wall limit) must be stopped and named, the running test and not one its
# batch finished, with exit 124, and neither that nor a SIGTERM of the runner may
# leave a process behind, a test's own child process included. A SIGTERM must also
# end a runner whose output nobody reads any more. --filter runs only the matching
# tests. A test whose last outcome was skipped keeps its mark in the timings file
# until it runs, and then runs alone, before every other batch. The tests of a
# fixture group share one process, in which the limits still hold per test and a
# crash loses no other test, and a stale name in FIXTURE_GROUPS fails the run.
# With NOIRPX_SLOT_WRAPPER set the runner takes one heavy slot, arguments and
# exit status unchanged.
# The process-table cases (they run first) check that the runner's kill_trees and
# CPU sample return within their bounds, and still stop what they can, when `ps`
# is stuck, slow, failing, prints garbage or is missing; a shim `ps` on PATH
# stands in for it. With --process-table-cases RUNNER only those cases run, against
# the runner file RUNNER (any version of run-unit-tests.py), exit 0 if all pass.
#
# usage: scripts/test-run-unit-tests.sh [--process-table-cases RUNNER]
set -eu
# The cases below must not queue for, or inherit, a real slot.
unset NOIRPX_SLOT_SELF NOIRPX_SLOT_WAIT_MARK NOIRPX_HEAVY_SLOT_HELD
export NOIRPX_SLOT_WRAPPER=

usage() {
    echo "usage: scripts/test-run-unit-tests.sh [--process-table-cases RUNNER]" >&2
    exit 2
}
only_process_table=0
case $# in
    0) ;;
    2)
        [ "$1" = --process-table-cases ] || usage
        [ -f "$2" ] || { echo "error: no runner file $2" >&2; exit 2; }
        only_process_table=1
        table_runner="$2"
        ;;
    *) usage ;;
esac

runner="$(cd "$(dirname "$0")" && pwd)/run-unit-tests.py"
work="$(mktemp -d "${TMPDIR:-/tmp}/run-unit-tests-selftest.XXXXXX")"
work="$(cd "$work" && pwd)"
case $work in *[!A-Za-z0-9/._-]*) echo "FAIL: work dir $work has pgrep regex characters"; exit 1;; esac
child="$work/hang-child"
trap 'rm -rf "$work"' EXIT

# kill_trees and the CPU sample against a process table that is stuck, slow,
# failing, garbled or missing. Each shim `ps` acts only on the runner's table
# read (`ps -axo pid=,ppid=,pgid=,time=`), records the pid that read ran as in
# `ps-<case>/ps.calls`, and is the real ps otherwise.
if [ "$only_process_table" = 1 ]; then
    runner="$(cd "$(dirname "$table_runner")" && pwd)/$(basename "$table_runner")"
fi
python_bin="$(command -v python3)"
mkdir -p "$work/bin" "$work/empty-dir"
ln -s /bin/sleep "$work/bin/sleeper"

make_shim() {  # make_shim <case>; the shell for the table read comes on stdin
    mkdir -p "$work/ps-$1"
    {
        echo '#!/bin/sh'
        echo 'if [ "$*" = "-axo pid=,ppid=,pgid=,time=" ]; then'
        echo '    echo $$ >> "$0.calls"'
        sed 's/^/    /'
        echo 'fi'
        echo 'exec /bin/ps "$@"'
    } > "$work/ps-$1/ps"
    chmod +x "$work/ps-$1/ps"
}
# The read never answers and leaves a child holding the output pipe open.
for stuck in kill-trees-stuck-ps cpu-sample-stuck-ps; do
    make_shim "$stuck" <<'EOF'
"$FAKE_WORK/bin/sleeper" 3600 &
exec "$FAKE_WORK/bin/sleeper" 3600
EOF
done
# The first read takes 6 s and answers; every later one never does.
make_shim kill-trees-slow-then-stuck <<'EOF'
if [ $(wc -l < "$0.calls") -eq 1 ]; then
    "$FAKE_WORK/bin/sleeper" 6
else
    "$FAKE_WORK/bin/sleeper" 3600 &
    exec "$FAKE_WORK/bin/sleeper" 3600
fi
EOF
# Every read takes 6 s and answers.
make_shim kill-trees-slow-ps <<'EOF'
"$FAKE_WORK/bin/sleeper" 6
EOF
for failing in kill-trees-failing-ps cpu-sample-failing-ps; do
    make_shim "$failing" <<'EOF'
exit 1
EOF
done
make_shim kill-trees-garbage-ps <<'EOF'
printf '1 1 1 0:00.00\ngarbage row\n'
exit 0
EOF

# bounded.py LIMIT CMD...: runs CMD in a session of its own, with the output the
# shell gave it (files, so a process that outlives CMD cannot hold up the
# reader), and kills that whole process group when CMD has not returned within
# LIMIT seconds (exit 124); otherwise exits with CMD's status.
cat > "$work/bounded.py" <<'EOF'
import os, signal, subprocess, sys

sys.dont_write_bytecode = True
limit = float(sys.argv[1])
child = subprocess.Popen(sys.argv[2:], stdin=subprocess.DEVNULL, start_new_session=True)
try:
    sys.exit(child.wait(timeout=limit))
except subprocess.TimeoutExpired:
    try:
        os.killpg(child.pid, signal.SIGKILL)
    except ProcessLookupError:
        pass
    child.wait()
    sys.exit(124)
EOF

# process-table-case.py CASE RUNNER WORK: loads RUNNER (run-unit-tests.py guards
# its main, so loading runs nothing) and runs one case against it.
#  kill-trees-*: builds a root (session of its own), its child (the root's
#    group) and a grandchild in a group of its own, all running the work
#    directory's sleeper, and times kill_trees({root}).
#  cpu-sample-*: runs run_limited with a CPU limit over a child that outlives
#    the first CPU sample.
cat > "$work/process-table-case.py" <<'EOF'
import contextlib, importlib.util, io, os, select, signal, sys, time

sys.dont_write_bytecode = True
case, runner, work = sys.argv[1:4]
spec = importlib.util.spec_from_file_location("run_unit_tests", runner)
rut = importlib.util.module_from_spec(spec)
spec.loader.exec_module(rut)
sleeper = os.path.join(work, "bin", "sleeper")


def gone(pid):
    for _ in range(50):
        try:
            os.kill(pid, 0)
        except ProcessLookupError:
            return True
        time.sleep(0.1)
    return False


def group_gone(group):
    # macOS answers EPERM while a group holds only zombies: dead, but not gone
    # until reaped, ours here and an orphan's by launchd, so keep polling.
    for _ in range(50):
        try:
            os.waitpid(-group, os.WNOHANG)
        except ChildProcessError:
            pass
        try:
            os.killpg(group, 0)
        except ProcessLookupError:
            return True
        except PermissionError:
            pass
        time.sleep(0.1)
    return False


def shim_reads():
    """Pids the shim ps ran as for the runner's table reads; each ran in a group of its own."""
    try:
        with open(os.path.join(work, "ps-" + case, "ps.calls")) as handle:
            return [int(line) for line in handle.read().split()]
    except FileNotFoundError:
        return []


def check_shim(minimum_reads, readers_gone=True):
    reads = shim_reads()
    if len(reads) < minimum_reads:
        raise SystemExit("expected at least %d table reads through the shim, saw %d" % (minimum_reads, len(reads)))
    for pid in reads if readers_gone else []:
        if not group_gone(pid):
            raise SystemExit("the table reader's process group %d survived" % pid)


# case: (reads through the shim, waits for the stuck read, longest time,
# grandchild killed, readers' groups killed). The grandchild, in a group of its
# own, is killed only when a read saw it; with the table stuck, failing or
# missing none did, the stated limit of the fallback, and the finally below kills
# it. A reader that ends by itself (slow-ps) needs no kill.
KILL_TREES = {
    "kill-trees-stuck-ps": (1, True, 20, False, True),
    "kill-trees-slow-then-stuck": (2, True, 20, True, True),
    "kill-trees-slow-ps": (2, False, 20, True, False),
    "kill-trees-missing-ps": (0, False, 5, False, False),
    "kill-trees-failing-ps": (1, False, 5, False, True),
    "kill-trees-garbage-ps": (1, False, 5, False, True),
}


def kill_trees_case():
    reads, waits, longest, grandchild_dies, readers = KILL_TREES[case]
    read_end, write_end = os.pipe()
    root = os.fork()
    if root == 0:
        try:
            os.close(read_end)
            os.setsid()
            if os.fork() == 0:
                if os.fork() == 0:
                    os.setpgid(0, 0)
                    os.write(write_end, b"grandchild %d\n" % os.getpid())
                    os.execv(sleeper, [sleeper, "3600"])
                os.write(write_end, b"child %d\n" % os.getpid())
                os.execv(sleeper, [sleeper, "3600"])
            os.execv(sleeper, [sleeper, "3600"])
        finally:
            os._exit(1)
    os.close(write_end)
    pids = {}
    try:
        data = b""
        give_up = time.monotonic() + 10
        while True:
            left = give_up - time.monotonic()
            if left <= 0 or not select.select([read_end], [], [], left)[0]:
                raise SystemExit("tree did not start")
            chunk = os.read(read_end, 4096)
            if not chunk:
                break
            data += chunk
        for line in data.decode().splitlines():
            name, pid = line.split()
            pids[name] = int(pid)
        child, grandchild = pids.get("child"), pids.get("grandchild")
        if child is None or grandchild is None:
            raise SystemExit("tree did not start")
        if os.getpgid(child) != root or os.getpgid(grandchild) != grandchild:
            raise SystemExit("tree not as intended")

        started = time.monotonic()
        try:
            rut.kill_trees({root})
        except BaseException as exc:
            raise SystemExit("kill_trees raised %r" % exc)
        elapsed = time.monotonic() - started

        for _ in range(50):
            if os.waitpid(root, os.WNOHANG)[0] == root:
                break
            time.sleep(0.1)
        else:
            raise SystemExit("root not killed")
        low = rut.KILL_TREES_SECONDS - rut.KILL_PS_REAP_SECONDS - 1 if waits else 0
        if elapsed < low or elapsed > longest:
            raise SystemExit("took %.1f s, expected %d to %d s" % (elapsed, low, longest))
        if not group_gone(root):
            raise SystemExit("root's process group survived")
        if not gone(child):
            raise SystemExit("child %d survived" % child)
        if grandchild_dies and not gone(grandchild):
            raise SystemExit("grandchild %d survived (own process group)" % grandchild)
        check_shim(reads, readers)
        print("returned in %.1f s" % elapsed)
    finally:
        for pid in [root] + list(pids.values()):
            try:
                os.kill(pid, signal.SIGKILL)
            except OSError:
                pass
        try:
            os.waitpid(root, os.WNOHANG)
        except ChildProcessError:
            pass


# case: longest time. The child sleeps 12 s, so the first sample, after
# CPU_SAMPLE_SECONDS, runs while it is alive.
CPU_SAMPLE = {"cpu-sample-stuck-ps": 29, "cpu-sample-failing-ps": 19}


def cpu_sample_case():
    longest = CPU_SAMPLE[case]
    captured = io.StringIO()
    started = time.monotonic()
    try:
        with contextlib.redirect_stdout(captured):
            result = rut.run_limited([sleeper, "12"], work, lambda *_: "cpu-sample fixture",
                                     wall_limit=60, cpu_limit=1)
    except BaseException as exc:
        raise SystemExit("run_limited raised %r" % exc)
    elapsed = time.monotonic() - started
    if result.returncode != 0:
        raise SystemExit("run_limited returned exit %r" % result.returncode)
    notes = [line for line in captured.getvalue().splitlines() if line.startswith("note: CPU sample failed")]
    if len(notes) != 1:
        raise SystemExit("expected one 'note: CPU sample failed' line, saw %r" % captured.getvalue())
    if elapsed > longest:
        raise SystemExit("took %.1f s, expected at most %d s" % (elapsed, longest))
    check_shim(1)
    print("returned in %.1f s" % elapsed)


if case in KILL_TREES:
    kill_trees_case()
elif case in CPU_SAMPLE:
    cpu_sample_case()
else:
    raise SystemExit("unknown case %s" % case)
EOF

failures=0
process_table_case() {  # process_table_case <case> <PATH for the case>
    rc=0
    env FAKE_WORK="$work" PATH="$2" "$python_bin" "$work/bounded.py" 60 "$python_bin" \
        "$work/process-table-case.py" "$1" "$runner" "$work" > "$work/case-$1.txt" 2>&1 || rc=$?
    sleep 1
    reason=""
    if [ "$rc" = 124 ]; then
        reason="no return within 60 s"
    elif [ "$rc" != 0 ]; then
        reason="exit $rc"
    elif pgrep -fl "$work" > "$work/survivors-$1.txt"; then
        reason="processes survived: $(cat "$work/survivors-$1.txt")"
    fi
    if [ -n "$reason" ]; then
        pkill -9 -f "$work" || true
        echo "FAIL $1: $reason"
        cat "$work/case-$1.txt"
        failures=$((failures + 1))
    else
        echo "ok   $1 ($(tail -n 1 "$work/case-$1.txt"))"
    fi
}

process_table_case kill-trees-stuck-ps "$work/ps-kill-trees-stuck-ps:$PATH"
process_table_case kill-trees-slow-then-stuck "$work/ps-kill-trees-slow-then-stuck:$PATH"
process_table_case kill-trees-slow-ps "$work/ps-kill-trees-slow-ps:$PATH"
process_table_case kill-trees-missing-ps "$work/empty-dir"
process_table_case kill-trees-failing-ps "$work/ps-kill-trees-failing-ps:$PATH"
process_table_case kill-trees-garbage-ps "$work/ps-kill-trees-garbage-ps:$PATH"
process_table_case cpu-sample-stuck-ps "$work/ps-cpu-sample-stuck-ps:$PATH"
process_table_case cpu-sample-failing-ps "$work/ps-cpu-sample-failing-ps:$PATH"
if [ "$failures" -ne 0 ]; then
    echo "FAIL: $failures process-table case(s) failed"
    exit 1
fi
if [ "$only_process_table" = 1 ]; then
    echo "all process-table cases passed"
    exit 0
fi

pkg="$work/Fixture"
mkdir -p "$pkg/Sources/Fixture" "$pkg/Tests/FixtureTests" "$pkg/Tests/SimulationCoreTests"

cat > "$pkg/Package.swift" <<'EOF'
// swift-tools-version: 6.0
import PackageDescription
let package = Package(
    name: "Fixture",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "Fixture"),
        .testTarget(name: "FixtureTests", dependencies: ["Fixture"]),
        .testTarget(name: "SimulationCoreTests", dependencies: ["Fixture"]),
    ]
)
EOF

# Each mode switches on FIXTURE_MODE at run time, so one build serves all cases.
cat > "$pkg/Sources/Fixture/Fixture.swift" <<'EOF'
import Foundation

public let mode = ProcessInfo.processInfo.environment["FIXTURE_MODE"] ?? "pass"

public func answer() -> Int { 42 }

// Calls itself: Release compiles this to a jump-to-self that burns a core.
public func spin() { spin() }

// Appends `<pid> <test>` to the file FIXTURE_LOG names, when it is set.
public func logRun(_ test: String) {
    guard let path = ProcessInfo.processInfo.environment["FIXTURE_LOG"] else { return }
    let line = Array("\(getpid()) \(test)\n".utf8)
    let log = open(path, O_WRONLY | O_APPEND | O_CREAT, 0o644)
    precondition(log >= 0 && write(log, line, line.count) == line.count)
    close(log)
}
EOF

cat > "$pkg/Tests/FixtureTests/FixtureTests.swift" <<'EOF'
import Fixture
import Foundation
import Testing
import XCTest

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
    func testChatty() {
        logRun("GammaTests/testChatty")
        if mode == "chatty" { for i in 0..<5000 { print("chatty line \(i)") } }
    }
    func testExitsNonzero() { if mode == "exit" { atexit { _exit(3) } } }
}

final class TierTests: XCTestCase {
    private func runInSlowTier(_ test: String) throws {
        guard ProcessInfo.processInfo.environment["FIXTURE_TIER"] == "slow" else { throw XCTSkip("slow tier only") }
        logRun(test)
    }
    func testSlowOne() throws { try runInSlowTier("TierTests/testSlowOne") }
    func testSlowTwo() throws { try runInSlowTier("TierTests/testSlowTwo") }
}

@Test func swiftTestingCase() {
    if mode == "swift-testing-hang" { spin() }
    #expect(mode != "swift-testing-fail")
}
EOF

# The names in the runner's FIXTURE_GROUPS, and two tests of the same class that
# do not read the fixture.
cat > "$pkg/Tests/SimulationCoreTests/BossArenaGenerationTests.swift" <<'EOF'
import Fixture
import Foundation
import XCTest

final class BossArenaGenerationTests: XCTestCase {
    private static let worlds: Int = {
        logRun("fixture")
        return 12
    }()

    private func readWorlds(_ test: String = #function) {
        XCTAssertEqual(Self.worlds, 12)
        logRun(String(test.dropLast(2)))
        if mode == "group-sum" { sleep(8) }
    }

    func testArenaKeepsSpawnGoalVaultsAndStructures() { readWorlds() }
    func testArenaKeepsTheSpawnShaft() {
        readWorlds()
        if mode == "group-hang" { spin() }
    }
    func testArenaMatchesTheTemplateAndOverlapsNothing() { readWorlds() }
    func testClosedDoorSealsTheArena() {
        readWorlds()
        if mode == "group-crash" { fatalError("deliberate crash") }
    }
    func testDoorIsReachableFromTheBottomRow() { readWorlds() }
    func testEverySeedHasOneArenaAndRepeats() { readWorlds() }
    func testNoLooseMaterialBesideTheDoor() { readWorlds() }
    func testOpenRouteFromSpawnToDoorAndGoal() { readWorlds() }

    func testPlacementSucceedsOnThreeHundredSeeds() { logRun("testPlacementSucceedsOnThreeHundredSeeds") }
    func testTemplateGeometryInBothOrientations() { logRun("testTemplateGeometryInBothOrientations") }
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

expect pass 0 "19 passed, 3 skipped" "swift-testing: 1 tests passed"
expect chatty 0 "19 passed, 3 skipped"
expect fail 1 "failed	FixtureTests.AlphaTests/testFails" "failed: FixtureTests.AlphaTests/testFails"

# A quick run skips the tier tests, a slow run then runs them. testSlowTwo has a
# recorded duration, which a skip must keep; testChatty's is the longest of all.
tier_timings="$work/timings-tier.tsv"
tier_fail() {
    echo "FAIL tier: $1"; cat "$tier_timings" "$work/out-tier.txt"; exit 1
}
tier_lines() { grep -F "FixtureTests.TierTests/" "$tier_timings" || true; }
printf '50.000\tFixtureTests.GammaTests/testChatty\n2.000\tFixtureTests.TierTests/testSlowTwo\n' \
    > "$tier_timings"
args="--jobs 1 --filter TierTests"
expect tier 0 "xctest: 2 skipped in"
marked="$(tier_lines)"
[ "$(echo "$marked" | grep -Ec '^[0-9.]+	FixtureTests\.TierTests/testSlow(One|Two)	skipped$')" = 2 ] \
    || tier_fail "a skipped test is not marked in the timings file"
echo "$marked" | grep -q '^2\.000	FixtureTests\.TierTests/testSlowTwo	' \
    || tier_fail "a skip replaced the recorded duration of testSlowTwo"
grep -q '^50\.000	FixtureTests\.GammaTests/testChatty$' "$tier_timings" \
    || tier_fail "the line of testChatty, which did not run, changed"
args="--jobs 1 --filter AlphaTests"
expect tier 0 "3 passed, 1 skipped in"
[ "$(tier_lines)" = "$marked" ] || tier_fail "a run without the marked tests changed their lines"
args="--jobs 1 --filter TierTests|GammaTests"
export FIXTURE_TIER=slow FIXTURE_LOG="$work/tier-log.txt"
expect tier 0 "xctest: 4 passed in 4 processes"
unset FIXTURE_TIER FIXTURE_LOG
args=""
# One worker: the log is in start order.
[ "$(cut -d ' ' -f 2 "$work/tier-log.txt" | tr '\n' ' ')" \
    = "TierTests/testSlowTwo TierTests/testSlowOne GammaTests/testChatty " ] \
    && [ "$(cut -d ' ' -f 1 "$work/tier-log.txt" | sort -u | wc -l)" -eq 3 ] \
    || { cat "$work/tier-log.txt"; tier_fail "the marked tests did not run once each, alone and first"; }
[ "$(tier_lines | grep -Ec '^[0-9.]+	FixtureTests\.TierTests/testSlow(One|Two)$')" = 2 ] \
    || tier_fail "a test that ran is still marked"
echo "ok   tier-order ($(tr '\n' ' ' < "$work/tier-log.txt"))"

# A fixture group: its tests are heavy enough to run alone each, but share one
# process; the class's other tests share another one.
arena=SimulationCoreTests.BossArenaGenerationTests
arena_tests="testArenaKeepsSpawnGoalVaultsAndStructures testArenaKeepsTheSpawnShaft
testArenaMatchesTheTemplateAndOverlapsNothing"
group_tests="$arena_tests testClosedDoorSealsTheArena testDoorIsReachableFromTheBottomRow
testEverySeedHasOneArenaAndRepeats testNoLooseMaterialBesideTheDoor testOpenRouteFromSpawnToDoorAndGoal"
other_tests="testPlacementSucceedsOnThreeHundredSeeds testTemplateGeometryInBothOrientations"
group_log="$work/group-log.txt"
export FIXTURE_LOG="$group_log"
# shellcheck disable=SC2086
group_seed() {  # group_seed <case>: records run times and empties the log
    printf "5.000\t$arena/%s\n" $group_tests > "$work/timings-$1.tsv"
    printf "1.000\t$arena/%s\n" $other_tests >> "$work/timings-$1.tsv"
    : > "$group_log"
}
group_fail() {  # group_fail <case> <reason>
    echo "FAIL $1: $2"; cat "$group_log" "$work/out-$1.txt"; exit 1
}
group_ran_once() {  # group_ran_once <test>...: exactly these tests ran, once each
    [ "$(cut -d ' ' -f 2 "$group_log" | grep -vx fixture | sort)" = "$(printf '%s\n' "$@" | sort)" ]
}
group_pids() {  # group_pids <test>...: the processes that ran them, one pid per line
    for test in "$@"; do grep " $test\$" "$group_log" | cut -d ' ' -f 1; done | sort -u
}
group_count() { grep -c . || true; }

group_seed group
args="--filter BossArenaGenerationTests"
expect group 0 "xctest: 10 passed in 2 processes"
# shellcheck disable=SC2086
{
    group_ran_once $group_tests $other_tests || group_fail group "a test did not run exactly once"
    [ "$(group_pids $group_tests | group_count)" = 1 ] || group_fail group "the group ran in several processes"
    [ "$(group_pids fixture)" = "$(group_pids $group_tests)" ] && [ "$(grep -c ' fixture$' "$group_log")" = 1 ] \
        || group_fail group "the fixture was not built once, by the group"
    [ "$(group_pids $other_tests | group_count)" = 1 ] || group_fail group "the other tests were not packed together"
    [ "$(group_pids $other_tests)" != "$(group_pids $group_tests)" ] \
        || group_fail group "the group's process ran other tests"
}
echo "ok   group-log ($(tr '\n' ' ' < "$group_log"))"

# The plan itself, with the real suite's two long sweeps of the same class. One
# sweep's name starts with the name of a group member.
rc=0
# shellcheck disable=SC2086
python3 - "$runner" $group_tests > "$work/out-group-plan.txt" 2>&1 <<'PY' || rc=$?
import importlib.util, sys
sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location("rut", sys.argv[1])
rut = importlib.util.module_from_spec(spec); spec.loader.exec_module(rut)
arena = "SimulationCoreTests.BossArenaGenerationTests/"
group = [arena + name for name in sys.argv[2:]]
long_sweep = arena + "testPlacementSucceedsOnThreeHundredSeeds"
short_sweep = arena + "testArenaKeepsTheSpawnShaftOnEnclosedSeeds"
light = [arena + "testTemplateGeometryInBothOrientations", arena + "testTooSmallWorldHasNoArena"]
tests = sorted(group + [long_sweep, short_sweep] + light)


def check(name, expected, skipped=(), group_seconds=18.0):
    seconds = {long_sweep: 339.0, short_sweep: 87.0, **{t: 1.0 for t in light}, **{t: group_seconds for t in group}}
    plan = [members for _, _, members in rut.make_batches(tests, seconds.get, frozenset(skipped))]
    if plan != expected:
        raise SystemExit("%s: planned %s, expected %s" % (name, plan, expected))


check("no skips", [[long_sweep], group, [short_sweep], light])
check("light group", [[long_sweep], [short_sweep], light, group], group_seconds=0.1)
check("sweeps skipped", [[long_sweep], [short_sweep], group, light], [short_sweep, long_sweep])
check("one member skipped", [[group[3]], [long_sweep], group[:3] + group[4:], [short_sweep], light], [group[3]])
PY
[ "$rc" = 0 ] || { echo "FAIL group-plan: exit $rc"; cat "$work/out-group-plan.txt"; exit 1; }
echo "ok   group-plan"

# One crash: the members that had not started run together in one new process.
group_seed group-crash
expect group-crash 1 "1 crashed, 9 passed in 3 processes" "rerunning [0-9]+ unstarted" \
    "^failed: $arena/testClosedDoorSealsTheArena$"
# shellcheck disable=SC2086
{
    group_ran_once $group_tests $other_tests || group_fail group-crash "a test did not run exactly once"
    crash_pid="$(group_pids testClosedDoorSealsTheArena)"
    before="$(for test in $group_tests; do grep "^$crash_pid $test\$" "$group_log"; done | group_count)"
    [ "$before" -ge 2 ] || group_fail group-crash "no member ran before the crash"
    [ "$before" -le 6 ] || group_fail group-crash "fewer than two members were left to rerun"
    [ "$(group_pids $group_tests | group_count)" = 2 ] \
        || group_fail group-crash "the rest of the group did not share one new process"
}
echo "ok   group-crash-log ($before members up to the crash, $((8 - before)) in one new process)"

# The limits count per test, not per group. This filter matches three members and
# nothing else, for the reason given at the blocked case below.
group_seed group-sum
args="--filter BossArenaGenerationTests/testArena --test-wall-limit 20"
expect group-sum 0 "built and listed 3 XCTest and 0 Swift Testing tests" "xctest: 3 passed in 1 processes"
# shellcheck disable=SC2086
{
    group_ran_once $arena_tests || group_fail group-sum "a test did not run exactly once"
    [ "$(group_pids $arena_tests | group_count)" = 1 ] || group_fail group-sum "the group ran in several processes"
}
echo "ok   group-sum-log (24 s of tests in one process under a 20 s limit)"
group_seed group-hang
args="--filter BossArenaGenerationTests/testArena --test-cpu-limit 5"
expect group-hang 124 "TIMEOUT \(CPU limit of 5s\): test $arena/testArenaKeepsTheSpawnShaft$" \
    "built and listed 3 XCTest and 0 Swift Testing tests"
no_survivors group-hang
unset FIXTURE_LOG

# A renamed or removed test must not leave its group silently, whatever runs.
for stale_filter in "" "--filter AlphaTests"; do
    rc=0
    # shellcheck disable=SC2086
    (cd "$pkg" && exec python3 - "$runner" --timings "$work/timings-group-stale.tsv" $stale_filter) \
        > "$work/out-group-stale.txt" 2>&1 <<'PY' || rc=$?
import importlib.util, sys
sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location("rut", sys.argv.pop(1))
rut = importlib.util.module_from_spec(spec); spec.loader.exec_module(rut)
arena = "SimulationCoreTests.BossArenaGenerationTests/"
rut.FIXTURE_GROUPS = ((arena + "testClosedDoorSealsTheArena", arena + "testRenamedAway"),)
sys.exit(rut.main())
PY
    [ "$rc" = 1 ] && grep -qx "error: FIXTURE_GROUPS names $arena/testRenamedAway, which is not a listed test" \
        "$work/out-group-stale.txt" \
        || { echo "FAIL group-stale: exit $rc"; cat "$work/out-group-stale.txt"; exit 1; }
    echo "ok   group-stale${stale_filter:+ ($stale_filter)}"
done
args=""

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

# A test that is blocked uses no CPU; only the wall limit stops it. Only the
# blocked test and one that passes before it in its batch run, so the timeout
# must name the running test, not the one that finished. Nothing else may run
# under the 20 s limit: a Swift Testing pass or another batch starts its clock
# earlier, and a Swift Testing pass once went 20 s without progress. The filter
# matches no Swift Testing test, so no such pass runs.
args="--filter AlphaTests/testOne|DeltaTests/testBlocks --test-cpu-limit 5 --test-wall-limit 20"
expect blocked 124 'TIMEOUT \(wall-clock limit of 20s\): test FixtureTests\.DeltaTests/testBlocks$' \
    "Test Case '-\[FixtureTests.AlphaTests testOne\]' passed" \
    "built and listed 2 XCTest and 0 Swift Testing tests"
no_survivors blocked
# Waiting longer than the CPU limit is not a hang while no CPU is used.
args="--test-cpu-limit 2"
expect slow-wait 0 "19 passed, 3 skipped"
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

# The same with the reader of the runner's output gone, so that its report fails
# with EPIPE: the runner once kept its lock then and never exited.
mkfifo "$work/output-pipe"
cat "$work/output-pipe" > "$work/out-signal-no-reader.txt" &
reader=$!
(run signal) > "$work/output-pipe" 2>&1 &
pid=$!
waited=0
until pgrep -f "$child" > /dev/null; do
    [ "$waited" -lt 600 ] || { echo "FAIL signal-no-reader: the hang never started"; exit 1; }
    sleep 1; waited=$((waited + 1))
done
kill -KILL "$reader"
wait "$reader" 2>/dev/null || true
kill -TERM "$pid"
waited=0
while kill -0 "$pid" 2>/dev/null; do
    if [ "$waited" -ge 60 ]; then
        echo "FAIL signal-no-reader: still running 60 s after SIGTERM"
        kill -KILL "$pid"; pkill -9 -f "$work" || true; exit 1
    fi
    sleep 1; waited=$((waited + 1))
done
rc=0; wait "$pid" || rc=$?
[ "$rc" = 143 ] || { echo "FAIL signal-no-reader: exit $rc, expected 143"; exit 1; }
no_survivors signal-no-reader
echo "ok   signal-no-reader"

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
