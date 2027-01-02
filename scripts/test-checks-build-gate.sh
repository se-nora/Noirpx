#!/bin/sh
# Self-test of the build limit and the gate marker of scripts/checks.sh: it
# runs a copy of the scripts' checks.sh in a throwaway worktree with fake
# xcodebuild and swift, and checks that a hung build is stopped at the limit or
# on a signal with its whole process tree gone, that an in-time build is not
# disturbed, and that only a warning the legitimate baseline lacks leaves
# <build>.gate-failed. --full's Release app builds and the xcodebuild cleans of
# an invalidated build run under the same limit. --full's testable and plain
# Release builds use separate derived data, and only the testable one is built
# with ENABLE_TESTABILITY=YES. A run with NOIRPX_SLOT_WRAPPER set takes the slot
# once, before its first step. --quick runs the static checks first and the
# hosted-test-watchdog and footprint-run self-tests only when scripts/ changed,
# and --full, --merge, --rerun and --scripts run exactly their steps, --merge
# those of --full without the iOS Simulator build and the ThreadSanitizer
# replay, neither --quick nor --rerun builds for iOS, --scripts runs without a
# slot except for the build that a changed showcase-videos.sh needs, and every
# self-test step of --full is one of --scripts too. --rerun fails before any
# build when a test source has another number of anchors than its row of
# affected-checks.py says. A failing, killed or
# signalled run of --full's or --scripts' lanes ends with the right exit code and
# leaves no process, also one that ignores SIGTERM, starts after the last record
# of the lanes' processes or during the stop, also when SIGKILL of the group of
# checks.sh follows during the stop; without a process table it ends the lanes'
# groups and reports an error. phased-replay-gate.sh
# --tsan-build builds with the options of --tsan. --affected leaves out exactly
# what the selection names; a selection that fails or does not read as complete,
# NOIRPX_AFFECTED_CHECKS=0 and a list left by an earlier run leave nothing out,
# and no other mode but --rerun and --quick asks for one. Each case runs
# in its own copy of the throwaway worktree. The seven that mostly wait (T2, T3, R1, R2, C1, I, M3) run at once
# and the others one after another beside them, so that at most eight run
# together; their output is printed in case order once all have ended.
# A wait of the harness that reaches its bound measures how slow the host is
# then and waits up to that many times longer; a wait extended this way reports
# how long it took. The limits under test do not change, so a very slow host can
# still fail a case on one of them.
#
# usage: [NOIRPX_SELFTEST_WAIT_LOG=<absolute path>] scripts/test-checks-build-gate.sh [T2|I]
#
# With T2 or I, only that case runs, and the last line names the subset instead
# of PASS.
#
# With NOIRPX_SELFTEST_WAIT_LOG set, every wait of the harness appends a
# tab-separated row to that file (pace_report says how to read one), and case I
# its largest gap between wait marks.
set -eu
case "$#:${1:-}" in
  0:|1:T2|1:I) only="${1:-}" ;;
  *) echo "usage: scripts/test-checks-build-gate.sh [T2|I]" >&2; exit 2 ;;
esac

here="$(cd "$(dirname "$0")" && pwd)"
wait_log="${NOIRPX_SELFTEST_WAIT_LOG:-}"
case "$wait_log" in
  ''|/*) ;;
  *) echo "test-checks-build-gate: NOIRPX_SELFTEST_WAIT_LOG is not an absolute path: $wait_log" >&2
     exit 2 ;;
esac
if [ -n "$wait_log" ]; then
    printf '# %s load %s pri %s\n# case\twait\tbase_s\tprobe_ms\tprobe_at\tfactor\tactual_s\toutcome\n' \
        "$(date '+%Y-%m-%dT%H:%M:%S')" "$(uptime | sed 's/.*load average[s]*: *//')" \
        "$(ps -o pri= -p $$ | tr -d ' ')" >> "$wait_log" || {
        echo "test-checks-build-gate: cannot write NOIRPX_SELFTEST_WAIT_LOG: $wait_log" >&2
        exit 2
    }
fi
case_name=setup
case_pids=""
reported=""

# Kill what the running case started: checks.sh's process group, what is under
# checks.sh, such as its lanes with groups of their own, and the processes the
# hang fake recorded. The group gets TERM and up to 5 s first, so that
# build-limit.py can kill its build, which has a session of its own.
kill_recorded() {
    # While the group has a member, its id is no other process's pid. Without one,
    # checks.sh has ended with nothing under it, and an unrelated process may have
    # its pid by now: take no tree from it.
    if [ -s "$work/pgid" ] && kill -0 -- "-$(cat "$work/pgid")" 2>/dev/null; then
        pgid="$(cat "$work/pgid")"
        python3 "$top/shared/processes.py" snapshot "$pgid" "$work/at-kill" || :
        if kill -TERM -- "-$pgid" 2>/dev/null; then
            tries=0
            while [ "$tries" -lt 50 ] && kill -0 -- "-$pgid" 2>/dev/null; do
                sleep 0.1
                tries=$((tries + 1))
            done
        fi
        kill -KILL -- "-$pgid" 2>/dev/null || :
        python3 "$top/shared/processes.py" kill "$work/at-kill" || :
    fi
    if [ -s "$work/pids" ]; then
        while read -r pid; do kill -KILL "$pid" 2>/dev/null || :; done < "$work/pids"
    fi
}

# The script's exit on every path: stop the cases still running, then remove
# the scratch tree. A case has cleaned up once it has written `cleaned`; only a
# case without it is signalled. A signal handler passes its exit status.
stop_all() {
    status="${1:-$?}"
    set +e
    trap '' INT TERM HUP PIPE
    : > "$top/stopping"
    for entry in $case_pids; do
        [ -e "$top/${entry#*:}/cleaned" ] || kill -TERM "${entry%:*}" 2>/dev/null
    done
    # Up to 40 s for the cases to clean up. One that has not started after 1 s
    # is not going to: the signal reached it first, or it will see `stopping`.
    tries=0
    while [ "$tries" -lt 200 ]; do
        running=""
        for dir in "$top"/[0-9][0-9]; do
            [ -d "$dir" ] && [ ! -e "$dir/cleaned" ] || continue
            [ ! -e "$dir/started" ] && [ "$tries" -ge 5 ] || running=1
        done
        [ -n "$running" ] || break
        sleep 0.2
        tries=$((tries + 1))
    done
    for dir in "$top"/[0-9][0-9]; do
        [ -d "$dir" ] && [ ! -e "$dir/cleaned" ] || continue
        : > "$dir/stop"
        for entry in $case_pids; do
            [ "${entry#*:}" != "${dir##*/}" ] || kill -KILL "${entry%:*}" 2>/dev/null
        done
        (work="$dir"; kill_recorded)
    done
    wait
    rm -rf "$top"
    if [ -z "$reported" ]; then
        echo "test-checks-build-gate: aborted in $case_name" >&2
        [ "$status" -ne 0 ] || status=1
    fi
    exit "$status"
}

# A signal handler cleans up itself instead of calling exit: an exit in a
# handler that a signal starts inside the EXIT trap, before that ignores
# signals, would end the script there. A handler that another signal starts
# before this one ignores signals cleans up in its place. A child just forked
# runs the handler for a signal that reached it before it reset its traps; $$
# names the script there too, so only the shell whose own pid it is cleans up.
stop_on() {
    trap '' INT TERM HUP PIPE
    trap - EXIT
    [ "$(exec sh -c 'echo $PPID')" != "$$" ] || stop_all "$1"
    exit "$1"
}

top="$(mktemp -d "${TMPDIR:-/tmp}/checks-build-gate-selftest.XXXXXX")"
trap stop_all EXIT
trap 'stop_on 130' INT
trap 'stop_on 143' TERM
trap 'stop_on 129' HUP
top="$(cd "$top" && pwd -P)"

# What the cases share: the fakes, and the worktree each of them copies.
template="$top/shared/template"
mkdir -p "$template/scripts" "$template/Tests" "$top/shared/bin"
cp -R "$here/." "$template/scripts/"
# The copied checks.sh runs every step script: all become no-ops except what
# the cases exercise (checks.sh, the limit, the tree killer it loads, the lane
# stopper, the gate).
for stub in "$template/scripts/"*.sh; do
    [ "${stub##*/}" = checks.sh ] || echo 'exit 0' > "$stub"
done
for stub in "$template/scripts/"*.py; do
    case "${stub##*/}" in
      build-limit.py|hosted-test-watchdog.py|stop-lanes.py|warning-gate.py) ;;
      *) echo 'raise SystemExit(0)' > "$stub" ;;
    esac
done
: > "$template/Package.swift"
printf '1\t-\told tool warning\n' > "$template/Tests/WarningBaseline.txt"
git -C "$template" init -q -b main
git -C "$template" config user.name test
git -C "$template" config user.email test@test.invalid
git -C "$template" add -A
git -C "$template" commit -qm base
git -C "$template" checkout -q -b topic

cat > "$top/shared/processes.py" <<'EOF'
# usage: processes.py snapshot <pid> <file>   the tree under <pid>
#        processes.py left <file>             what is left of it; status 1 if any
#        processes.py kill <file>             SIGKILL to those of it still there
import os, signal, subprocess, sys

def table():
    """(pid, parent, group, start time, command) of every process but zombies."""
    text = subprocess.check_output(["ps", "-axo", "pid=,ppid=,pgid=,stat=,lstart=,comm="],
                                   env=dict(os.environ, LC_ALL="C"), text=True)
    rows = (line.split(None, 9) for line in text.splitlines())
    return [(int(r[0]), int(r[1]), int(r[2]), " ".join(r[4:9]), "".join(r[9:]))
            for r in rows if not r[3].startswith("Z")]

def recorded(path):
    with open(path) as file:
        return [line.rstrip("\n").split("\t") for line in file]

action = sys.argv[1]
if action == "snapshot":
    rows, found = table(), {int(sys.argv[2])}
    while True:
        more = {row[0] for row in rows if row[1] in found} - found
        if not more:
            break
        found |= more
    with open(sys.argv[3], "w") as out:
        out.writelines("%d\t%d\t%s\n" % (row[0], row[2], row[3]) for row in rows if row[0] in found)
elif action == "left":
    # By pid, and by group for what started after the snapshot.
    before = recorded(sys.argv[2])
    pids = {(int(pid), started) for pid, _, started in before}
    groups = {int(group) for _, group, _ in before}
    left = ["%d %s" % (row[0], row[4]) for row in table()
            if (row[0], row[3]) in pids or row[2] in groups]
    print("; ".join(left))
    sys.exit(1 if left or not before else 0)
else:
    pids = {(int(pid), started) for pid, _, started in recorded(sys.argv[2])}
    for row in table():
        if (row[0], row[3]) in pids:
            try:
                os.kill(row[0], signal.SIGKILL)
            except (ProcessLookupError, PermissionError):
                pass
EOF

ln -s /bin/sleep "$top/shared/bin/fake-sleeper"
cat > "$top/shared/bin/xcodebuild" <<'EOF'
#!/bin/sh
# Fake xcodebuild and swift: records the call (and in `derived` its derived
# data path and testability), then plays the mode that FAKE_MAC, FAKE_IOS or
# FAKE_SWIFT names.
work="$FAKE_WORK"
mark="${NOIRPX_SLOT_WAIT_MARK:-}"
if [ "${FAKE_MAC:-}" = queued ]; then
    # Every call of case I's run: mark the wait first, and start no process
    # before the queue loop. On a starved host process starts can outlast the
    # 15 s limit under test.
    [ -z "$mark" ] || : > "$mark"
    tool="${0##*/}"
    case "$mark" in
      '') shown=unset ;;
      */build-wait-*) shown=build-wait ;;
      *) shown="${mark##*/}" ;;
    esac
