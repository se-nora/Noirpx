#!/usr/bin/env python3
"""Keep track of the processes of checks.sh's test lanes, and stop them all.

usage: scripts/stop-lanes.py record --seen <file> <lane pid>...
       scripts/stop-lanes.py stop --grace <seconds> --group <pgid> --seen <file> <lane pid>...

A lane is a background child of the calling shell. `record` adds to <file> the
pid and start time of every lane and of every process whose parent is a live,
already recorded one. It never removes a line, so the children of a lane that
was killed alone stay known although their parent is now 1. When the process
table cannot be read the file stays as it is.

`stop` records once more and then ends every recorded process that is still
alive. It sends SIGTERM to the lanes, then to the recorded processes in process
group <pgid> (that of checks.sh). Those outside it, such as a build or xcodebuild
with its test host, belong to build-limit.py and hosted-test-watchdog.py: a
SIGTERM of their own would make the watchdog take xcodebuild's end for a normal
one and leave the test host running. What is alive after <seconds>, processes
started meanwhile included, is killed with its whole tree, one printed line for
each process.

Not covered: a process that starts and loses its parent between two calls.

Exit codes: 0, also when `record` could not read the process table; 1 when a
process outlived the kill; 2 on a usage error.
"""

import argparse
import importlib.util
import os
import signal
import subprocess
import sys
import time

# Loading the tree killer from its script must leave no __pycache__ behind.
sys.dont_write_bytecode = True
_spec = importlib.util.spec_from_file_location(
    "hosted_test_watchdog",
    os.path.join(os.path.dirname(os.path.abspath(__file__)), "hosted-test-watchdog.py"))
_watchdog = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(_watchdog)

PS_TIMEOUT_SECONDS = 5
POLL_SECONDS = 0.5
KILL_WAIT_SECONDS = 5


def read_table():
    """{pid: (parent, group, start time, command)} without zombies, or None when
    the process table cannot be read."""
    try:
        text = _watchdog.run_bounded(
            ["env", "LC_ALL=C", "ps", "-axo", "pid=,ppid=,pgid=,stat=,lstart=,comm="],
            PS_TIMEOUT_SECONDS, check=True).stdout
        table = {}
        for line in text.splitlines():
            fields = line.split(None, 9)
            if not fields[3].startswith("Z"):
                table[int(fields[0])] = (int(fields[1]), int(fields[2]), " ".join(fields[4:9]),
                                         fields[9] if len(fields) > 9 else "?")
        return table
    except (OSError, subprocess.SubprocessError, ValueError, IndexError):
        return None


class Seen:
    """The recorded processes, {(pid, start time)}, and their file."""

    def __init__(self, path, lanes):
        self.path, self.lanes = path, lanes
        self.entries = set()
        try:
            with open(path, encoding="utf-8") as file:
                for line in file:
                    pid, started = line.rstrip("\n").split("\t")
                    self.entries.add((int(pid), started))
        except FileNotFoundError:
            pass

    def live(self, table):
        return {pid for pid, started in self.entries
                if pid in table and table[pid][2] == started}

    def update(self):
        """Read the process table, add what is new and return the table, or None
        when it cannot be read."""
        table = read_table()
        if table is None:
            return None
        before = len(self.entries)
        for pid in self.lanes:
            # Only a child of the calling shell: not a later owner of the pid.
            if pid in table and table[pid][0] == os.getppid():
                self.entries.add((pid, table[pid][2]))
        found = self.live(table)
        while True:
            more = {pid for pid, row in table.items() if row[0] in found} - found
            if not more:
                break
            found |= more
        self.entries |= {(pid, table[pid][2]) for pid in found}
        if len(self.entries) != before:
            with open(self.path + ".part", "w", encoding="utf-8") as file:
                file.writelines("%d\t%s\n" % entry for entry in sorted(self.entries))
            os.replace(self.path + ".part", self.path)
        return table


def in_group(pid, group):
    try:
        return os.getpgid(pid) == group
    except (ProcessLookupError, PermissionError):
        return False


def stop(seen, group, grace):
    deadline = time.monotonic() + grace
    table = seen.update()
    # Without a table, the recorded pids still in checks.sh's process group.
    # Start times cannot be compared then, and the caller may share that group,
    # so membership only narrows which reused pid could be signalled.
    alive = (seen.live(table) if table is not None
             else {pid for pid, _ in seen.entries if in_group(pid, group)})
    for pid in seen.lanes:
        if pid in alive:
            _watchdog.send(pid, signal.SIGTERM)
    for pid in alive - set(seen.lanes):
        if in_group(pid, group):
            _watchdog.send(pid, signal.SIGTERM)

    names = {}
    while True:
        table = seen.update()
        if table is not None:
            alive = seen.live(table)
            names.update((pid, table[pid][3]) for pid in alive)
            if not alive:
                return 0
        if time.monotonic() >= deadline:
            break
        time.sleep(POLL_SECONDS)

    killed = _watchdog.kill_trees(alive)
    for pid in alive:
        # kill_trees reaches only group leaders when it cannot read the table.
        _watchdog.send(pid, signal.SIGKILL)
    for pid in sorted(killed | alive):
        print("    killed %d %s" % (pid, names.get(pid, "")), flush=True)
    deadline = time.monotonic() + KILL_WAIT_SECONDS
    while True:
        table = seen.update()
        left = seen.live(table) if table is not None else alive
        if not left:
            return 0
        if time.monotonic() >= deadline:
            print("error: stop-lanes: still alive or unknown after the kill: %s"
                  % " ".join(map(str, sorted(left))), file=sys.stderr)
            return 1
        time.sleep(POLL_SECONDS)


def main():
    parser = argparse.ArgumentParser(allow_abbrev=False)
    parser.add_argument("action", choices=("record", "stop"))
    parser.add_argument("--seen", required=True)
    parser.add_argument("--grace", type=int)
    parser.add_argument("--group", type=int)
    parser.add_argument("lanes", type=int, nargs="+")
    args = parser.parse_args()
    if args.action == "stop" and (args.grace is None or args.group is None):
        parser.error("stop needs --grace and --group")
    seen = Seen(args.seen, args.lanes)
    if args.action == "stop":
        return stop(seen, args.group, args.grace)
    seen.update()
    return 0


if __name__ == "__main__":
    sys.exit(main())
