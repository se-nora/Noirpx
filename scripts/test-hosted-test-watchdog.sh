#!/bin/sh
# Self-test for scripts/hosted-test-watchdog.py: drives it with a fake
# xcodebuild and checks that it passes a run through byte for byte with its
# exit code (also when its stdout is closed early), lets a test start late
# but within the bound or after longer than it in a build slot queue, and stops a run whose test host never connects with
# exit 124 and the named message, leaving no process behind (the fake's
# child, grandchild and detached fake test host included); a SIGTERM of the
# watchdog cleans up the same way. A fake test host that dirties more memory
# than --memory-limit-mb, before or after its first test started, is stopped
# with exit 125, one under the limit passes through with the command's own
# code, and a run whose host cannot be measured gets one warning and is left
# alone. kill_trees, which scripts/build-limit.py loads, kills a grandchild in
# its own process group when each process-table read takes 6 s, and when a
# later read never ends it returns within about KILL_TREES_SECONDS with the stopped
# tree and the root's process group killed. It kills that grandchild also when ps
# never answers or is missing, and says when no reader of the process table works.
# The host probes (ps, stat, id) return
# within their timeouts with their timeout reading, and leave nothing alive, when
# a probe's child holds the output pipe. It also checks that every hosted
# `xcodebuild test` in scripts/checks.sh runs under the watchdog.
# For --memory-report it feeds test lines through the line scanner with stubbed
# probes, and runs a fake test host that grows during one test of more than
# 800, is killed mid-test (also without the option), passes the ceiling or is
# running at a SIGTERM, and a table that cannot be written; the wiring check
# also requires the option in scripts/checks.sh.
# For the post-mortem of that option it runs a fake host killed during the last
# test or before a later one that a new host finishes, checks that a finished
# run, a run without the option and a never-connecting one print no block and
# that an unreadable --jetsam-dir is reported, and feeds the line scanner more
# cases.
#
# usage: scripts/test-hosted-test-watchdog.sh
set -eu

here="$(cd "$(dirname "$0")" && pwd)"
helper="$here/hosted-test-watchdog.py"
work="$(mktemp -d "${TMPDIR:-/tmp}/hosted-test-watchdog-selftest.XXXXXX")"
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/bin" "$work/Fake.app/Contents/MacOS" "$work/dd"
host="$work/Fake.app/Contents/MacOS/Noirpx"
ln -s /bin/sleep "$work/bin/sleeper"
ln -s /bin/sleep "$host"

printf 'Command line invocation:\n    xcodebuild test-without-building\n\377 raw byte\n' > "$work/out-a"
printf "Test Case '-[F.T testA]' started.\nwarning: on stderr\n" > "$work/err-expected"
printf "Test Case '-[F.T testA]' passed (0.001 seconds).\n** TEST SUCCEEDED **" > "$work/out-b"
cat "$work/out-a" "$work/out-b" > "$work/out-expected"

# detach.py PID_FILE PROGRAM ARGV0 [ARGS...]: starts PROGRAM with that argv[0]
# outside the command's process group and tree, as testmanagerd starts the
# real test host, and writes its pid to PID_FILE.
cat > "$work/detach.py" <<'EOF'
import os, sys
pid_file, program, argv = sys.argv[1], sys.argv[2], sys.argv[3:]
first = os.fork()
if first == 0:
    os.setsid()
    if os.fork() == 0:
        null = os.open(os.devnull, os.O_RDWR)
        for fd in (0, 1, 2):
            os.dup2(null, fd)
        with open(pid_file + ".tmp", "w") as out:
            out.write(str(os.getpid()))
        os.rename(pid_file + ".tmp", pid_file)
        os.execv(program, argv)
    os._exit(0)
os.waitpid(first, 0)
EOF

# Every process the fake starts names the work directory in its command line.
cat > "$work/bin/xcodebuild" <<'EOF'
#!/bin/sh
work="$FAKE_WORK"
# For the memory report cases (profile-*). Every wait gives up after 60 s.
give_up() {  # give_up <attempts so far> <what was awaited>
    [ "$1" -lt 600 ] || { echo "fake: gave up waiting for $2" >&2; exit 99; }
    sleep 0.1
}
wait_file() {
    n=0
    until [ -f "$1" ]; do give_up "$n" "$1"; n=$((n + 1)); done
}
listings() {  # the memory monitor's process listings so far (FAKE_PS=log)
    awk 'END { print NR }' "$work/ps-log" 2> /dev/null || echo 0
}
# Starts a perl fake host, which dirties 300 MB once $work/grow exists, and
# returns when the watchdog has listed and measured it. Of the three new ps-log
# entries awaited, each a listing ps finished, the second is the first certainly
# to contain the host. An entry does not mean check() has published that
# listing: the third one proves the second was published.
start_host() {
    python3 "$work/detach.py" "$work/host.pid" /usr/bin/perl "$work/Fake.app/Contents/MacOS/Noirpx" \
        -e 'alarm 180; my $w = $ARGV[0]; open(my $r, ">", "$w/host-ready") or die; close $r; select(undef, undef, undef, 0.1) until -e "$w/grow"; my @held; push @held, chr(65 + $_ % 26) x 1048576 for 1 .. 300; open(my $g, ">", "$w/grown") or die; close $g; sleep 180' \
        "$work"
    wait_file "$work/host-ready"
    target=$(($(listings) + 3))
    n=0
    until [ "$(listings)" -ge "$target" ]; do give_up "$n" "a process listing"; n=$((n + 1)); done
}
# kill -9 the fake host and return once it is gone.
kill_host() {
    victim="$(cat "$work/host.pid")"
    kill -9 "$victim"
    n=0
    while kill -0 "$victim" 2> /dev/null; do give_up "$n" "the host to die"; n=$((n + 1)); done
}
# Returns when the watchdog has scanned every line printed so far: it scans one
# read before it copies the next, so the second marker proves the first.
markers=0
sync_scan() {
    markers=$((markers + 1))
    for mark in a b; do
        echo "fake: marker $markers$mark"
        n=0
        until grep -qxF "fake: marker $markers$mark" "$work/stdout-$FAKE_MODE"; do
            give_up "$n" "marker $markers$mark"; n=$((n + 1))
        done
    done
}
case "$FAKE_MODE" in
  profile-suite)
    start_host
    i=0
    while [ "$i" -lt 850 ]; do
        echo "Test Case '-[F.T test$i]' started."
        echo "Test Case '-[F.T test$i]' passed (0.001 seconds)."
        i=$((i + 1))
    done
    sync_scan
    echo "Test Case '-[F.T testQuiet]' started."
    echo "Test Case '-[F.T testQuiet]' passed (0.001 seconds)."
    sync_scan
    echo "Test Case '-[F.T testGrow]' started."
    sync_scan
    : > "$work/grow"
    wait_file "$work/grown"
    echo "Test Case '-[F.T testGrow]' passed (1.000 seconds)."
    sync_scan
    kill "$(cat "$work/host.pid")"
    ;;
  profile-killed)
    start_host
    echo "Test Case '-[F.T testKilled]' started."
    sync_scan
    kill -9 "$(cat "$work/host.pid")"
    exit 65
    ;;
  profile-over)
    start_host
    echo "Test Case '-[F.T testLeak]' started."
    sync_scan
    : > "$work/grow"
    wait_file "$work/grown"
    "$work/bin/sleeper" 90
    ;;
  profile-signal)
    start_host
    echo "Test Case '-[F.T testSignal]' started."
    sync_scan
    : > "$work/signal-ready"
    "$work/bin/sleeper" 60
    ;;
  post-mortem-killed)
    start_host
    echo "Test Case '-[F.T testKilled]' started."
    sync_scan
    kill_host
    [ ! -d "$work/jetsam" ] || : > "$work/jetsam/JetsamEvent-2026-12-13-031209.ips"
    exit 65
    ;;
  post-mortem-relaunched)
    start_host
    echo "Test Case '-[F.T testKilled]' started."
    sync_scan
    kill_host
    rm -f "$work/host-ready"
    start_host
    echo "Test Case '-[F.T testLater]' started."
    echo "Test Case '-[F.T testLater]' passed (0.001 seconds)."
    sync_scan
    kill_host
    kill -9 $$
    ;;
  post-mortem-finished)
    echo "Test Case '-[F.T testA]' started."
    echo "Test Case '-[F.T testA]' failed (0.001 seconds)."
    exit 65
    ;;
  pass)
    cat "$work/out-a"; cat "$work/err-expected" >&2; cat "$work/out-b"
    ;;
  chatty-pass)
    echo "Test Case '-[F.T testA]' started."
    i=0
    while [ "$i" -lt 5000 ]; do
        echo "chatty line $i of the passing fake test run"; i=$((i + 1))
    done
    ;;
  fail-after-start)
    echo "Test Case '-[F.T testA]' started."
    exit 65
    ;;
  late)
    sleep 2
    echo "Test Suite 'Selected tests' started at 2026-12-08 10:00:00.000."
    sleep 4
    ;;
  queued|queued-then-silent)
    # Queued for longer than the bound: the slot shim's touches of the mark.
    i=0
    while [ "$i" -lt 7 ]; do
        [ -z "${NOIRPX_SLOT_WAIT_MARK:-}" ] || : > "$NOIRPX_SLOT_WAIT_MARK"
        sleep 1; i=$((i + 1))
    done
    [ "$FAKE_MODE" = queued ] || exec "$work/bin/sleeper" 3600
    echo "Test Case '-[F.T testA]' started."
    ;;
  never|never-ps-fails|never-ps-slow)
    trap '' INT TERM
    mkdir -p "$work/dd/Logs/Test/Test-Fake.xcresult"
    echo "fake: waiting for the test runner"
    "$work/bin/sleeper" 3600 &
    sh -c '"$0" 3600 & wait' "$work/bin/sleeper" &
    host="$work/Fake.app/Contents/MacOS/Noirpx"
    python3 "$work/detach.py" "$work/host.pid" "$host" "$host" 3600
    wait
    ;;
  memory-over|memory-before-test|memory-under)
    # The fake host is perl under the host's path as argv[0]; it writes one
    # distinct megabyte at a time, so every page is dirty. It exits on its own
    # after 60 s, so a failing case leaves nothing holding memory.
    [ "$FAKE_MODE" = memory-before-test ] || echo "Test Case '-[F.T testLeak]' started."
    megabytes=100
    [ "$FAKE_MODE" = memory-under ] || megabytes=300
    python3 "$work/detach.py" "$work/host.pid" /usr/bin/perl "$work/Fake.app/Contents/MacOS/Noirpx" \
        -e 'my @held; push @held, chr(65 + $_ % 26) x 1048576 for 1 .. $ARGV[0]; sleep 60' "$megabytes"
    if [ "$FAKE_MODE" != memory-under ]; then
        echo "fake: app log line"
        "$work/bin/sleeper" 30
        exit 0
    fi
    "$work/bin/sleeper" 7
    kill "$(cat "$work/host.pid")"
    exit 7
    ;;
  unwatched)
    # A test runs, but no process matches the host path.
    echo "Test Case '-[F.T testA]' started."
    "$work/bin/sleeper" 12
    ;;