else
    tool="$(basename "$0")"
    shown=unset
    [ -z "$mark" ] || shown="$(basename "$mark" | cut -c1-10)"
fi
case "$tool" in
  xcodebuild)
    what=mac; mode="${FAKE_MAC:-quiet}"; release=0; action=""; derived=""; previous=""; testability=plain
    for arg in "$@"; do
        case "$previous" in
          -configuration) [ "$arg" != Release ] || release=1 ;;
          -derivedDataPath) derived="$arg" ;;
        esac
        case "$arg" in
          *'iOS Simulator'*) what=ios; mode="${FAKE_IOS:-quiet}" ;;
          ENABLE_TESTABILITY=YES) testability=testable ;;
          clean|build|build-for-testing|test-without-building) action="$arg" ;;
        esac
        previous="$arg"
    done
    case "$release:$action" in
      1:build-for-testing) what=release-tests; mode="${FAKE_RELEASE_TESTS:-quiet}" ;;
      1:build) what=release-app; mode="${FAKE_RELEASE_APP:-quiet}" ;;
      1:test-without-building) what=release-host-tests; mode="${FAKE_HOST_TESTS:-quiet}" ;;
      *:clean) what="clean-$what"; mode="${FAKE_CLEAN:-clean}" ;;
    esac
    ;;
  swift)
    if [ "$1 $2" = "test list" ]; then
        what="list-$4"; mode="${FAKE_SWIFT:-list}"
    elif [ "$1 $2 $3 $4" = "build -c release --product" ]; then
        what="build-$5"; mode=quiet
    else
        what=other; mode=other
    fi
    ;;
esac
echo "$tool $what mark=$shown" >> "$work/calls"
echo "$what ${derived:-none} $testability" >> "$work/derived"
case "$mode" in
  clean) ;;
  quiet) echo 'Build succeeded' ;;
  counted) echo 'Executed 3 tests, with 0 failures (0 unexpected) in 1.0 seconds' ;;
  warn) echo 'ld: warning: fresh warning' ;;
  fail42) exit 42 ;;
  flood)
    # About 235 KB: more than the pipes down to a stalled reader hold, by
    # little enough that the fake exits while its end is still undelivered.
    yes 'fake: a line of build output that fills the pipes while nobody reads' | head -n 3400
    echo 'ld: warning: trailing warning'
    : > "$work/flooded"
    ;;
  queued)
    [ -n "$mark" ] || { echo 'fake: no wait mark'; exit 1; }
    # One process marks for the whole 20 s, as the slot shim does (a
    # truncation), and starts no other. It records each new largest gap
    # between marks, which queue_gaps reads.
    # The beat file keeps the time of the last mark: the mark itself goes with
    # the build.
    exec python3 -S -c '
import os, sys, time
mark, log, beat = sys.argv[1], open(sys.argv[2], "a", 1), sys.argv[3]
stat = os.stat(mark)
last, most = stat.st_mtime, -1.0
def gap(name, seconds):
    global most
    if seconds > most:
        most = seconds
        log.write("%s %d\n" % (name, seconds * 1000))
def keep():
    stamp = os.stat(mark).st_mtime_ns
    os.utime(beat, ns=(stamp, stamp))
open(beat, "w").close()
keep()
gap("start-up", last - stat.st_birthtime)
name, end = "python-start", time.monotonic() + 20
while time.monotonic() < end:
    open(mark, "w").close()
    now = time.time()
    keep()
    gap(name, now - last)
    name, last = "loop", now
    time.sleep(0.2)
gap("end", time.time() - last)
log.write("done 0\n")
print("Build succeeded")' "$mark" "$work/mark-gaps" "$work/beat"
    ;;
  hang)
    if [ "$tool" = swift ]; then
        echo 'Fake.T/testA'
        echo 'fake: compiled before hang' >&2
    else
        echo 'fake: compiled before hang'
    fi
    trap '' INT TERM
    "$work/bin/fake-sleeper" 3600 &
    child=$!
    python3 -c '
import os, sys
os.setsid()
open(sys.argv[1], "w").close()
os.execv(sys.argv[2], sys.argv[2:])' "$work/ready" "$work/bin/fake-sleeper" 3600 &
    grandchild=$!
    # Published once the grandchild has left this session.
    while [ ! -e "$work/ready" ]; do sleep 0.1; done
    printf '%s\n' "$$" "$child" "$grandchild" > "$work/pids.tmp"
    mv "$work/pids.tmp" "$work/pids"
    wait
    ;;
  list)
    echo 'fake: compiling' >&2
    printf 'Fake.T/testA\nFake.T/testB\n'
    ;;
  *) exit 1 ;;
esac
EOF
chmod +x "$top/shared/bin/xcodebuild"
ln -s xcodebuild "$top/shared/bin/swift"

mkdir -p "$top/shared/slot wrapper"
cat > "$top/shared/slot wrapper/with-slot" <<'EOF'
#!/bin/sh
# Fake slot wrapper: records the request, then execs the command as the real
# one does once it holds a slot.
echo "fake-wrapper: $1 $2"
echo "$1 $2" >> "$FAKE_WORK/slot-calls"
shift 2
exec "$@"
EOF
chmod +x "$top/shared/slot wrapper/with-slot"

# checks.sh gets its own process group, which its pid names, and takes SIGINT
# and SIGHUP (a background or nohup'd shell command ignores them).
launch='import os, signal, sys
os.setpgid(0, 0)
signal.signal(signal.SIGINT, signal.SIG_DFL)
signal.signal(signal.SIGHUP, signal.SIG_DFL)
with open(sys.argv[1], "w") as out:
    out.write(str(os.getpid()))
os.execvp(sys.argv[2], sys.argv[2:])'

# checks <mode> [VAR=value...]: run the copied checks.sh, output on stdout.
checks() {
    checks_mode="$1"; shift
    env -u NOIRPX_WARNING_GATE -u NOIRPX_CHECKS_BUILD_LIMIT -u WARNING_GATE_ALLOW_GROWTH \
        -u NOIRPX_SLOT_WAIT_MARK -u NOIRPX_SLOT_WRAPPER -u NOIRPX_SLOT_SELF \
        -u NOIRPX_HEAVY_SLOT_HELD -u FAKE_CLEAN -u FAKE_RELEASE_TESTS \
        -u FAKE_RELEASE_APP -u FAKE_HOST_TESTS -u NOIRPX_CHECKS_LANE_GRACE \
        -u NOIRPX_AFFECTED_CHECKS \
        PATH="$work/bin:$PATH" FAKE_WORK="$work" HOME="$work/home" "$@" \
        python3 -c "$launch" "$work/pgid" sh "$wt/scripts/checks.sh" "$wt" "$checks_mode" 2>&1
}

# start <mode> [VAR=value...]: checks in the background; its exit status goes to
# $work/rc. The shell's own notice of a signalled run is dropped.
start() {
    starter=pending
    ( rc=0; checks "$@" > "$work/out" || rc=$?; echo "$rc" > "$work/rc" ) 2>/dev/null &
    starter=$!
}

bad() {
    echo "$case_name: $*" | tee -a "$failures" >&2
    [ ! -f "$work/out" ] || tail -n 5 "$work/out" | sed 's/^/    | /' >&2
}

# The slow-host rule of the harness's own waits (await, hung, gone). A wait that
# reaches its bound measures how slow the host is at that moment and, only if
# that factor is higher than the one it has used, extends the bound to its base
# times the factor.
#
# pace_unit_ms is uncalibrated: no wait was extended in a saturated run with a
# wait log, so there is no probe row to set it from. The three subset runs on a
# saturated host that recorded waits met them all within base (longest: 27 s of
# T2's 60 s, 45 s of I's 120 s). The cap of 45 for 60 s waits (2700 s; all other
# waits are capped at 29) was chosen after a saturated run in which 29 was too
# low: in the full run of 2026-12-24, at cap 29, M3's 60 s wait was met after
# 1513 s and C2's timed out after 1771 s. 2700 s is also above a T2 wait of
# 2119 s seen once earlier. For what later runs showed, see the Result of goal
# checks-build-gate-selftest-saturated-runs under Goals/.
# No single wait may reach 3600 s. Case I's 120 s base has the least room: a cap
# of 30 gives 3600 s plus the probe. Case I starts no sleeper, so its ceiling is
# a choice about how late a failure may be reported. The waits of a case with a
# hanging fake must add up to less than 3600 s, because the fake's sleepers end
# by themselves then. One probe is bounded at 3 rounds of 3 starts of 10 s, 90 s.
# So the longest single wait is 3573 s (case I), and a hanging case's waits add
# up to at most about 3330 s (T2, T3, R1, R2, C1, L2, L4: 2829 s, 494 s and about
# 5 s of kill_recorded's TERM grace between them) or about 3080 s (S1-S4). The
# first wait of L3, L7, L8, L9 and L11 ends when the sleepers start, so only those
# after it count. These figures include the 1 s that date +%s can hide in each wait and assume that
# python3, date and sleep start promptly; a host that delays them adds to them.
pace_unit_ms=150
pace_cap=29
pace_cap_60=45

# Times three rounds of process starts and prints the factor and the slowest
# round's milliseconds. A start that takes 10 s reads as the cap.
pace_py='import math, subprocess, sys, time
unit, cap = int(sys.argv[1]), int(sys.argv[2])
null = subprocess.DEVNULL
worst = 0.0
try:
    for _ in range(3):
        started = time.monotonic()
        for command in (["sh", "-c", ":"], ["git", "--version"], ["python3", "-S", "-c", ""]):
            subprocess.run(command, stdin=null, stdout=null, stderr=null, timeout=10)
        worst = max(worst, time.monotonic() - started)
except subprocess.TimeoutExpired:
    print(cap, 10000)
    sys.exit()
ms = math.ceil(worst * 1000)
print(min(cap, max(1, math.ceil(ms / unit))), ms)'

# Set pace_next and pace_ms; fail without a usable reading.
pace_probe() {
    pace_reading="$(python3 -S -c "$pace_py" "$pace_unit_ms" "$pace_limit")" || return 1
    case "$pace_reading" in
      *[!0-9\ ]*|*' '*' '*) return 1 ;;
      ?*' '?*) ;;
      *) return 1 ;;
    esac
    pace_next="${pace_reading% *}"
    pace_ms="${pace_reading#* }"
    [ "$pace_next" -ge 1 ] && [ "$pace_next" -le "$pace_limit" ]
}

