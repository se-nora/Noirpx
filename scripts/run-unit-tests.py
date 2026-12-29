#!/usr/bin/env python3
"""Run the package's unit tests in a bounded number of batched test processes.

usage: scripts/run-unit-tests.py [-c release|debug] [--scratch-path DIR]
                                 [--jobs N] [--timings PATH] [--report PATH]
                                 [--filter REGEX] [--test-cpu-limit SECONDS]
                                 [--test-wall-limit SECONDS]
                                 [--build-limit SECONDS]

`swift test --parallel` starts one `xctest` process per test; loading the test
bundle costs about 0.1 s of CPU each time, which across ~1600 tests is a third
of the suite's CPU time. This runner builds and lists the tests with
`swift test list`, packs the XCTest cases of each bundle into batches, and runs
the batches on N worker slots, one `xctest` process per batch:

- Each test's duration is estimated from the timings file the previous run
  wrote (unknown tests get UNKNOWN_ESTIMATE). A test estimated at BATCH_TARGET
  seconds or more runs alone; lighter tests are packed into batches of up to
  BATCH_TARGET seconds. Batches start longest first, so the slowest tests do
  not end up last on an otherwise idle machine.
- A test whose last outcome was skipped is marked in the timings file. The time
  a skip took says nothing about the test's run time once its tier is switched
  on, so it is no estimate: each marked test runs alone, and these batches start
  before all others.
- The tests of a FIXTURE_GROUPS entry read one expensive static fixture, which
  every process that touches it builds again. The selected, unmarked ones run in
  one process of their own, whatever their estimates. A listed name that is no
  longer a test fails the run.
- Swift Testing tests (listed with a trailing `()`) run in one in-process
  `swift test --disable-xctest` pass, which parallelizes them itself.

The run is fail-closed: a failing test, a test process that crashes, a test
that never reports a result, a nonzero exit without a reported failure, or a
Swift Testing pass that does not report the expected test count all fail the
run. When a test crashes its process, the tests of that batch that had not
started run again in a new batch, so one crash hides no other result.

A hung test stops the run, and a slow machine must not: parallel runs slow each
other by an order of magnitude in wall-clock time. The test limit is therefore
CPU time (--test-cpu-limit), which a looping test keeps piling up and load
barely changes. --test-wall-limit is a loose backstop for a test that is
blocked and uses no CPU. Both count since the last `Test Case` line of an
`xctest` batch, so they bound each test and also a hang outside a test (bundle
load, class setUp); they bound the Swift Testing pass as a whole. A build step
has only a wall-clock limit (--build-limit). On a limit the runner kills every
child with all its descendants, names the test or batch that was running, and
exits 124; on SIGINT, SIGTERM or SIGHUP it kills them too. A SIGKILL of the
runner cannot be handled and leaves them. --filter runs only the tests whose id
matches the regular expression.

XCTest prints its `Test Case` lines on unbuffered stderr; a test's own output
goes to block-buffered stdout, which can split a merged line, so results are
parsed from stderr alone. A test in a nested XCTestCase class
(`Module.Outer.Inner/test`) cannot be selected with `xctest -XCTest` and is
reported as having no result.

Per-test durations are written back to the timings file (default
`<scratch>/noirpx-test-timings.tsv`) as `seconds<TAB>test` lines, with a third
column `skipped` on a marked test, whose seconds stay those of its last real run
if one is recorded; the mark goes when the test passes or fails. With --report
they also go to a TSV of `seconds<TAB>status<TAB>test` lines for
scripts/test-timings.sh. They are wall-clock times inside one process while
other batches run, not CPU times.
Environment variables such as NOIRPX_SLOW_TESTS pass through to every test.

The runner re-executes itself once, after its arguments are checked, as
`<slot wrapper> heavy 2 <python> <runner> <args>`, whoever started it. The
wrapper is $NOIRPX_SLOT_WRAPPER, else the loop's installed with-slot.sh under
$HOME; with neither, or with NOIRPX_SLOT_WRAPPER set to nothing, the run does not
queue. It so holds a machine-wide heavy slot before any timer or limit starts. The
wrapper must exec its command (the pid marks the re-executed run); under a
caller that already holds a slot it execs at once.

process_tree and kill_trees follow scripts/hosted-test-watchdog.py's bounded
versions and constants, but the runner keeps its own copy: it also reads the
`time=` column for the CPU limit, and that script's self-test shims match its
three-column read. Neither script imports the other. The kill reads the process
table for at most KILL_TREES_SECONDS in all; when ps hangs or fails it kills the
processes already stopped and each child's process group, so a descendant in a
group of its own that no read saw survives. A CPU sample whose read fails or
passes CPU_SAMPLE_PS_SECONDS is skipped, with one `note:` line per run_limited
call (one build, batch or Swift Testing pass); until a sample succeeds only the
wall-clock limit applies.
"""
import argparse
import concurrent.futures
import os
import re
import signal
import subprocess
import sys
import tempfile
import threading
import time

