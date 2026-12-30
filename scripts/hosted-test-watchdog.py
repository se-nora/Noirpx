#!/usr/bin/env python3
"""Run a hosted `xcodebuild test-without-building` step and stop it when the
test host never connects or its memory passes a ceiling.

usage: python3 scripts/hosted-test-watchdog.py --host-executable PATH
           [--first-test-bound SECONDS] [--grace SECONDS]
           [--memory-limit-mb N] [--report FILE] [--memory-report FILE]
           [--jetsam-dir DIR] -- COMMAND [ARGS...]

The command's stdout and stderr pass through byte for byte, each on its own
stream. The first line on either stream that matches START_PATTERN (an XCTest
"Test Suite ... started at" or "Test Case ... started." line) disarms the
first-test bound; from then on only the memory ceiling can stop the run.
The command gets NOIRPX_SLOT_WAIT_MARK, and the bound restarts whenever that
file is touched: time queued for a loop build slot is not time without a test.
When no test has started within the bound, it gathers evidence (the test host
processes, console and watchdog user), sends SIGINT to the command's process
group so xcodebuild can finalize its result bundle, waits the grace period,
then SIGKILLs the command's whole process tree and every process of this
user whose command line starts with the test host executable (the macOS test
host is launched by testmanagerd, not as a child of xcodebuild), prints one
`error: test host never connected` message and exits 124.

For the whole run it also reads, about every 2 s, the macOS physical footprint
(memory including its compressed and swapped pages, as proc_pid_rusage reports
it) of each test host process. When one passes the ceiling (6144 MB, where
1 MB is 1024 x 1024 bytes), it SIGKILLs that process, stops the run with the
cleanup above without a grace period, prints one
`error: test host memory limit exceeded` message and exits 125. A probe that
fails leaves the run alone; when no footprint can be read at all, one
`warning:` line says so.

Exit codes: the command's own code (signal N: 128+N); 124 when no test
started within the bound; 125 when the test host passed the memory ceiling;
128+N when the watchdog itself gets SIGINT, SIGTERM or SIGHUP (same cleanup,
no grace); 2 on a usage error; 127 when the command cannot be started. A
SIGKILL of the watchdog cannot be caught and leaves xcodebuild and the test
host running.

--memory-report FILE records the test host's physical footprint per test. It
reads the hosts of the latest process listing again when a test's start or
finish line arrives, taking the highest single process as the ceiling does.
FILE is a TSV with the header test, start_bytes, end_bytes, peak_bytes and one
row per started test in log order; a missing reading is "-". The peak of a row
is the highest reading while the test was running, the periodic ones included.
At exit up to 12 lines go to stderr: the overall peak and its test, the five
largest growths (end minus start) and the five highest peaks. A FILE that
cannot be written only adds a `warning:` line; the exit code is unchanged.

With --memory-report, a post-mortem follows the summary on stderr when the
command ends on its own with a non-zero code or by a signal, a started test has
no finish line and no listed test host still runs. Its first line starts with
`hosted post-mortem: ` and gives that code or signal; then come the last test
started, up to 5 other tests without a finish line (each unfinished test with
its peak footprint) and the JetsamEvent-*.ips files of --jetsam-dir (default
/Library/Logs/DiagnosticReports) modified since the run started: their total and
the 5 newest. It claims no cause: a host that crashed by itself looks the same,
and a listed report may concern another process. The footprint is the highest
reading from that test's start line until the next test's start line, not the
value at death, and can include a replacement host's readings. A report written
after the run ends is missed, and the directory may be unreadable. A relaunched
host still alive at exit suppresses the block, and a `failed` line for the
killed test would hide it (unverified). The exit code is unchanged. Without
--memory-report, --jetsam-dir has no effect.

--first-test-bound, --grace and --memory-limit-mb exist for the self-test
(scripts/test-hosted-test-watchdog.sh) and for measuring; scripts/checks.sh
never passes them. It does pass --memory-report. --report FILE writes key=value
lines (start_wall, first_test_seconds, exit_seconds, exit_code, outcome, host,
console_user, watchdog_user, peak_footprint_bytes) at every exit after the
arguments are parsed.

process_tree and kill_trees are a bounded variant of scripts/run-unit-tests.py's
(see kill_trees); neither script imports the other. Every host probe (ps, stat,
id) goes through run_bounded: its own session, and its whole process group is
killed on its timeout.
"""