# pace_wait <base seconds> <poll tenths> <command...>: poll until the command
# succeeds; fail when the bound is reached and may not be extended. Polls are
# <poll tenths> of a second apart, or the factor's tenths when that is longer.
# Call it only under if, ! or ||.
pace_wait() {
    pace_base="$1"; pace_tick="$2"; shift 2
    pace_limit="$pace_cap"    # the highest factor for this base
    [ "$pace_base" != 60 ] || pace_limit="$pace_cap_60"
    pace_factor=1
    pace_used=-             # the reading that chose pace_factor, in ms
    pace_ms=-
    pace_outcome=met
    pace_took=0
    pace_bound="$pace_base"
    pace_from="$(date +%s)"
    until "$@"; do
        # Taken before the probe, so a timed-out wait does not count its last one.
        pace_took=$(($(date +%s) - pace_from))
        if [ "$pace_took" -ge "$pace_bound" ]; then
            if ! pace_probe || [ "$pace_next" -le "$pace_factor" ]; then
                pace_outcome="timed out"
                break
            fi
            pace_factor="$pace_next"
            pace_used="$pace_ms"
            pace_bound=$((pace_base * pace_factor))
            echo "$case_name: slow host: waiting up to ${pace_bound}s (slowdown factor $pace_factor, probe $pace_ms ms)" >&2
            [ "$pace_factor" -le "$(cat "$work/pace" 2>/dev/null || echo 1)" ] ||
                echo "$pace_factor" > "$work/pace"
        fi
        tenths=$((pace_factor > pace_tick ? pace_factor : pace_tick))
        sleep "$((tenths / 10)).$((tenths % 10))"
    done
    [ "$pace_outcome" != met ] || pace_took=$(($(date +%s) - pace_from))
    pace_report "$1"
    [ "$pace_outcome" = met ]
}

# pace_report <wait name>: one line for a wait that was extended and, with
# NOIRPX_SELFTEST_WAIT_LOG set, one row for every wait. probe_at says when
# probe_ms was read:
#   bound  when the wait reached its bound; if it was extended, the reading that
#          chose the factor
#   end    after a wait met within its base, once actual_s was taken
# An `end` probe delays the case's next step, so a none_alive wait after it can
# read short by up to one probe, and the wall time of a measured run is not
# evidence. actual_s resolves whole seconds plus one poll interval.
pace_report() {
    [ "$pace_factor" -le 1 ] ||
        echo "$case_name: slow host: $1 $pace_outcome after ${pace_took}s (base ${pace_base}s, slowdown factor $pace_factor, probe $pace_used ms)" >&2
    [ -n "$wait_log" ] || return 0
    pace_at=bound
    if [ "$pace_used" = - ]; then
        if [ "$pace_outcome" = met ]; then
            pace_at=end
            pace_probe || pace_ms=-
        fi
        pace_used="$pace_ms"
    fi
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "${case_name%% *}" "$1" "$pace_base" \
        "$pace_used" "$pace_at" "$pace_factor" "$pace_took" "$pace_outcome" >> "$wait_log" ||
        echo "$case_name: cannot write $wait_log" >&2
}

# What a timeout adds to its text after a wait that was extended.
pace_text() { [ "$pace_factor" -le 1 ] || echo " at slowdown factor $pace_factor"; }

exited() { [ -s "$work/rc" ]; }

# await <seconds>: wait for checks.sh to exit; past the bound, record that and
# kill everything.
await() {
    if ! pace_wait "$1" 1 exited; then
        bad "checks.sh not stopped within ${pace_bound}s$(pace_text)"
        kill_recorded
        return 1
    fi
}

# hung: wait until the hang fake has recorded its processes and what it printed
# is in the build log.
hang_seen() {
    [ -s "$work/pids" ] && grep -qs 'fake: compiled before hang' "$logs/mac-debug.log"
}
hung() {
    if ! pace_wait 30 1 hang_seen; then
        bad "the fake never hung$(pace_text)"
        return 1
    fi
}

# recorded: wait until a fake has recorded its processes, after every step of
# --full before the lanes (31 to 34 s on a loaded host).
pids_seen() { [ -s "$work/pids" ]; }
recorded() {
    if ! pace_wait 60 1 pids_seen; then
        bad "no fake recorded its processes$(pace_text)"
        return 1
    fi
}

# gone [seconds]: the hang fake's three processes ended.
none_alive() {
    alive=""
    for pid in $gone_pids; do
        ! kill -0 "$pid" 2>/dev/null || alive="$alive $pid"
    done
    [ -z "$alive" ]
}
gone() {
    if [ ! -s "$work/pids" ] || [ "$(wc -l < "$work/pids")" -ne 3 ]; then
        bad "fake never recorded its processes"
        return
    fi
    gone_pids="$(cat "$work/pids")"
    pace_wait "${1:-10}" 2 none_alive || bad "processes still alive:$alive$(pace_text)"
}

# snapshot: what is under checks.sh now. nothing_left: none of it, and nothing
# else in its groups, is alive, given a few seconds.
snapshot() { python3 "$top/shared/processes.py" snapshot "$(cat "$work/pgid")" "$work/before"; }
none_left() { left="$(python3 "$top/shared/processes.py" left "$work/before")"; }
nothing_left() {
    pace_wait 10 2 none_left || bad "left of the run: ${left:-nothing was seen before the signal}$(pace_text)"
}

# A case's own copy of the throwaway worktree, beside the shared fakes.
begin() {
    ln -s "$top/shared/bin" "$work/bin"
    ln -s "$top/shared/slot wrapper" "$work/slot wrapper"
    cp -R "$top/shared/template" "$wt"
    # --full runs a built product, which the fake swift does not produce.
    mkdir -p "$wt/.build/release"
    printf '#!/bin/sh\nexit 0\n' > "$wt/.build/release/SimBenchmark"
    chmod +x "$wt/.build/release/SimBenchmark"
}

finish() {
    : > "$work/stop"
    kill_recorded
    wait
    rm -f "$work/pids" "$work/pgid"
}

# want <what> <command...>: record <what> as a failure when the command fails.
want() {
    what="$1"; shift
    "$@" || bad "$what"
}
lacks() { ! grep -qs -- "$1" "$2"; }
has() { grep -qsF -- "$1" "$2"; }
called() { grep -qsxF -- "$1" "$work/calls"; }
built_in() { grep -qsxF -- "$1" "$work/derived"; }
rc_of() { cat "$logs/$1.log.rc" 2>/dev/null || echo none; }
no_marker() { [ -z "$(find "$logs" -name '*.gate-failed' 2>/dev/null)" ]; }

case_T2() {
    mkdir -p "$logs"
    echo sentinel > "$logs/mac-debug.gate-failed"
    start --quick NOIRPX_WARNING_GATE=1 FAKE_MAC=hang NOIRPX_CHECKS_BUILD_LIMIT=15
    if await 60; then
        want "not exit status 124" [ "$(cat "$work/rc")" = 124 ]
        want "the build step's status is not 124" [ "$(rc_of build-mac-debug)" = 124 ]
        want "no timeout error naming the build" has 'build mac-debug timeout' "$work/out"
        want "the limit is not named" has '15s wall-clock limit' "$work/out"
        want "the output before the hang is not in the log" has 'fake: compiled before hang' "$logs/mac-debug.log"
        want "the earlier marker changed" [ "$(cat "$logs/mac-debug.gate-failed" 2>/dev/null)" = sentinel ]
        want "the clean had no wait mark" called 'xcodebuild clean-mac mark=build-wait'
        want "the build had no wait mark" called 'xcodebuild mac mark=build-wait'
    fi
    gone
    finish
}

case_T3() {
    start --quick FAKE_SWIFT=hang NOIRPX_CHECKS_BUILD_LIMIT=15
    if await 60; then
        want "not exit status 124" [ "$(cat "$work/rc")" = 124 ]
        want "the build step's status is not 124" [ "$(rc_of build-package-release)" = 124 ]
        want "no timeout error naming the build" has 'build package-release timeout' "$work/out"
        want "the output before the hang is not in the log" has 'fake: compiled before hang' "$logs/package-release.log"
        want "a test id is in the log" lacks 'Fake.T/testA' "$logs/package-release.log"
        want "the test id is not in .tests" has 'Fake.T/testA' "$logs/package-release.tests"
        want "a marker was left" no_marker
    fi
    gone
    finish
}

case_R1() {
    start --full FAKE_RELEASE_TESTS=hang NOIRPX_CHECKS_BUILD_LIMIT=8
    if await 60; then
        want "not exit status 124" [ "$(cat "$work/rc")" = 124 ]
        want "the build step's status is not 124" \
            [ "$(rc_of hosted-tests-macOS-Release-build)" = 124 ]
        want "the limit is not named" has '8s wall-clock limit' "$work/out"
        want "no timeout error naming the step" \
            has 'build hosted tests macOS Release build timeout' "$work/out"
        want "the build had no wait mark" called 'xcodebuild release-tests mark=build-wait'
        want "the output before the hang is not in the log" \
            has 'fake: compiled before hang' "$logs/hosted-tests-macOS-Release-build.log"
    fi
    gone
    finish
}

case_R2() {
    start --full FAKE_RELEASE_APP=hang NOIRPX_CHECKS_BUILD_LIMIT=8
    if await 60; then
        want "not exit status 124" [ "$(cat "$work/rc")" = 124 ]
        want "the build step's status is not 124" [ "$(rc_of headless-smoke-app-build)" = 124 ]
        want "the limit is not named" has '8s wall-clock limit' "$work/out"
        want "no timeout error naming the step" \
            has 'build headless smoke app build timeout' "$work/out"
        want "the build had no wait mark" called 'xcodebuild release-app mark=build-wait'
        want "the hosted-tests Release build did not pass" \
            [ "$(rc_of hosted-tests-macOS-Release-build)" = 0 ]
        want "the app was not built plain (no testability) in DerivedData/mac-release" \
            built_in 'release-app DerivedData/mac-release plain'
        want "the build is not testable in DerivedData/mac-release-testable" \
            built_in 'release-tests DerivedData/mac-release-testable testable'
        want "a testable build went into DerivedData/mac-release" \
            lacks ' DerivedData/mac-release testable$' "$work/derived"
    fi
    gone
    finish
}

case_C1() {
    mkdir -p "$logs"
    echo sentinel > "$logs/mac-debug.gate-failed"
    start --quick NOIRPX_WARNING_GATE=1 FAKE_CLEAN=hang NOIRPX_CHECKS_BUILD_LIMIT=8
    if await 60; then
        want "not exit status 124" [ "$(cat "$work/rc")" = 124 ]
        want "the clean step's status is not 124" \
            [ "$(rc_of invalidate-mac-debug-warning-gate-failed-)" = 124 ]
        want "the limit is not named" has '8s wall-clock limit' "$work/out"
        want "no timeout error naming the clean" has 'build invalidate mac-debug timeout' "$work/out"
        want "the clean had no wait mark" called 'xcodebuild clean-mac mark=build-wait'
        want "the build ran after the hung clean" lacks 'xcodebuild mac ' "$work/calls"
        want "the earlier marker changed" [ "$(cat "$logs/mac-debug.gate-failed" 2>/dev/null)" = sentinel ]
    fi
    gone
    finish
}

case_C2() {
    mkdir -p "$logs"
    : > "$logs/ios-simulator.gate-failed"
    start --ios
    if await 60; then
        want "the run did not pass" [ "$(cat "$work/rc")" = 0 ]
        want "the clean step did not pass" \
            [ "$(rc_of invalidate-ios-simulator-warning-gate-failed-)" = 0 ]
        want "the clean had no wait mark" called 'xcodebuild clean-ios mark=build-wait'
        want "a marker was left" no_marker
    fi
    finish
}

# stop_case <signal> <kill target prefix>: signal a run whose build hangs. The
# prefix "-" signals checks.sh's process group, "" checks.sh alone.
stop_case() {
    start --quick NOIRPX_WARNING_GATE=1 FAKE_MAC=hang
    if hung; then
        kill "-$1" -- "$2$(cat "$work/pgid")"
        if await 30; then
            gone 30
        fi
    fi
    finish
}