BATCH_TARGET = 3.0        # seconds of estimated test time per batch
UNKNOWN_ESTIMATE = 0.5    # estimate for a test with no recorded duration
MAX_BATCH_TESTS = 200     # keeps the -XCTest argument a reasonable length
# Tests that read one expensive lazily built static fixture; each group runs in
# one process. List only tests that read the fixture, all of one module. A
# reader missing here still runs correctly, but builds the fixture again.
FIXTURE_GROUPS = (
    # BossArenaGenerationTests.worlds: twelve generated level-8 worlds.
    tuple("SimulationCoreTests.BossArenaGenerationTests/" + name for name in (
        "testArenaKeepsSpawnGoalVaultsAndStructures",
        "testArenaKeepsTheSpawnShaft",
        "testArenaMatchesTheTemplateAndOverlapsNothing",
        "testClosedDoorSealsTheArena",
        "testDoorIsReachableFromTheBottomRow",
        "testEverySeedHasOneArenaAndRepeats",
        "testNoLooseMaterialBesideTheDoor",
        "testOpenRouteFromSpawnToDoorAndGoal",
    )),
)
# Limits in seconds; see "A hung test stops the run" above.
TEST_CPU_LIMIT = 900
TEST_WALL_LIMIT = 3600
BUILD_LIMIT = 3600
TIMEOUT_EXIT = 124
POLL_SECONDS = 0.5
CPU_SAMPLE_SECONDS = 5    # most batches end before the first sample
# Whole-call bound for kill_trees, all its process-table reads together. The
# loop reads the table at least twice (the scan that stops the tree, then an
# empty rescan). Each read must finish by the deadline minus KILL_PS_REAP_SECONDS,
# so two 6 s reads (12 s) fit with 2 s to spare; a busy host has taken over 5 s
# for one read.
KILL_TREES_SECONDS = 15
# Time kept inside that budget to SIGKILL and reap a ps that has not finished.
KILL_PS_REAP_SECONDS = 1
# Bound for one CPU-sample read of the process table (run_limited); a busy
# host has taken over 5 s for one read. A read that fails or passes it skips
# that sample.
CPU_SAMPLE_PS_SECONDS = 10

XCTEST_ID = re.compile(r"^([A-Za-z_][A-Za-z0-9_]*)\.([A-Za-z_][A-Za-z0-9_.]*)/([A-Za-z_][A-Za-z0-9_]*)$")
# Swift Testing ids end in a parameter list; a global @Test function has no
# type part: `Module/function()`, `Module.Suite/function(_:)`.
SWIFT_TESTING_ID = re.compile(r"^([A-Za-z_][A-Za-z0-9_]*)[./]\S*\(\S*\)$")
# Build progress lines contain spaces; a space-free line with a `/` is a test id.
TEST_ID_LIKE = re.compile(r"^\S+/\S+$")
CASE_LINE = re.compile(
    r"^Test Case '-\[(\S+) (\S+)\]' (started|passed|failed|skipped)"
    r"(?: \((\d+(?:\.\d+)?) seconds\))?")
