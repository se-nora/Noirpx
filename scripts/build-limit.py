#!/usr/bin/env python3
"""Run one checks.sh build under a wall-clock limit and kill its whole process
tree when it passes the limit or checks.sh stops.

usage: scripts/build-limit.py <build-name> <checks-pid> <command> [args...]

The command runs in its own session with stdin closed. Its output is passed
through as it arrives: as one stream when this script's stdout and stderr are
the same file, else each on its own stream. The limit is 3600 seconds, or
NOIRPX_CHECKS_BUILD_LIMIT. Time queued for a loop build slot does not count:
the slot shim touches the file named by NOIRPX_SLOT_WAIT_MARK while waiting.

The tree is killed on the limit, on SIGINT, SIGTERM or SIGHUP, and when the
process <checks-pid> is gone. After the command exits, the rest of its output
is read for as long as it keeps coming, up to 60 seconds (time blocked on a
slow reader excluded), or until 5 seconds pass without any.

Exit codes, the first that applies: 128+N when signal N stopped the run; 143
when <checks-pid> is gone; 124 on the limit; 1 when the command exited 0 but
its output could not all be written; else the command's own code (signal N:
128+N). 2 on a usage error; 127 when the command cannot be started. A SIGKILL
of this script cannot be caught and leaves the command running.
"""

import errno
import importlib.util
import os
import select
import signal
import subprocess
import sys
import tempfile
import threading
import time

# Loading the tree killer from its script must leave no __pycache__ behind.
sys.dont_write_bytecode = True
_spec = importlib.util.spec_from_file_location(
    "hosted_test_watchdog",
    os.path.join(os.path.dirname(os.path.abspath(__file__)), "hosted-test-watchdog.py"))
_watchdog = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(_watchdog)
kill_trees = _watchdog.kill_trees

# Seconds. Matches the default of run-unit-tests.py --build-limit.
BUILD_LIMIT = 3600
POLL_SECONDS = 0.5
DRAIN_IDLE_SECONDS = 5
DRAIN_CAP_SECONDS = 60


def say(message):
    try:
        os.write(2, (message + "\n").encode())
    except OSError:
        pass  # the reader is gone; the exit code still tells the outcome


class Pump(threading.Thread):
    """Copy a pipe of the command to one of this script's own streams. `done`
    is set once the command has ended, at `done.time`; the pump then stops at
    the end of the stream or when the drain bounds are passed."""

    def __init__(self, source, target, done):
        super().__init__(daemon=True)
        self.source, self.target, self.done = source, target, done
        self.dropped = 0
        self.error = None
        # None at the end of the stream, else "idle-holder" or "still-arriving".
        self.stopped = None

    def write(self, data):
        if not self.dropped:
            try:
                while data:
                    data = data[os.write(self.target, data):]
                return
            except OSError as error:
                if error.errno not in (errno.EPIPE, errno.EBADF):
                    self.error = error.strerror
        # Keep reading, so the command never blocks on a full pipe.
        self.dropped += len(data)

    def run(self):
        last = blocked = 0.0
        while True:
            if select.select([self.source], [], [], POLL_SECONDS)[0]:
                data = os.read(self.source, 65536)
                if not data:
                    return
                started = time.monotonic()
                self.write(data)
                last = time.monotonic()
                if self.done.is_set():
                    blocked += max(0.0, last - max(started, self.done.time))
            if self.done.is_set():
                now = time.monotonic()
                if now - max(last, self.done.time) >= DRAIN_IDLE_SECONDS:
                    self.stopped = "idle-holder"
                    return
                if now - self.done.time - blocked >= DRAIN_CAP_SECONDS:
                    self.stopped = "still-arriving"
                    return


def run(name, checks_pid, command, limit):
    received = []
    for number in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
        if signal.getsignal(number) != signal.SIG_IGN:
            signal.signal(number, lambda number, frame: received.append(number))
    out, err = os.fstat(1), os.fstat(2)
    merged = (out.st_dev, out.st_ino) == (err.st_dev, err.st_ino)

    with tempfile.NamedTemporaryFile(prefix="build-wait-") as mark:
        try:
            child = subprocess.Popen(
                command, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT if merged else subprocess.PIPE,
                start_new_session=True,
                env={**os.environ, "NOIRPX_SLOT_WAIT_MARK": mark.name})
        except OSError as error:
            say("error: build %s: cannot run %s: %s" % (name, command[0], error.strerror))
            return 127

        done = threading.Event()
        pumps = [Pump(child.stdout.fileno(), 1, done)]
        if not merged:
            pumps.append(Pump(child.stderr.fileno(), 2, done))
        for pump in pumps:
            pump.start()

        def signalled():
            return (128 + received[0],
                    "error: build %s stopped by signal %d; its process tree was killed"
                    % (name, received[0]))

        since = time.monotonic()
        marked = os.fstat(mark.fileno()).st_mtime_ns
        message = None
        while True:
            try:
                returned = child.wait(timeout=POLL_SECONDS)
            except subprocess.TimeoutExpired:
                returned = None
            now = time.monotonic()
            touched = os.fstat(mark.fileno()).st_mtime_ns
            if touched != marked:
                marked, since = touched, now
            if received:
                code, message = signalled()
                break
            if returned is not None:
                code = returned if returned >= 0 else 128 - returned
                break
            try:
                os.kill(checks_pid, 0)
            except ProcessLookupError:
                code = 143
                message = ("error: build %s: checks.sh (pid %d) is gone; its process tree "
                           "was killed" % (name, checks_pid))
                break
            except PermissionError:
                pass  # alive
            if now - since >= limit:
                code = 124
                message = ("error: build %s timeout: still running after the %ds wall-clock "
                           "limit (time queued for a build slot excluded); its process tree "
                           "was killed" % (name, limit))
                break

        if message:
            kill_trees({child.pid})
            child.wait()
        done.time = time.monotonic()
        done.set()
        for pump in pumps:
            pump.join()
        if received and not message:
            kill_trees({child.pid})
            code, message = signalled()

    if any(pump.stopped == "idle-holder" for pump in pumps):
        say("note: build %s: a process outside the build still holds its output; stopped "
            "reading after %ds idle" % (name, DRAIN_IDLE_SECONDS))
    for pump in pumps:
        if pump.error:
            reason = pump.error
        elif pump.dropped:
            reason = "%d bytes dropped, the reader closed" % pump.dropped
        elif pump.stopped == "still-arriving":
            reason = "still arriving %ds after the command ended" % DRAIN_CAP_SECONDS
        else:
            continue
        say("error: build %s: output not fully written (%s); its log is incomplete"
            % (name, reason))
        code = code or 1
    if message:
        say(message)
    return code


def main():
    if len(sys.argv) < 4:
        say("usage: scripts/build-limit.py <build-name> <checks-pid> <command> [args...]")
        return 2
    name, pid, command = sys.argv[1], sys.argv[2], sys.argv[3:]
    if not pid.isdigit() or int(pid) < 1:
        say("error: build %s: checks pid '%s' is not a process id" % (name, pid))
        return 2
    limit = os.environ.get("NOIRPX_CHECKS_BUILD_LIMIT", str(BUILD_LIMIT))
    if not limit.isdigit() or int(limit) < 1:
        say("error: build %s: NOIRPX_CHECKS_BUILD_LIMIT '%s' is not a number of seconds, "
            "1 or more" % (name, limit))
        return 2
    return run(name, int(pid), command, int(limit))


if __name__ == "__main__":
    sys.exit(main())