import argparse
import ctypes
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
# 6 GiB, to stop a leaking test host while a 16 GB machine still has memory to
# work with. Highest sampled healthy peak: 1967 MB (2063305224 bytes; 1 MB is
# 1048576 bytes), in HeadlessStateRouteTests.testEveryRouteReachesItsScreen,
# which passed in four hosted runs with peaks of 1934 to 1967 MB. Margin: 4177 MB
# (the ceiling is about 3.1 times that peak). Source: goal
# checks-hosted-host-low-swap-kill, ## Result.
MEMORY_LIMIT_MB = 6 * 1024
MEMORY_LIMIT_EXIT = 125
MEMORY_CHECK_SECONDS = 2
# Failed checks without any footprint ever read before the warning.
MEMORY_BLIND_CHECKS = 3
BYTES_PER_MB = 1024 * 1024
STOP_GRACE_SECONDS = 15
KILL_WAIT_SECONDS = 5
PROBE_TIMEOUT_SECONDS = 2
KILL_PS_TIMEOUT_SECONDS = 5
# Bound for all the ps reads of one kill_trees call together; the libproc reads
# that follow when ps fails are counted (KILL_LIBPROC_READS), not timed. The
# loop reads the table at least twice (the scan that stops the tree, then an
# empty rescan). Each ps read must finish by the deadline minus
# KILL_PS_REAP_SECONDS, so two 6 s reads (12 s) fit with 2 s to spare; a busy
# host has taken over 5 s for one read.
KILL_TREES_SECONDS = 15
# Time kept to SIGKILL and reap a probe (ps, stat, id) that has not finished:
# inside kill_trees' budget, and after run_bounded's timeout.
KILL_PS_REAP_SECONDS = 1
# Most table reads kill_trees makes in this process once ps has failed. They wait
# for nothing, so they are counted, not timed: a stalled host cannot use them up.
KILL_LIBPROC_READS = 50
PUMP_JOIN_SECONDS = 5
POLL_SECONDS = 0.2
LAST_LINE_LIMIT = 200
LINE_BUFFER_LIMIT = 65536
START_PATTERN = re.compile(rb"^Test (Suite '.*' started at |Case '.*' started\.)")
# A test's own lines. A "measured" line of a performance test matches neither.
TEST_STARTED = re.compile(rb"^Test Case '(.*)' started\.")
TEST_FINISHED = re.compile(rb"^Test Case '(.*)' (passed|failed|skipped) \([0-9.]+ seconds\)\.")
# Rows in each of the two lists of the memory report's summary.
MEMORY_REPORT_TOP = 5
# Where macOS writes its JetsamEvent reports.
JETSAM_DIR = "/Library/Logs/DiagnosticReports"
# Most "unfinished test" lines and report paths of the post-mortem.
POST_MORTEM_UNFINISHED = 5
POST_MORTEM_REPORTS = 5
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
RUSAGE_INFO_V2 = 2  # <sys/resource.h>
PROC_PIDT_SHORTBSDINFO = 13  # <sys/proc_info.h>

received_signals = []


class RUsageInfoV2(ctypes.Structure):
    """struct rusage_info_v2 of <sys/resource.h>."""

    _fields_ = [("ri_uuid", ctypes.c_uint8 * 16)] + [
        (name, ctypes.c_uint64) for name in (
            "ri_user_time", "ri_system_time", "ri_pkg_idle_wkups", "ri_interrupt_wkups",
            "ri_pageins", "ri_wired_size", "ri_resident_size", "ri_phys_footprint",
            "ri_proc_start_abstime", "ri_proc_exit_abstime", "ri_child_user_time",
            "ri_child_system_time", "ri_child_pkg_idle_wkups", "ri_child_interrupt_wkups",
            "ri_child_pageins", "ri_child_elapsed_abstime", "ri_diskio_bytesread",
            "ri_diskio_byteswritten")]