SWIFT_TESTING_SUMMARY = re.compile(r"Test run with (\d+) tests?\b.*\b(passed|failed)")

# Reentrant: a signal handler runs on the main thread, which may hold either.
print_lock = threading.RLock()
# Held while a child starts or is forgotten. abort() never releases it, so no
# child can start behind its back.
children_lock = threading.RLock()
children = set()
wait_marks = set()  # slot-wait mark files; abort() removes them (os._exit skips cleanup)


def log(message=""):
    with print_lock:
        print(message, flush=True)


def send(pid, number):
    try:
        os.kill(pid, number)
    except (ProcessLookupError, PermissionError):
        pass  # already gone


def cpu_seconds(text):
    """Parse the `time` column of ps ([[hours:]minutes:]seconds)."""
    seconds = 0.0
    for part in text.split(":"):
        seconds = seconds * 60 + float(part)
    return seconds


def process_tree(roots, deadline):
    """{pid: CPU seconds} for the roots' process groups and all descendants.
    The process table is read until `deadline` (a time.monotonic() value), less
    KILL_PS_REAP_SECONDS kept to kill the reader; a read that has not finished
    raises subprocess.TimeoutExpired and one that fails raises
    CalledProcessError. The reader runs in its own session so a timeout kills
    its whole process group: subprocess.run would kill only the child and
    leave a child of it holding the pipe."""
    command = ["ps", "-axo", "pid=,ppid=,pgid=,time="]
    if deadline - time.monotonic() <= KILL_PS_REAP_SECONDS:
        raise subprocess.TimeoutExpired(command, 0)
    reader = subprocess.Popen(command, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                              text=True, start_new_session=True)
    try:
        table, _ = reader.communicate(
            timeout=max(0.0, deadline - time.monotonic() - KILL_PS_REAP_SECONDS))
    finally:
        if reader.returncode is None:
            try:
                os.killpg(reader.pid, signal.SIGKILL)
            except (ProcessLookupError, PermissionError):
                pass
            try:
                reader.wait(timeout=KILL_PS_REAP_SECONDS)
            except subprocess.TimeoutExpired:
                pass
            try:
                reader.stdout.close()
            except OSError:
                pass
    if reader.returncode != 0:
        raise subprocess.CalledProcessError(reader.returncode, command)
    rows = []
    for line in table.splitlines():
        pid, parent, group, used = line.split()
        rows.append((int(pid), int(parent), int(group), cpu_seconds(used)))
    found = {pid for pid, _, group, _ in rows if pid in roots or group in roots}
    while True:
        more = {pid for pid, parent, _, _ in rows if parent in found} - found
        if not more:
            return {pid: used for pid, _, _, used in rows if pid in found}
        found |= more


def kill_trees(roots):
    """SIGKILL every process under the roots. Killing the roots' process groups
    is not enough: `swift test` starts its test processes in groups of their
    own. Each process is stopped first, so none forks or reparents unseen; the
    tree stays stopped while the table is read again, which is harmless. All
    the reads together take at most KILL_TREES_SECONDS. If the process table
    cannot be read (a read fails or the deadline passes), the already stopped
    processes and the roots' process groups are killed instead, so a descendant
    in its own process group that no earlier read saw survives; this never
    raises."""
    deadline = time.monotonic() + KILL_TREES_SECONDS
    stopped = set()
    while True:
        try:
            found = set(process_tree(roots, deadline)) - stopped
        except (OSError, subprocess.SubprocessError, ValueError):
            for pid in stopped:
                send(pid, signal.SIGKILL)
            for root in roots:
                try:
                    os.killpg(root, signal.SIGKILL)
                except (ProcessLookupError, PermissionError):
                    pass
            return
        if not found:
            break
        for pid in found:
            send(pid, signal.SIGSTOP)
        stopped |= found
    for pid in stopped:
        send(pid, signal.SIGKILL)


