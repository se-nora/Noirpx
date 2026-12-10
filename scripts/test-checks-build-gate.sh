#!/bin/sh
# Self-test of the build limit and the gate marker of scripts/checks.sh: it
# runs a copy of the scripts' checks.sh in a throwaway worktree with fake
# xcodebuild and swift, and checks that a hung build is stopped at the limit or
# on a signal with its whole process tree gone, that an in-time build behaves
# as it did, and that only a warning the legitimate baseline lacks leaves
# <build>.gate-failed. --full's Release app builds and the xcodebuild cleans of
# an invalidated build run under the same limit. A run with NOIRPX_SLOT_WRAPPER
# set takes the slot once, before its first step. Takes about 110 s.
#
# usage: scripts/test-checks-build-gate.sh
set -eu

here="$(cd "$(dirname "$0")" && pwd)"
work="$(mktemp -d "${TMPDIR:-/tmp}/checks-build-gate-selftest.XXXXXX")"
work="$(cd "$work" && pwd -P)"
wt="$work/work tree"
logs="$wt/.build/checks-logs"
failures="$work/failures"
case_name=setup

# Kill what the running case started: checks.sh's process group and the
# processes the hang fake recorded. The group gets TERM and up to 5 s first, so
# that build-limit.py in it can kill its build, which has a session of its own.
kill_recorded() {
    if [ -s "$work/pgid" ]; then
        pgid="$(cat "$work/pgid")"
        if kill -TERM -- "-$pgid" 2>/dev/null; then
            tries=0
            while [ "$tries" -lt 50 ] && kill -0 -- "-$pgid" 2>/dev/null; do
                sleep 0.1
                tries=$((tries + 1))
            done
        fi
        kill -KILL -- "-$pgid" 2>/dev/null || :
    fi
    if [ -s "$work/pids" ]; then
        while read -r pid; do kill -KILL "$pid" 2>/dev/null || :; done < "$work/pids"
    fi
}
trap 'kill_recorded; rm -rf "$work"' EXIT

mkdir -p "$wt/scripts" "$wt/Tests" "$work/bin"
cp -R "$here/." "$wt/scripts/"
# The copied checks.sh runs every step script: all become no-ops except what
# the cases exercise (checks.sh, the limit, the tree killer it loads, the gate).
for stub in "$wt/scripts/"*.sh; do
    [ "${stub##*/}" = checks.sh ] || echo 'exit 0' > "$stub"
done
for stub in "$wt/scripts/"*.py; do
    case "${stub##*/}" in
      build-limit.py|hosted-test-watchdog.py|warning-gate.py) ;;
      *) echo 'raise SystemExit(0)' > "$stub" ;;
    esac
done
: > "$wt/Package.swift"
printf '1\t-\told tool warning\n' > "$wt/Tests/WarningBaseline.txt"
git -C "$wt" init -q -b main
git -C "$wt" config user.name test
git -C "$wt" config user.email test@test.invalid
git -C "$wt" add -A
git -C "$wt" commit -qm base
git -C "$wt" checkout -q -b topic

ln -s /bin/sleep "$work/bin/fake-sleeper"
cat > "$work/bin/xcodebuild" <<'EOF'
#!/bin/sh
# Fake xcodebuild and swift: records the call, then plays the mode that
# FAKE_MAC, FAKE_IOS or FAKE_SWIFT names.
work="$FAKE_WORK"
tool="$(basename "$0")"
mark="${NOIRPX_SLOT_WAIT_MARK:-}"
shown=unset
[ -z "$mark" ] || shown="$(basename "$mark" | cut -c1-10)"
case "$tool" in
  xcodebuild)
    what=mac; mode="${FAKE_MAC:-quiet}"; release=0; action=""
    for arg in "$@"; do
        case "$arg" in
          *'iOS Simulator'*) what=ios; mode="${FAKE_IOS:-quiet}" ;;
          DerivedData/mac-release) release=1 ;;
          clean|build|build-for-testing|test-without-building) action="$arg" ;;
        esac
    done
    case "$release:$action" in
      1:build-for-testing) what=release-tests; mode="${FAKE_RELEASE_TESTS:-quiet}" ;;
      1:build) what=release-app; mode="${FAKE_RELEASE_APP:-quiet}" ;;
      1:test-without-building) what=release-host-tests; mode=quiet ;;
      *:clean) what="clean-$what"; mode="${FAKE_CLEAN:-clean}" ;;
    esac
    ;;
  swift)
    if [ "$1 $2" = "test list" ]; then
        what="list-$4"; mode="${FAKE_SWIFT:-list}"
    else
        what=other; mode=other
    fi
    ;;