class ProcBSDShortInfo(ctypes.Structure):
    """struct proc_bsdshortinfo of <sys/proc_info.h>."""

    _fields_ = [
        ("pbsi_pid", ctypes.c_uint32), ("pbsi_ppid", ctypes.c_uint32),
        ("pbsi_pgid", ctypes.c_uint32), ("pbsi_status", ctypes.c_uint32),
        ("pbsi_comm", ctypes.c_char * 16)] + [
        (name, ctypes.c_uint32) for name in (
            "pbsi_flags", "pbsi_uid", "pbsi_gid", "pbsi_ruid", "pbsi_rgid", "pbsi_svuid",
            "pbsi_svgid", "pbsi_rfu")]


def load_libproc(name, *argtypes):
    """The libproc function `name`, or None where it cannot be loaded."""
    try:
        function = getattr(ctypes.CDLL("/usr/lib/libproc.dylib"), name)
    except (OSError, AttributeError):
        return None
    function.argtypes = argtypes
    function.restype = ctypes.c_int
    return function


proc_pid_rusage = load_libproc("proc_pid_rusage", ctypes.c_int, ctypes.c_int, ctypes.c_void_p)
proc_listallpids = load_libproc("proc_listallpids", ctypes.c_void_p, ctypes.c_int)
proc_pidinfo = load_libproc("proc_pidinfo", ctypes.c_int, ctypes.c_int, ctypes.c_uint64,
                            ctypes.c_void_p, ctypes.c_int)


def read_footprint(pid):
    """(physical footprint in bytes, process start time) of pid, or None when
    it cannot be read."""
    if proc_pid_rusage is None:
        return None
    info = RUsageInfoV2()
    if proc_pid_rusage(pid, RUSAGE_INFO_V2, ctypes.byref(info)) != 0:
        return None
    return info.ri_phys_footprint, info.ri_proc_start_abstime


class StreamState:
    """What the pumps have seen: when the first test started, the last
    non-empty output line and the last test start line. `on_line` gets every
    line after it has been scanned."""

    def __init__(self, start, on_line=None):
        self.lock = threading.Lock()
        self.start = start
        self.on_line = on_line
        self.first_test_seconds = None
        self.last_line = b""
        self.last_started_line = b""

    def scan(self, line):
        line = line.rstrip(b"\r")
        with self.lock:
            if line.strip():
                self.last_line = line
            if START_PATTERN.match(line):
                self.last_started_line = line
                if self.first_test_seconds is None:
                    self.first_test_seconds = time.monotonic() - self.start
        if self.on_line is not None:
            self.on_line(line)

    def snapshot(self):
        with self.lock:
            return self.first_test_seconds, self.last_line


def parse_args(argv):
    parser = argparse.ArgumentParser(
        prog="python3 scripts/hosted-test-watchdog.py",
        usage="%(prog)s --host-executable PATH [--first-test-bound SECONDS] "
              "[--grace SECONDS] [--memory-limit-mb N] [--report FILE] "
              "[--memory-report FILE] [--jetsam-dir DIR] -- COMMAND [ARGS...]")
    parser.add_argument("--host-executable", required=True)
    parser.add_argument("--first-test-bound", type=int, default=FIRST_TEST_BOUND_SECONDS)
    parser.add_argument("--grace", type=int, default=STOP_GRACE_SECONDS)
    parser.add_argument("--memory-limit-mb", type=int, default=MEMORY_LIMIT_MB)
    parser.add_argument("--report")
    parser.add_argument("--memory-report")
    parser.add_argument("--jetsam-dir", default=JETSAM_DIR)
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
    if args.memory_limit_mb < 1:
        parser.error("--memory-limit-mb must be at least 1")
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


def ps_table(deadline):
    """The process table as (pid, parent, group) rows, read with ps until
    `deadline` (a time.monotonic() value), less
    KILL_PS_REAP_SECONDS kept to kill the reader; a read that has not finished
    raises subprocess.TimeoutExpired and one that fails raises
    CalledProcessError. The reader runs in its own session so a timeout kills
    its whole process group: subprocess.run would kill only the child and
    leave a child of it holding the pipe."""
    command = ["ps", "-axo", "pid=,ppid=,pgid="]
    if deadline - time.monotonic() <= KILL_PS_REAP_SECONDS:
        raise subprocess.TimeoutExpired(command, 0)
    reader = subprocess.Popen(command, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                              text=True, start_new_session=True)
    try:
        table, _ = reader.communicate(
            timeout=max(0.0, deadline - time.monotonic() - KILL_PS_REAP_SECONDS))
    finally:
        if reader.returncode is None:
            try:
                os.killpg(reader.pid, signal.SIGKILL)
            except (ProcessLookupError, PermissionError):
                pass
            try:
                reader.wait(timeout=KILL_PS_REAP_SECONDS)
            except subprocess.TimeoutExpired:
                pass
            try:
                reader.stdout.close()
            except OSError:
                pass
    if reader.returncode != 0:
        raise subprocess.CalledProcessError(reader.returncode, command)
    rows = []
    for line in table.splitlines():
        pid, parent, group = line.split()
        rows.append((int(pid), int(parent), int(group)))
    return rows