def abort(code, message):
    """Kill every child and its descendants, report why, and exit the runner.

    Exits whatever fails on the way: it still holds children_lock, so if it
    raised instead (the report goes to a pipe nobody reads any more), the main
    thread would wait for workers that wait for that lock, forever."""
    try:
        children_lock.acquire()
        kill_trees({child.pid for child in children})
        for child in children:
            child.wait()
        for mark in list(wait_marks):
            try:
                os.unlink(mark)
            except OSError:
                pass
        print_lock.acquire()
        os.write(sys.stdout.fileno(), (message + "\n").encode(errors="replace"))
    finally:
        os._exit(code)


def on_signal(number, _frame):
    abort(128 + number, "error: stopped by signal %d; test processes killed" % number)


def read_back(handle):
    handle.seek(0)
    return handle.read().decode(errors="replace")


def run_limited(args, cwd, describe, wall_limit, cpu_limit=None, progress=None,
                merge_stderr=True):
    """Run args in a new process group and return a CompletedProcess.

    The runner aborts when the run passes wall_limit seconds, or its process
    tree uses cpu_limit CPU seconds. With `progress` (a pattern), both restart
    at every stderr line that matches it. They also restart while the child
    waits for a loop build slot: the slot shim touches the file named by
    NOIRPX_SLOT_WAIT_MARK on every poll, and time queued is not time hung (a
    child queued behind a holder that never exits is bounded by the loop's own
    stall check, not here).
    describe(stderr, stdout) names what was running, for the report."""
    with tempfile.TemporaryFile() as out, tempfile.TemporaryFile() as err, \
            tempfile.NamedTemporaryFile(prefix="slot-wait-") as wait_mark:
        wait_marks.add(wait_mark.name)

        def written(handle, offset=0):
            # pread leaves the offset the child writes at alone.
            return os.pread(handle.fileno(), os.fstat(handle.fileno()).st_size - offset, offset)

        with children_lock:
            child = subprocess.Popen(args, cwd=cwd, stdout=out,
                                     stderr=subprocess.STDOUT if merge_stderr else err,
                                     env={**os.environ, "NOIRPX_SLOT_WAIT_MARK": wait_mark.name},
                                     start_new_session=True)
            children.add(child)
        since = time.monotonic()
        next_sample = since + CPU_SAMPLE_SECONDS
        cpu_before, cpu_used = None, 0.0
        sample_failed = False
        offset, partial = 0, b""
        queued_at = os.fstat(wait_mark.fileno()).st_mtime
        while True:
            try:
                child.wait(timeout=POLL_SECONDS)
                break
            except subprocess.TimeoutExpired:
                pass
            now = time.monotonic()
            waited_at = os.fstat(wait_mark.fileno()).st_mtime
            if waited_at != queued_at:
                queued_at = waited_at
                since, next_sample = now, now + CPU_SAMPLE_SECONDS
                cpu_before, cpu_used = None, 0.0
            if progress:
                data = written(err, offset)
                offset += len(data)
                lines = (partial + data).split(b"\n")
                partial = lines.pop()
                if any(progress.match(line.decode(errors="replace")) for line in lines):
                    since, next_sample = now, now + CPU_SAMPLE_SECONDS
                    cpu_before, cpu_used = None, 0.0
            if cpu_limit and now >= next_sample:
                next_sample = now + min(CPU_SAMPLE_SECONDS, cpu_limit)
                try:
                    total = sum(process_tree({child.pid}, now + CPU_SAMPLE_PS_SECONDS).values())
                except (OSError, subprocess.SubprocessError, ValueError) as error:
                    if not sample_failed:
                        sample_failed = True
                        log("note: CPU sample failed (%s); the CPU limit is not checked until a "
                            "sample succeeds, the wall-clock limit still applies" % error)
                else:
                    if cpu_before is None:
                        cpu_before = total
                    cpu_used = total - cpu_before
            if cpu_limit and cpu_used >= cpu_limit:
                reason = "CPU limit of %ds" % cpu_limit
            elif now - since >= wall_limit:
                reason = "wall-clock limit of %ds" % wall_limit
            else:
                continue
            stdout = written(out).decode(errors="replace")
            stderr = written(err).decode(errors="replace")
            tail = "\n".join((stdout + stderr).splitlines()[-20:])
            used = ", %.0fs CPU" % cpu_used if cpu_limit else ""
            abort(TIMEOUT_EXIT, "--- last output\n%s\nTIMEOUT (%s): %s\n"
                  "error: %.0fs wall%s without progress; all test processes killed and the "
                  "run is incomplete. Find the loop or the wait before running it again."
                  % (tail, reason, describe(stderr, stdout), now - since, used))
        wait_marks.discard(wait_mark.name)
        with children_lock:
            children.discard(child)
        return subprocess.CompletedProcess(args, child.returncode, read_back(out),
                                           None if merge_stderr else read_back(err))


