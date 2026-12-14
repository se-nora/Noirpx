#!/usr/bin/env python3
"""Run a hosted `xcodebuild test-without-building` step and stop it when the
test host never connects.

usage: python3 scripts/hosted-test-watchdog.py --host-executable PATH
           [--first-test-bound SECONDS] [--grace SECONDS] [--report FILE]
           -- COMMAND [ARGS...]

The command's stdout and stderr pass through byte for byte, each on its own
stream. The first line on either stream that matches START_PATTERN (an XCTest
"Test Suite ... started at" or "Test Case ... started." line) disarms the
watchdog; from then on it only waits and returns the command's exit code.
The command gets NOIRPX_SLOT_WAIT_MARK, and the bound restarts whenever that
file is touched: time queued for a loop build slot is not time without a test.
When no test has started within the bound, it gathers evidence (the test host
processes, console and watchdog user), sends SIGINT to the command's process
group so xcodebuild can finalize its result bundle, waits the grace period,
then SIGKILLs the command's whole process tree and every process of this
user whose command line starts with the test host executable (the macOS test
host is launched by testmanagerd, not as a child of xcodebuild), prints one
`error: test host never connected` message and exits 124.

Exit codes: the command's own code (signal N: 128+N); 124 when no test
started within the bound; 128+N when the watchdog itself gets SIGINT,
SIGTERM or SIGHUP (same cleanup, no grace); 2 on a usage error; 127 when the
command cannot be started. A SIGKILL of the watchdog cannot be caught and
leaves xcodebuild and the test host running.

--first-test-bound and --grace exist for the self-test
(scripts/test-hosted-test-watchdog.sh) and for measuring the bound;
scripts/checks.sh never passes them. --report FILE writes key=value lines
(start_wall, first_test_seconds, exit_seconds, exit_code, outcome, host,
console_user, watchdog_user) at every exit after the arguments are parsed.

process_tree and kill_trees are copied from scripts/run-unit-tests.py rather
than imported, so neither script depends on the other's internals.
"""

import argparse
import datetime
import errno
import glob
import os
import re
import signal
import subprocess
import sys
import tempfile
import threading
import time

# Measured on 2026-12-08, Apple M3 (Mac15,12, 16 GB): --report
# first_test_seconds, spawn of test-without-building to first Test Suite/Case
# started line, after `build-for-testing` into DerivedData/mac-release-testable.
# Runs: 1 (first launch after this worktree's first, cold Release build)
# 22.207 s, 2 (warm) 9.692 s, 3 (while scripts/run-unit-tests.py -c release ran
# in the same worktree) 13.716 s. Bound = max(1200, 5 x slowest), rounded up to
# 10: 5 x 22.207 = 111.0, so the 1200 s floor applies.
# Run 1 is the first launch after a cold build, not after a cold boot or a
# Gatekeeper/XProtect first-launch scan; the 1200 s floor absorbs those.
FIRST_TEST_BOUND_SECONDS = 1200
STOP_GRACE_SECONDS = 15
KILL_WAIT_SECONDS = 5
PROBE_TIMEOUT_SECONDS = 2
KILL_PS_TIMEOUT_SECONDS = 5
PUMP_JOIN_SECONDS = 5
POLL_SECONDS = 0.2
LAST_LINE_LIMIT = 200
LINE_BUFFER_LIMIT = 65536
START_PATTERN = re.compile(rb"^Test (Suite '.*' started at |Case '.*' started\.)")
KNOWN_CAUSES = (
    "  likely cause (not proven): a modal macOS privacy (TCC) prompt blocking the test host at "
    "launch, e.g. app code reading a protected folder (Documents, Desktop, Downloads); Mac saves "
    "live in Application Support and the scheme's Test action sets NOIRPX_SAVE_DIR to avoid it. "
    "A missing or locked GUI login session is suspected, not confirmed.\n"
    "  what to do: look on the console for a pending privacy prompt; compare console user and "
    "watchdog user above; open the result bundle; see README \"Build and test\". Whether "
    "NOIRPX_SAVE_DIR reaches the host is unverified (goal save-store-test-folder). Do not rerun "
    "unchanged.\n"
)
HANDLED_SIGNALS = (signal.SIGINT, signal.SIGTERM, signal.SIGHUP)

received_signals = []