# Prints the milliseconds from the last wait mark to the end of the mac-debug
# step, and what they count from. They include the kill and the drain, so they
# are an upper bound. Without a beat file the mark loop never ran, and they
# count from the start time checks.sh printed for the step.
trailing_py='import os, sys, time
beat, status, out = sys.argv[1:]
end = os.stat(status).st_mtime
try:
    start, since = os.stat(beat).st_mtime, "the last mark"
except FileNotFoundError:
    step = open(out).read().split("=== build mac-debug ===\n", 1)[1]
    start = time.mktime(time.strptime(step.split()[1], "%Y-%m-%dT%H:%M:%S"))
    since = "the start of the step"
print(int((end - start) * 1000), since)'

# Case I's largest gap between wait marks; its limit under test is 15 s. A fake
# killed at the limit could not record the gap it was killed in: that is the
# trailing gap. Always returns 0: this is a note, not a check.
queue_gaps() {
    gaps="no gap recorded"
    if [ -s "$work/mark-gaps" ]; then
        gaps="$(awk '$1 == "done" { ended = 1; next }
            $2 + 0 >= most { most = $2 + 0; which = $1 }
            END { printf "%s%d ms (%s)\n", ended ? "" : "at least ", most, which }' \
            "$work/mark-gaps")" || gaps="gap file unreadable"
    fi
    if [ "$(rc_of build-mac-debug)" = 124 ]; then
        if trailing="$(python3 -S -c "$trailing_py" "$work/beat" \
            "$logs/build-mac-debug.log.rc" "$work/out")"; then
            gaps="$gaps; trailing gap at most ${trailing%% *} ms since ${trailing#* }"
        else
            gaps="$gaps; trailing gap unknown"
        fi
    fi
    echo "$case_name: largest gap between wait marks: $gaps" >&2 || :
    [ -z "$wait_log" ] || echo "# I largest gap between wait marks: $gaps" >> "$wait_log" || :
}

case_I() {
    start --ios FAKE_MAC=queued NOIRPX_CHECKS_BUILD_LIMIT=15
    if await 120; then
        want "the queued build did not pass" [ "$(rc_of build-mac-debug)" = 0 ]
        want "a timeout was reported" lacks timeout "$work/out"
        for call in 'xcodebuild mac' 'xcodebuild ios' 'swift list-debug'; do
            want "$call had no wait mark" called "$call mark=build-wait"
        done
        want "a marker was left" no_marker
    fi
    queue_gaps
    finish
}

case_P1() {
    start --quick
    if await 60; then
        want "the build failed" [ "$(rc_of build-package-release)" = 0 ]
        want "the gate failed" [ "$(rc_of warning-gate-package-release)" = 0 ]
        want "the build output is not in the log" has 'fake: compiling' "$logs/package-release.log"
        want "a test id is in the log" lacks 'Fake\.T/' "$logs/package-release.log"
        want "testA is not in .tests" has 'Fake.T/testA' "$logs/package-release.tests"
        want "testB is not in .tests" has 'Fake.T/testB' "$logs/package-release.tests"
        want "the build output is not on the screen" has 'fake: compiling' "$work/out"
        want "the build had no wait mark" called 'swift list-release mark=build-wait'
        want "a marker was left" no_marker
    fi
    finish
}

case_P3() {
    start --quick NOIRPX_WARNING_GATE=1
    if await 60; then
        want "the run did not pass" [ "$(cat "$work/rc")" = 0 ]
        want "the macOS app was not built" ran 'build mac-debug'
        want "the iOS Simulator app was built" lacks 'xcodebuild ios' "$work/calls"
    fi
    finish
}

case_P2() {
    start --quick NOIRPX_WARNING_GATE=1 FAKE_MAC=fail42
    if await 60; then
        want "not the build's exit status" [ "$(cat "$work/rc")" = 42 ]
        want "a marker was left" no_marker
    fi
    finish
}

# baseline_case <baseline line> [VAR=value...]: a run whose baseline has the
# line added, up to its gate failure.
baseline_case() {
    printf '%b\n' "$1" >> "$wt/Tests/WarningBaseline.txt"
    shift
    start --quick NOIRPX_WARNING_GATE=1 "$@"
}

case_M1() {
    baseline_case '1\t-\tbranch only'
    if await 60; then
        want "the gate passed" [ "$(rc_of warning-gate-mac-debug)" != 0 ]
        want "a marker was left" no_marker
    fi
    finish
}

case_M2() {
    baseline_case 'not a baseline'
    if await 60; then
        want "the gate passed" [ "$(rc_of warning-gate-mac-debug)" != 0 ]
        want "a marker was left" no_marker
    fi
    finish
}

# The case has not been told to stop and its directory is still there: stop_all
# removes it soon after writing `stop`.
staying() { [ -d "$work" ] && [ ! -e "$work/stop" ]; }

# M3's reader: wait until the fake has printed everything, then stay away long
# enough to outlast build-limit.py's 5 s idle drain bound. If checks.sh takes
# more than 30 s to finish the flood, M3 does not test the drain and notes that
# without failing.
stall() {
    deadline=$(($(date +%s) + 30))
    while staying && [ ! -e "$work/flooded" ] && [ "$(date +%s)" -lt "$deadline" ]; do
        sleep 0.1
    done
    [ -e "$work/flooded" ] || ! staying ||
        echo "$case_name: note: the flood did not finish within 30s; the drain was not tested" >&2
    resume=$(($(date +%s) + 8)) # whole seconds: at least 7 s from here
    while staying && [ "$(date +%s)" -lt "$resume" ]; do sleep 0.1; done
}

# Whether M3 catches a too-short drain depends on pipe buffer sizes: against a
# short join it was observed to fail for 3000-3700 flood lines. Correct code
# passes at any size.
case_M3() {
    starter=pending
    ( checks --quick NOIRPX_WARNING_GATE=1 FAKE_MAC=flood | { stall; cat > "$work/out"; }
      echo x > "$work/rc" ) &
    starter=$!
    if await 60; then
        want "the log lacks its end" \
            sh -c 'grep . "$1" | tail -n 1 | grep -q "trailing warning"' sh "$logs/mac-debug.log"
        want "no marker for the warning" [ -e "$logs/mac-debug.gate-failed" ]
    fi
    finish
}

case_M4() {
    baseline_case '1\t-\tfresh warning' FAKE_MAC=warn
    if await 60; then
        want "no marker for the warning" [ -e "$logs/mac-debug.gate-failed" ]
    fi
    finish
}

case_W1() {
    start --quick NOIRPX_WARNING_GATE=1 FAKE_MAC=fail42 "NOIRPX_SLOT_WRAPPER=$work/slot wrapper/with-slot"
    if await 60; then
        want "not the build's exit status through the wrapper" [ "$(cat "$work/rc")" = 42 ]
        want "not one request for heavy 2" [ "$(cat "$work/slot-calls" 2>/dev/null)" = "heavy 2" ]
        want "something ran before the slot was held" [ "$(head -n 1 "$work/out")" = "fake-wrapper: heavy 2" ]
    fi
    finish
}

case_W2() {
    start --bogus "NOIRPX_SLOT_WRAPPER=$work/slot wrapper/with-slot"
    if await 60; then
        want "not the usage status" [ "$(cat "$work/rc")" = 2 ]
        want "a slot was requested" [ ! -e "$work/slot-calls" ]
    fi
    finish
}

# The names of the steps a run started, and of the ones it said it skipped.
steps_are() {
    [ "$(sed -n -e 's/^=== \(.*\) ===$/\1/p' -e 's/^--- skipped: \(.*\) (.*$/skipped \1/p' "$work/out" |
        grep -v '^total ')" = "$(printf '%s\n' "$@")" ]
}
ran() { has "=== $1 ===" "$work/out"; }
skipped() { has "--- skipped: $1 (scripts/ does not differ from main) ---" "$work/out"; }

# quick_case <ran|skipped> [preparation command...]: what --quick does with the
# two self-tests after the preparation in the case's worktree.
quick_case() {
    expected="$1"; shift
    [ "$#" = 0 ] || (cd "$wt" && "$@")
    start --quick
    if await 60; then
        want "the run did not pass" [ "$(cat "$work/rc")" = 0 ]
        for step in 'hosted-test-watchdog self-test' 'footprint-run self-test'; do
            want "$step not $expected" "$expected" "$step"
        done
        want "the static checks, the inventory and the declared reads did not come first" \
            [ "$(sed -n 's/^=== \(.*\) ===$/\1/p' "$work/out" | head -n 5 | tr '\n' ,)" = \
              'simcore-layout,edit-convention,legacy-input,test inventory,declared reads,' ]
    fi
    finish
}

commit_script_change() {
    echo '# changed' >> scripts/replay-gate.sh
    git commit -qam 'change a script'
}
edit_script() { echo '# changed' >> scripts/replay-gate.sh; }
add_script() { : > scripts/new-file; }
drop_main() { git branch -q -D main; }

case_N1() {
    start --rerun
    if await 60; then
        want "the run did not pass" [ "$(cat "$work/rc")" = 0 ]
        want "not exactly the --rerun steps" steps_are \
            simcore-layout edit-convention legacy-input 'test inventory' 'declared reads' \
            'build mac-debug' 'warning gate mac-debug' \
            'build package-release' 'warning gate package-release' \
            'hosted tests macOS Release build' 'headless smoke app build' \
            'unit tests, default and slow tier'
        want "the hosted tests ran" lacks 'release-host-tests' "$work/calls"
    fi
    finish
}

# scripts_case <slot requests> [last steps...]: --scripts after a committed
# change of the script named by $changed.
scripts_case() {
    requests="$1"; shift
    (cd "$wt" && echo '# changed' >> "scripts/$changed" && git commit -qam 'change a script')
    start --scripts "NOIRPX_SLOT_WRAPPER=$work/slot wrapper/with-slot"
    if await 60; then
        want "the run did not pass" [ "$(cat "$work/rc")" = 0 ]
        want "not exactly the --scripts steps" steps_are \
            simcore-layout edit-convention legacy-input 'test inventory' 'declared reads' \
            'warning gate self-test' 'checks build gate self-test' 'test inventory self-test' \
            'run-unit-tests self-test' 'diagnose-goal-queue self-test' \
            'hosted-test-watchdog self-test' 'memory-headroom-gate self-test' \
            'footprint-run self-test' 'measure-audio-sink-cost self-test' \
            'bundle-music-assets self-test' 'bundle-sfx-assets self-test' \
            'bundle audio origin self-test' 'legacy-input self-test' \
            'affected-checks self-test' "$@"
        want "not the expected slot requests" [ "$(cat "$work/slot-calls" 2>/dev/null)" = "$requests" ]
    fi
}

case_N2() {
    fake_selection
    answer_some
    changed=replay-gate.sh
    scripts_case "" 'skipped showcase-videos self-test'
    want "--scripts asked for a selection" never_asked
    want "something was built" [ ! -s "$work/calls" ]
    finish
}

case_N3() {
    changed=showcase-videos.sh
    scripts_case "heavy 2" 'CaptureComparison build' 'showcase-videos self-test'
    want "not exactly the one build" [ "$(cut -d' ' -f1,2 "$work/calls")" = "swift build-CaptureComparison" ]
    finish
}