def run_capture(args, cwd, limit=BUILD_LIMIT):
    return run_limited(args, cwd, lambda *_: " ".join(args), limit)


def list_tests(root, configuration, scratch, limit):
    """Build the test bundles and list every test id; exit on failure."""
    result = run_capture(["swift", "test", "list", "-c", configuration,
                          "--scratch-path", scratch], root, limit)
    if result.returncode != 0:
        sys.stdout.write(result.stdout)
        sys.exit("error: swift test list failed (exit %d)" % result.returncode)
    xctests, swift_testing = [], []
    for line in result.stdout.splitlines():
        line = line.strip()
        if SWIFT_TESTING_ID.match(line):
            swift_testing.append(line)
        elif XCTEST_ID.match(line):
            xctests.append(line)
        elif TEST_ID_LIKE.match(line):
            sys.exit("error: unrecognized test id from swift test list: %s" % line)
    if not xctests and not swift_testing:
        sys.stdout.write(result.stdout)
        sys.exit("error: swift test list reported no tests")
    return xctests, swift_testing


def bin_path(root, configuration, scratch, limit):
    result = run_capture(["swift", "build", "-c", configuration,
                          "--scratch-path", scratch, "--show-bin-path"], root, limit)
    if result.returncode != 0:
        sys.stdout.write(result.stdout)
        sys.exit("error: swift build --show-bin-path failed")
    return result.stdout.strip().splitlines()[-1]


def read_timings(path):
    """Return ({test: seconds}, tests whose last outcome was skipped)."""
    durations, skipped = {}, set()
    try:
        with open(path) as handle:
            for line in handle:
                parts = line.rstrip("\n").split("\t")
                if len(parts) == 2 or parts[2:] == ["skipped"]:
                    try:
                        durations[parts[1]] = float(parts[0])
                    except ValueError:
                        continue
                    if len(parts) == 3:
                        skipped.add(parts[1])
                    else:
                        skipped.discard(parts[1])
    except FileNotFoundError:
        pass
    return durations, skipped


def write_tsv(path, rows):
    directory = os.path.dirname(path)
    if directory:
        os.makedirs(directory, exist_ok=True)
    temporary = path + ".tmp"
    with open(temporary, "w") as handle:
        for row in rows:
            handle.write("\t".join(row) + "\n")
    os.replace(temporary, path)