class StreamState:
    """What the pumps have seen: when the first test started, and the last
    non-empty output line."""

    def __init__(self, start):
        self.lock = threading.Lock()
        self.start = start
        self.first_test_seconds = None
        self.last_line = b""

    def scan(self, line):
        line = line.rstrip(b"\r")
        with self.lock:
            if line.strip():
                self.last_line = line
            if self.first_test_seconds is None and START_PATTERN.match(line):
                self.first_test_seconds = time.monotonic() - self.start

    def snapshot(self):
        with self.lock:
            return self.first_test_seconds, self.last_line


def parse_args(argv):
    parser = argparse.ArgumentParser(
        prog="python3 scripts/hosted-test-watchdog.py",
        usage="%(prog)s --host-executable PATH [--first-test-bound SECONDS] "
              "[--grace SECONDS] [--report FILE] -- COMMAND [ARGS...]")
    parser.add_argument("--host-executable", required=True)
    parser.add_argument("--first-test-bound", type=int, default=FIRST_TEST_BOUND_SECONDS)
    parser.add_argument("--grace", type=int, default=STOP_GRACE_SECONDS)
    parser.add_argument("--report")
    if "--" not in argv:
        parser.error("missing -- before the command")
    split = argv.index("--")
    args = parser.parse_args(argv[:split])
    args.command = argv[split + 1:]
    if not args.command:
        parser.error("missing command after --")
    if args.first_test_bound < 1:
        parser.error("--first-test-bound must be at least 1")
    if args.grace < 1:
        parser.error("--grace must be at least 1")
    return args


def write_all(fd, data):
    while data:
        written = os.write(fd, data)
        data = data[written:]


def pump(src_fd, dst_fd, state):
    """Copy src_fd to dst_fd as it arrives and scan it line by line. When the
    destination is closed, stop writing but keep reading, so the command never
    blocks on a full pipe or gets SIGPIPE."""
    writing = True
    pending = b""
    while True:
        try:
            data = os.read(src_fd, 65536)
        except OSError:
            break
        if not data:
            break
        if writing:
            try:
                write_all(dst_fd, data)
            except OSError as error:
                if not isinstance(error, BrokenPipeError) and error.errno not in (errno.EPIPE, errno.EBADF):
                    raise
                writing = False
        pending += data
        *lines, pending = pending.split(b"\n")
        for line in lines:
            state.scan(line)
        pending = pending[:LINE_BUFFER_LIMIT]
    if pending:
        state.scan(pending)


def send(pid, number):
    try:
        os.kill(pid, number)
    except (ProcessLookupError, PermissionError):
        pass  # already gone


def process_tree(roots):
    """The pids of the roots' process groups and all their descendants."""
    table = subprocess.run(["ps", "-axo", "pid=,ppid=,pgid="], stdout=subprocess.PIPE,
                           text=True, check=True, timeout=KILL_PS_TIMEOUT_SECONDS).stdout
    rows = []
    for line in table.splitlines():
        pid, parent, group = line.split()
        rows.append((int(pid), int(parent), int(group)))
    found = {pid for pid, _, group in rows if pid in roots or group in roots}
    while True:
        more = {pid for pid, parent, _ in rows if parent in found} - found
        if not more:
            return found
        found |= more


# scripts/build-limit.py imports this; keep it bounded and never raising.
def kill_trees(roots):
    """SIGKILL every process under the roots. Each process is stopped first,
    so none forks or reparents unseen. If the process table cannot be read,
    the already stopped processes and the roots' process groups are killed
    instead; this never raises."""
    stopped = set()
    while True:
        try:
            found = process_tree(roots) - stopped
        except (OSError, subprocess.SubprocessError, ValueError):
            for pid in stopped:
                send(pid, signal.SIGKILL)
            for root in roots:
                try:
                    os.killpg(root, signal.SIGKILL)
                except (ProcessLookupError, PermissionError):
                    pass
            return stopped | set(roots)
        if not found:
            break
        for pid in found:
            send(pid, signal.SIGSTOP)
        stopped |= found
    for pid in stopped:
        send(pid, signal.SIGKILL)
    return stopped


def host_table(host_path, timeout=PROBE_TIMEOUT_SECONDS):
    """{pid: (stat, etime)} of this user's processes whose command line starts
    with the host executable (or its real path) followed by a space or its end.
    One ps call, so the evidence probe stays within its timeout."""
    paths = {host_path, os.path.realpath(host_path)}
    table = subprocess.run(["ps", "-axww", "-o", "pid=,uid=,stat=,etime=,args="],
                           stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True,
                           errors="replace", check=True, timeout=timeout).stdout
    found = {}
    for line in table.splitlines():
        fields = line.split(None, 4)
        if len(fields) < 5:
            continue
        pid, uid, stat, etime, command = int(fields[0]), int(fields[1]), fields[2], fields[3], fields[4]
        if uid != os.getuid() or pid == os.getpid():
            continue
        if any(command == path or command.startswith(path + " ") for path in paths):
            found[pid] = (stat, etime)
    return found