def libproc_table():
    """The rows of ps_table without zombies, read in this process: no program
    has to start. Raises OSError when they cannot be read."""
    if proc_listallpids is None or proc_pidinfo is None:
        raise OSError("libproc cannot be loaded")
    room = 4096
    while True:
        pids = (ctypes.c_int * room)()
        count = proc_listallpids(pids, ctypes.sizeof(pids))
        if count <= 0:
            raise OSError("proc_listallpids failed")
        if count < room:
            break
        room *= 2
    rows = []
    info = ProcBSDShortInfo()
    size = ctypes.sizeof(info)
    for pid in pids[:count]:
        # Fails for a process that has ended meanwhile.
        if proc_pidinfo(pid, PROC_PIDT_SHORTBSDINFO, 0, ctypes.byref(info), size) == size:
            rows.append((pid, info.pbsi_ppid, info.pbsi_pgid))
    if (os.getpid(), os.getpgrp()) not in ((pid, group) for pid, _, group in rows):
        raise OSError("proc_pidinfo does not describe this process")
    return rows


def process_tables(deadline, failures):
    """Yield the process table, read anew each time: with ps until a read fails
    or `deadline` passes, then up to KILL_LIBPROC_READS times in this process.
    Ends when neither reader is left; the reason each was given up is added to
    `failures`."""
    try:
        while True:
            yield ps_table(deadline)
    except (OSError, subprocess.SubprocessError, ValueError) as error:
        failures.append("ps: %s" % error)
    try:
        for _ in range(KILL_LIBPROC_READS):
            yield libproc_table()
        failures.append("libproc: new processes in each of %d reads" % KILL_LIBPROC_READS)
    except OSError as error:
        failures.append("libproc: %s" % error)


def process_tree(roots, rows):
    """The pids of the roots' process groups and all their descendants in the
    (pid, parent, group) rows of a process table."""
    found = {pid for pid, _, group in rows if pid in roots or group in roots}
    while True:
        more = {pid for pid, parent, _ in rows if parent in found} - found
        if not more:
            return found
        found |= more


def run_bounded(command, timeout, stderr=subprocess.DEVNULL, check=False):
    """subprocess.run(command, stdout=PIPE, stderr=stderr, text=True,
    errors="replace", timeout=timeout, check=check), but the command runs in
    its own session with stdin closed and a timeout SIGKILLs its whole process
    group: a child of the command holding the output pipe neither outlives the
    call nor keeps it past timeout + KILL_PS_REAP_SECONDS. Raises
    TimeoutExpired, CalledProcessError (check=True) and the OSError of a
    command that cannot start, as subprocess.run does. The probe no longer
    receives the watchdog's terminal signals; its timeout bounds it."""
    probe = subprocess.Popen(command, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                             stderr=stderr, text=True, errors="replace",
                             start_new_session=True)
    try:
        output, errors = probe.communicate(timeout=timeout)
    finally:
        if probe.returncode is None:
            try:
                os.killpg(probe.pid, signal.SIGKILL)
            except (ProcessLookupError, PermissionError):
                pass
            try:
                probe.wait(timeout=KILL_PS_REAP_SECONDS)
            except subprocess.TimeoutExpired:
                pass
        for stream in (probe.stdout, probe.stderr):
            if stream is not None:  # stderr is None when it is DEVNULL
                try:
                    stream.close()
                except OSError:
                    pass
    if check and probe.returncode != 0:
        raise subprocess.CalledProcessError(probe.returncode, command, output, errors)
    return subprocess.CompletedProcess(command, probe.returncode, output, errors)