def make_batches(tests, estimate, skipped=frozenset()):
    """Pack tests into per-module batches, heaviest first, after one batch for
    each test in skipped; the estimate of those only orders them. The other
    tests of each fixture group form one batch of their own, of any size."""
    alone = sorted((t for t in tests if t in skipped), key=lambda t: (-estimate(t), t))
    remaining = [t for t in tests if t not in skipped]
    batches = []
    for group in FIXTURE_GROUPS:
        members = [t for t in remaining if t in group]
        if members:
            batches.append((sum(estimate(t) for t in members),
                            members[0].split(".", 1)[0], members))
            remaining = [t for t in remaining if t not in group]
    by_module = {}
    for test in remaining:
        by_module.setdefault(test.split(".", 1)[0], []).append(test)
    for module, module_tests in by_module.items():
        module_tests.sort(key=lambda t: (-estimate(t), t))
        open_batches = []
        for test in module_tests:
            cost = estimate(test)
            if cost >= BATCH_TARGET:
                batches.append((cost, module, [test]))
                continue
            for index, (total, members) in enumerate(open_batches):
                if total + cost <= BATCH_TARGET and len(members) < MAX_BATCH_TESTS:
                    open_batches[index] = (total + cost, members + [test])
                    break
            else:
                open_batches.append((cost, [test]))
        batches.extend((total, module, members) for total, members in open_batches)
    batches.sort(key=lambda batch: -batch[0])
    return [(estimate(t), t.split(".", 1)[0], [t]) for t in alone] + batches


def running_in_batch(module, tests, stderr):
    """Name the XCTest case a batch was in, or the batch when it was in none."""
    open_tests = []
    for line in stderr.splitlines():
        match = CASE_LINE.match(line)
        if not match:
            continue
        test = "%s/%s" % match.groups()[:2]
        if match.group(3) == "started":
            open_tests.append(test)
        elif test in open_tests:
            open_tests.remove(test)
    if open_tests:
        return "test %s" % ", ".join(open_tests)
    return "no test running in the %s batch of %d: %s" % (module, len(tests), ", ".join(tests))


def run_batch(xctest, bundles, root, module, tests, limits):
    """Run one batch; return ({test: (status, seconds)}, output, exit code)."""
    result = run_limited([xctest, "-XCTest", ",".join(tests), bundles[module]], root,
                         lambda stderr, _: running_in_batch(module, tests, stderr),
                         *limits, progress=CASE_LINE, merge_stderr=False)
    outcomes, started = {}, set()
    for line in result.stderr.splitlines():
        match = CASE_LINE.match(line)
        if not match:
            continue
        class_name, method, status, seconds = match.groups()
        test = "%s/%s" % (class_name, method)
        if status == "started":
            started.add(test)
        else:
            outcomes[test] = (status, float(seconds or 0))
    crashed = [t for t in tests if t in started and t not in outcomes]
    for test in crashed:
        outcomes[test] = ("crashed", 0.0)
    output = result.stderr + ("\n--- test stdout ---\n" + result.stdout if result.stdout else "")
    return outcomes, output, result.returncode


def running_in_swift_testing(output):
    started = re.findall(r"^\S+ Test (.+?) started\.$", output, re.MULTILINE)
    ended = set(re.findall(r"^\S+ Test (.+?) (?:passed|failed|skipped)\b", output, re.MULTILINE))
    unfinished = [name for name in started if name != "run" and name not in ended]
    return "Swift Testing pass, unfinished: %s" % (", ".join(unfinished) or "unknown")


def run_swift_testing(root, configuration, scratch, expected, name_filter, limits):
    args = ["swift", "test", "--skip-build", "--disable-xctest",
            "-c", configuration, "--scratch-path", scratch]
    if name_filter:
        args += ["--filter", name_filter]
    result = run_limited(args, root, lambda _, stdout: running_in_swift_testing(stdout),
                         *limits)
    # SwiftPM runs the pass once per test bundle and prints one summary each.
    summaries = SWIFT_TESTING_SUMMARY.findall(result.stdout)
    counted = sum(int(count) for count, _ in summaries) if summaries else -1
    ok = (result.returncode == 0 and counted == expected
          and all(outcome == "passed" for _, outcome in summaries))
    return ok, counted, result.stdout