def host_processes(host_path):
    """The host's pids on the kill path: the ps call is retried once with a
    longer timeout. Returns (pids, reason); reason is None when the host was
    checked and a text when it could not be."""
    reason = None
    for timeout in (PROBE_TIMEOUT_SECONDS, KILL_PS_TIMEOUT_SECONDS):
        try:
            return set(host_table(host_path, timeout)), None
        except subprocess.TimeoutExpired:
            reason = "ps timed out after %ds" % timeout
        except (OSError, subprocess.SubprocessError, ValueError) as error:
            reason = "ps failed: %s" % error
    return set(), reason


def probe_output(command):
    try:
        completed = subprocess.run(command, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                                   text=True, errors="replace", timeout=PROBE_TIMEOUT_SECONDS)
    except subprocess.TimeoutExpired:
        return "unavailable (%s timed out after %ds)" % (command[0], PROBE_TIMEOUT_SECONDS)
    except OSError as error:
        return "unavailable (%s: %s)" % (command[0], error.strerror)
    if completed.returncode != 0:
        return "unavailable (%s exited %d: %s)" % (
            command[0], completed.returncode, completed.stderr.strip()[:LAST_LINE_LIMIT])
    return completed.stdout.strip() or "unavailable (%s printed nothing)" % command[0]


def gather_evidence(host_path):
    """The host, console user and watchdog user, each probe bounded by its
    timeout; a failing probe reads `unavailable (...)` and never raises."""
    try:
        hosts = host_table(host_path)
        if hosts:
            host = "; ".join("pid %d stat %s etime %s" % (pid, stat, etime)
                             for pid, (stat, etime) in sorted(hosts.items()))
        else:
            host = "no host process launched"
    except subprocess.TimeoutExpired:
        host = "unavailable (ps timed out after %ds)" % PROBE_TIMEOUT_SECONDS
    except (OSError, subprocess.SubprocessError, ValueError) as error:
        host = "unavailable (%s)" % error
    return {
        "host": host,
        "console_user": probe_output(["stat", "-f%Su", "/dev/console"]),
        "watchdog_user": probe_output(["id", "-un"]),
    }


def child_exited(child):
    """Whether the command has exited, without reaping it: its pid stays
    reserved until kill_trees has run."""
    try:
        return os.waitid(os.P_PID, child.pid, os.WEXITED | os.WNOHANG | os.WNOWAIT) is not None
    except ChildProcessError:
        return True


def stop_run(child, host_path, grace):
    """SIGINT the command's process group, wait up to `grace` seconds, then
    kill its process tree and the test host. Returns the pids still alive
    after KILL_WAIT_SECONDS and the reason the host could not be checked
    (None when it was)."""
    try:
        os.killpg(child.pid, signal.SIGINT)
    except (ProcessLookupError, PermissionError):
        pass
    deadline = time.monotonic() + grace
    while time.monotonic() < deadline and not child_exited(child):
        time.sleep(POLL_SECONDS)
    killed = kill_trees({child.pid})
    hosts, unchecked = host_processes(host_path)
    for pid in hosts:
        send(pid, signal.SIGKILL)
    child.wait()
    watched = (killed | hosts) - {child.pid}
    deadline = time.monotonic() + KILL_WAIT_SECONDS
    while True:
        alive = sorted(pid for pid in watched if is_alive(pid))
        if not alive or time.monotonic() >= deadline:
            return alive, unchecked
        time.sleep(POLL_SECONDS)


def is_alive(pid):
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        return False
    except PermissionError:
        return True
    return True


def derived_data_path(command):
    for index, argument in enumerate(command[:-1]):
        if argument == "-derivedDataPath":
            return command[index + 1]
    return None


def result_bundle(command, since):
    """The newest *.xcresult under <-derivedDataPath>/Logs/Test modified since
    the run started, or None."""
    derived = derived_data_path(command)
    if derived is None:
        return None
    bundles = []
    for path in glob.glob(os.path.join(glob.escape(derived), "Logs", "Test", "*.xcresult")):
        try:
            modified = os.path.getmtime(path)
        except OSError:
            continue
        if modified >= since - 1:
            bundles.append((modified, path))
    if not bundles:
        return None
    return os.path.abspath(max(bundles)[1])


def emit(fd, text):
    try:
        write_all(fd, text.encode(errors="replace"))
    except OSError:
        pass