# scripts/build-limit.py imports this; keep it bounded and never raising.
def kill_trees(roots):
    """SIGKILL every process under the roots and return their pids. Each process
    is stopped first, so none forks or reparents unseen; the tree stays stopped
    while the table is read again, which is harmless. All the ps reads together
    take at most KILL_TREES_SECONDS. When one fails or that time is up, the scan
    goes on with a table read in this process, and a `note:` line on stderr says
    so. If that fails too, the already stopped processes and the roots' process
    groups are killed, and an `error:` line says that a descendant in a process
    group of its own may survive. A descendant in its own group that lost its
    parent before the first read is in no table's tree and survives unreported.
    This never raises."""
    stopped = set()
    failures = []
    for rows in process_tables(time.monotonic() + KILL_TREES_SECONDS, failures):
        found = process_tree(roots, rows) - stopped
        if not found:
            if failures:
                emit(2, "note: process table read without ps to kill a process tree (%s)\n"
                     % failures[0])
            break
        for pid in found:
            send(pid, signal.SIGSTOP)
        stopped |= found
    else:
        emit(2, "error: process table unreadable while killing a process tree; a descendant in "
                "a process group of its own may survive (%s)\n" % "; ".join(failures))
        for root in roots:
            try:
                os.killpg(root, signal.SIGKILL)
            except (ProcessLookupError, PermissionError):
                pass
        stopped |= set(roots)
    for pid in stopped:
        send(pid, signal.SIGKILL)
    return stopped


def host_table(host_path, timeout=PROBE_TIMEOUT_SECONDS, columns=("stat=", "etime=")):
    """{pid: values of the ps `columns`} of this user's processes whose command
    line starts with the host executable (or its real path) followed by a space
    or its end. One ps call, so the evidence probe stays within its timeout."""
    paths = {host_path, os.path.realpath(host_path)}
    table = run_bounded(["ps", "-axww", "-o", ",".join(("pid=", "uid=") + columns + ("args=",))],
                        timeout, check=True).stdout
    found = {}
    for line in table.splitlines():
        fields = line.split(None, 2 + len(columns))
        if len(fields) < 3 + len(columns):
            continue
        pid, uid, command = int(fields[0]), int(fields[1]), fields[-1]
        if uid != os.getuid() or pid == os.getpid():
            continue
        if any(command == path or command.startswith(path + " ") for path in paths):
            found[pid] = tuple(fields[2:-1])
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
        completed = run_bounded(command, PROBE_TIMEOUT_SECONDS, stderr=subprocess.PIPE)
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


class MemoryProfile:
    """The footprint per test of --memory-report. Plain data: called only
    under MemoryMonitor.lock."""

    def __init__(self):
        # [name, start, end, peak] per started test, in log order; a byte
        # count, or None for a missing reading.
        self.rows = []
        self.open_row = None  # the running test's row
        self.peak = None  # (bytes, test name or None outside a test)
        self.problem = None  # the first error on_line swallowed
        # [name, row] per started test without a finish line, in log order; row
        # is its entry in rows, or None when the read at its start raised.
        self.unfinished = []
        self.last_started = None  # the newest such entry, kept after it finishes

    def track(self, name, started):
        """A test's start or finish line, noted before any footprint is read."""
        if started:
            self.last_started = [name, None]
            self.unfinished.append(self.last_started)
            return
        for index in range(len(self.unfinished) - 1, -1, -1):
            if self.unfinished[index][0] == name:
                del self.unfinished[index]
                return

    def sample(self, footprint):
        row = self.open_row
        if self.peak is None or footprint > self.peak[0]:
            self.peak = footprint, None if row is None else row[0]
        if row is not None and (row[3] is None or footprint > row[3]):
            row[3] = footprint

    def started(self, name, footprint):
        self.open_row = [name, footprint, None, None]
        self.rows.append(self.open_row)
        self.unfinished[-1][1] = self.open_row
        if footprint is not None:
            self.sample(footprint)

    def finished(self, name, footprint):
        if self.open_row is None or self.open_row[0] != name:
            return
        if footprint is not None:
            self.open_row[2] = footprint
            self.sample(footprint)
        self.open_row = None