# scripts_has_every_self_test <checks.sh>: --scripts names every self-test step
# that --full names (a lane stands for the steps of its function).
scripts_has_every_self_test() {
    python3 - "$1" <<'PYTHON'
import re, sys
text = open(sys.argv[1], encoding="utf-8").read()
def steps_of(lane):
    return re.search(r"^%s\(\) \{\n(.*?)^\}$" % lane[1], text, re.M | re.S)[1]
def self_tests(mode):
    body = re.search(r"^  %s(?:\|--merge)?\)\n(.*?)^    ;;$" % mode, text, re.M | re.S)[1]
    body = re.sub(r"^ *lane \S+ (\w+)\n", steps_of, body, flags=re.M)
    return set(re.findall(r'^ *run_step "([^"]*self-test)"', body, re.M))
full, scripts = self_tests("--full"), self_tests("--scripts")
if len(full) < 2 or full - scripts:
    sys.exit("missing from --scripts: %s" % sorted(full - scripts))
PYTHON
}

case_N4() {
    want "--scripts lacks a self-test of --full" scripts_has_every_self_test "$here/checks.sh"
    awk '{ print } /^  --full\|--merge\)$/ { print "    run_step \"new self-test\" sh scripts/test-new.sh" }' \
        "$here/checks.sh" > "$work/full-only.sh"
    want "a self-test in --full alone was not noticed" lacks_parity "$work/full-only.sh"
    awk '/^  --scripts\)$/ { inside = 1 } inside && /^    lane / { inside = 0; next } { print }' \
        "$here/checks.sh" > "$work/lane-missing.sh"
    want "a lane missing from --scripts was not noticed" lacks_parity "$work/lane-missing.sh"
    finish
}

lacks_parity() { ! scripts_has_every_self_test "$1" 2>/dev/null; }

# lanes_whole <lane...>: the output holds each lane's log unbroken, in this order.
lanes_whole() {
    python3 - "$logs" "$work/out" "$@" <<'PYTHON'
import sys
logs, out, *lanes = sys.argv[1:]
output, position = open(out, "rb").read(), 0
for lane in lanes:
    log = open("%s/lane-%s.log" % (logs, lane), "rb").read()
    found = output.find(log, position)
    if not log or found < 0:
        sys.exit(1)
    position = found + len(log)
PYTHON
}

# whole_run <mode> [VAR=value...]: --full or --merge from start to end (or
# --affected with nothing left out): its steps in their order, all builds first.
# --merge names the iOS Simulator build and the two ThreadSanitizer steps as
# skipped.
whole_run() {
    whole_mode="$1"; shift; whole_env="$*"; skipped=""
    set -- 'warning gate ios-simulator'
    [ "$whole_mode" = --full ] || { skipped="skipped "; set --; }
    cat > "$wt/scripts/run-unit-tests.py" <<'EOF'
import os
with open(os.path.join(os.environ["FAKE_WORK"], "benchmark-gate"), "w") as out:
    out.write(os.environ.get("NOIRPX_BENCHMARK_GATE", "unset") + "\n")
EOF
    start "$whole_mode" $whole_env
    if await 60; then
        want "the unit tests did not get NOIRPX_BENCHMARK_GATE=1" \
            has 1 "$work/benchmark-gate"
        want "not one CPU time, in seconds, for each step" \
            [ "$(grep -c '^    cpu     [0-9][0-9]*s$' "$work/out")" = \
              "$(grep -c '^    elapsed ' "$work/out")" ]
        want "the run did not pass" [ "$(cat "$work/rc")" = 0 ]
        want "the hosted tests did not run under a heavy slot mark" \
            called 'xcodebuild release-host-tests mark=host-slot-'
        want "the hosted tests did not run testable from DerivedData/mac-release-testable" \
            built_in 'release-host-tests DerivedData/mac-release-testable testable'
        want "not exactly the $whole_mode steps" steps_are \
            'warning gate self-test' 'checks build gate self-test' \
            'build mac-debug' 'warning gate mac-debug' \
            "${skipped}build ios-simulator" "$@" \
            'build package-release' 'warning gate package-release' \
            'test inventory self-test' 'test inventory' 'declared reads' \
            'unit tests, default and slow tier' 'snapshot churn guard' \
            'showcase-videos self-test' \
            'hosted tests macOS Release build' 'headless smoke app build' \
            "${skipped}phased replay gate build, ThreadSanitizer" 'memory headroom gate' \
            'hosted tests macOS Release (all AppleHostTests)' \
            "${skipped}phased replay gate, ThreadSanitizer" \
            'run-unit-tests self-test' 'diagnose-goal-queue self-test' \
            'hosted-test-watchdog self-test' 'memory-headroom-gate self-test' \
            'footprint-run self-test' 'measure-audio-sink-cost self-test' \
            'bundle-music-assets self-test' 'bundle-sfx-assets self-test' \
            'bundle audio origin self-test' 'legacy-input self-test' \
            'affected-checks self-test' \
            replay-gate 'bundle audio origin' 'headless smoke' \
            simcore-layout edit-convention legacy-input 'test counts'
        want "a lane's output is missing or broken up" \
            lanes_whole hosted runner-self-test script-self-tests
        [ -n "$skipped" ] || want "the TSan replay did not run after the hosted tests in their lane" \
            awk '/^=== hosted tests macOS Release \(all AppleHostTests\) ===$/ { hosted = 1 }
                hosted && /^=== phased replay gate, ThreadSanitizer ===$/ { replay = 1 }
                END { exit !replay }' "$logs/lane-hosted.log"
    fi
    finish
}

last_header() { [ "$(grep '^=== ' "$work/out" | tail -n 1)" = "=== $1 ===" ]; }

# fail_when_recorded: the footprint-run self-test, a step of the lane
# script-self-tests, waits up to 600 s for a fake to record its processes and
# then fails with 37.
fail_when_recorded() {
    cat > "$wt/scripts/test-footprint-run.sh" <<'EOF'
tries=0
while [ ! -s "$FAKE_WORK/pids" ] && [ "$tries" -lt 6000 ]; do sleep 0.1; tries=$((tries + 1)); done
exit 37
EOF
}

case_L2() {
    fail_when_recorded
    start --full FAKE_HOST_TESTS=hang
    if await 60; then
        want "not the failing step's exit status" [ "$(cat "$work/rc")" = 37 ]
        want "the failing step is not the last one shown" last_header 'footprint-run self-test'
        want "a later step of the lane ran" lacks '=== legacy-input self-test ===' "$work/out"
        want "a later step of the lane has an exit code" [ "$(rc_of legacy-input-self-test)" = none ]
        want "the stopped lane's output is missing" has 'fake: compiled before hang' "$work/out"
        want "the stopped lane is not marked" \
            has '--- stopped: lane script-self-tests failed ---' "$work/out"
    fi
    gone
    finish
}

# stop_signalled <signal> <kill target prefix> <exit status>: signal the started
# run once the hang fake runs in a lane, and wait for its end.
stop_signalled() {
    if recorded; then
        snapshot
        kill "-$1" -- "$2$(cat "$work/pgid")"
        # Longer than the lanes' 35 s grace.
        if await 45; then
            want "not exit status $3" [ "$(cat "$work/rc")" = "$3" ]
        fi
        nothing_left
    fi
    gone
    finish
}

# start_scripts_hung: --scripts, which reaches its lanes without the steps of
# --full, with a runner self-test that hangs and ignores SIGTERM.
start_scripts_hung() {
    echo 'exec xcodebuild build' > "$wt/scripts/test-run-unit-tests.sh"
    start --scripts FAKE_MAC=hang NOIRPX_CHECKS_LANE_GRACE=3
}

# signalled_lanes <signal> <kill target prefix> <exit status>: a --full run whose
# hosted tests hang in their lane.
signalled_lanes() {
    start --full FAKE_HOST_TESTS=hang
    stop_signalled "$@"
}

# signalled_scripts_lanes <signal> <kill target prefix> <exit status>: the same
# for the lanes of --scripts.
signalled_scripts_lanes() {
    start_scripts_hung
    stop_signalled "$@"
}

# The hanging fake stands in for a self-test that ignores SIGTERM.
case_L4() {
    fail_when_recorded
    start_scripts_hung
    if await 60; then
        want "not the failing step's exit status" [ "$(cat "$work/rc")" = 37 ]
        want "the kill was not reported" has '    killed ' "$work/out"
    fi
    gone
    finish
}

# A lane killed alone: what it had started must still be found.
case_L5() {
    cat > "$wt/scripts/test-footprint-run.sh" <<'EOF'
for each in 1 2 3; do
    sleep 3600 &
    echo "$!" >> "$FAKE_WORK/pids.tmp"
done
mv "$FAKE_WORK/pids.tmp" "$FAKE_WORK/pids"
seen=.build/checks-logs/lanes.seen
tries=0
while [ "$tries" -lt 6000 ]; do
    found=0
    while read -r pid; do ! grep -qs "^$pid	" "$seen" || found=$((found + 1)); done < "$FAKE_WORK/pids"
    [ "$found" -lt 3 ] || break
    sleep 0.1
    tries=$((tries + 1))
done
kill -KILL "$(ps -o ppid= -p "$PPID" | tr -d ' ')"
wait
EOF
    start --scripts
    if await 60; then
        want "not the killed lane's exit status" [ "$(cat "$work/rc")" = 137 ]
        want "the killed lane is not the last block" last_header 'lane script-self-tests'
        want "the killed lane's block has no start line" sh -c \
            'grep -A 1 "^=== lane script-self-tests ===$" "$1" | grep -q "^    start   "' sh "$work/out"
    fi
    gone
    finish
}

# wrap_stop_lanes: replace the copy's stop-lanes.py by the python read from
# stdin, which runs the real one, in its own process, with real().
wrap_stop_lanes() {
    mv "$wt/scripts/stop-lanes.py" "$wt/scripts/stop-lanes-real.py"
    {
        printf '%s\n' 'import os, runpy, sys' 'sys.dont_write_bytecode = True' 'def real():' \
            '    runpy.run_path(os.path.join(os.path.dirname(__file__), "stop-lanes-real.py"), run_name="__main__")'
        cat
    } > "$wt/scripts/stop-lanes.py"
}

# `record` does nothing here, so all that the lanes started is newer than the last
# record of their processes; `stop` is real.
case_L7() {
    wrap_stop_lanes <<'EOF'
if sys.argv[1] != "record":
    real()
EOF
    signalled_scripts_lanes TERM - 143
}

# A process that ignores SIGTERM, starts during the stop and loses its parent at
# once: only its lane's group still names it.
case_L8() {
    cat > "$wt/scripts/test-run-unit-tests.sh" <<'EOF'
trap 'trap "" TERM; "$FAKE_WORK/bin/fake-sleeper" 3600 & echo "$!" > "$FAKE_WORK/late"; exit 0' TERM
"$FAKE_WORK/bin/fake-sleeper" 3600 &
echo "$$" > "$FAKE_WORK/pids.tmp"
mv "$FAKE_WORK/pids.tmp" "$FAKE_WORK/pids"
wait
EOF
    # The grace leaves a loaded host time to start that process before the kill.
    start --scripts NOIRPX_CHECKS_LANE_GRACE=10
    if recorded; then
        snapshot
        kill -TERM "$(cat "$work/pgid")"
        if await 45; then
            want "not exit status 143" [ "$(cat "$work/rc")" = 143 ]
        fi
        want "nothing started during the stop" [ -s "$work/late" ]
        nothing_left
        [ ! -s "$work/late" ] || cat "$work/late" >> "$work/pids"
    fi
    finish
}

