#!/usr/bin/env python3
"""Run the package's unit tests in a bounded number of batched test processes.

usage: scripts/run-unit-tests.py [-c release|debug] [--scratch-path DIR]
                                 [--jobs N] [--timings PATH] [--report PATH]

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
- Swift Testing tests (listed with a trailing `()`) run in one in-process
  `swift test --disable-xctest` pass, which parallelizes them itself.

The run is fail-closed: a failing test, a test process that crashes, a test
that never reports a result, a nonzero exit without a reported failure, or a
Swift Testing pass that does not report the expected test count all fail the
run. When a test crashes its process, the tests of that batch that had not
started run again in a new batch, so one crash hides no other result.

XCTest prints its `Test Case` lines on unbuffered stderr; a test's own output
goes to block-buffered stdout, which can split a merged line, so results are
parsed from stderr alone. A test in a nested XCTestCase class
(`Module.Outer.Inner/test`) cannot be selected with `xctest -XCTest` and is
reported as having no result.

Per-test durations are written back to the timings file (default
`<scratch>/noirpx-test-timings.tsv`) and, with --report, to a TSV of
`seconds<TAB>status<TAB>test` lines for scripts/test-timings.sh. They are
wall-clock times inside one process while other batches run, not CPU times.
Environment variables such as NOIRPX_SLOW_TESTS pass through to every test.
"""
import argparse
import concurrent.futures
import os
import re
import subprocess
import sys
import threading
import time

BATCH_TARGET = 3.0        # seconds of estimated test time per batch
UNKNOWN_ESTIMATE = 0.5    # estimate for a test with no recorded duration
MAX_BATCH_TESTS = 200     # keeps the -XCTest argument a reasonable length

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

print_lock = threading.Lock()


def log(message=""):
    with print_lock:
        print(message, flush=True)


def run_capture(args, cwd, env=None):
    return subprocess.run(args, cwd=cwd, env=env, stdout=subprocess.PIPE,
                          stderr=subprocess.STDOUT, text=True, errors="replace")


def list_tests(root, configuration, scratch):
    """Build the test bundles and list every test id; exit on failure."""
    result = run_capture(["swift", "test", "list", "-c", configuration,
                          "--scratch-path", scratch], root)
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


def bin_path(root, configuration, scratch):
    result = run_capture(["swift", "build", "-c", configuration,
                          "--scratch-path", scratch, "--show-bin-path"], root)
    if result.returncode != 0:
        sys.stdout.write(result.stdout)
        sys.exit("error: swift build --show-bin-path failed")
    return result.stdout.strip().splitlines()[-1]


def read_timings(path):
    timings = {}
    try:
        with open(path) as handle:
            for line in handle:
                parts = line.rstrip("\n").split("\t")
                if len(parts) == 2:
                    try:
                        timings[parts[1]] = float(parts[0])
                    except ValueError:
                        pass
    except FileNotFoundError:
        pass
    return timings


def write_tsv(path, rows):
    directory = os.path.dirname(path)
    if directory:
        os.makedirs(directory, exist_ok=True)
    temporary = path + ".tmp"
    with open(temporary, "w") as handle:
        for row in rows:
            handle.write("\t".join(row) + "\n")
    os.replace(temporary, path)


def make_batches(tests, estimate):
    """Pack tests into per-module batches, heaviest first."""
    by_module = {}
    for test in tests:
        by_module.setdefault(test.split(".", 1)[0], []).append(test)
    batches = []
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
    return batches


def run_batch(xctest, bundles, root, module, tests):
    """Run one batch; return ({test: (status, seconds)}, output, exit code)."""
    result = subprocess.run([xctest, "-XCTest", ",".join(tests), bundles[module]],
                            cwd=root, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                            text=True, errors="replace")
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


def run_swift_testing(root, configuration, scratch, expected):
    result = run_capture(["swift", "test", "--skip-build", "--disable-xctest",
                          "-c", configuration, "--scratch-path", scratch], root)
    # SwiftPM runs the pass once per test bundle and prints one summary each.
    summaries = SWIFT_TESTING_SUMMARY.findall(result.stdout)
    counted = sum(int(count) for count, _ in summaries) if summaries else -1
    ok = (result.returncode == 0 and counted == expected
          and all(outcome == "passed" for _, outcome in summaries))
    return ok, counted, result.stdout


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("-c", "--configuration", default="release",
                        choices=["release", "debug"])
    parser.add_argument("--scratch-path", default=".build")
    parser.add_argument("--jobs", type=int, default=os.cpu_count() or 4)
    parser.add_argument("--timings", help="per-test duration file "
                        "(default <scratch>/noirpx-test-timings.tsv)")
    parser.add_argument("--report", help="write seconds/status/test TSV here")
    options = parser.parse_args()
    if options.jobs < 1:
        parser.error("--jobs must be at least 1")

    root = os.getcwd()
    if not os.path.isfile(os.path.join(root, "Package.swift")):
        sys.exit("error: run from the package root (no Package.swift in %s)" % root)
    scratch = options.scratch_path
    timings_path = options.timings or os.path.join(scratch, "noirpx-test-timings.tsv")

    started_at = time.monotonic()
    xctests, swift_testing = list_tests(root, options.configuration, scratch)
    build_seconds = time.monotonic() - started_at
    log("built and listed %d XCTest and %d Swift Testing tests in %.0fs"
        % (len(xctests), len(swift_testing), build_seconds))

    products = bin_path(root, options.configuration, scratch)
    bundles = {}
    for module in sorted({t.split(".", 1)[0] for t in xctests}):
        bundle = os.path.join(products, module + ".xctest")
        if not os.path.isdir(bundle):
            sys.exit("error: test bundle not found: %s" % bundle)
        bundles[module] = bundle
    xctest = run_capture(["xcrun", "--find", "xctest"], root).stdout.strip()
    if not os.path.isfile(xctest):
        sys.exit("error: xcrun could not find xctest")

    recorded = read_timings(timings_path)
    estimate = lambda test: recorded.get(test, UNKNOWN_ESTIMATE)
    batches = make_batches(xctests, estimate)

    outcomes = {}
    failure_outputs = []
    processes = 0
    state_lock = threading.Lock()
    test_start = time.monotonic()

    batch_errors = []

    def execute(module, tests, retry_allowed):
        nonlocal processes
        batch_outcomes, output, code = run_batch(xctest, bundles, root, module, tests)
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
        swift_testing_future = pool.submit(run_swift_testing, root, options.configuration,
                                           scratch, len(swift_testing))
        futures = [swift_testing_future]
        for _, module, tests in batches:
            futures.append(pool.submit(execute, module, tests, True))
        for future in concurrent.futures.as_completed(futures):
            future.result()
        swift_testing_result = swift_testing_future.result()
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

    merged = dict(recorded)
    merged.update({t: s for t, (status, s) in outcomes.items()
                   if status in ("passed", "failed", "skipped")})
    listed = set(xctests)
    write_tsv(timings_path, sorted((("%.3f" % s), t) for t, s in merged.items() if t in listed))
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