esac
EOF
chmod +x "$work/bin/xcodebuild"

run() {  # run <mode> [watchdog args]...; the watchdog replaces the subshell
    mode="$1"; shift
    exec env FAKE_MODE="$mode" FAKE_WORK="$work" PATH="$work/bin:$PATH" python3 "$helper" \
        --host-executable "$host" --report "$work/report-$mode" "$@" \
        -- xcodebuild -derivedDataPath "$work/dd" test-without-building
}

no_survivors() {
    sleep 1
    if pgrep -fl "$work"; then
        echo "FAIL $1: processes survived"; pkill -9 -f "$work"; exit 1
    fi
}

no_post_mortem() {  # no_post_mortem <case>
    if grep -q '^hosted post-mortem:' "$work/stderr-$1"; then
        fail "$1" "a post-mortem block"
    fi
}

fail() {  # fail <case> <reason>; prints the case's output files
    echo "FAIL $1: $2"
    for file in "$work/stdout-$1" "$work/stderr-$1" "$work/report-$1"; do
        [ -f "$file" ] && { echo "--- $file"; cat "$file"; echo; }
    done
    exit 1
}

expect_rc() {  # expect_rc <case> <exit code> [watchdog args]...
    name="$1"; want="$2"; shift 2
    rc=0
    (run "$name" "$@") > "$work/stdout-$name" 2> "$work/stderr-$name" || rc=$?
    [ "$rc" = "$want" ] || fail "$name" "exit $rc, expected $want"
    if grep -q "never connected" "$work/stdout-$name" "$work/stderr-$name"; then
        [ "$want" = 124 ] || fail "$name" "unexpected never-connected message"
    fi
}

# Joins backslash continuations and checks that every statement running
# `xcodebuild test` (or test-without-building) is wrapped by the watchdog and
# that a wrapped one runs test-without-building, so the bound never covers a
# build. Returns 1 and prints the statement when not.
check_wiring() {
    statements="$(grep -v '^[[:space:]]*#' "$1" | sed -e ':a' -e '/\\$/N' -e 's/\\\n/ /' -e 'ta')"
    hosted=0
    while IFS= read -r statement; do
        case "$statement" in *xcodebuild*) ;; *) continue ;; esac
        printf '%s\n' "$statement" \
            | grep -Eq '(^|[[:space:]])(test|test-without-building)([[:space:]]|$)' || continue
        hosted=1
        if ! printf '%s\n' "$statement" | grep -q 'hosted-test-watchdog.py --host-executable'; then
            echo "not under the watchdog: $statement"; return 1
        fi
        if printf '%s\n' "$statement" | grep -Eq '(^|[[:space:]])test([[:space:]]|$)' \
            || ! printf '%s\n' "$statement" | grep -Eq '(^|[[:space:]])test-without-building([[:space:]]|$)'; then
            echo "watchdog run is not test-without-building: $statement"; return 1
        fi
        if ! printf '%s\n' "$statement" | grep -qF -- '--memory-report "$LOGS/hosted-memory.tsv"'; then
            echo "watchdog run writes no memory report: $statement"; return 1
        fi
    done <<EOF
$statements
EOF
    [ "$hosted" = 1 ] || { echo "no hosted xcodebuild test statement in $1"; return 1; }
}

rc=0
python3 "$helper" -- xcodebuild > /dev/null 2> "$work/stderr-usage" || rc=$?
[ "$rc" = 2 ] || fail usage "exit $rc, expected 2"
grep -q "usage:" "$work/stderr-usage" || fail usage "no usage text"
rc=0
python3 "$helper" --host-executable "$host" --memory-limit-mb 0 -- xcodebuild > /dev/null \
    2> "$work/stderr-usage" || rc=$?
[ "$rc" = 2 ] || fail usage "--memory-limit-mb 0: exit $rc, expected 2"
grep -q -- "--memory-limit-mb must be at least 1" "$work/stderr-usage" || fail usage "no limit message"
echo "ok   usage"

expect_rc pass 0 --first-test-bound 4
cmp -s "$work/stdout-pass" "$work/out-expected" || fail pass "stdout differs from the fake's"
cmp -s "$work/stderr-pass" "$work/err-expected" || fail pass "stderr differs from the fake's"
grep -q '^outcome=passed-through$' "$work/report-pass" || fail pass "report outcome"
echo "ok   pass"

{ (run chatty-pass --first-test-bound 4) 2> "$work/stderr-closed-stdout"; echo $? > "$work/rc-closed"; } \
    | head -c 1 > /dev/null
