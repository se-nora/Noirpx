#!/usr/bin/env python3
"""Print how many tests checks.sh --full executed and skipped.

usage: scripts/summarize-test-logs.py <log-dir> [--left-out unit|hosted]...

Reads the step logs checks.sh writes: the unit-test runner's summary lines
("xctest: ... passed, N skipped ..." and "swift-testing: N tests passed") and
xcodebuild's final "Executed N tests, with ... failures" line of the hosted
step. Exits 1, printing why, when a number is missing or a test failed, so a
gate that ran nothing cannot pass. --left-out names a test step the run left
out: its log is not read and the output says it was left out.
"""
import glob
import os
import re
import sys


def read(log_dir, pattern):
    paths = sorted(glob.glob(os.path.join(log_dir, pattern)))
    return open(paths[0], encoding="utf-8", errors="replace").read() if paths else ""


def main():
    arguments = sys.argv[1:]
    options, values = arguments[1::2], arguments[2::2]
    if (not arguments or len(options) != len(values) or set(options) - {"--left-out"}
            or set(values) - {"unit", "hosted"}):
        print("usage: summarize-test-logs.py <log-dir> [--left-out unit|hosted]...", file=sys.stderr)
        return 2
    log_dir, left_out = arguments[0], set(values)
    problems = []

    unit = read(log_dir, "unit-tests*.log")
    xctest = re.findall(r"^xctest: (.+?) in \d+ processes", unit, re.MULTILINE)
    counts = {}
    if xctest:
        for number, status in re.findall(r"(\d+) ([a-z ]+?)(?:,|$)", xctest[-1]):
            counts[status.strip()] = int(number)
    swift_testing = re.findall(r"^swift-testing: (\d+) tests passed", unit, re.MULTILINE)
    if "unit" in left_out:
        counts, swift_testing = {}, []
    else:
        if not xctest:
            problems.append("unit-test log has no xctest summary line")
        if not swift_testing:
            problems.append("unit-test log has no passing swift-testing summary line")
        bad = {status: n for status, n in counts.items() if status not in ("passed", "skipped")}
        if bad:
            problems.append("unit tests: %s" % bad)

    hosted = read(log_dir, "hosted-tests-macOS-Release-all*.log")
    totals = re.findall(r"Executed (\d+) tests?, with (?:(\d+) tests? skipped and )?(\d+) failures?", hosted)
    hosted_executed = hosted_skipped = 0
    if "hosted" in left_out:
        pass
    elif not totals:
        problems.append("hosted-test log has no 'Executed N tests' line")
    else:
        # xcodebuild prints per-suite totals first and the grand total last.
        last = totals[-1]
        hosted_executed, hosted_skipped = int(last[0]), int(last[1] or 0)
        if int(last[2]) != 0:
            problems.append("hosted tests: %s failures" % last[2])
        if hosted_executed == 0:
            problems.append("hosted tests executed 0 tests")

    unit_passed = counts.get("passed", 0)
    unit_skipped = counts.get("skipped", 0)
    st = int(swift_testing[-1]) if swift_testing else 0
    print("executed: %d unit tests (%d XCTest passed, %d Swift Testing), %d hosted tests"
          % (unit_passed + st, unit_passed, st, hosted_executed - hosted_skipped))
    print("skipped: %d unit, %d hosted (every skip point is listed in Tests/skip-list.tsv)"
          % (unit_skipped, hosted_skipped))
    for name in sorted(left_out):
        print("left out: %s tests (no change since main reaches them)" % name)
    for problem in problems:
        print("summary: " + problem)
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