class MemoryMonitor:
    """Watches the physical footprint of the test host processes."""

    def __init__(self, host_path, limit_bytes, start, profile=None):
        self.host_path = host_path
        self.limit_bytes = limit_bytes
        self.next_check = start + MEMORY_CHECK_SECONDS
        # pid -> start time; None until measured after the latest listing.
        self.hosts = {}
        self.peak_bytes = None
        self.blind_checks = 0
        # Guards hosts, peak_bytes and profile: check() runs on the main
        # thread, on_line on the pump threads.
        self.lock = threading.Lock()
        self.profile = profile

    def record(self, footprint):
        """Count one reading; the caller holds the lock."""
        self.peak_bytes = max(self.peak_bytes or 0, footprint)
        if self.profile is not None:
            self.profile.sample(footprint)

    def on_line(self, line):
        """An output line, with a profile: at a test's start or finish line,
        read the listed hosts and record the highest. Never raises."""
        try:
            started = TEST_STARTED.match(line)
            match = started or TEST_FINISHED.match(line)
            if match is None:
                return
            name = match.group(1).decode(errors="replace")
            with self.lock:
                self.profile.track(name, started is not None)
                footprint = None
                for pid, start_time in self.hosts.items():
                    usage = read_footprint(pid)
                    # Another start time, or none measured yet: not the host.
                    if usage is not None and usage[1] == start_time:
                        footprint = max(footprint or 0, usage[0])
                if footprint is not None:
                    self.peak_bytes = max(self.peak_bytes or 0, footprint)
                (self.profile.started if started else self.profile.finished)(name, footprint)
        except Exception as error:
            with self.lock:
                self.profile.problem = self.profile.problem or "test line not recorded: %r" % error

    def host_alive(self):
        """Whether a listed test host still runs, read without a ps probe; the
        caller holds the lock."""
        for pid, start_time in self.hosts.items():
            usage = read_footprint(pid)
            if usage is not None and start_time in (None, usage[1]):
                return True
        return False

    def check(self, test_started):
        """(pid, footprint) of a test host over the limit, else None. Does
        nothing until the next check is due; a failing probe never raises.
        While ps fails, the hosts it last listed are still measured."""
        if time.monotonic() < self.next_check:
            return None
        self.next_check = time.monotonic() + MEMORY_CHECK_SECONDS
        reason = None
        try:
            hosts = dict.fromkeys(host_table(self.host_path, columns=()))
        except subprocess.TimeoutExpired:
            hosts = dict(self.hosts)
            reason = "ps timed out after %ds" % PROBE_TIMEOUT_SECONDS
        except (OSError, subprocess.SubprocessError, ValueError) as error:
            hosts = dict(self.hosts)
            reason = "ps failed: %s" % error
        over = None
        for pid, started in list(hosts.items()):
            # Read and record in one hold, so a test line cannot move the
            # reading to another test's row.
            with self.lock:
                usage = read_footprint(pid)
                # Another start time: the pid now belongs to another process.
                if usage is None or started not in (None, usage[1]):
                    reason = reason or "no footprint for pid %d" % pid
                    continue
                footprint, hosts[pid] = usage
                self.record(footprint)
            if footprint > self.limit_bytes:
                over = pid, footprint
                break
        with self.lock:
            self.hosts = hosts
        if over:
            return over
        if test_started and not self.hosts:
            reason = reason or "a test started but no process runs %s" % self.host_path
        if reason and self.peak_bytes is None:
            self.blind_checks += 1
            if self.blind_checks == MEMORY_BLIND_CHECKS:
                emit(2, "warning: hosted-test-watchdog: memory limit not enforced, no test host "
                        "footprint read so far (%s)\n" % reason)
        return None


def survivor_lines(survivors, unchecked):
    """The message lines for what stop_run could not stop or check."""
    lines = ""
    if survivors:
        lines += "  survivors: %s\n" % " ".join(map(str, survivors))
    if unchecked:
        lines += "  survivors: host not checked (%s)\n" % unchecked
    return lines


def shown(line):
    """An output line as a message shows it."""
    return line.decode(errors="replace")[:LAST_LINE_LIMIT] if line else "(none)"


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
                    "host", "console_user", "watchdog_user", "peak_footprint_bytes"):
            report.write("%s=%s\n" % (key, fields.get(key, "none")))