[ "$(cat "$work/rc-closed")" = 0 ] || fail closed-stdout "exit $(cat "$work/rc-closed"), expected 0"
grep -q '^outcome=passed-through$' "$work/report-chatty-pass" || fail closed-stdout "report outcome"
grep -Eq '^first_test_seconds=[0-9]+\.[0-9]+$' "$work/report-chatty-pass" \
    || fail closed-stdout "no first test time in the report"
if grep -q "never connected" "$work/stderr-closed-stdout"; then
    fail closed-stdout "unexpected never-connected message"
fi
echo "ok   closed-stdout"

expect_rc fail-after-start 65 --first-test-bound 4
echo "ok   fail-after-start"

expect_rc late 0 --first-test-bound 4
awk -F= '$1 == "first_test_seconds" { found = 1; if (!($2 + 0 >= 2)) exit 1 } END { exit !found }' \
    "$work/report-late" || fail late "first test reported before 2 s"
echo "ok   late"

expect_rc queued 0 --first-test-bound 4
grep -q '^outcome=passed-through$' "$work/report-queued" || fail queued "report outcome"
echo "ok   queued"

expect_rc queued-then-silent 124 --first-test-bound 4 --grace 1
no_survivors queued-then-silent
echo "ok   queued-then-silent"

bound=4
grace=1
kill_wait="$(python3 -c 'import importlib.util as u, sys
spec = u.spec_from_file_location("watchdog", sys.argv[1]); module = u.module_from_spec(spec)
spec.loader.exec_module(module); print(module.KILL_WAIT_SECONDS)' "$helper")"
upper=$((bound + grace + kill_wait + 3))
started="$(date +%s)"
expect_rc never 124 --first-test-bound "$bound" --grace "$grace"
elapsed=$(($(date +%s) - started))
[ "$elapsed" -ge "$bound" ] && [ "$elapsed" -le "$upper" ] \
    || fail never "took ${elapsed}s, expected ${bound}s to ${upper}s"
[ -f "$work/host.pid" ] || fail never "the fake test host never started"
host_pid="$(cat "$work/host.pid")"
for pattern in "^error: test host never connected: no test started within ${bound}s \(elapsed [0-9]+s\)" \
    "^  last output: fake: waiting for the test runner$" \
    "^  host: pid $host_pid " \
    "^  session: console user [^,]+, watchdog user " \
    "^  result bundle: .*/dd/Logs/Test/Test-Fake.xcresult$" \
    "^  likely cause \(not proven\): a modal macOS privacy \(TCC\) prompt"; do
    grep -Eq "$pattern" "$work/stderr-never" || fail never "no match for '$pattern'"
done
grep -q "^host=pid $host_pid " "$work/report-never" || fail never "report has no host pid"
grep -q '^outcome=never-connected$' "$work/report-never" || fail never "report outcome"
no_survivors never
echo "ok   never"

# A fake `ps` first on PATH: FAKE_PS=fail makes every call fail, FAKE_PS=hang-twice
# makes the first two host lookups with `stat=` hang; everything else is the
# real ps.
cat > "$work/bin/ps" <<'EOF'
#!/bin/sh
case "${FAKE_PS:-}" in
  fail)
    echo "fake ps: failing" >&2; exit 1
    ;;
  hang-twice)
    # Only the lookups asking for the process state: the evidence probe and
    # the kill path, not the memory monitor's.
    case "$*" in
      *stat=*)
        n="$(cat "$FAKE_WORK/ps-count" 2>/dev/null || echo 0)"; n=$((n + 1))
        echo "$n" > "$FAKE_WORK/ps-count"
        [ "$n" -le 2 ] && exec sleep 30
        ;;
    esac
    ;;
  log)
    # One line per listing of the memory monitor, and of no other probe,
    # written once the real ps has succeeded: one killed on a timeout adds none.
    case "$*" in
      *pid=,uid=,args=*)
        /bin/ps "$@" || exit
        echo listing >> "$FAKE_WORK/ps-log"
        exit 0
        ;;
    esac
    ;;
esac
exec /bin/ps "$@"
EOF
chmod +x "$work/bin/ps"

# Every ps call fails: the process group fallback still stops xcodebuild and
# its children; the detached fake host is in another session, so the message
# must say it was not checked, and the test stops it by its pid.
rm -f "$work/host.pid"
FAKE_PS=fail; export FAKE_PS
expect_rc never-ps-fails 124 --first-test-bound 3 --grace 1
unset FAKE_PS
[ -f "$work/host.pid" ] || fail never-ps-fails "the fake test host never started"
host_pid="$(cat "$work/host.pid")"
kill -9 "$host_pid" 2> /dev/null || true
for pattern in "^error: test host never connected: no test started within 3s" \
    "^  host: unavailable \(" \
    "^  survivors: host not checked \(ps failed: " \
    "^  likely cause \(not proven\)"; do
    grep -Eq "$pattern" "$work/stderr-never-ps-fails" || fail never-ps-fails "no match for '$pattern'"
done
sleep 1
if pgrep -fl "$work/bin/sleeper"; then
    echo "FAIL never-ps-fails: the xcodebuild tree survived"; pkill -9 -f "$work"; exit 1
fi
no_survivors never-ps-fails
echo "ok   never-ps-fails"

# The first two host probes time out (2 s): the evidence line says so, the kill
# path retries with the longer timeout, and the host is found and killed.
rm -f "$work/host.pid" "$work/ps-count"
FAKE_PS=hang-twice; export FAKE_PS
expect_rc never-ps-slow 124 --first-test-bound 3 --grace 1
unset FAKE_PS
[ -f "$work/host.pid" ] || fail never-ps-slow "the fake test host never started"
[ "$(cat "$work/ps-count" 2> /dev/null || echo 0)" = 3 ] \
    || fail never-ps-slow "expected 3 host lookups (probe, 2 s attempt, 5 s retry), saw $(cat "$work/ps-count" 2> /dev/null || echo 0)"
for pattern in "^  host: unavailable \(ps timed out after 2s\)$" "^error: test host never connected"; do
    grep -Eq "$pattern" "$work/stderr-never-ps-slow" || fail never-ps-slow "no match for '$pattern'"
done
if grep -q "host not checked\|survivors:" "$work/stderr-never-ps-slow"; then
    fail never-ps-slow "the retry should have checked the host"
fi
no_survivors never-ps-slow
echo "ok   never-ps-slow"

# kill_trees, which scripts/build-limit.py loads, against a process table that
# is slow or unreadable. Each shim delays only the table read
# (`ps -axo pid=,ppid=,pgid=`) and is the real ps otherwise; $work/bin/ps stays
# untouched.
mkdir -p "$work/ps-slow" "$work/ps-slow-then-stuck" "$work/ps-stuck" "$work/empty-dir"
cat > "$work/ps-slow/ps" <<'EOF'
#!/bin/sh
if [ "$*" = "-axo pid=,ppid=,pgid=" ]; then
    echo $$ >> "$FAKE_WORK/ps-slow-calls"
    "$FAKE_WORK/bin/sleeper" 6
fi
exec /bin/ps "$@"
EOF
# The first read takes 6 s and answers; every later one never does, and leaves
# a child holding the output pipe open.
cat > "$work/ps-slow-then-stuck/ps" <<'EOF'
#!/bin/sh
if [ "$*" = "-axo pid=,ppid=,pgid=" ]; then
    echo $$ >> "$FAKE_WORK/ps-slow-then-stuck-calls"
    if [ $(wc -l < "$FAKE_WORK/ps-slow-then-stuck-calls") -eq 1 ]; then
        "$FAKE_WORK/bin/sleeper" 6
    else
        "$FAKE_WORK/bin/sleeper" 3600 &
        exec "$FAKE_WORK/bin/sleeper" 3600
    fi
fi
exec /bin/ps "$@"
EOF
cat > "$work/ps-stuck/ps" <<'EOF'
#!/bin/sh
if [ "$*" = "-axo pid=,ppid=,pgid=" ]; then
    exec "$FAKE_WORK/bin/sleeper" 3600