# Every read of the process table fails: the lanes' groups still end, and
# stop-lanes.py says that it cannot tell about the rest (here the fake's
# grandchild, in a session of its own) and returns non-zero.
case_L9() {
    mkdir "$work/no-table"
    cat > "$work/no-table/ps" <<'EOF'
#!/bin/sh
case " $* " in *' -axo '*) exit 1 ;; esac
exec /bin/ps "$@"
EOF
    chmod +x "$work/no-table/ps"
    # checks.sh drops the status of stop-lanes.py: keep it.
    wrap_stop_lanes <<'EOF'
try:
    real()
except SystemExit as end:
    if sys.argv[1] == "stop":
        with open(os.environ["FAKE_WORK"] + "/stop-status", "w") as file:
            file.write("%s\n" % end.code)
    raise
EOF
    echo 'exec xcodebuild build' > "$wt/scripts/test-run-unit-tests.sh"
    start --scripts FAKE_MAC=hang NOIRPX_CHECKS_LANE_GRACE=3 "PATH=$work/no-table:$work/bin:$PATH"
    if recorded; then
        kill -TERM -- "-$(cat "$work/pgid")"
        if await 45; then
            want "not exit status 143" [ "$(cat "$work/rc")" = 143 ]
        fi
        want "stop-lanes.py did not return 1" [ "$(cat "$work/stop-status" 2>/dev/null)" = 1 ]
        want "no error about the process table" \
            has 'error: stop-lanes: cannot read the process table' "$work/out"
        gone_pids="$(head -n 2 "$work/pids")"
        pace_wait 10 2 none_alive || bad "processes of the lane's group still alive:$alive$(pace_text)"
    fi
    finish
}

# A lane that ends before it writes its start line.
case_L10() {
    awk '{ print } /^runner_self_tests\(\) \{$/ { print "    echo \"fake: before the first step\"; return 7" }' \
        "$here/checks.sh" > "$wt/scripts/checks.sh"
    start --scripts
    if await 60; then
        want "not the lane's exit status" [ "$(cat "$work/rc")" = 7 ]
        want "the failing lane is not the last block" last_header 'lane runner-self-test'
        want "no reason" has '    reason  failed before its first step' "$work/out"
        want "the lane's output is missing" has 'fake: before the first step' "$work/out"
    fi
    finish
}

# SIGKILL of the whole group while the lanes are being stopped, as main-check.py
# does after SIGTERM: stop-lanes.py has to finish without checks.sh, here with no
# reader on its stdout and stderr. The runner self-test notes the SIGTERM that
# stop-lanes.py sends its lane and goes on; its child ignores SIGTERM.
case_L11() {
    cat > "$wt/scripts/test-run-unit-tests.sh" <<'EOF'
trap "" TERM
"$FAKE_WORK/bin/fake-sleeper" 3600 &
child=$!
trap ': > "$FAKE_WORK/termed"' TERM
echo "$child" > "$FAKE_WORK/pids.tmp"
mv "$FAKE_WORK/pids.tmp" "$FAKE_WORK/pids"
while kill -0 "$child" 2>/dev/null; do wait "$child" || :; done
EOF
    wrap_stop_lanes <<'EOF'
if sys.argv[1] == "stop":
    with open(os.environ["FAKE_WORK"] + "/stopper", "w") as file:
        file.write("%d\n" % os.getpid())
    read, write = os.pipe()
    os.close(read)
    os.dup2(write, 1)
    os.dup2(write, 2)
real()
EOF
    # The grace leaves a loaded host time to see that SIGTERM and kill before it ends.
    start --scripts NOIRPX_CHECKS_LANE_GRACE=10
    if recorded; then
        snapshot
        child="$(cat "$work/pids")"
        kill -TERM -- "-$(cat "$work/pgid")"
        if pace_wait 30 1 test -e "$work/termed"; then
            kill -KILL -- "-$(cat "$work/pgid")"
            want "the grace ended before the SIGKILL of the group" kill -0 "$child"
            if await 30; then
                want "not killed by SIGKILL" [ "$(cat "$work/rc")" = 137 ]
            fi
            # Past the rest of the grace and the kill.
            pace_wait 30 2 none_left || bad "left of the run: $left$(pace_text)"
            gone_pids="$(cat "$work/stopper")"
            pace_wait 10 2 none_alive || bad "stop-lanes.py did not end:$alive$(pace_text)"
        else
            bad "stop-lanes.py did not signal the lanes$(pace_text)"
        fi
        python3 "$top/shared/processes.py" kill "$work/before" || :
    fi
    finish
}

case_L6() {
    for grace in '' 0 abc; do
        rm -f "$work/rc"
        start --full "NOIRPX_CHECKS_LANE_GRACE=$grace" "NOIRPX_SLOT_WRAPPER=$work/slot wrapper/with-slot"
        await 60 || break
        want "grace '$grace': not the usage status" [ "$(cat "$work/rc")" = 2 ]
        want "grace '$grace': no error" has "error: NOIRPX_CHECKS_LANE_GRACE '$grace' is not" "$work/out"
        want "grace '$grace': a step ran" lacks '^===' "$work/out"
        want "grace '$grace': a slot was requested" [ ! -e "$work/slot-calls" ]
    done
    finish
}

# phased-replay-gate.sh itself (the copies in the worktrees are no-op stubs):
# --tsan-build builds with the options --tsan tests with, and fails with the
# compiler's errors.
case_N5() {
    mkdir "$work/tsan-bin"
    cat > "$work/tsan-bin/swift" <<'EOF'
#!/bin/sh
echo "$*" >> "$FAKE_WORK/swift-args"
[ -z "${FAKE_TSAN_ERROR:-}" ] || { echo 'x.swift:1:1: error: fake type error'; exit 42; }
EOF
    chmod +x "$work/tsan-bin/swift"
    cp "$here/phased-replay-gate.sh" "$work/gate.sh"
    tsan_gate() {
        env -u PHASED_REPLAY_GATE_LOG PATH="$work/tsan-bin:$PATH" FAKE_WORK="$work" "$@" \
            > "$work/out" 2>&1
    }
    want "the build did not pass" tsan_gate sh "$work/gate.sh" "$wt" --tsan-build
    want "no log of the build" [ -f "$wt/.build/tsan/phased-replay-gate-tsan-build.log" ]
    # The run itself fails here: the fake prints no test results.
    tsan_gate sh "$work/gate.sh" "$wt" --tsan || :
    want "not the list command with the sanitizer options of the run" \
        [ "$(sed -n 1p "$work/swift-args")" = \
          'test list -c release --sanitize=thread --scratch-path .build/tsan' ]
    want "--tsan does not test with the same options" \
        has 'test -c release --sanitize=thread --scratch-path .build/tsan --filter ' "$work/swift-args"
    rc=0
    tsan_gate env FAKE_TSAN_ERROR=1 sh "$work/gate.sh" "$wt" --tsan-build || rc=$?
    want "a failed build: not exit status 1" [ "$rc" = 1 ]
    want "a failed build: the error is not shown" has 'x.swift:1:1: error: fake type error' "$work/out"
    want "a failed build: not reported" \
        has 'tsan build FAILED, swift test list exited 42' "$work/out"
    finish
}

# The declared-read check of --rerun: a tree that holds what the tables of
# affected-checks.py name passes it, and one anchor more than a row says fails
# the run before anything is built.
case_N6() {
    cp "$here/affected-checks.py" "$wt/scripts/"
    python3 -B - "$wt" <<'PYTHON'
import importlib.util, os, sys
tree = sys.argv[1]
spec = importlib.util.spec_from_file_location("affected_checks",
                                              os.path.join(tree, "scripts/affected-checks.py"))
checks = importlib.util.module_from_spec(spec)
spec.loader.exec_module(checks)

def write(path, text):
    path = os.path.join(tree, path)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as out:
        out.write(text)

declared = [read for entry in checks.READ_ROWS for read in entry["reads"]]
declared += [read for reads in checks.SELF_TEST_PATHS.values() for read in reads]
for read in declared:
    path = read + "x" if read.endswith("/") else read
    if not os.path.exists(os.path.join(tree, path)):
        write(path, "")
for entry in checks.READ_ROWS:
    write(entry["file"], "let a = #filePath\n" * entry["anchors"])
for path, count in checks.ROOT_ESCAPES.items():
    # In two parts, so that this file does not count as one that leaves scripts/.
    write(path, "exit 0\n" + (": show-" "toplevel\n") * count)
write(checks.PROJECT, "")
write("Noirpx.xcodeproj/xcshareddata/xcschemes/Noirpx.xcscheme", "")
PYTHON
    want "the tree does not pass the check as it is" \
        python3 "$wt/scripts/affected-checks.py" reads "$wt"
    echo 'let more = #filePath' >> "$wt/Tests/SimulationCoreTests/CreatureDocumentationTests.swift"
    start --rerun
    if await 60; then
        want "the run did not fail" [ "$(cat "$work/rc")" = 1 ]
        want "the row is not named" has \
            'CreatureDocumentationTests.swift: has 3 anchor(s), its row says 2' "$work/out"
        want "the run went past the declared reads" steps_are \
            simcore-layout edit-convention legacy-input 'test inventory' 'declared reads'
    fi
    finish
}

# The slot wrapper where checks.sh looks for it when no variable names one.
install_wrapper() {
    mkdir -p "$work/home/.config/opencode/skills/noirpx-loop-v2/scripts"
    cp "$work/slot wrapper/with-slot" "$work/home/.config/opencode/skills/noirpx-loop-v2/scripts/with-slot.sh"
}

case_W3() {
    install_wrapper
    start --quick NOIRPX_WARNING_GATE=1 FAKE_MAC=fail42
    if await 60; then
        want "not one request for heavy 2" [ "$(cat "$work/slot-calls" 2>/dev/null)" = "heavy 2" ]
    fi
    finish
}

case_W4() {
    install_wrapper
    start --quick NOIRPX_WARNING_GATE=1 FAKE_MAC=fail42 NOIRPX_SLOT_WRAPPER=
    if await 60; then
        want "not the build's exit status" [ "$(cat "$work/rc")" = 42 ]
        want "a slot was requested" [ ! -e "$work/slot-calls" ]
    fi
    finish
}

# fake_selection: affected-checks.py of the worktree notes a call for a selection
# in $work/selection-calls and prints $work/selection, or fails with the text of
# $work/selection-error when that exists. Its `reads` passes and is not noted.
fake_selection() {
    cat > "$wt/scripts/affected-checks.py" <<'EOF'
import os, sys
if sys.argv[1] == "reads":
    sys.exit(0)
work = os.environ["FAKE_WORK"]
with open(os.path.join(work, "selection-calls"), "a") as out:
    out.write(sys.argv[1] + "\n")
error = os.path.join(work, "selection-error")
if os.path.exists(error):
    sys.exit("error: " + open(error).read().strip())
sys.stdout.write(open(os.path.join(work, "selection")).read())
EOF
}

# answer <kind|verb|name|reason>...: a complete selection of these lines.
answer() {
    {
        echo 'affected-checks 1'
        for item in "$@"; do printf '%s\n' "$item" | tr '|' '\t'; done
        printf 'end\t%s\n' "$#"
    } > "$work/selection"
}

# A selection that leaves out something of each kind.
answer_some() {
    answer 'unit|run|SimulationCoreTests|changed' \
        'unit|skip|HUDRenderTests|no HUD input' \
        'unit|run|GamePersistenceTests|changed' \
        'unit|skip|InputAdaptersTests|no input source' \
        'step|run|snapshot churn guard|changed' \
        'step|skip|hosted tests macOS Release (all AppleHostTests)|no app source' \
        'step|run|memory headroom gate|changed' \
        'step|skip|headless smoke|no app input' \
        'self-test|skip|warning gate self-test|no gate source' \
        'self-test|run|checks build gate self-test|changed' \
        'self-test|skip|footprint-run self-test|no footprint source'
}