def memory_summary(path, rows, peak):
    """The summary lines of the memory report, at most 1 + 2 x
    MEMORY_REPORT_TOP."""
    lines = ["hosted memory: peak %s in %s; %d tests, %d with a missing reading; table %s" % (
        "-" if peak is None else "%d MB" % (peak[0] // BYTES_PER_MB),
        "no test" if peak is None or peak[1] is None else peak[1],
        len(rows), sum(1 for row in rows if row[1] is None or row[2] is None), path)]
    growths = sorted(((end - start, name) for name, start, end, _ in rows
                      if start is not None and end is not None),
                     key=lambda entry: entry[0], reverse=True)
    lines += ["  growth %+d MB %s" % (growth / BYTES_PER_MB, name)
              for growth, name in growths[:MEMORY_REPORT_TOP]]
    peaks = sorted(((highest, name) for name, _, _, highest in rows if highest is not None),
                   key=lambda entry: entry[0], reverse=True)
    lines += ["  peak %d MB %s" % (highest // BYTES_PER_MB, name)
              for highest, name in peaks[:MEMORY_REPORT_TOP]]
    return lines


def write_memory_report(path, monitor):
    """The TSV of --memory-report at `path` and its summary on stderr. A
    failure only warns; this never raises."""
    if path is None:
        return
    try:
        # A pump thread may still be running when its join timed out.
        with monitor.lock:
            rows = [list(row) for row in monitor.profile.rows]
            peak = monitor.profile.peak
            problem = monitor.profile.problem
        reasons = []
        try:
            with open(path, "w", encoding="utf-8", errors="replace") as table:
                table.write("test\tstart_bytes\tend_bytes\tpeak_bytes\n")
                for name, *readings in rows:
                    fields = [name.replace("\t", " ")]
                    fields += ["-" if value is None else str(value) for value in readings]
                    table.write("\t".join(fields) + "\n")
        except OSError as error:
            reasons.append("cannot write %s: %s" % (path, error.strerror))
        if problem:
            reasons.append(problem)
        lines = memory_summary(path, rows, peak)
        if reasons:
            lines.append("warning: hosted-test-watchdog: memory report: %s" % "; ".join(reasons))
        emit(2, "".join(line + "\n" for line in lines))
    except Exception as error:
        emit(2, "warning: hosted-test-watchdog: memory report: %r\n" % error)


def jetsam_reports(directory, since):
    """The JetsamEvent-*.ips paths of `directory` modified at or after `since`,
    newest first. Raises OSError when the directory cannot be listed."""
    reports = []
    for name in os.listdir(directory):
        if not (name.startswith("JetsamEvent-") and name.endswith(".ips")):
            continue
        path = os.path.join(directory, name)
        try:
            modified = os.stat(path).st_mtime
        except OSError:
            continue
        if modified >= since:
            reports.append((modified, path))
    return [path for _, path in sorted(reports, reverse=True)]


def peak_shown(peak):
    """A test's peak footprint as the post-mortem shows it."""
    return "-" if peak is None else "%d MB" % (peak // BYTES_PER_MB)


def write_post_mortem(monitor, jetsam_dir, since, code):
    """With --memory-report, after a command that failed on its own and left no
    test host running: the tests without a finish line and the jetsam reports
    written since `since`, on stderr. `code` is Popen's return code. States no
    cause; never raises."""
    try:
        if monitor.profile is None or code == 0:
            return
        # A pump thread may still be running when its join timed out.
        with monitor.lock:
            profile = monitor.profile
            if not profile.unfinished or monitor.host_alive():
                return
            last_name = profile.last_started[0]
            last_unfinished = profile.unfinished[-1] is profile.last_started
            entries = [(name, None if row is None else row[3]) for name, row in profile.unfinished]
        lines = ["hosted post-mortem: command ended with %s; no live test host process known; "
                 "%d started %s without a finish line" % (
                     "signal %d" % -code if code < 0 else "exit code %d" % code,
                     len(entries), "test" if len(entries) == 1 else "tests")]
        last_line = "  last test started: %s" % last_name
        if last_unfinished:
            last_line += " (no finish line, peak footprint %s)" % peak_shown(entries.pop()[1])
        lines.append(last_line)
        lines += ["  unfinished test: %s (peak footprint %s)" % (name, peak_shown(peak))
                  for name, peak in entries[:POST_MORTEM_UNFINISHED]]
        try:
            reports = jetsam_reports(jetsam_dir, since)
        except OSError as error:
            lines.append("  jetsam reports: cannot read %s: %s" % (jetsam_dir, error.strerror))
        else:
            if reports:
                lines.append("  jetsam reports modified since the run started: %d in %s "
                             "(may concern another process)" % (len(reports), jetsam_dir))
                lines += ["    " + path for path in reports[:POST_MORTEM_REPORTS]]
            else:
                lines.append("  jetsam reports modified since the run started: none found in %s" % jetsam_dir)
        emit(2, "".join(line + "\n" for line in lines))
    except Exception as error:
        emit(2, "warning: hosted-test-watchdog: post-mortem: %r\n" % error)


def on_signal(number, _frame):
    received_signals.append(number)


def main():
    args = parse_args(sys.argv[1:])
    for number in HANDLED_SIGNALS:
        signal.signal(number, on_signal)
    start = time.monotonic()
    start_epoch = time.time()
    report = {"start_wall": datetime.datetime.now().astimezone().isoformat(timespec="milliseconds")}
    profile = None
    if args.memory_report is not None:
        profile = MemoryProfile()
        # A SIGKILLed watchdog writes nothing: leave no earlier run's table.
        try:
            os.remove(args.memory_report)
        except OSError:
            pass
    monitor = MemoryMonitor(args.host_executable, args.memory_limit_mb * BYTES_PER_MB, start, profile)

    def finish(code, outcome, first_test_seconds):
        write_memory_report(args.memory_report, monitor)
        if monitor.peak_bytes is not None:
            report["peak_footprint_bytes"] = str(monitor.peak_bytes)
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

    state = StreamState(start, None if profile is None else monitor.on_line)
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
            result = finish(128 - code if code < 0 else code, "passed-through", first_test_seconds)
            if not received_signals:
                write_post_mortem(monitor, args.jetsam_dir, start_epoch, code)
            return result
        if received_signals:
            number = received_signals[0]
            survivors, unchecked = stop_run(child, args.host_executable, 0)
            join_pumps()
            message = "error: hosted-test-watchdog stopped by signal %d; stopped xcodebuild and its test host\n" % number
            emit(2, message + survivor_lines(survivors, unchecked))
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
        over = monitor.check(not armed)
        if over:
            pid, footprint = over
            last_line, last_started_line = state.last_line, state.last_started_line
            # The host is not in the command's process group, so SIGINT and a
            # grace period would leave it allocating: kill it first, then the
            # rest with no grace. The result bundle is given up.
            send(pid, signal.SIGKILL)
            survivors, unchecked = stop_run(child, args.host_executable, 0)
            join_pumps()
            emit(2, "error: test host memory limit exceeded: host pid %d physical footprint %d MB, "
                    "limit %d MB; stopped xcodebuild and its test host\n"
                    "  last output: %s\n"
                    "  last test started: %s\n"
                 % (pid, footprint // BYTES_PER_MB, args.memory_limit_mb, shown(last_line),
                    shown(last_started_line))
                 + survivor_lines(survivors, unchecked))
            first_test_seconds, _ = state.snapshot()
            return finish(MEMORY_LIMIT_EXIT, "memory-limit", first_test_seconds)
        time.sleep(POLL_SECONDS)

    evidence = gather_evidence(args.host_executable)
    report.update(evidence)
    survivors, unchecked = stop_run(child, args.host_executable, args.grace)
    join_pumps()
    _, last_line = state.snapshot()
    message = (
        "error: test host never connected: no test started within %ds (elapsed %ds); "
        "stopped xcodebuild and its test host\n"
        "  last output: %s\n"
        "  host: %s\n"
        "  session: console user %s, watchdog user %s\n"
        % (args.first_test_bound, round(time.monotonic() - start), shown(last_line),
           evidence["host"], evidence["console_user"], evidence["watchdog_user"]))
    bundle = result_bundle(args.command, start_epoch)
    if bundle:
        message += "  result bundle: %s\n" % bundle
    emit(2, message + survivor_lines(survivors, unchecked) + KNOWN_CAUSES)
    return finish(124, "never-connected", None)


if __name__ == "__main__":
    sys.exit(main())