fi
exec /bin/ps "$@"
EOF
chmod +x "$work/ps-slow/ps" "$work/ps-slow-then-stuck/ps" "$work/ps-stuck/ps"

# kill-trees-case.py CASE WATCHDOG WORK: builds a root (own session), its child
# (the root's group) and a grandchild in a group of its own, all running the
# work directory's sleeper, calls kill_trees({root}) and checks the outcome.
cat > "$work/kill-trees-case.py" <<'EOF'
import importlib.util, os, select, signal, sys, time

sys.dont_write_bytecode = True
case, helper, work = sys.argv[1:4]
spec = importlib.util.spec_from_file_location("hosted_test_watchdog", helper)
watchdog = importlib.util.module_from_spec(spec)
spec.loader.exec_module(watchdog)
sleeper = os.path.join(work, "bin", "sleeper")

read_end, write_end = os.pipe()
root = os.fork()
if root == 0:
    try:
        os.close(read_end)
        os.setsid()
        if os.fork() == 0:
            if os.fork() == 0:
                os.setpgid(0, 0)
                os.write(write_end, b"grandchild %d\n" % os.getpid())
                os.execv(sleeper, [sleeper, "3600"])
            os.write(write_end, b"child %d\n" % os.getpid())
            os.execv(sleeper, [sleeper, "3600"])
        os.execv(sleeper, [sleeper, "3600"])
    finally:
        os._exit(1)
os.close(write_end)
pids = {}
try:
    data = b""
    give_up = time.monotonic() + 10
    while True:
        left = give_up - time.monotonic()
        if left <= 0 or not select.select([read_end], [], [], left)[0]:
            raise SystemExit("tree did not start")
        chunk = os.read(read_end, 4096)
        if not chunk:
            break
        data += chunk
    for line in data.decode().splitlines():
        name, pid = line.split()
        pids[name] = int(pid)
    child, grandchild = pids.get("child"), pids.get("grandchild")
    if child is None or grandchild is None:
        raise SystemExit("tree did not start")
    if os.getpgid(child) != root or os.getpgid(grandchild) != grandchild:
        raise SystemExit("tree not as intended")

    def gone(pid):
        for _ in range(50):
            try:
                os.kill(pid, 0)
            except ProcessLookupError:
                return True
            time.sleep(0.1)
        return False

    def group_gone(group):
        # macOS answers EPERM while a group holds only zombies: dead, but not
        # gone until reaped, ours here and an orphan's by launchd, so keep polling.
        for _ in range(50):
            try:
                os.waitpid(-group, os.WNOHANG)
            except ChildProcessError:
                pass
            try:
                os.killpg(group, 0)
            except ProcessLookupError:
                return True
            except PermissionError:
                pass
            time.sleep(0.1)
        return False

    if case == "kill-trees-no-table":
        watchdog.proc_listallpids = None
    started = time.monotonic()
    try:
        result = watchdog.kill_trees({root})
    except BaseException as error:
        raise SystemExit("kill_trees raised %r" % error)
    elapsed = time.monotonic() - started

    for _ in range(50):
        if os.waitpid(root, os.WNOHANG)[0] == root:
            break
        time.sleep(0.1)
    else:
        raise SystemExit("root not killed")

    if case == "kill-trees-slow-ps":
        if not {root, child, grandchild} <= result:
            raise SystemExit("result %r lacks part of the tree" % sorted(result))
        if not gone(child):
            raise SystemExit("child %d survived" % child)
        if not gone(grandchild):
            raise SystemExit("grandchild %d survived (own process group)" % grandchild)
        print("tree killed in %.1f s" % elapsed)
    elif case == "kill-trees-slow-then-stuck":
        bound = watchdog.KILL_TREES_SECONDS
        low = bound - watchdog.KILL_PS_REAP_SECONDS - 1
        if elapsed < low:
            raise SystemExit("did not wait for the table: %.1f s, expected at least %d s" % (elapsed, low))
        if elapsed > bound + 3:
            raise SystemExit("took %.1f s, bound %d s" % (elapsed, bound))
        if root not in result:
            raise SystemExit("root %d not in result %r" % (root, sorted(result)))
        if not group_gone(root):
            raise SystemExit("root's process group survived")
        if not gone(child):
            raise SystemExit("child %d survived" % child)
        if not gone(grandchild):
            raise SystemExit("grandchild %d survived (stopped by the first read)" % grandchild)
        print("returned in %.1f s, bound %d s" % (elapsed, bound))
    elif case in ("kill-trees-stuck-ps", "kill-trees-missing-ps"):
        # No ps read ever shows the tree: the read in the process itself does.
        bound = watchdog.KILL_TREES_SECONDS + 3 if case == "kill-trees-stuck-ps" else 5
        if elapsed > bound:
            raise SystemExit("took %.1f s, bound %d s" % (elapsed, bound))
        if not {root, child, grandchild} <= result:
            raise SystemExit("result %r lacks part of the tree" % sorted(result))
        if not gone(child):
            raise SystemExit("child %d survived" % child)
        if not gone(grandchild):
            raise SystemExit("grandchild %d survived (own process group)" % grandchild)
        print("tree killed without ps in %.1f s" % elapsed)
    elif case == "kill-trees-no-table":
        # Neither reader works, so the grandchild in its own process group is
        # never seen: the stated limit of the fallback. The finally below
        # kills it.
        if elapsed >= 5:
            raise SystemExit("took %.1f s without a process table" % elapsed)
        if root not in result:
            raise SystemExit("root %d not in result %r" % (root, sorted(result)))
        if not group_gone(root):
            raise SystemExit("root's process group survived")
        print("fell back in %.1f s" % elapsed)
    else:
        raise SystemExit("unknown case %s" % case)
finally:
    for pid in [root] + list(pids.values()):
        try:
            os.kill(pid, signal.SIGKILL)
        except OSError:
            pass
    try:
        os.waitpid(root, os.WNOHANG)
    except ChildProcessError:
        pass
EOF

python_bin="$(command -v python3)"
kill_case() {  # kill_case <case> <PATH for the case>
    rc=0
    env FAKE_WORK="$work" PATH="$2" "$python_bin" "$work/kill-trees-case.py" "$1" "$helper" "$work" \
        > "$work/stdout-$1" 2> "$work/stderr-$1" || rc=$?
    if [ "$rc" -ne 0 ]; then
        pkill -9 -f "$work" || true
        fail "$1" "exit $rc"
    fi
    no_survivors "$1"
}

kill_case kill-trees-slow-ps "$work/ps-slow:$PATH"
[ -s "$work/ps-slow-calls" ] || fail kill-trees-slow-ps "the slow ps shim was never called"
echo "ok   kill-trees-slow-ps ($(cat "$work/stdout-kill-trees-slow-ps"))"

kill_case kill-trees-slow-then-stuck "$work/ps-slow-then-stuck:$PATH"
[ "$(wc -l < "$work/ps-slow-then-stuck-calls" 2> /dev/null || echo 0)" -ge 2 ] \
    || fail kill-trees-slow-then-stuck "expected at least 2 table reads through the shim"
echo "ok   kill-trees-slow-then-stuck ($(cat "$work/stdout-kill-trees-slow-then-stuck"))"

kill_case kill-trees-missing-ps "$work/empty-dir"
grep -q "^note: process table read without ps" "$work/stderr-kill-trees-missing-ps" \
    || fail kill-trees-missing-ps "no note that ps could not be used"
echo "ok   kill-trees-missing-ps ($(cat "$work/stdout-kill-trees-missing-ps"))"

kill_case kill-trees-stuck-ps "$work/ps-stuck:$PATH"
grep -q "^note: process table read without ps" "$work/stderr-kill-trees-stuck-ps" \
    || fail kill-trees-stuck-ps "no note that ps could not be used"
echo "ok   kill-trees-stuck-ps ($(cat "$work/stdout-kill-trees-stuck-ps"))"

