#!/usr/bin/env python3
"""Fail when build logs report a warning that Tests/WarningBaseline.txt lacks.

usage: scripts/warning-gate.py [--print] --logs FILE...

Run from the package root, on the logs of builds that just ran. Package.swift
and the Xcode project settings turn every Swift warning into an error, so a
Swift warning stops the build itself; what reaches the gate are the warnings
of the linker and the build tools.

A warning's fingerprint is its file and message, with the number of places in
that file that report it, so edits that only move lines change nothing.

A warning the baseline lacks, or reported in more places than it lists, fails
the gate: fix it. A baselined warning missing from the logs passes: a tool
prints its warnings only when the step that emits them runs, and an
incremental build skips steps whose inputs did not change. After fixing a
baselined warning, lower the baseline by editing Tests/WarningBaseline.txt by
hand.

The gate also fails when the baseline has entries that the branch's fork point
on main lacks. Only the project owner re-records a larger one (a toolchain
update, say): --print writes what the logs report in baseline format, and
WARNING_GATE_ALLOW_GROWTH=1 lets the gate accept it.

The logs are judged against the legitimate baseline, so a branch cannot hide a
warning by listing it: the entries that both the file and the fork point have;
whichever of the two can be read when the other cannot (none when neither can);
the file alone with WARNING_GATE_ALLOW_GROWTH=1.

Exit codes: 0 pass; 1 a warning the legitimate baseline lacks, a missing or
empty log, a run outside the package root, or a crash; 2 usage; 3 the logs hold
no such warning but the baseline itself is at fault (grown, malformed or
missing).
"""
import argparse
import collections
import os
import re
import subprocess
import sys

BASELINE = "Tests/WarningBaseline.txt"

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


def read_logs(paths, root):
    """The warnings in all the logs; a missing or empty log is an error."""
    found = set()
    for path in paths:
        if not os.path.isfile(path):
            sys.exit("error: build log %s is missing" % path)
        with open(path, encoding="utf-8", errors="replace") as log:
            text = log.read()
        if not text:
            sys.exit("error: build log %s is empty" % path)
        found |= warnings_in(text, root)
    return found


def fingerprints(found):
    return collections.Counter((path, message) for path, _, _, message in found)


def render(counts):
    return "".join("%d\t%s\t%s\n" % (counts[key], key[0], key[1]) for key in sorted(counts))


class BaselineError(Exception):
    """A baseline cannot be read; the message says why."""


def parse_baseline(text, name):
    counts = collections.Counter()
    for number, line in enumerate(text.splitlines(), 1):
        fields = line.split("\t")
        if len(fields) != 3 or not fields[0].isdigit():
            raise BaselineError("error: %s:%d is not 'count<TAB>file<TAB>message'" % (name, number))
        counts[(fields[1], fields[2])] = int(fields[0])
    return counts


def read_baseline(path):
    if not os.path.isfile(path):
        raise BaselineError("error: %s is missing" % path)
    with open(path, encoding="utf-8") as handle:
        return parse_baseline(handle.read(), path)


def git(*args):
    """The command's output, or None when git cannot answer."""
    result = subprocess.run(("git",) + args, capture_output=True, text=True)
    return result.stdout if result.returncode == 0 else None


def fork_baseline():
    """The baseline the branch forked from main with, and what is wrong with
    it: (None, None) when git cannot answer."""
    fork = git("merge-base", "HEAD", "main")
    committed = fork and git("show", "%s:%s" % (fork.strip(), BASELINE))
    if committed is None:
        return None, None
    try:
        return parse_baseline(committed, "main:" + BASELINE), None
    except BaselineError as error:
        return None, str(error)


def legitimate_baseline():
    """The counts the logs are judged against, and the messages about what is
    wrong with the baseline itself."""
    problems = []
    try:
        working = read_baseline(BASELINE)
    except BaselineError as error:
        working = None
        problems.append(str(error))
    if working is not None and os.environ.get("WARNING_GATE_ALLOW_GROWTH") == "1":
        return working, problems
    committed, problem = fork_baseline()
    if problem:
        problems.append(problem)
    if working is None:
        return collections.Counter() if committed is None else committed, problems
    if committed is None:
        return working, problems
    grown = working - committed
    if grown:
        problems.append("warning-gate: FAIL, %s has entries main does not; fix those "
                        "warnings instead:" % BASELINE)
        problems.extend("  %s: %s" % key for key in sorted(grown))
    return working & committed, problems


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--print", action="store_true", dest="show")
    parser.add_argument("--logs", nargs="+", required=True)
    options = parser.parse_args()
    root = os.getcwd()
    if not os.path.isfile("Package.swift"):
        sys.exit("error: run from the package root")

    found = read_logs(options.logs, root)
    current = fingerprints(found)
    if options.show:
        sys.stdout.write(render(current))
        return 0

    baseline, problems = legitimate_baseline()
    for line in problems:
        print(line, file=sys.stderr)
    added = current - baseline
    if added:
        print("warning-gate: FAIL, %d new warning(s):" % sum(added.values()))
        # Every place with that message: the baseline does not say which is new.
        for path, row, column, message in sorted(found):
            if (path, message) in added:
                print("  %s:%d:%d: %s" % (path, row, column, message))
        return 1
    if problems:
        return 3
    print("warning-gate: PASS, %d warning(s) in %d log(s), all baselined "
          "(%d baselined not reported by these builds)"
          % (sum(current.values()), len(options.logs),
             sum((baseline - current).values())))
    return 0


if __name__ == "__main__":
    sys.exit(main())