answer_no_units() {
    answer 'unit|skip|SimulationCoreTests|no core source' \
        'unit|skip|HUDRenderTests|no HUD input'
}

# recording_unit_tests: run-unit-tests.py of the worktree notes its arguments in
# $work/unit-args and prints the summary lines of a passed run.
recording_unit_tests() {
    cat > "$wt/scripts/run-unit-tests.py" <<'EOF'
import os, sys
with open(os.path.join(os.environ["FAKE_WORK"], "unit-args"), "a") as out:
    out.write(" ".join(sys.argv[1:]) + "\n")
print("xctest: 2 passed in 1 processes")
print("swift-testing: 1 tests passed")
EOF
}

left_out_line() { has "--- skipped: $1 ($2) ---" "$work/out"; }
never_asked() { [ ! -e "$work/selection-calls" ]; }

# passed_run <checks arguments>: run to the end; a failed run is recorded.
passed_run() {
    start "$@"
    await 60 || return 1
    want "the run did not pass" [ "$(cat "$work/rc")" = 0 ]
}

# quick_steps: the steps of --quick with scripts/ changed and nothing left out.
quick_steps() {
    steps_are simcore-layout edit-convention legacy-input 'test inventory' 'declared reads' \
        'warning gate self-test' 'checks build gate self-test' \
        'build package-release' 'warning gate package-release' \
        'unit tests' 'showcase-videos self-test' 'hosted-test-watchdog self-test' \
        'memory-headroom-gate self-test' 'footprint-run self-test' \
        'measure-audio-sink-cost self-test' 'legacy-input self-test' replay-gate
}

case_A1() {
    fake_selection
    answer_some
    recording_unit_tests
    cp "$here/summarize-test-logs.py" "$wt/scripts/"
    mkdir -p "$logs"
    hosted_log="$logs/hosted-tests-macOS-Release-all-AppleHostTests-.log"
    echo 'Executed 1 test, with 1 failure' > "$hosted_log"
    if passed_run --affected "NOIRPX_SLOT_WRAPPER=$work/slot wrapper/with-slot"; then
        want "not one request for heavy 2" [ "$(cat "$work/slot-calls" 2>/dev/null)" = "heavy 2" ]
        want "not exactly the --affected steps" steps_are \
            'skipped unit tests HUDRenderTests' 'skipped unit tests InputAdaptersTests' \
            'skipped warning gate self-test' 'checks build gate self-test' \
            'build mac-debug' 'warning gate mac-debug' 'skipped build ios-simulator' \
            'build package-release' 'warning gate package-release' \
            'test inventory self-test' 'test inventory' 'declared reads' \
            'unit tests, default and slow tier' 'snapshot churn guard' \
            'showcase-videos self-test' \
            'hosted tests macOS Release build' 'headless smoke app build' \
            'skipped phased replay gate build, ThreadSanitizer' 'memory headroom gate' \
            'skipped hosted tests macOS Release (all AppleHostTests)' \
            'skipped phased replay gate, ThreadSanitizer' \
            'run-unit-tests self-test' 'diagnose-goal-queue self-test' \
            'hosted-test-watchdog self-test' 'memory-headroom-gate self-test' \
            'skipped footprint-run self-test' 'measure-audio-sink-cost self-test' \
            'bundle-music-assets self-test' 'bundle-sfx-assets self-test' \
            'bundle audio origin self-test' 'legacy-input self-test' \
            'affected-checks self-test' \
            replay-gate 'bundle audio origin' 'skipped headless smoke' \
            simcore-layout edit-convention legacy-input 'test counts'
        want "a unit target's reason is missing" \
            left_out_line 'unit tests HUDRenderTests' 'no HUD input'
        want "a unit target's reason is missing" \
            left_out_line 'unit tests InputAdaptersTests' 'no input source'
        want "the hosted tests' reason is missing" \
            left_out_line 'hosted tests macOS Release (all AppleHostTests)' 'no app source'
        want "the smoke run's reason is missing" left_out_line 'headless smoke' 'no app input'
        want "a self-test's reason is missing" \
            left_out_line 'footprint-run self-test' 'no footprint source'
        want "the unit tests did not get the filter of the targets left in" has \
            '--scratch-path .build --filter ^(SimulationCoreTests|GamePersistenceTests)[./]' \
            "$work/unit-args"
        for build in 'xcodebuild mac' 'xcodebuild release-tests' 'xcodebuild release-app' \
            'swift list-release'; do
            want "not built: $build" has "$build " "$work/calls"
        done
        want "the hosted tests ran" lacks 'release-host-tests' "$work/calls"
        want "built for iOS" lacks ' ios ' "$work/calls"
        want "the old log of the left-out step is still there" [ ! -e "$hosted_log" ]
        want "the counts do not say the hosted tests were left out" \
            has 'left out: hosted tests' "$work/out"
        want "the counts call the unit tests left out" lacks 'left out: unit tests' "$work/out"
    fi
    finish
}

case_A2() {
    fake_selection
    answer_no_units
    recording_unit_tests
    cp "$here/summarize-test-logs.py" "$wt/scripts/"
    mkdir -p "$logs"
    unit_log="$logs/unit-tests-default-and-slow-tier.log"
    echo 'xctest: 1 failed in 1 processes' > "$unit_log"
    if passed_run --affected FAKE_HOST_TESTS=counted; then
        want "the unit step was not left out" left_out_line \
            'unit tests, default and slow tier' 'no changed file reaches any unit test target'
        want "the unit tests ran" [ ! -e "$work/unit-args" ]
        want "the old log of the left-out step is still there" [ ! -e "$unit_log" ]
        want "the hosted tests did not run" has 'release-host-tests' "$work/calls"
        want "the counts do not say the unit tests were left out" \
            has 'left out: unit tests' "$work/out"
        want "the hosted tests were not counted" has ', 3 hosted tests' "$work/out"
    fi
    finish
}

case_A3() {
    fake_selection
    answer_some
    recording_unit_tests
    if passed_run --rerun; then
        want "not exactly the --rerun steps" steps_are \
            'skipped unit tests HUDRenderTests' 'skipped unit tests InputAdaptersTests' \
            simcore-layout edit-convention legacy-input 'test inventory' 'declared reads' \
            'build mac-debug' 'warning gate mac-debug' \
            'build package-release' 'warning gate package-release' \
            'hosted tests macOS Release build' 'headless smoke app build' \
            'unit tests, default and slow tier'
        want "the unit tests did not get the filter of the targets left in" has \
            '--filter ^(SimulationCoreTests|GamePersistenceTests)[./]' "$work/unit-args"
    fi
    finish
}

case_A4() {
    fake_selection
    answer_some
    recording_unit_tests
    if passed_run --quick; then
        want "not exactly the --quick steps" steps_are \
            'skipped unit tests HUDRenderTests' 'skipped unit tests InputAdaptersTests' \
            simcore-layout edit-convention legacy-input 'test inventory' 'declared reads' \
            'skipped warning gate self-test' 'checks build gate self-test' \
            'build package-release' 'warning gate package-release' \
            'unit tests' 'showcase-videos self-test' 'hosted-test-watchdog self-test' \
            'memory-headroom-gate self-test' 'skipped footprint-run self-test' \
            'measure-audio-sink-cost self-test' 'legacy-input self-test' replay-gate
        want "a self-test's reason is missing" \
            left_out_line 'footprint-run self-test' 'no footprint source'
        want "the unit tests did not get the filter of the targets left in" has \
            '--filter ^(SimulationCoreTests|GamePersistenceTests)[./]' "$work/unit-args"
    fi
    finish
}

case_A5() {
    fake_selection
    answer_no_units
    recording_unit_tests
    if passed_run --quick; then
        want "the unit step was not left out" \
            left_out_line 'unit tests' 'no changed file reaches any unit test target'
        want "the unit tests ran" [ ! -e "$work/unit-args" ]
    fi
    finish
}

malformed="affected-checks.py list gave an incomplete or malformed answer"

# fell_back <cause>: the run asked, said why nothing is left out, and left no
# unit test target out.
fell_back() {
    want "the selection was not asked for" \
        [ "$(cat "$work/selection-calls" 2>/dev/null)" = list ]
    want "the cause is not named" has "--- selection: $1; everything runs ---" "$work/out"
    want "a unit target was left out" lacks 'skipped: unit tests' "$work/out"
}

# broken_selection <error|truncated>: a list that fails, or stops before its end
# line; sets the cause the run has to name.
broken_selection() {
    fake_selection
    answer_some
    if [ "$1" = error ]; then
        echo 'fake cause' > "$work/selection-error"
        cause='fake cause'
    else
        sed '$d' "$work/selection" > "$work/selection.cut"
        mv "$work/selection.cut" "$work/selection"
        cause="$malformed"
    fi
}

case_A6() {
    broken_selection "$1"
    # whole_run asserts the exact steps of --merge.
    whole_run --affected
    fell_back "$cause"
}

case_A7() {
    broken_selection "$1"
    recording_unit_tests
    # case_N1 asserts the exact steps of --rerun.
    case_N1
    fell_back "$cause"
    want "a filter was passed" lacks '--filter' "$work/unit-args"
}

case_A8() {
    broken_selection "$1"
    recording_unit_tests
    if passed_run --quick; then
        want "not exactly the --quick steps" quick_steps
        fell_back "$cause"
        want "a filter was passed" lacks '--filter' "$work/unit-args"
    fi
    finish
}

unlike() { ! cmp -s "$1" "$2"; }

# completeness_is <status> <answer>: what the function of checks.sh that judges
# an answer of affected-checks.py returns for this one: 0 whole, 1 refused.
completeness_is() {
    judged=0
    (
        selection="$2"
        eval "$(sed -n '/^selection_is_complete() {$/,/^}$/p' "$wt/scripts/checks.sh")"
        selection_is_complete
    ) || judged=$?
    [ "$judged" = "$1" ]
}

# Each answer differs from a complete one in one way. One runs --rerun, for what
# a refused answer leads to; every one goes to the function that refuses it.
case_A9() {
    fake_selection
    recording_unit_tests
    answer_some
    good="$work/good"
    mv "$work/selection" "$good"
    want "the complete answer is refused" completeness_is 0 "$good"
    tab="$(printf '\t')"
    for flaw in header count fields kind verb reason trailing unit-name no-units twice; do
        case_name="A9 a selection with a flaw ($flaw)"
        case "$flaw" in
          header) sed '1s/1$/2/' "$good" ;;
          count) sed '$s/11$/12/' "$good" ;;
          fields) sed "2s/\$/${tab}more/" "$good" ;;
          kind) sed '2s/^unit/units/' "$good" ;;
          verb) sed "2s/${tab}run${tab}/${tab}maybe${tab}/" "$good" ;;
          reason) sed '2s/changed$//' "$good" ;;
          trailing) cat "$good"; echo ;;
          unit-name) sed '2s/SimulationCoreTests/Simulation.*/' "$good" ;;
          no-units) printf 'affected-checks 1\nend\t0\n' ;;
          twice) sed '4s/GamePersistenceTests/SimulationCoreTests/' "$good" ;;
        esac > "$work/selection"
        want "the answer is not flawed" unlike "$good" "$work/selection"
        want "the answer is not refused" completeness_is 1 "$work/selection"
    done
    case_name="A9 a selection with a flaw (count)"
    sed '$s/11$/12/' "$good" > "$work/selection"
    if passed_run --rerun; then
        fell_back "$malformed"
        want "a filter was passed" lacks '--filter' "$work/unit-args"
    fi
    finish
}