kill_case kill-trees-no-table "$work/empty-dir"
grep -q "^error: process table unreadable .* may survive (ps: .*; libproc: " \
    "$work/stderr-kill-trees-no-table" || fail kill-trees-no-table "no error that a process may survive"
echo "ok   kill-trees-no-table ($(cat "$work/stdout-kill-trees-no-table"))"

# The host probes (ps, stat, id) against a tool whose child holds the output
# pipe: each shim starts a background sleeper (its command line names $work) that
# inherits the pipe, records its pid in $work/pipe-hold-pids, then hangs (ps) or
# exits (stat, id). Every other call is the real tool.
mkdir -p "$work/pipe-hold"
cat > "$work/pipe-hold/ps" <<'EOF'
#!/bin/sh
case "$*" in
  *args=*)
    "$FAKE_WORK/bin/sleeper" 3600 &
    echo "ps $!" >> "$FAKE_WORK/pipe-hold-pids"
    exec "$FAKE_WORK/bin/sleeper" 3600
    ;;
esac
exec /bin/ps "$@"
EOF
cat > "$work/pipe-hold/stat" <<'EOF'
#!/bin/sh
if [ "$*" = "-f%Su /dev/console" ]; then
    "$FAKE_WORK/bin/sleeper" 3600 &
    echo "stat $!" >> "$FAKE_WORK/pipe-hold-pids"
    exit 0
fi
exec /usr/bin/stat "$@"
EOF
cat > "$work/pipe-hold/id" <<'EOF'
#!/bin/sh
if [ "$*" = "-un" ]; then
    "$FAKE_WORK/bin/sleeper" 3600 &
    echo "id $!" >> "$FAKE_WORK/pipe-hold-pids"
    exit 0
fi
exec /usr/bin/id "$@"
EOF
chmod +x "$work/pipe-hold/ps" "$work/pipe-hold/stat" "$work/pipe-hold/id"

# probe-case.py CASE WATCHDOG WORK HOST: calls the watchdog's host probes with
# the pipe-holding shims first on PATH. Each call must end with its timeout
# reading within its timeouts plus a loose slack, must have reached the shims
# it was meant to, and must leave none of their pipe holders alive. It uses only
# names the watchdog had before run_bounded, so a probe that keeps its pipe
# holder alive fails it by behavior.
cat > "$work/probe-case.py" <<'EOF'
import importlib.util, os, signal, subprocess, sys, time

sys.dont_write_bytecode = True
case, helper, work, host = sys.argv[1:5]
spec = importlib.util.spec_from_file_location("hosted_test_watchdog", helper)
watchdog = importlib.util.module_from_spec(spec)
spec.loader.exec_module(watchdog)
pid_file = os.path.join(work, "pipe-hold-pids")
slack = watchdog.KILL_PS_REAP_SECONDS + 2
holders = []


def gone(pid):
    for _ in range(50):
        try:
            os.kill(pid, 0)
        except ProcessLookupError:
            return True
        time.sleep(0.1)
    return False


def timed(call, timeouts, tools):
    """(result, seconds) of call(), once the shims in `tools` ran in that order,
    it took about sum(timeouts) s and every pipe holder is gone."""
    try:
        os.remove(pid_file)
    except FileNotFoundError:
        pass
    start = time.monotonic()
    try:
        result = call()
    except Exception as error:
        result = error
    elapsed = time.monotonic() - start
    entries = []
    try:
        with open(pid_file) as recorded:
            entries = [(line.split()[0], int(line.split()[1])) for line in recorded if line.strip()]
    except FileNotFoundError:
        pass
    holders.extend(pid for _, pid in entries)
    if [tool for tool, _ in entries] != tools:
        raise SystemExit("shim never ran: recorded %r, expected tools %r" % (entries, tools))
    low, high = sum(timeouts) - 0.1, sum(timeouts) + slack * len(timeouts)
    if not low <= elapsed <= high:
        raise SystemExit("took %.2f s, expected %.1f to %.1f s" % (elapsed, low, high))
    for tool, pid in entries:
        if not gone(pid):
            raise SystemExit("pipe holder %d of the %s shim survived the probe" % (pid, tool))
    return result, elapsed


def overshoot(elapsed, timeouts):
    return "%.2f s, timeout %s s, overshoot %.2f s, bound +%d s" % (
        elapsed, "+".join(map(str, timeouts)), elapsed - sum(timeouts), slack * len(timeouts))


try:
    if case == "probe-pipe-hold-host-table":
        result, elapsed = timed(lambda: watchdog.host_table(host), [2], ["ps"])
        if not isinstance(result, subprocess.TimeoutExpired) or result.timeout != watchdog.PROBE_TIMEOUT_SECONDS:
            raise SystemExit("host_table gave %r, expected TimeoutExpired after %d s"
                             % (result, watchdog.PROBE_TIMEOUT_SECONDS))
        print("host_table: TimeoutExpired in %s" % overshoot(elapsed, [2]))
    elif case == "probe-pipe-hold-host-processes":
        result, elapsed = timed(lambda: watchdog.host_processes(host), [2, 5], ["ps", "ps"])
        if isinstance(result, Exception):
            raise SystemExit("host_processes raised %r" % result)
        if result != (set(), "ps timed out after 5s"):
            raise SystemExit("host_processes gave %r" % (result,))
        print("host_processes: %r in %s" % (result[1], overshoot(elapsed, [2, 5])))
    elif case == "probe-pipe-hold-output":
        said = []
        for tool, command in (("stat", ["stat", "-f%Su", "/dev/console"]), ("id", ["id", "-un"])):
            result, elapsed = timed(lambda: watchdog.probe_output(command), [2], [tool])
            want = "unavailable (%s timed out after 2s)" % tool
            if result != want:
                raise SystemExit("probe_output(%s) gave %r, expected %r" % (command, result, want))
            said.append("%s: %r in %s" % (tool, result, overshoot(elapsed, [2])))
        print("; ".join(said))
    elif case == "probe-pipe-hold-evidence":
        result, elapsed = timed(lambda: watchdog.gather_evidence(host), [2, 2, 2], ["ps", "stat", "id"])
        want = {"host": "unavailable (ps timed out after 2s)",
                "console_user": "unavailable (stat timed out after 2s)",
                "watchdog_user": "unavailable (id timed out after 2s)"}
        if result != want:
            raise SystemExit("gather_evidence gave %r, expected %r" % (result, want))
        print("gather_evidence: three timeout readings in %s" % overshoot(elapsed, [2, 2, 2]))
    else:
        raise SystemExit("unknown case %s" % case)
finally:
    for pid in holders:
        try:
            os.kill(pid, signal.SIGKILL)
        except OSError:
            pass
EOF

# probe_case <case>: runs the driver with the shims on PATH under a hard outer
# bound, so a probe that never returns fails the self-test instead of hanging it.
probe_bound=40
probe_case() {
    rm -f "$work/rc-$1"
    ( rc=0
      env FAKE_WORK="$work" PATH="$work/pipe-hold:$PATH" "$python_bin" "$work/probe-case.py" \
          "$1" "$helper" "$work" "$host" > "$work/stdout-$1" 2> "$work/stderr-$1" || rc=$?
      echo "$rc" > "$work/rc-$1" ) &
    job=$!
    waited=0
    until [ -f "$work/rc-$1" ]; do
        if [ "$waited" -ge $((probe_bound * 10)) ]; then
            pkill -9 -f "$work" || true; wait "$job" || true
            fail "$1" "still running after ${probe_bound}s: a probe outlived its timeout"
        fi
        sleep 0.1; waited=$((waited + 1))
    done
    wait "$job"
    rc="$(cat "$work/rc-$1")"
    if [ "$rc" -ne 0 ]; then
        pkill -9 -f "$work" || true
        fail "$1" "exit $rc"
    fi
    no_survivors "$1"
}

probe_case probe-pipe-hold-host-table
echo "ok   probe-pipe-hold-host-table ($(cat "$work/stdout-probe-pipe-hold-host-table"))"

