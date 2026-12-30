#!/usr/bin/env python3
"""Fail-closed inventory of the tests that checks.sh --full runs.

usage: scripts/check-test-inventory.py [--root DIR]

Fails (exit 1, one line per problem) when

  * a directory under Tests/ holds Swift files but is not a testTarget in
    Package.swift, or a testTarget has no directory;
  * a *Tests directory at the top level is neither AppleHostTests (an app
    target, checked below) nor iOSDeviceTests (the one suite outside the gate,
    it needs a physical iPhone);
  * a Swift file under AppleHostTests/ is not compiled into the AppleHostTests
    target of Noirpx.xcodeproj;
  * a test script, gate or smoke test in scripts/ (test-*, *-gate.*,
    *-smoke.*, *-check.*, verify_*) is not named in the --full case of
    scripts/checks.sh;
  * the number of skip points (XCTSkip, XCTSkipIf, XCTSkipUnless, .disabled(,
    .enabled(if:) in a test file differs from Tests/skip-list.tsv, which lists
    every file that may skip with its count and the reason. A listed file with
    no skip point, an unreadable list line, or an empty reason also fails.
"""
import argparse
import os
import re
import sys

SKIP_POINT = re.compile(r"\bXCTSkip(?:If|Unless)?\s*\(|\.disabled\s*\(|\.enabled\s*\(\s*if\s*:")
GATE_SCRIPT = re.compile(r"^(test-.*|.*-gate\..*|.*-smoke\..*|.*-check\..*|verify_.*)\.(sh|py)$|"
                         r"^(test-.*|.*-gate|.*-smoke|.*-check|verify_.*)\.(sh|py)$")
OUTSIDE_GATE = {"iOSDeviceTests"}
# Measurement tool, not a test: prints per-test durations.
NOT_A_GATE = {"test-timings.sh"}
HOSTED = "AppleHostTests"


def swift_files(directory):
    for base, _dirs, names in os.walk(directory):
        for name in sorted(names):
            if name.endswith(".swift"):
                yield os.path.join(base, name)


def code_lines(path):
    with open(path, encoding="utf-8") as handle:
        for number, line in enumerate(handle, 1):
            stripped = line.lstrip()
            if stripped.startswith("//"):
                continue
            yield number, line


def check_targets(root, problems):
    package = open(os.path.join(root, "Package.swift"), encoding="utf-8").read()
    declared = set(re.findall(r"\.testTarget\(\s*name:\s*\"([^\"]+)\"", package))
    tests_dir = os.path.join(root, "Tests")
    present = set()
    if os.path.isdir(tests_dir):
        for name in sorted(os.listdir(tests_dir)):
            full = os.path.join(tests_dir, name)
            if os.path.isdir(full) and any(True for _ in swift_files(full)):
                present.add(name)
            elif os.path.isfile(full) and name.endswith(".swift"):
                problems.append("Tests/%s is a Swift file outside every test target" % name)
    for name in sorted(present - declared):
        problems.append("Tests/%s holds Swift files but is not a testTarget in Package.swift" % name)
    for name in sorted(declared - present):
        problems.append("testTarget %s in Package.swift has no Swift files under Tests/%s" % (name, name))
    for name in sorted(os.listdir(root)):
        if name.endswith("Tests") and name != "Tests" and os.path.isdir(os.path.join(root, name)):
            if name not in OUTSIDE_GATE and name != HOSTED:
                problems.append("%s/ is a test directory that no gate step runs" % name)


def check_hosted(root, problems):
    hosted_dir = os.path.join(root, HOSTED)
    if not os.path.isdir(hosted_dir):
        return
    project = open(os.path.join(root, "Noirpx.xcodeproj", "project.pbxproj"), encoding="utf-8").read()
    compiled = set(re.findall(r"/\* (\S+\.swift) in Sources \*/ = \{isa = PBXBuildFile", project))
    for path in swift_files(hosted_dir):
        name = os.path.basename(path)
        if name not in compiled:
            problems.append("%s/%s is in no target of Noirpx.xcodeproj" % (HOSTED, name))


def full_case(checks_text):
    start = re.search(r"^\s*--full(?:\|--merge)?\)\s*$", checks_text, re.MULTILINE)
    if not start:
        return None
    end = re.search(r"^\s*;;\s*$", checks_text[start.end():], re.MULTILINE)
    return checks_text[start.end():start.end() + end.start()] if end else None


def check_scripts(root, problems):
    scripts_dir = os.path.join(root, "scripts")
    checks_path = os.path.join(scripts_dir, "checks.sh")
    text = open(checks_path, encoding="utf-8").read()
    full = full_case(text)
    if full is None:
        problems.append("scripts/checks.sh has no --full case")
        return
    # Helper functions above the mode switch (build_and_gate calls the warning
    # gate) count as called by --full; comments never count.
    preamble = text[:text.index("\ncase ")] if "\ncase " in text else ""
    full = "\n".join(line for line in (preamble + "\n" + full).splitlines()
                     if not line.lstrip().startswith("#"))
    for name in sorted(os.listdir(scripts_dir)):
        if GATE_SCRIPT.match(name) and name not in NOT_A_GATE and not re.search(r"(?<![\w-])" + re.escape(name) + r"(?![\w-])", full):
            problems.append("scripts/%s is a test or gate script that checks.sh --full never calls" % name)


def read_skip_list(root, problems):
    path = os.path.join(root, "Tests", "skip-list.tsv")
    entries = {}
    if not os.path.isfile(path):
        problems.append("Tests/skip-list.tsv is missing")
        return entries
    with open(path, encoding="utf-8") as handle:
        for number, line in enumerate(handle, 1):
            line = line.rstrip("\n")
            if not line.strip() or line.startswith("#"):
                continue
            fields = line.split("\t")
            if len(fields) != 3 or not fields[1].isdigit() or int(fields[1]) < 1 or not fields[2].strip():
                problems.append("Tests/skip-list.tsv:%d needs <path>, <count >= 1>, <reason> separated by tabs" % number)
                continue
            if fields[0] in entries:
                problems.append("Tests/skip-list.tsv:%d lists %s twice" % (number, fields[0]))
                continue
            entries[fields[0]] = int(fields[1])
    return entries


def check_skips(root, problems):
    listed = read_skip_list(root, problems)
    found = {}
    for directory in (os.path.join(root, "Tests"), os.path.join(root, HOSTED)):
        if not os.path.isdir(directory):
            continue
        for path in swift_files(directory):
            count = sum(len(SKIP_POINT.findall(line)) for _n, line in code_lines(path))
            if count:
                found[os.path.relpath(path, root)] = count
    for path, count in sorted(found.items()):
        if path not in listed:
            problems.append("%s has %d skip point(s) and is not in Tests/skip-list.tsv" % (path, count))
        elif listed[path] != count:
            problems.append("%s has %d skip point(s) but Tests/skip-list.tsv says %d" % (path, count, listed[path]))
    for path in sorted(set(listed) - set(found)):
        problems.append("Tests/skip-list.tsv lists %s, which has no skip point" % path)
    return found


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--root", default=os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
    root = os.path.abspath(parser.parse_args().root)
    problems = []
    check_targets(root, problems)
    check_hosted(root, problems)
    check_scripts(root, problems)
    found = check_skips(root, problems)
    for problem in problems:
        print("inventory: " + problem)
    if problems:
        print("inventory: FAILED (%d problems)" % len(problems))
        return 1
    print("inventory: ok (%d files with skip points, %d skip points, all listed)"
          % (len(found), sum(found.values())))
    return 0


if __name__ == "__main__":
    sys.exit(main())