esac
echo "$tool $what mark=$shown" >> "$work/calls"
case "$mode" in
  clean) ;;
  quiet) echo 'Build succeeded' ;;
  warn) echo 'ld: warning: fresh warning' ;;
  fail42) exit 42 ;;
  flood)
    # About 235 KB: more than the pipes down to a stalled reader hold, by
    # little enough that the fake exits while its end is still undelivered.
    yes 'fake: a line of build output that fills the pipes while nobody reads' | head -n 3400
    echo 'ld: warning: trailing warning'
    ;;
  queued)
    [ -n "$mark" ] || { echo 'fake: no wait mark'; exit 1; }
    i=0
    while [ "$i" -lt 32 ]; do
        touch "$mark"; sleep 1; i=$((i + 1))
    done
    echo 'Build succeeded'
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
os.setpgid(0, 0)
open(sys.argv[1], "w").close()
os.execv(sys.argv[2], sys.argv[2:])' "$work/ready" "$work/bin/fake-sleeper" 3600 &
    grandchild=$!
    # Published once the grandchild has left this process group.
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
chmod +x "$work/bin/xcodebuild"
ln -s xcodebuild "$work/bin/swift"

mkdir -p "$work/slot wrapper"
cat > "$work/slot wrapper/with-slot" <<'EOF'
#!/bin/sh
# Fake slot wrapper: records the request, then execs the command as the real
# one does once it holds a slot.
echo "fake-wrapper: $1 $2"
echo "$1 $2" >> "$FAKE_WORK/slot-calls"
shift 2
exec "$@"
EOF
chmod +x "$work/slot wrapper/with-slot"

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
        -u FAKE_RELEASE_APP PATH="$work/bin:$PATH" FAKE_WORK="$work" \
        HOME="$work/home" "$@" \
        python3 -c "$launch" "$work/pgid" sh "$wt/scripts/checks.sh" "$wt" "$checks_mode" 2>&1
}

# start <mode> [VAR=value...]: checks in the background; its exit status goes to
# $work/rc. The shell's own notice of a signalled run is dropped.
start() {
    ( rc=0; checks "$@" > "$work/out" || rc=$?; echo "$rc" > "$work/rc" ) 2>/dev/null &
}

bad() {
    echo "$case_name: $*" | tee -a "$failures" >&2
    [ ! -f "$work/out" ] || tail -n 5 "$work/out" | sed 's/^/    | /' >&2
}

# await <seconds>: wait for checks.sh to exit; past the bound, record that and
# kill everything.
await() {
    deadline=$(($(date +%s) + $1))
    while [ ! -s "$work/rc" ]; do
        if [ "$(date +%s)" -ge "$deadline" ]; then
            bad "checks.sh not stopped within ${1}s"
            kill_recorded
            return 1
        fi
        sleep 0.1
    done
}

# hung: wait until the hang fake has recorded its processes and what it printed
# is in the build log.
hung() {
    deadline=$(($(date +%s) + 30))
    until [ -s "$work/pids" ] && grep -qs 'fake: compiled before hang' "$logs/mac-debug.log"; do
        if [ "$(date +%s)" -ge "$deadline" ]; then
            bad "the fake never hung"
            return 1
        fi
        sleep 0.1
    done
}