probe_case probe-pipe-hold-host-processes
echo "ok   probe-pipe-hold-host-processes ($(cat "$work/stdout-probe-pipe-hold-host-processes"))"

probe_case probe-pipe-hold-output
echo "ok   probe-pipe-hold-output ($(cat "$work/stdout-probe-pipe-hold-output"))"

probe_case probe-pipe-hold-evidence
echo "ok   probe-pipe-hold-evidence ($(cat "$work/stdout-probe-pipe-hold-evidence"))"

rm -f "$work/host.pid"
(run never --first-test-bound 600) > "$work/stdout-signal" 2> "$work/stderr-signal" &
pid=$!
waited=0
until [ -f "$work/host.pid" ]; do
    [ "$waited" -lt 100 ] || { kill -TERM "$pid"; fail signal "the fake test host never started"; }
    sleep 0.1; waited=$((waited + 1))
done
kill -TERM "$pid"
rc=0; wait "$pid" || rc=$?
[ "$rc" = 143 ] || fail signal "exit $rc, expected 143"
no_survivors signal
echo "ok   signal"

rm -f "$work/host.pid"
expect_rc memory-over 125 --memory-limit-mb 100
[ -f "$work/host.pid" ] || fail memory-over "the fake test host never started"
host_pid="$(cat "$work/host.pid")"
for pattern in \
    "^error: test host memory limit exceeded: host pid $host_pid physical footprint [0-9]+ MB, limit 100 MB; " \
    "^  last output: fake: app log line$" \
    "^  last test started: Test Case '-\[F.T testLeak\]' started\.$"; do
    grep -Eq "$pattern" "$work/stderr-memory-over" || fail memory-over "no match for '$pattern'"
done
grep -q '^outcome=memory-limit$' "$work/report-memory-over" || fail memory-over "report outcome"
awk -F= '$1 == "peak_footprint_bytes" { found = 1; if (!($2 + 0 > 100 * 1048576)) exit 1 } END { exit !found }' \
    "$work/report-memory-over" || fail memory-over "report peak is not above the limit"
no_survivors memory-over
echo "ok   memory-over"

rm -f "$work/host.pid"
expect_rc memory-before-test 125 --memory-limit-mb 100 --first-test-bound 60
[ -f "$work/host.pid" ] || fail memory-before-test "the fake test host never started"
host_pid="$(cat "$work/host.pid")"
for pattern in \
    "^error: test host memory limit exceeded: host pid $host_pid physical footprint [0-9]+ MB, limit 100 MB; " \
    "^  last output: fake: app log line$" \
    "^  last test started: \(none\)$"; do
    grep -Eq "$pattern" "$work/stderr-memory-before-test" || fail memory-before-test "no match for '$pattern'"
done
grep -q '^outcome=memory-limit$' "$work/report-memory-before-test" || fail memory-before-test "report outcome"
grep -q '^first_test_seconds=none$' "$work/report-memory-before-test" \
    || fail memory-before-test "a test is reported as started"
no_survivors memory-before-test
echo "ok   memory-before-test"

rm -f "$work/host.pid"
expect_rc memory-under 7 --memory-limit-mb 500
grep -q '^outcome=passed-through$' "$work/report-memory-under" || fail memory-under "report outcome"
awk -F= '$1 == "peak_footprint_bytes" { found = 1; if (!($2 + 0 >= 100 * 1048576 && $2 + 0 < 500 * 1048576)) exit 1 }
    END { exit !found }' "$work/report-memory-under" || fail memory-under "report peak is not the host's"
[ ! -s "$work/stderr-memory-under" ] || fail memory-under "unexpected stderr"
no_survivors memory-under
echo "ok   memory-under"

expect_rc unwatched 0
[ "$(grep -c '^warning: hosted-test-watchdog: memory limit not enforced' "$work/stderr-unwatched")" = 1 ] \
    || fail unwatched "expected one warning line"
grep -q '^peak_footprint_bytes=none$' "$work/report-unwatched" || fail unwatched "report peak"
echo "ok   unwatched"

# --memory-report. profile-case.py WATCHDOG WORK: stubs the process listing and
# the footprint reading and feeds lines through StreamState.scan; a periodic
# check runs only where the case makes one due. No process is started.
cat > "$work/profile-case.py" <<'EOF'
import importlib.util, os, sys

sys.dont_write_bytecode = True
helper, work = sys.argv[1:3]
spec = importlib.util.spec_from_file_location("hosted_test_watchdog", helper)
watchdog = importlib.util.module_from_spec(spec)
spec.loader.exec_module(watchdog)
MB = watchdog.BYTES_PER_MB
table = os.path.join(work, "memory-lines.tsv")
listing = [11]
usage = {}
said = []


def list_hosts(*_args, **_kwargs):
    if listing is None:
        raise OSError("fake ps")
    return dict.fromkeys(listing, ())


def read(pid):
    value = usage.get(pid)
    if isinstance(value, Exception):
        raise value
    return value


watchdog.host_table = list_hosts
watchdog.read_footprint = read
watchdog.emit = lambda fd, text: said.append(text)


def expect(label, got, want):
    if got != want:
        raise SystemExit("%s: got %r, expected %r" % (label, got, want))


def run(limit_mb=1000):
    monitor = watchdog.MemoryMonitor("host", limit_mb * MB, 0.0, watchdog.MemoryProfile())
    return monitor, watchdog.StreamState(0.0, monitor.on_line)


def due(monitor):
    monitor.next_check = 0.0
    return monitor.check(True)


def host(megabytes, started=100, pid=11):
    usage[pid] = (megabytes * MB, started)


def started(state, name):
    state.scan(b"Test Case '%s' started.\r" % name.encode())


def finished(state, name, word="passed"):
    state.scan(b"Test Case '%s' %s (0.519 seconds)." % (name.encode(), word.encode()))


