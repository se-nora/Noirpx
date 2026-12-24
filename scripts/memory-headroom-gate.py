#!/usr/bin/env python3
"""Wait for enough free memory to start the hosted tests, or refuse.

usage: scripts/memory-headroom-gate.py [--probe CMD] [--bound S]
       [--interval S] [--probe-timeout S]

The options are for scripts/test-memory-headroom-gate.sh only; checks.sh passes
none. Each duration is a whole number of seconds, at least 1.

Every --interval the probe reads total memory, the percentage of it that is
available (kern.memorystatus_level) and swap use (information only). Exit 0 as
soon as free memory reaches NEEDED_MB, 75 when it is still short at --bound,
70 when the probe fails, hangs past --probe-timeout or prints anything but its
three lines, 2 on a usage error. Memory free at the start does not predict the
middle of a run.
"""

import argparse
import importlib.util
import os
import re
import subprocess
import sys
import time

# Loading the bounded runner from its script must leave no __pycache__ behind.
sys.dont_write_bytecode = True
_spec = importlib.util.spec_from_file_location(
    "hosted_test_watchdog",
    os.path.join(os.path.dirname(os.path.abspath(__file__)), "hosted-test-watchdog.py"))
_watchdog = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(_watchdog)
run_bounded = _watchdog.run_bounded

# The measured peak of the hosted tests, 1934 MB, plus a 1138 MB margin. Source:
# Goals/Merged/checks-hosted-host-low-swap-kill/0.424.1.hosted-host-memory-profile.md
# ## Result, one run of 1030 tests; the run-to-run spread was not measured.
NEEDED_MB = 3072
# The heavy slot is held while the gate waits.
BOUND_SECONDS = 600
INTERVAL_SECONDS = 10
# A loaded machine took more than 5 s for one ps.
PROBE_TIMEOUT_SECONDS = 30
REFUSED_EXIT = 75
PROBE_ERROR_EXIT = 70
BYTES_PER_MB = 1024 * 1024

DEFAULT_PROBE = ["/usr/bin/env", "LC_ALL=C", "/usr/sbin/sysctl",
                 "hw.memsize", "kern.memorystatus_level", "vm.swapusage"]

_NUMBER = r"[0-9]{1,20}(?:\.[0-9]{1,20})?"
PROBE_LINES = {
    "hw.memsize": re.compile(r"hw\.memsize: ([0-9]{1,20})"),
    "kern.memorystatus_level": re.compile(r"kern\.memorystatus_level: ([0-9]{1,20})"),
    "vm.swapusage": re.compile(
        rf"vm\.swapusage: total = ({_NUMBER})M\s+used = ({_NUMBER})M\s+"
        rf"free = {_NUMBER}M(?:\s+\(encrypted\))?"),
}


class ProbeError(Exception):
    pass


class MissingLine(ProbeError):
    pass


def seconds(text):
    value = int(text)
    if value < 1:
        raise argparse.ArgumentTypeError(f"{value} is less than 1")
    return value


def parse_args(argv):
    parser = argparse.ArgumentParser(
        description="Wait for enough free memory to start the hosted tests, or refuse.")
    parser.add_argument("--probe", metavar="CMD", help="self-test only")
    parser.add_argument("--bound", type=seconds, default=BOUND_SECONDS, help="self-test only")
    parser.add_argument("--interval", type=seconds, default=INTERVAL_SECONDS,
                        help="self-test only")
    parser.add_argument("--probe-timeout", type=seconds, default=PROBE_TIMEOUT_SECONDS,
                        help="self-test only")
    return parser.parse_args(argv)


def parse_probe(text):
    """(total bytes, available percent, swap used MB, swap total MB) from the
    probe's output: each of PROBE_LINES exactly once and no other line."""
    found = {}
    for line in (raw.strip() for raw in text.splitlines()):
        if not line:
            continue
        shown = ascii(line[:200])
        for name, pattern in PROBE_LINES.items():
            match = pattern.fullmatch(line)
            if match:
                break
        else:
            raise ProbeError(f"unexpected line {shown}")
        if name in found:
            raise ProbeError(f"{name} given twice: {shown}")
        if name == "hw.memsize" and int(match[1]) == 0:
            raise ProbeError(f"{name} out of range: {shown}")
        if name == "kern.memorystatus_level" and int(match[1]) > 100:
            raise ProbeError(f"{name} out of range: {shown}")
        found[name] = match.groups()
    for name in PROBE_LINES:
        if name not in found:
            raise MissingLine(f"no {name} line")
    swap_total, swap_used = found["vm.swapusage"]
    return (int(found["hw.memsize"][0]), int(found["kern.memorystatus_level"][0]),
            int(float(swap_used)), int(float(swap_total)))


def read_probe(command, timeout):
    try:
        probe = run_bounded(command, timeout, stderr=subprocess.PIPE)
    except subprocess.TimeoutExpired:
        raise ProbeError(f"did not finish within {timeout} s")
    except OSError as error:
        raise ProbeError(f"cannot start: {error}")
    errors = probe.stderr.strip()
    shown = ascii(errors[-200:])
    if probe.returncode != 0:
        status = (f"exit code {probe.returncode}" if probe.returncode > 0
                  else f"signal {-probe.returncode}")
        raise ProbeError(f"{status}: {shown}" if errors else status)
    try:
        return parse_probe(probe.stdout)
    except MissingLine as error:
        # sysctl may report an unknown name on stderr and still exit 0.
        if not errors:
            raise
        raise ProbeError(f"{error}; stderr: {shown}")


def main():
    args = parse_args(sys.argv[1:])
    command = DEFAULT_PROBE if args.probe is None else ["/bin/sh", "-c", args.probe]
    start = time.monotonic()
    while True:
        try:
            total, level, swap_used, swap_total = read_probe(command, args.probe_timeout)
        except ProbeError as error:
            print(f"error: memory probe failed: {error}", file=sys.stderr, flush=True)
            return PROBE_ERROR_EXIT
        free_mb = total * level // 100 // BYTES_PER_MB
        print(f"memory headroom: total {total // BYTES_PER_MB} MB, free {free_mb} MB ({level}%), "
              f"swap used {swap_used} MB of {swap_total} MB, needed {NEEDED_MB} MB", flush=True)
        if free_mb >= NEEDED_MB:
            return 0
        elapsed = time.monotonic() - start
        if elapsed >= args.bound:
            print("error: not enough free memory to start the hosted tests: "
                  f"free {free_mb} MB, need {NEEDED_MB} MB", file=sys.stderr, flush=True)
            return REFUSED_EXIT
        print(f"memory headroom: waiting, {int(elapsed)} s of {args.bound} s", flush=True)
        time.sleep(min(args.interval, args.bound - elapsed))


if __name__ == "__main__":
    sys.exit(main())
