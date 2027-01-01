#!/usr/bin/env python3
"""Keep track of the processes of checks.sh's test lanes, and stop them all.

usage: scripts/stop-lanes.py record --seen <file> <lane pid>...
       scripts/stop-lanes.py stop --grace <seconds> --seen <file> <lane pid>...

A lane is a background child of the calling shell that leads a process group of
its own. What it starts stays in that group unless it leaves it, also after its
parent is gone. `record` adds to <file> the pid and start time of every lane, of
every process in a lane's group and of every process whose parent is a live,
already recorded one. It never removes a line, so a process that has left its
lane's group stays known after its parent ends. A group once seen without a
member is noted there too and left alone from then on, as its id can be reused.
When the process table cannot be read, only those notes are added.

`stop` records once more and sends SIGTERM to every lane's group. Processes
outside them, such as a build or xcodebuild with its test host, belong to
build-limit.py and hosted-test-watchdog.py: a SIGTERM of their own would make
the watchdog take xcodebuild's end for a normal one and leave the test host
running. What is alive after <seconds>, processes started meanwhile included, is
killed with its whole tree, one printed line for each process, and so are the
lanes' groups.

A signal to the process group of the calling shell does not reach the lanes; the
shell's trap has to run `stop`. `stop` moves to a process group of its own as it
starts, so SIGKILL of the shell's group, sent after SIGTERM, does not end it: it
goes on without the shell to the end of the grace and the kill, and exits up to
<seconds> and the waits for the process table later. SIGKILL of that group before
`stop` has moved (while the trap and Python start), and SIGKILL of the shell or
of its group with no signal before it, leave the lanes running with all they
started. Only a build under build-limit.py notices that checks.sh is gone and
kills its command.

Not covered: a process that has left its lane's group and loses its parent
between two calls. A lane that no call saw while the calling shell lived: once
the shell is gone, its live lane shell cannot be told from a later owner of the
pid, and its group is left alone. Without a process table only the lanes' groups
are signalled and killed, and `stop` returns 1, as it cannot tell what is outside
them.

Exit codes: 0, also when `record` could not read the process table; 1 when a
process outlived the kill or `stop` ends without a process table; 2 on a usage
error.
"""

import os
import signal
import sys

# The calling shell, read before anything slow: os.getppid() becomes 1 (launchd)
# once the shell is gone. The process group is the shell's until `stop` leaves it.
CALLER = os.getppid()
CALLER_GROUP = os.getpgrp()
# `stop` leaves that group before its other imports, so that SIGKILL of the group
# does not end it with lanes left to kill. Outside it, a terminal write must not
# stop the process.
if sys.argv[1:2] == ["stop"]:
    os.setpgid(0, 0)
    signal.signal(signal.SIGTTOU, signal.SIG_IGN)