def row(monitor, name):
    found = [entry[1:] for entry in monitor.profile.rows if entry[0] == name]
    expect("rows of " + name, len(found), 1)
    return [None if value is None else value // MB for value in found[0]]


monitor, state = run()
host(10)
expect("check under the limit", due(monitor), None)
host(20)
started(state, "A")
host(50)
finished(state, "A")
expect("line readings only", row(monitor, "A"), [20, 50, 50])
expect("overall peak from a line", (monitor.peak_bytes, monitor.profile.peak), (50 * MB, (50 * MB, "A")))

host(30)
started(state, "B")
host(90)
due(monitor)
host(40)
finished(state, "B", "failed")
expect("periodic reading inside a test", row(monitor, "B"), [30, 40, 90])
expect("periodic reading leaves earlier rows", row(monitor, "A"), [20, 50, 50])

usage[11] = None
started(state, "unreadable")
finished(state, "unreadable", "skipped")
expect("unreadable host", row(monitor, "unreadable"), [None, None, None])
expect("skipped closes the row", monitor.profile.open_row, None)

host(500, started=999)
started(state, "mismatch")
finished(state, "mismatch")
expect("another start time", row(monitor, "mismatch"), [None, None, None])
expect("another start time, peak", monitor.peak_bytes, 90 * MB)

count = len(monitor.profile.rows)
for line in (b"Test Case '-[F.T testA]' measured [Time, seconds] average: 0.1, values: [0.1]",
             b"Test Suite 'T' started at 2026-12-08 10:00:00.000.",
             b"Test Suite 'T' passed at 2026-12-08 10:00:00.000."):
    state.scan(line)
expect("measured and Suite lines", len(monitor.profile.rows), count)

host(60)
started(state, "first")
started(state, "second")
host(70)
finished(state, "first")
finished(state, "second")
expect("start without a finish", row(monitor, "first"), [60, None, 60])
expect("the next start", row(monitor, "second"), [60, 70, 70])

listing = [11, 12]
due(monitor)
host(80, started=200, pid=12)
due(monitor)
listing = None
due(monitor)
started(state, "two\thosts")
host(75)
finished(state, "two\thosts")
expect("highest host, ps failing", row(monitor, "two\thosts"), [80, 80, 80])
listing = [11]

usage[11] = RuntimeError("first stub failure")
started(state, "raises")
usage[11] = RuntimeError("second stub failure")
finished(state, "raises")
watchdog.write_memory_report(table, monitor)
warnings = [line for line in said[-1].splitlines() if line.startswith("warning:")]
expect("warnings", len(warnings), 1)
expect("first error kept", "first stub failure" in warnings[0] and "second" not in warnings[0], True)

monitor, state = run(limit_mb=100)
host(10)
due(monitor)
started(state, "leak")
host(200)
listing = [11, 12]
expect("over the limit", due(monitor), (11, 200 * MB))
expect("published hosts", monitor.hosts, {11: 100, 12: None})
expect("recorded sample", row(monitor, "leak"), [10, None, 200])
listing = [11]

monitor, state = run()
host(100)
due(monitor)
for name, start, end in (("shrinks", 300, 100), ("grows", 100, 300), ("tie", 100, 300), ("flat", 100, 100)):
    host(start)
    started(state, name)
    host(end)
    finished(state, name)
started(state, "o\tpen")
del said[:]
watchdog.write_memory_report(table, monitor)
expect("summary", said[0].splitlines(), [
    "hosted memory: peak 300 MB in shrinks; 5 tests, 1 with a missing reading; table " + table,
    "  growth +200 MB grows",
    "  growth +200 MB tie",
    "  growth +0 MB flat",
    "  growth -200 MB shrinks",
    "  peak 300 MB shrinks",
    "  peak 300 MB grows",
    "  peak 300 MB tie",
    "  peak 100 MB flat",
    "  peak 100 MB o\tpen"])
with open(table, encoding="utf-8") as written:
    lines = written.read().splitlines()
expect("table header", lines[0], "test\tstart_bytes\tend_bytes\tpeak_bytes")
expect("table rows", len(lines), 6)
expect("open row", lines[5], "o pen\t%d\t-\t%d" % (100 * MB, 100 * MB))

monitor, state = run()
del said[:]
watchdog.write_memory_report(table, monitor)
expect("no tests, summary", said[0],
       "hosted memory: peak - in no test; 0 tests, 0 with a missing reading; table %s\n" % table)
with open(table, encoding="utf-8") as written:
    expect("no tests, table", written.read(), "test\tstart_bytes\tend_bytes\tpeak_bytes\n")


def post_mortem(monitor, directory, code=65, since=0.0):
    del said[:]
    watchdog.write_post_mortem(monitor, directory, since, code)
    return "".join(said).splitlines()


def header(count, ended="exit code 65"):
    return ("hosted post-mortem: command ended with %s; no live test host process known; "
            "%d started %s without a finish line" % (ended, count, "test" if count == 1 else "tests"))


reports = os.path.join(work, "jetsam-lines")
os.mkdir(reports)
none_found = "  jetsam reports modified since the run started: none found in " + reports

listing = [11]
usage.clear()
monitor, state = run()
host(500)
due(monitor)
started(state, "A")
del usage[11]
listing = [12]
host(20, started=200, pid=12)
due(monitor)
started(state, "B")
finished(state, "B")
del usage[12]
expect("replacement host", post_mortem(monitor, reports), [
    header(1), "  last test started: B", "  unfinished test: A (peak footprint 500 MB)", none_found])

listing = [11]
monitor, state = run()
host(10)
due(monitor)
started(state, "C")
usage[11] = RuntimeError("stub")
finished(state, "C")
expect("finish with a raising read", monitor.profile.unfinished, [])

host(10)
monitor, state = run()
due(monitor)
usage[11] = RuntimeError("stub")
started(state, "D")
usage.clear()
expect("start with a raising read", post_mortem(monitor, reports, code=-9), [
    header(1, "signal 9"), "  last test started: D (no finish line, peak footprint -)", none_found])

host(10)
monitor, state = run()
due(monitor)
started(state, "E")
expect("live host", post_mortem(monitor, reports), [])
usage.clear()
expect("host gone", post_mortem(monitor, reports), [
    header(1), "  last test started: E (no finish line, peak footprint 10 MB)", none_found])
expect("command succeeded", post_mortem(monitor, reports, code=0), [])

monitor, state = run()
for index in range(7):
    started(state, "F%d" % index)
for index in range(7):
    path = os.path.join(reports, "JetsamEvent-%d.ips" % index)
    open(path, "w").close()
    os.utime(path, (1000 + index, 1000 + index))
expect("seven unfinished tests, seven reports", post_mortem(monitor, reports, since=1000.0), [
    header(7), "  last test started: F6 (no finish line, peak footprint -)"]
    + ["  unfinished test: F%d (peak footprint -)" % index for index in range(5)]
    + ["  jetsam reports modified since the run started: 7 in %s (may concern another process)" % reports]
    + ["    " + os.path.join(reports, "JetsamEvent-%d.ips" % index) for index in (6, 5, 4, 3, 2)])

locked = os.path.join(work, "jetsam-locked")
os.mkdir(locked)
os.chmod(locked, 0)
try:
    expect("unreadable directory", post_mortem(monitor, locked)[-1],
           "  jetsam reports: cannot read %s: Permission denied" % locked)
finally:
    os.chmod(locked, 0o700)
EOF
rc=0
"$python_bin" "$work/profile-case.py" "$helper" "$work" > "$work/stdout-profile-lines" \
    2> "$work/stderr-profile-lines" || rc=$?
[ "$rc" = 0 ] || fail profile-lines "exit $rc"
echo "ok   profile-lines"

profile_reset() {
    rm -f "$work/host.pid" "$work/host-ready" "$work/grow" "$work/grown" "$work/signal-ready" "$work/ps-log"
}
# The row of test <name> in a table: a number, then `-` for the end.
open_row() {  # open_row <table> <name> <least peak in bytes>
    awk -F'\t' -v name="$2" -v least="$3" 'NR > 1 { rows++ }
        NR > 1 && $1 == name && $2 ~ /^[0-9]+$/ && $3 == "-" && $4 ~ /^[0-9]+$/ && $4 + 0 > least { found = 1 }
        END { exit !(rows == 1 && found) }' "$1"
}
FAKE_PS=log; export FAKE_PS

profile_reset
table="$work/memory-profile-suite.tsv"
expect_rc profile-suite 0 --first-test-bound 90 --memory-report "$table"
[ "$(head -n 1 "$table")" = "$(printf 'test\tstart_bytes\tend_bytes\tpeak_bytes')" ] \
    || fail profile-suite "table header"
awk -F'\t' 'NR > 1 { rows++; if ($2 == "-" || $3 == "-" || $4 == "-") missing++ }
    END { print rows + 0 " rows, " missing + 0 " with a missing reading"; exit !(rows == 852 && !missing) }' \
    "$table" || fail profile-suite "expected 852 complete rows"
awk -F'\t' '$1 == "-[F.T testGrow]" { found = 1; if (!($3 - $2 >= 280 * 1048576)) exit 1 } END { exit !found }' \
    "$table" || fail profile-suite "testGrow grew by less than 280 MB"
sed -n '/^hosted memory:/,$p' "$work/stderr-profile-suite" > "$work/summary-profile-suite"
[ "$(wc -l < "$work/summary-profile-suite")" -le 12 ] || fail profile-suite "summary longer than 12 lines"
head -n 1 "$work/summary-profile-suite" \
    | grep -Eq '^hosted memory: peak [0-9]+ MB in -\[F\.T testGrow\]; 852 tests, 0 with a missing reading; table ' \
    || fail profile-suite "first summary line"
grep '^  growth ' "$work/summary-profile-suite" | head -n 1 | grep -Eq '^  growth \+[0-9]+ MB -\[F\.T testGrow\]$' \
    || fail profile-suite "testGrow does not lead the growth list"
no_survivors profile-suite
echo "ok   profile-suite"

profile_reset
expect_rc profile-killed 65 --first-test-bound 90
if grep -q "hosted memory:" "$work/stderr-profile-killed"; then
    fail profile-killed "a memory report without the option"
fi
no_post_mortem profile-killed
no_survivors profile-killed
profile_reset
table="$work/memory-profile-killed.tsv"
expect_rc profile-killed 65 --first-test-bound 90 --memory-report "$table"
open_row "$table" "-[F.T testKilled]" 0 || fail profile-killed "expected one row with a start and no end"
no_survivors profile-killed
echo "ok   profile-killed"

profile_reset
table="$work/memory-profile-over.tsv"
expect_rc profile-over 125 --first-test-bound 90 --memory-limit-mb 200 --memory-report "$table"
open_row "$table" "-[F.T testLeak]" $((200 * 1048576)) \
    || fail profile-over "expected one row without an end and a peak above the limit"
no_survivors profile-over
echo "ok   profile-over"

profile_reset
table="$work/memory-profile-signal.tsv"
(run profile-signal --first-test-bound 90 --memory-report "$table") \
    > "$work/stdout-profile-signal" 2> "$work/stderr-profile-signal" &
pid=$!
waited=0
until [ -f "$work/signal-ready" ]; do
    [ "$waited" -lt 600 ] || { kill -TERM "$pid" || true; fail profile-signal "the fake never got ready"; }
    sleep 0.1; waited=$((waited + 1))
done
kill -TERM "$pid"
rc=0; wait "$pid" || rc=$?
[ "$rc" = 143 ] || fail profile-signal "exit $rc, expected 143"
open_row "$table" "-[F.T testSignal]" 0 || fail profile-signal "the open row is not in the table"
no_survivors profile-signal
echo "ok   profile-signal"

# The post-mortem of --memory-report.
show_post_mortem() {  # show_post_mortem <case>; before $work is deleted
    sed -n '/^hosted post-mortem:/,$p' "$work/stderr-$1"
}
killed_line='^  last test started: -\[F\.T testKilled\] \(no finish line, peak footprint [0-9]+ MB\)$'
table="$work/memory-post-mortem.tsv"
mkdir "$work/jetsam"
: > "$work/jetsam/JetsamEvent-2026-12-13-031107.ips"
touch -t 202601010000 "$work/jetsam/JetsamEvent-2026-12-13-031107.ips"

profile_reset
expect_rc post-mortem-killed 65 --first-test-bound 90 --memory-report "$table" --jetsam-dir "$work/jetsam"
for line in "hosted post-mortem: command ended with exit code 65; no live test host process known; 1 started test without a finish line" \
    "  jetsam reports modified since the run started: 1 in $work/jetsam (may concern another process)" \
    "    $work/jetsam/JetsamEvent-2026-12-13-031209.ips"; do
    grep -qxF "$line" "$work/stderr-post-mortem-killed" || fail post-mortem-killed "no line '$line'"
done
grep -Eq "$killed_line" "$work/stderr-post-mortem-killed" || fail post-mortem-killed "last test started line"
if grep -q "JetsamEvent-2026-12-13-031107" "$work/stderr-post-mortem-killed"; then
    fail post-mortem-killed "a report older than the run is listed"
fi
no_survivors post-mortem-killed
show_post_mortem post-mortem-killed
echo "ok   post-mortem-killed"

profile_reset
expect_rc post-mortem-relaunched 137 --first-test-bound 90 --memory-report "$table" --jetsam-dir "$work/jetsam"
for line in "hosted post-mortem: command ended with signal 9; no live test host process known; 1 started test without a finish line" \
    "  last test started: -[F.T testLater]"; do
    grep -qxF "$line" "$work/stderr-post-mortem-relaunched" || fail post-mortem-relaunched "no line '$line'"
done
grep -Eq '^  unfinished test: -\[F\.T testKilled\] \(peak footprint [0-9]+ MB\)$' "$work/stderr-post-mortem-relaunched" \
    || fail post-mortem-relaunched "unfinished test line"
no_survivors post-mortem-relaunched
show_post_mortem post-mortem-relaunched
echo "ok   post-mortem-relaunched"

profile_reset
expect_rc post-mortem-finished 65 --first-test-bound 90 --memory-report "$table" --jetsam-dir "$work/jetsam"
no_post_mortem post-mortem-finished
no_survivors post-mortem-finished
echo "ok   post-mortem-finished"

profile_reset
expect_rc never 124 --first-test-bound 4 --grace 1 --memory-report "$table" --jetsam-dir "$work/jetsam"
no_post_mortem never
no_survivors never
for name in profile-suite profile-over profile-signal; do
    no_post_mortem "$name"
done
echo "ok   post-mortem-silent"

profile_reset
expect_rc post-mortem-killed 65 --first-test-bound 90 --memory-report "$table" --jetsam-dir "$work/no-such-dir"
grep -qF "  jetsam reports: cannot read $work/no-such-dir: " "$work/stderr-post-mortem-killed" \
    || fail post-mortem-killed "no cannot-read line"
grep -Eq "$killed_line" "$work/stderr-post-mortem-killed" || fail post-mortem-killed "last test started line"
if grep -q "Traceback" "$work/stderr-post-mortem-killed"; then
    fail post-mortem-killed "a traceback"
fi
no_survivors post-mortem-killed
echo "ok   post-mortem-unreadable"
unset FAKE_PS

rc=0
(run fail-after-start --first-test-bound 30 --memory-report "$work/no-such-dir/memory.tsv") \
    > "$work/stdout-profile-unwritable" 2> "$work/stderr-profile-unwritable" || rc=$?
[ "$rc" = 65 ] || fail profile-unwritable "exit $rc, expected 65"
[ "$(grep -c '^warning: hosted-test-watchdog: memory report: cannot write ' "$work/stderr-profile-unwritable")" = 1 ] \
    || fail profile-unwritable "expected one warning line"
grep -q '^hosted memory: peak - in no test; 1 tests, 1 with a missing reading; ' "$work/stderr-profile-unwritable" \
    || fail profile-unwritable "first summary line"
no_survivors profile-unwritable
echo "ok   profile-unwritable"

check_wiring "$here/checks.sh" || fail wiring "scripts/checks.sh runs a hosted test outside the watchdog"
echo "ok   wiring"

cat > "$work/unwrapped.sh" <<'EOF'
run_step "x" \
    xcodebuild -scheme Noirpx \
    ENABLE_TESTABILITY=YES test -only-testing:A/B
EOF
cat > "$work/wrapped-test.sh" <<'EOF'
run_step "x" \
    python3 scripts/hosted-test-watchdog.py --host-executable "$PWD/x" -- \
    xcodebuild -scheme Noirpx \
    ENABLE_TESTABILITY=YES test -only-testing:A/B
EOF
for fixture in unwrapped:"not under the watchdog" wrapped-test:"not test-without-building"; do
    name="${fixture%%:*}"
    reason="${fixture#*:}"
    if check_wiring "$work/$name.sh" > "$work/wiring-$name"; then
        fail wiring-negative "$name fixture passed the wiring check"
    fi
    grep -q "$reason" "$work/wiring-$name" || fail wiring-negative "$name fixture failed for another reason"
done
cat > "$work/no-report.sh" <<'EOF'
run_step "x" \
    python3 scripts/hosted-test-watchdog.py --host-executable "$PWD/x" -- \
    xcodebuild -scheme Noirpx \
    ENABLE_TESTABILITY=YES test-without-building -only-testing:A/B
EOF
if check_wiring "$work/no-report.sh" > "$work/wiring-no-report"; then
    fail wiring-negative "no-report fixture passed the wiring check"
fi
grep -q "writes no memory report" "$work/wiring-no-report" \
    || fail wiring-negative "no-report fixture failed for another reason"
echo "ok   wiring-negative"
echo "all hosted-test-watchdog self-tests passed"