def take_heavy_slot():
    """Re-execute this runner under the slot wrapper, once per process."""
    wrapper = os.environ.get("NOIRPX_SLOT_WRAPPER")
    if wrapper is None:
        installed = os.path.expanduser(
            "~/.config/opencode/skills/noirpx-loop-v2/scripts/with-slot.sh")
        wrapper = installed if os.access(installed, os.X_OK) else ""
    if not wrapper or os.environ.get("NOIRPX_SLOT_SELF") == str(os.getpid()):
        return
    os.environ["NOIRPX_SLOT_SELF"] = str(os.getpid())  # exec keeps the pid
    sys.stdout.flush()
    os.execv(wrapper, [wrapper, "heavy", "2", sys.executable, sys.argv[0], *sys.argv[1:]])


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("-c", "--configuration", default="release",
                        choices=["release", "debug"])
    parser.add_argument("--scratch-path", default=".build")
    parser.add_argument("--jobs", type=int, default=os.cpu_count() or 4)
    parser.add_argument("--timings", help="per-test duration file "
                        "(default <scratch>/noirpx-test-timings.tsv)")
    parser.add_argument("--report", help="write seconds/status/test TSV here")
    parser.add_argument("--filter", help="run only tests whose id matches this regex")
    parser.add_argument("--test-cpu-limit", type=int, default=TEST_CPU_LIMIT,
                        help="CPU seconds without test progress (default %(default)s)")
    parser.add_argument("--test-wall-limit", type=int, default=TEST_WALL_LIMIT,
                        help="wall seconds without test progress (default %(default)s)")
    parser.add_argument("--build-limit", type=int, default=BUILD_LIMIT,
                        help="wall seconds per build step (default %(default)s)")
    options = parser.parse_args()
    if options.jobs < 1:
        parser.error("--jobs must be at least 1")
    limits = (options.test_wall_limit, options.test_cpu_limit)
    if min(limits + (options.build_limit,)) < 1:
        parser.error("limits must be at least 1 second")
    root = os.getcwd()
    if not os.path.isfile(os.path.join(root, "Package.swift")):
        sys.exit("error: run from the package root (no Package.swift in %s)" % root)
    take_heavy_slot()
    # The Swift Testing "started" lines must be on disk when a pass is killed.
    os.environ["NSUnbufferedIO"] = "YES"
    for number in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
        signal.signal(number, on_signal)

    scratch = options.scratch_path
    timings_path = options.timings or os.path.join(scratch, "noirpx-test-timings.tsv")

    started_at = time.monotonic()
    xctests, swift_testing = list_tests(root, options.configuration, scratch,
                                        options.build_limit)
    listed = set(xctests)
    for test in (t for group in FIXTURE_GROUPS for t in group):
        if test not in listed:
            sys.exit("error: FIXTURE_GROUPS names %s, which is not a listed test" % test)
    if options.filter:
        try:
            pattern = re.compile(options.filter)
        except re.error as error:
            sys.exit("error: bad --filter: %s" % error)
        xctests = [t for t in xctests if pattern.search(t)]
        swift_testing = [t for t in swift_testing if pattern.search(t)]
        if not xctests and not swift_testing:
            sys.exit("error: --filter %r matches no test" % options.filter)
    build_seconds = time.monotonic() - started_at
    log("built and listed %d XCTest and %d Swift Testing tests in %.0fs"
        % (len(xctests), len(swift_testing), build_seconds))

    products = bin_path(root, options.configuration, scratch, options.build_limit)
    bundles = {}
    for module in sorted({t.split(".", 1)[0] for t in xctests}):
        bundle = os.path.join(products, module + ".xctest")
        if not os.path.isdir(bundle):
            sys.exit("error: test bundle not found: %s" % bundle)
        bundles[module] = bundle
    xctest = run_capture(["xcrun", "--find", "xctest"], root).stdout.strip()
    if not os.path.isfile(xctest):
        sys.exit("error: xcrun could not find xctest")

    recorded, recorded_skips = read_timings(timings_path)
    estimate = lambda test: recorded.get(test, UNKNOWN_ESTIMATE)
    batches = make_batches(xctests, estimate, recorded_skips)

    outcomes = {}
    failure_outputs = []
    processes = 0
    state_lock = threading.Lock()
    test_start = time.monotonic()

    batch_errors = []

    def execute(module, tests, retry_allowed):
        nonlocal processes
        batch_outcomes, output, code = run_batch(xctest, bundles, root, module, tests,
                                                 limits)
        rerun = []
        with state_lock:
            processes += 1
            outcomes.update(batch_outcomes)
            missing = [t for t in tests if t not in batch_outcomes]
            bad = [t for t in tests if batch_outcomes.get(t, ("",))[0] in ("failed", "crashed")]
            if retry_allowed and any(batch_outcomes.get(t, ("",))[0] == "crashed" for t in tests):
                rerun, missing = missing, []
            for test in missing:
                outcomes[test] = ("no result", 0.0)
            if bad or missing:
                failure_outputs.append("--- %s batch of %d (exit %d): %s\n%s"
                                       % (module, len(tests), code, ", ".join(bad + missing), output))
            elif code != 0:
                # Every test reported success, yet the process failed: fail closed.
                batch_errors.append(module)
                failure_outputs.append("--- %s batch of %d exited %d with no failed test\n%s"
                                       % (module, len(tests), code, output))
        if rerun:
            log("rerunning %d unstarted tests after a crash in %s" % (len(rerun), module))
            execute(module, rerun, False)

    with concurrent.futures.ThreadPoolExecutor(max_workers=options.jobs) as pool:
        # The Swift Testing pass always runs, so tests the listing missed
        # still show up as a count mismatch.
        # A filter that matches no Swift Testing test leaves nothing to run.
        futures = []
        swift_testing_future = None
        if swift_testing or not options.filter:
            swift_testing_future = pool.submit(
                run_swift_testing, root, options.configuration, scratch,
                len(swift_testing), options.filter, limits)
            futures.append(swift_testing_future)
        for _, module, tests in batches:
            futures.append(pool.submit(execute, module, tests, True))
        for future in concurrent.futures.as_completed(futures):
            future.result()
        swift_testing_result = (swift_testing_future.result() if swift_testing_future
                                else (True, 0, ""))
    test_seconds = time.monotonic() - test_start

    for output in failure_outputs:
        log(output)
    swift_testing_ok, counted, output = swift_testing_result
    if not swift_testing_ok:
        log("--- Swift Testing pass: expected %d tests, reported %d\n%s"
            % (len(swift_testing), counted, output))

    counts = {}
    for test in xctests:
        status = outcomes.get(test, ("no result", 0.0))[0]
        counts[status] = counts.get(status, 0) + 1
    bad_tests = sorted(t for t in xctests
                       if outcomes.get(t, ("no result",))[0] not in ("passed", "skipped"))

    durations, skipped = dict(recorded), set(recorded_skips)
    for test, (status, seconds) in outcomes.items():
        if status in ("passed", "failed"):
            durations[test] = seconds
            skipped.discard(test)
        elif status == "skipped":
            durations.setdefault(test, seconds)
            skipped.add(test)
    write_tsv(timings_path, sorted(
        ("%.3f" % s, t, "skipped") if t in skipped else ("%.3f" % s, t)
        for t, s in durations.items() if t in listed))
    if options.report:
        rows = [("%.3f" % outcomes.get(t, ("", 0.0))[1],
                 outcomes.get(t, ("no result",))[0], t) for t in xctests]
        rows.sort(key=lambda row: (-float(row[0]), row[2]))
        write_tsv(options.report, rows)

    log("xctest: %s in %d processes, %d batches planned, %d jobs, %.0fs"
        % (", ".join("%d %s" % (n, s) for s, n in sorted(counts.items())),
           processes, len(batches), options.jobs, test_seconds))
    log("swift-testing: %d tests %s" % (len(swift_testing),
                                         "passed" if swift_testing_ok else "FAILED"))
    if bad_tests:
        log("failed: " + ", ".join(bad_tests))
    if batch_errors:
        log("batches that exited nonzero without a failed test: %d" % len(batch_errors))
    return 0 if not bad_tests and not batch_errors and swift_testing_ok else 1


if __name__ == "__main__":
    sys.exit(main())