import argparse
import importlib.util
import subprocess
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
    """The recorded processes, {(pid, start time)}, the lanes whose groups have
    ended, and their file."""

    def __init__(self, path, lanes):
        self.path, self.lanes = path, lanes
        self.entries, self.ended = set(), set()
        try:
            with open(path, encoding="utf-8") as file:
                for line in file:
                    first, second = line.rstrip("\n").split("\t")
                    if first == "ended":
                        self.ended.add(int(second))
                    else:
                        self.entries.add((int(first), second))
        except FileNotFoundError:
            pass

    def live(self, table):
        return {pid for pid, started in self.entries
                if pid in table and table[pid][2] == started}

    def groups(self, table):
        """The lanes' process groups that have members. The lane's pid names its
        group also after the lane itself is gone. `table` may be None."""
        found = []
        for group in self.lanes:
            # Never the calling shell's group, which its caller may share, nor
            # this process's own.
            if group in self.ended or group in (CALLER_GROUP, os.getpgrp()):
                continue
            try:
                os.killpg(group, 0)
            except ProcessLookupError:
                self.ended.add(group)
                continue
            except PermissionError:
                pass
            # A process with the lane's pid that is neither a child of the calling
            # shell nor recorded is a later owner of the pid. A child of launchd
            # is none of the shell's, also when the shell is gone.
            leader = table.get(group) if table is not None else None
            if leader is None or leader[0] == CALLER != 1 or (group, leader[2]) in self.entries:
                found.append(group)
        return found

    def update(self):
        """Read the process table, add what is new and return the table, or None
        when it cannot be read."""
        before = len(self.entries), len(self.ended)
        table = read_table()
        groups = self.groups(table)
        if table is not None:
            for pid in self.lanes:
                # Only a child of the calling shell: not a later owner of the pid.
                if pid in table and table[pid][0] == CALLER != 1:
                    self.entries.add((pid, table[pid][2]))
            found = self.live(table)
            found |= {pid for pid, row in table.items() if row[1] in groups}
            while True:
                more = {pid for pid, row in table.items() if row[0] in found} - found
                if not more:
                    break
                found |= more
            self.entries |= {(pid, table[pid][2]) for pid in found}
        if (len(self.entries), len(self.ended)) != before:
            with open(self.path + ".part", "w", encoding="utf-8") as file:
                file.writelines("%d\t%s\n" % entry for entry in sorted(self.entries))
                file.writelines("ended\t%d\n" % group for group in sorted(self.ended))
            os.replace(self.path + ".part", self.path)
        return table


def signal_groups(groups, number):
    for group in groups:
        try:
            os.killpg(group, number)
        except (ProcessLookupError, PermissionError):
            pass


def stop(seen, grace):
    deadline = time.monotonic() + grace
    signal_groups(seen.groups(seen.update()), signal.SIGTERM)

    alive, names = set(), {}
    while True:
        table = seen.update()
        if table is not None:
            alive = seen.live(table)
            names.update((pid, table[pid][3]) for pid in alive)
            if not alive:
                return 0
        elif not alive and not seen.groups(table):
            break
        if time.monotonic() >= deadline:
            break
        time.sleep(POLL_SECONDS)

    killed = set()
    if alive:
        killed = _watchdog.kill_trees(alive)
        for pid in alive:
            # kill_trees reaches only group leaders when it cannot read the table.
            _watchdog.send(pid, signal.SIGKILL)
    signal_groups(seen.groups(table), signal.SIGKILL)
    # Reported after the kills, with writes that cannot raise: a reader that has
    # gone or stalls holds none of them up.
    for pid in sorted(killed | alive):
        _watchdog.emit(1, "    killed %d %s\n" % (pid, names.get(pid, "")))
    deadline = time.monotonic() + KILL_WAIT_SECONDS
    while True:
        table = seen.update()
        left = seen.live(table) if table is not None else seen.groups(table)
        if table is not None and not left:
            return 0
        if time.monotonic() >= deadline or not left:
            break
        time.sleep(POLL_SECONDS)
    if table is not None:
        problem = "still alive after the kill: %s" % " ".join(map(str, sorted(left)))
    else:
        problem = ("cannot read the process table; the lanes' process groups were killed%s, "
                   "processes outside them may be left"
                   % (" but %s still have members" % " ".join(map(str, left)) if left else ""))
    _watchdog.emit(2, "error: stop-lanes: %s\n" % problem)
    return 1


def main():
    parser = argparse.ArgumentParser(allow_abbrev=False)
    parser.add_argument("action", choices=("record", "stop"))
    parser.add_argument("--seen", required=True)
    parser.add_argument("--grace", type=int)
    parser.add_argument("lanes", type=int, nargs="+")
    args = parser.parse_args()
    if args.action == "stop" and args.grace is None:
        parser.error("stop needs --grace")
    seen = Seen(args.seen, list(dict.fromkeys(args.lanes)))
    if args.action == "stop":
        return stop(seen, args.grace)
    seen.update()
    return 0


if __name__ == "__main__":
    sys.exit(main())