def write_report(path, fields):
    if path is None:
        return
    with open(path, "w") as report:
        for key in ("start_wall", "first_test_seconds", "exit_seconds", "exit_code", "outcome",
                    "host", "console_user", "watchdog_user"):
            report.write("%s=%s\n" % (key, fields.get(key, "none")))


def on_signal(number, _frame):
    received_signals.append(number)


def main():
    args = parse_args(sys.argv[1:])
    for number in HANDLED_SIGNALS:
        signal.signal(number, on_signal)
    start = time.monotonic()
    start_epoch = time.time()
    report = {"start_wall": datetime.datetime.now().astimezone().isoformat(timespec="milliseconds")}

    def finish(code, outcome, first_test_seconds):
        report["first_test_seconds"] = "none" if first_test_seconds is None else "%.3f" % first_test_seconds
        report["exit_seconds"] = "%.3f" % (time.monotonic() - start)
        report["exit_code"] = str(code)
        report["outcome"] = outcome
        write_report(args.report, report)
        return code

    # Removed when main returns. A slot shim touches it on every poll while the
    # command is queued.
    wait_mark = tempfile.NamedTemporaryFile(prefix="host-slot-wait-")
    environment = dict(os.environ, NSUnbufferedIO="YES", NOIRPX_SLOT_WAIT_MARK=wait_mark.name)
    try:
        child = subprocess.Popen(args.command, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                                 stderr=subprocess.PIPE, env=environment, start_new_session=True)
    except OSError as error:
        emit(2, "error: hosted-test-watchdog: cannot run %s: %s\n" % (args.command[0], error.strerror))
        return finish(127, "command-not-found", None)

    state = StreamState(start)
    pumps = [threading.Thread(target=pump, args=(stream.fileno(), target, state), daemon=True)
             for stream, target in ((child.stdout, 1), (child.stderr, 2))]
    for thread in pumps:
        thread.start()

    def join_pumps():
        deadline = time.monotonic() + PUMP_JOIN_SECONDS
        for thread in pumps:
            thread.join(max(0, deadline - time.monotonic()))

    armed = True
    bound_start = start
    queued_at = os.fstat(wait_mark.fileno()).st_mtime_ns
    while True:
        code = child.poll()
        if code is not None:
            join_pumps()
            first_test_seconds, _ = state.snapshot()
            return finish(128 - code if code < 0 else code, "passed-through", first_test_seconds)
        if received_signals:
            number = received_signals[0]
            survivors, unchecked = stop_run(child, args.host_executable, 0)
            join_pumps()
            message = "error: hosted-test-watchdog stopped by signal %d; stopped xcodebuild and its test host\n" % number
            if survivors:
                message += "  survivors: %s\n" % " ".join(map(str, survivors))
            if unchecked:
                message += "  survivors: host not checked (%s)\n" % unchecked
            emit(2, message)
            first_test_seconds, _ = state.snapshot()
            return finish(128 + number, "signal", first_test_seconds)
        if armed:
            first_test_seconds, _ = state.snapshot()
            waited_at = os.fstat(wait_mark.fileno()).st_mtime_ns
            if waited_at != queued_at:
                queued_at, bound_start = waited_at, time.monotonic()
            if first_test_seconds is not None:
                armed = False
            elif time.monotonic() - bound_start >= args.first_test_bound:
                break
        time.sleep(POLL_SECONDS)

    evidence = gather_evidence(args.host_executable)
    report.update(evidence)
    survivors, unchecked = stop_run(child, args.host_executable, args.grace)
    join_pumps()
    _, last_line = state.snapshot()
    last_output = last_line.decode(errors="replace")[:LAST_LINE_LIMIT] if last_line else "(none)"
    message = (
        "error: test host never connected: no test started within %ds (elapsed %ds); "
        "stopped xcodebuild and its test host\n"
        "  last output: %s\n"
        "  host: %s\n"
        "  session: console user %s, watchdog user %s\n"
        % (args.first_test_bound, round(time.monotonic() - start), last_output,
           evidence["host"], evidence["console_user"], evidence["watchdog_user"]))
    bundle = result_bundle(args.command, start_epoch)
    if bundle:
        message += "  result bundle: %s\n" % bundle
    if survivors:
        message += "  survivors: %s\n" % " ".join(map(str, survivors))
    if unchecked:
        message += "  survivors: host not checked (%s)\n" % unchecked
    emit(2, message + KNOWN_CAUSES)
    return finish(124, "never-connected", None)


if __name__ == "__main__":
    sys.exit(main())