# stale_lists: lists of an earlier run that leave out the hosted tests.
stale_lists() {
    fake_selection
    answer_some
    mkdir -p "$logs"
    cp "$work/selection" "$logs/selection.tsv"
    printf 'hosted tests macOS Release (all AppleHostTests)\tstale\n' > "$logs/left-out.tsv"
}

# --merge asks for no selection and reads no list of an earlier run.
case_L1_merge() {
    stale_lists
    whole_run --merge
    want "the selection was asked for" never_asked
    want "a selection line was printed" lacks '^--- selection:' "$work/out"
    want "a stale list is still there" [ ! -e "$logs/left-out.tsv" ]
    want "a stale selection is still there" [ ! -e "$logs/selection.tsv" ]
}

case_L1_full() {
    fake_selection
    answer_some
    whole_run --full
    want "--full asked for a selection" never_asked
}

case_A10() {
    stale_lists
    whole_run --affected NOIRPX_AFFECTED_CHECKS=0
    want "the selection was asked for" never_asked
    want "not said to be off" \
        has '--- selection: off (NOIRPX_AFFECTED_CHECKS=0); everything runs ---' "$work/out"
    want "a stale selection is still there" [ ! -e "$logs/selection.tsv" ]
}

case_A11() {
    fake_selection
    answer_some
    if passed_run --ios; then
        want "--ios asked for a selection" never_asked
    fi
    finish
}

# A case's subshell ends here on every path. It ignores SIGINT, as every
# background job of a script does; stop_all stops it with SIGTERM. A signal
# handler passes its exit status.
case_exit() {
    status="${1:-$?}"
    set +e
    trap '' TERM HUP
    : > "$work/stop"
    # A start just forked may not have written pgid yet: wait up to 10 s.
    if [ -n "$starter" ] && [ ! -s "$work/rc" ]; then
        tries=0
        while [ ! -s "$work/pgid" ] && [ ! -s "$work/rc" ] && [ "$tries" -lt 100 ]; do
            sleep 0.1
            tries=$((tries + 1))
        done
    fi
    kill_recorded
    wait
    rm -f "$work/pids" "$work/pgid"
    # bash 3.2 gives this trap status 0 when set -u ends a subshell.
    [ -e "$work/case-done" ] || [ "$status" -ne 0 ] || status=1
    echo "$status" > "$work/exit-status"
    : > "$work/cleaned"
}

# A case's signal handler, for the reasons stop_on gives.
case_stop() {
    trap '' TERM HUP
    trap - EXIT
    [ "$(exec sh -c 'echo $PPID')" != "$case_pid" ] || case_exit "$1"
    exit "$1"
}

# run_case <directory> <case name> <command...>: one case, in its own directory.
run_case() {
    work="$1"; case_name="$2"; shift 2
    wt="$work/work tree"
    logs="$wt/.build/checks-logs"
    failures="$work/failures"
    starter=""
    case_pid="$(exec sh -c 'echo $PPID')"
    trap case_exit EXIT
    trap 'case_stop 143' TERM
    trap 'case_stop 129' HUP
    : > "$work/started"
    [ ! -e "$top/stopping" ] || exit 143
    begin
    # Called plainly, never in if, || or &&, so that set -e stays in force.
    "$@"
    : > "$work/case-done"
}

# chosen <case name>: whether this run includes the case.
chosen() { [ -z "$only" ] || [ "${1%% *}" = "$only" ]; }

# spawn <NN> <case name> <command...>: run a case in the background in directory
# NN, its place in the report, with its output in the log there.
spawn() {
    chosen "$2" || return 0
    nn="$1"; name="$2"; shift 2
    mkdir "$top/$nn"
    printf '%s\n' "$name" > "$top/$nn/name"
    ( run_case "$top/$nn" "$name" "$@" ) > "$top/$nn/log" 2>&1 &
    case_pids="$case_pids $!:$nn"
}

# spawn_and_wait <spawn's arguments>: run a case to its end. The report, not
# this status, says how it went.
spawn_and_wait() {
    chosen "$2" || return 0
    spawn "$@"
    wait "$!" || :
}

case_name="the cases"
# The cases that mostly wait run at once.
spawn 01 "T2 a hung xcodebuild is stopped at the limit" case_T2
spawn 02 "T3 a hung swift test list is stopped at the limit" case_T3
spawn 03 "R1 a hung hosted-tests Release build is stopped at the limit" case_R1
spawn 04 "R2 a hung headless smoke app build is stopped at the limit" case_R2
spawn 05 "C1 a hung invalidate clean is stopped at the limit" case_C1
spawn 11 "I time queued for a build slot does not count" case_I
spawn 16 "M3 a stalled reader loses no output" case_M3
# The others run one after another beside them.
spawn_and_wait 06 "C2 the ios-simulator clean runs under the limit" case_C2
spawn_and_wait 07 "S1 SIGTERM of the process group" stop_case TERM -
spawn_and_wait 08 "S2 SIGINT of the process group" stop_case INT -
spawn_and_wait 09 "S3 SIGTERM of checks.sh alone" stop_case TERM ""
spawn_and_wait 10 "S4 SIGHUP of the process group" stop_case HUP -
spawn_and_wait 12 "P1 an in-time swift test list" case_P1
spawn_and_wait 13 "P2 an in-time failing build" case_P2
spawn_and_wait 48 "P3 --quick with the warning gate builds no iOS app" case_P3
spawn_and_wait 14 "M1 a grown baseline leaves no marker" case_M1
spawn_and_wait 15 "M2 a malformed baseline leaves no marker" case_M2
spawn_and_wait 17 "M4 a warning the branch baselined marks" case_M4
spawn_and_wait 18 "W1 a run takes one heavy slot before its first step" case_W1
spawn_and_wait 19 "W2 an unknown mode takes no slot" case_W2
spawn_and_wait 20 "W3 with no variable the installed wrapper under HOME is used" case_W3
spawn_and_wait 21 "W4 an empty variable turns the slot off" case_W4
spawn_and_wait 22 "Q1 quick skips two self-tests with scripts unchanged" quick_case skipped
spawn_and_wait 23 "Q2 quick runs them after a committed script change" quick_case ran commit_script_change
spawn_and_wait 24 "Q3 quick runs them after an uncommitted script change" quick_case ran edit_script
spawn_and_wait 25 "Q4 quick runs them with an untracked file in scripts" quick_case ran add_script
spawn_and_wait 26 "Q5 quick runs them when main cannot be found" quick_case ran drop_main
spawn_and_wait 27 "N1 --rerun runs its steps and no others" case_N1
spawn_and_wait 28 "N2 --scripts runs the self-tests with no build and no slot" case_N2
spawn_and_wait 29 "N3 --scripts builds for a changed showcase script, in a slot" case_N3
spawn_and_wait 30 "N4 --scripts has every self-test of --full" case_N4
spawn_and_wait 40 "N5 --tsan-build builds what --tsan of the replay gate tests" case_N5
spawn_and_wait 65 "N6 --rerun fails on a wrong anchor count" case_N6
spawn_and_wait 31 "L1 --full runs its steps and no others" case_L1_full
spawn_and_wait 41 "L1 --merge runs them without the iOS build and the ThreadSanitizer replay" case_L1_merge
spawn_and_wait 32 "L2 a failing lane stops the others" case_L2
spawn_and_wait 33 "L3 SIGTERM of checks.sh alone stops the lanes" signalled_lanes TERM "" 143
spawn_and_wait 34 "L3 SIGINT of checks.sh alone stops the lanes" signalled_scripts_lanes INT "" 130
spawn_and_wait 35 "L3 SIGHUP of checks.sh alone stops the lanes" signalled_scripts_lanes HUP "" 129
spawn_and_wait 36 "L3 SIGTERM of the process group stops the lanes" signalled_lanes TERM - 143
spawn_and_wait 37 "L4 a lane that ignores SIGTERM is killed after the grace" case_L4
spawn_and_wait 38 "L5 a lane killed alone fails the run and leaves nothing" case_L5
spawn_and_wait 39 "L6 a wrong grace is refused before the slot" case_L6
spawn_and_wait 42 "L3 SIGTERM of the process group stops the --scripts lanes" signalled_scripts_lanes TERM - 143
spawn_and_wait 43 "L7 a child started after the last record does not survive SIGTERM of the group" case_L7
spawn_and_wait 44 "L8 a process started during the stop does not survive it" case_L8
spawn_and_wait 45 "L9 a ps that always fails is reported and the lanes end" case_L9
spawn_and_wait 46 "L10 a lane that failed before its first step is named" case_L10
spawn_and_wait 47 "L11 SIGKILL of the group during the stop leaves nothing" case_L11
spawn_and_wait 49 "A1 --affected leaves out what the selection names, and says why" case_A1
spawn_and_wait 50 "A2 --affected with no unit target left in skips the unit step" case_A2
spawn_and_wait 51 "A3 --rerun leaves out unit targets" case_A3
spawn_and_wait 52 "A4 --quick leaves out unit targets and self-tests" case_A4
spawn_and_wait 53 "A5 --quick with no unit target left in skips the unit step" case_A5
spawn_and_wait 54 "A6 --affected runs everything when the selection fails" case_A6 error
spawn_and_wait 55 "A6 --affected runs everything when the selection is truncated" case_A6 truncated
spawn_and_wait 56 "A7 --rerun runs everything when the selection fails" case_A7 error
spawn_and_wait 57 "A7 --rerun runs everything when the selection is truncated" case_A7 truncated
spawn_and_wait 58 "A8 --quick runs everything when the selection fails" case_A8 error
spawn_and_wait 59 "A8 --quick runs everything when the selection is truncated" case_A8 truncated
spawn_and_wait 60 "A9 a malformed selection leaves nothing out" case_A9
spawn_and_wait 61 "A10 NOIRPX_AFFECTED_CHECKS=0 leaves nothing out" case_A10
spawn_and_wait 62 "A11 --ios never asks for a selection" case_A11
wait
case_pids=""

case_name=report
for dir in "$top"/[0-9][0-9]; do
    [ ! -s "$dir/log" ] || cat "$dir/log" >&2
    [ ! -f "$dir/failures" ] || cat "$dir/failures" >> "$top/failures"
    if [ ! -e "$dir/case-done" ]; then
        status="$(cat "$dir/exit-status" 2>/dev/null || echo unknown)"
        echo "$(cat "$dir/name"): aborted before its end (exit status $status)" |
            tee -a "$top/failures" >&2
    fi
done

pace_max=1
for file in "$top"/*/pace; do
    [ ! -f "$file" ] || [ "$(cat "$file")" -le "$pace_max" ] || pace_max="$(cat "$file")"
done
echo "test-checks-build-gate: slowdown factor $pace_max (cap $pace_cap, $pace_cap_60 for 60 s waits, chosen after a saturated run in which 29 was too low; unit $pace_unit_ms ms, uncalibrated)"

reported=1
if [ -s "$top/failures" ]; then
    echo "test-checks-build-gate: FAIL" >&2
    cat "$top/failures" >&2
    exit 1
fi
if [ -n "$only" ]; then
    echo "test-checks-build-gate: subset $only passed; the other cases did not run"
else
    echo "test-checks-build-gate: PASS"
fi