# gone [seconds]: the hang fake's three processes ended.
gone() {
    if [ ! -s "$work/pids" ] || [ "$(wc -l < "$work/pids")" -ne 3 ]; then
        bad "fake never recorded its processes"
        return
    fi
    deadline=$(($(date +%s) + ${1:-10}))
    while :; do
        alive=""
        for pid in $(cat "$work/pids"); do
            ! kill -0 "$pid" 2>/dev/null || alive="$alive $pid"
        done
        [ -n "$alive" ] || return 0
        if [ "$(date +%s)" -ge "$deadline" ]; then
            bad "processes still alive:$alive"
            return
        fi
        sleep 0.2
    done
}

begin() {
    case_name="$1"
    rm -rf "$wt/.build" "$work/calls" "$work/pids" "$work/pgid" "$work/rc" "$work/out" "$work/ready" "$work/slot-calls"
    git -C "$wt" checkout -q Tests/WarningBaseline.txt
}

finish() {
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
rc_of() { cat "$logs/$1.log.rc" 2>/dev/null || echo none; }
no_marker() { [ -z "$(find "$logs" -name '*.gate-failed' 2>/dev/null)" ]; }

begin "T2 a hung xcodebuild is stopped at the limit"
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

begin "T3 a hung swift test list is stopped at the limit"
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

begin "R1 a hung hosted-tests Release build is stopped at the limit"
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

begin "R2 a hung headless smoke app build is stopped at the limit"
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
    want "the hosted tests did not run under a heavy slot mark" \
        called 'xcodebuild release-host-tests mark=host-slot-'
fi
gone
finish

begin "C1 a hung invalidate clean is stopped at the limit"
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

begin "C2 the ios-simulator clean runs under the limit"
mkdir -p "$logs"
: > "$logs/ios-simulator.gate-failed"
start --quick NOIRPX_WARNING_GATE=1
if await 60; then
    want "the run did not pass" [ "$(cat "$work/rc")" = 0 ]
    want "the clean step did not pass" \
        [ "$(rc_of invalidate-ios-simulator-warning-gate-failed-)" = 0 ]
    want "the clean had no wait mark" called 'xcodebuild clean-ios mark=build-wait'
    want "a marker was left" no_marker
fi
finish

# stop_case <name> <signal> <kill target prefix>: signal a run whose build
# hangs. The prefix "-" signals checks.sh's process group, "" checks.sh alone.
stop_case() {
    begin "$1"
    start --quick NOIRPX_WARNING_GATE=1 FAKE_MAC=hang
    if hung; then
        kill "-$2" -- "$3$(cat "$work/pgid")"
        if await 30; then
            gone 30
        fi
    fi
    finish
}
stop_case "S1 SIGTERM of the process group" TERM -
stop_case "S2 SIGINT of the process group" INT -
stop_case "S3 SIGTERM of checks.sh alone" TERM ""
stop_case "S4 SIGHUP of the process group" HUP -

begin "I time queued for a build slot does not count"
start --ios FAKE_MAC=queued NOIRPX_CHECKS_BUILD_LIMIT=15
if await 120; then
    want "the queued build did not pass" [ "$(rc_of build-mac-debug)" = 0 ]
    want "a timeout was reported" lacks timeout "$work/out"
    for call in 'xcodebuild mac' 'xcodebuild ios' 'swift list-debug'; do
        want "$call had no wait mark" called "$call mark=build-wait"
    done
    want "a marker was left" no_marker
fi
finish

begin "P1 an in-time swift test list"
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

begin "P2 an in-time failing build"
start --quick NOIRPX_WARNING_GATE=1 FAKE_MAC=fail42
if await 60; then
    want "not the build's exit status" [ "$(cat "$work/rc")" = 42 ]
    want "a marker was left" no_marker
fi
finish

# baseline_case <name> <baseline line> [VAR=value...]: a run whose baseline has
# the line added, up to its gate failure.
baseline_case() {
    begin "$1"
    printf '%b\n' "$2" >> "$wt/Tests/WarningBaseline.txt"
    shift 2
    start --quick NOIRPX_WARNING_GATE=1 "$@"
}

baseline_case "M1 a grown baseline leaves no marker" '1\t-\tbranch only'
if await 60; then
    want "the gate passed" [ "$(rc_of warning-gate-mac-debug)" != 0 ]
    want "a marker was left" no_marker
fi
finish

baseline_case "M2 a malformed baseline leaves no marker" 'not a baseline'
if await 60; then
    want "the gate passed" [ "$(rc_of warning-gate-mac-debug)" != 0 ]
    want "a marker was left" no_marker
fi
finish

# Whether M3 catches a too-short drain depends on pipe buffer sizes: against a
# short join it was observed to fail for 3000-3700 flood lines. Correct code
# passes at any size.
begin "M3 a stalled reader loses no output"
( checks --quick NOIRPX_WARNING_GATE=1 FAKE_MAC=flood | { sleep 8; cat > "$work/out"; }
  echo x > "$work/rc" ) &
if await 60; then
    want "the log lacks its end" \
        sh -c 'grep . "$1" | tail -n 1 | grep -q "trailing warning"' sh "$logs/mac-debug.log"
    want "no marker for the warning" [ -e "$logs/mac-debug.gate-failed" ]
fi
finish

baseline_case "M4 a warning the branch baselined marks" '1\t-\tfresh warning' FAKE_MAC=warn
if await 60; then
    want "no marker for the warning" [ -e "$logs/mac-debug.gate-failed" ]
fi
finish

begin "W1 a run takes one heavy slot before its first step"
start --quick NOIRPX_WARNING_GATE=1 FAKE_MAC=fail42 "NOIRPX_SLOT_WRAPPER=$work/slot wrapper/with-slot"
if await 60; then
    want "not the build's exit status through the wrapper" [ "$(cat "$work/rc")" = 42 ]
    want "not one request for heavy 2" [ "$(cat "$work/slot-calls" 2>/dev/null)" = "heavy 2" ]
    want "something ran before the slot was held" [ "$(head -n 1 "$work/out")" = "fake-wrapper: heavy 2" ]
fi
finish

begin "W2 an unknown mode takes no slot"
start --bogus "NOIRPX_SLOT_WRAPPER=$work/slot wrapper/with-slot"
if await 60; then
    want "not the usage status" [ "$(cat "$work/rc")" = 2 ]
    want "a slot was requested" [ ! -e "$work/slot-calls" ]
fi
finish

begin "W3 with no variable the installed wrapper under HOME is used"
mkdir -p "$work/home/.config/opencode/skills/noirpx-loop-v2/scripts"
cp "$work/slot wrapper/with-slot" "$work/home/.config/opencode/skills/noirpx-loop-v2/scripts/with-slot.sh"
start --quick NOIRPX_WARNING_GATE=1 FAKE_MAC=fail42
if await 60; then
    want "not one request for heavy 2" [ "$(cat "$work/slot-calls" 2>/dev/null)" = "heavy 2" ]
fi
finish

begin "W4 an empty variable turns the slot off"
start --quick NOIRPX_WARNING_GATE=1 FAKE_MAC=fail42 NOIRPX_SLOT_WRAPPER=
if await 60; then
    want "not the build's exit status" [ "$(cat "$work/rc")" = 42 ]
    want "a slot was requested" [ ! -e "$work/slot-calls" ]
fi
finish
rm -rf "$work/home"

if [ -s "$failures" ]; then
    echo "test-checks-build-gate: FAIL" >&2
    cat "$failures" >&2
    exit 1
fi
echo "test-checks-build-gate: PASS"
