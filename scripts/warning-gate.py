#!/usr/bin/env python3
"""Fail when the build warnings differ from Tests/WarningBaseline.txt.

usage: scripts/warning-gate.py [--update | --print] [--logs FILE...]

Run from the package root. The gate builds clean, into .build/warning-gate,
because an incremental build does not repeat the warnings of files it does not
recompile. The three builds cover the Swift package with its tests, the macOS
app with AppleHostTests, and the iOS app.

A warning's fingerprint is its file and message, with the number of places in
that file that report it, so edits that only move lines change nothing.

A new warning fails the gate: fix it. A fixed warning fails it too, until
--update lowers the baseline, so it cannot come back. --update never adds an
entry. --print writes what the build reports in baseline format. --logs reads
saved build logs instead of building.

The gate also fails when the baseline has entries that the branch's fork point
on main lacks. Only the project owner re-records a larger one (a toolchain
update, say), with WARNING_GATE_ALLOW_GROWTH=1.
"""
import argparse
import collections
import os
import re
import shutil
import subprocess
import sys

BASELINE = "Tests/WarningBaseline.txt"
SCRATCH = ".build/warning-gate"


def xcodebuild(name, destination, action):
    return (name, ["xcodebuild", "-project", "Noirpx.xcodeproj", "-scheme", "Noirpx",
                   "-configuration", "Debug", "-destination", destination,
                   "-derivedDataPath", "%s/%s" % (SCRATCH, name),
                   "CODE_SIGNING_ALLOWED=NO", action])


BUILDS = [
    ("package", ["swift", "build", "--build-tests", "-c", "release",
                 "-Xswiftc", "-enable-testing",
                 "--scratch-path", SCRATCH + "/package"]),
    xcodebuild("macos", "platform=macOS,arch=arm64", "build-for-testing"),
    xcodebuild("ios-simulator", "generic/platform=iOS Simulator", "build"),
]

ANSI = re.compile(r"\x1b\][^\x07\x1b]*(?:\x07|\x1b\\)|\x1b\[[0-9;]*m")
# The source excerpt under a diagnostic repeats its text.
EXCERPT = re.compile(r"^\s*\d*\s*\|")
LOCATED = re.compile(r"^(/[^:]+|[\w.][^:]*):(\d+):(\d+): warning: (.*)$")
UNLOCATED = re.compile(r"(?:^|: |\] )warning: (.*)$")
# The diagnostic group ends the message. SwiftPM's progress output can cut into
# the link around the group name, so drop all that follows its opening.
GROUP = re.compile(r" \[#.*$")
# Some tool messages name a place in their own text.
POSITION = re.compile(r"(\.swift):\d+:\d+")


def warnings_in(text, root):
    """The distinct (file, line, column, message) warnings in a build log."""
    found = set()
    prefix = root.rstrip("/") + "/"
    for line in text.splitlines():
        line = ANSI.sub("", line).rstrip()
        if EXCERPT.match(line):
            continue
        located = LOCATED.match(line)
        if located:
            path, row, column, message = located.groups()
        else:
            unlocated = UNLOCATED.search(line)
            if not unlocated:
                continue
            path, row, column, message = "-", 0, 0, unlocated.group(1)
        if path.startswith(prefix):
            path = path[len(prefix):]
        message = POSITION.sub(r"\1", GROUP.sub("", message.replace(prefix, "")))
        found.add((path, int(row), int(column), message))
    return found


def fingerprints(found):
    return collections.Counter((path, message) for path, _, _, message in found)


def render(counts):
    return "".join("%d\t%s\t%s\n" % (counts[key], key[0], key[1]) for key in sorted(counts))


def parse_baseline(text, name):
    counts = collections.Counter()
    for number, line in enumerate(text.splitlines(), 1):
        fields = line.split("\t")
        if len(fields) != 3 or not fields[0].isdigit():
            sys.exit("error: %s:%d is not 'count<TAB>file<TAB>message'" % (name, number))
        counts[(fields[1], fields[2])] = int(fields[0])
    return counts


def read_baseline(path):
    if not os.path.isfile(path):
        sys.exit("error: %s is missing" % path)
    with open(path, encoding="utf-8") as handle:
        return parse_baseline(handle.read(), path)


def git(*args):
    """The command's output, or None when git cannot answer."""
    result = subprocess.run(("git",) + args, capture_output=True, text=True)
    return result.stdout if result.returncode == 0 else None


def check_not_grown(baseline):
    """Exit when the branch added to the baseline it forked from main with."""
    if os.environ.get("WARNING_GATE_ALLOW_GROWTH") == "1":
        return
    fork = git("merge-base", "HEAD", "main")
    committed = fork and git("show", "%s:%s" % (fork.strip(), BASELINE))
    if committed is None:
        return
    grown = baseline - parse_baseline(committed, "main:" + BASELINE)
    if grown:
        print("warning-gate: FAIL, %s has entries main does not; fix those "
              "warnings instead:" % BASELINE)
        for path, message in sorted(grown):
            print("  %s: %s" % (path, message))
        sys.exit(1)


def build(root):
    shutil.rmtree(SCRATCH, ignore_errors=True)
    os.makedirs(SCRATCH)
    found = set()
    for name, command in BUILDS:
        log_path = "%s/%s.log" % (SCRATCH, name)
        print("warning-gate: clean build %s (log %s)" % (name, log_path),
              file=sys.stderr, flush=True)
        with open(log_path, "wb") as log:
            status = subprocess.call(command, stdout=log, stderr=subprocess.STDOUT)
        with open(log_path, encoding="utf-8", errors="replace") as log:
            text = log.read()
        if status != 0:
            print("\n".join(text.splitlines()[-40:]))
            sys.exit("error: warning-gate build %s failed (exit %d)" % (name, status))
        found |= warnings_in(text, root)
    return found


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    action = parser.add_mutually_exclusive_group()
    action.add_argument("--update", action="store_true")
    action.add_argument("--print", action="store_true", dest="show")
    parser.add_argument("--logs", nargs="+")
    options = parser.parse_args()
    root = os.getcwd()
    if not os.path.isfile("Package.swift"):
        sys.exit("error: run from the package root")

    if not options.show:
        # Both fail before the slow builds.
        check_not_grown(read_baseline(BASELINE))
    if options.logs:
        found = set()
        for path in options.logs:
            with open(path, encoding="utf-8", errors="replace") as log:
                found |= warnings_in(log.read(), root)
    else:
        found = build(root)
    current = fingerprints(found)
    if options.show:
        sys.stdout.write(render(current))
        return 0

    baseline = read_baseline(BASELINE)
    added = current - baseline
    fixed = baseline - current
    if added:
        print("warning-gate: FAIL, %d new warning(s):" % sum(added.values()))
        # Every place with that message: the baseline does not say which is new.
        for path, row, column, message in sorted(found):
            if (path, message) in added:
                print("  %s:%d:%d: %s" % (path, row, column, message))
        return 1
    if fixed:
        if options.update:
            with open(BASELINE, "w", encoding="utf-8") as handle:
                handle.write(render(current))
            print("warning-gate: baseline lowered by %d to %d"
                  % (sum(fixed.values()), sum(current.values())))
            return 0
        print("warning-gate: FAIL, %d warning(s) fixed but still in %s; run "
              "'python3 scripts/warning-gate.py --update' and commit it:"
              % (sum(fixed.values()), BASELINE))
        for path, message in sorted(fixed):
            print("  %s: %s" % (path, message))
        return 1
    print("warning-gate: PASS, %d baselined warning(s), none new" % sum(current.values()))
    return 0


if __name__ == "__main__":
    sys.exit(main())
