#!/bin/sh
# Run verification checks for a Noirpx goal worktree.
#
# usage: scripts/checks.sh <worktree-path> [--quick|--full|--merge|--affected|--rerun|--scripts|--ios]
#
# Builds reuse this worktree's own directories: .build (SwiftPM's default
# scratch path), DerivedData/mac and DerivedData/ios-simulator (the Debug app
# builds README.md uses day to day), DerivedData/mac-release-testable (--full's
# testable Release build, for the hosted tests) and DerivedData/mac-release
# (--full's plain Release build of the app, for the headless smoke test; --rerun
# builds both Release directories too), so a second run with no source change is
# incremental. .build/ and DerivedData/ are git-ignored and unique per
# worktree, so separate worktrees can run checks concurrently; never run two
# checks at once in one worktree (they would contend on the shared .build
# lock). Checks build the macOS app with build-for-testing (adding
# AppleHostTests) where README.md's day-to-day command uses build, into the
# same directory: never run a day-to-day build in a worktree while its checks
# run (the two contend for the build database and one fails), and relaunch an
# app running from DerivedData/mac after checks, whose build replaces its
# bundle. Likewise, never build the Release app into
# DerivedData/mac-release while --full runs in that worktree.
#
# The unit tests run through scripts/run-unit-tests.py, which runs the XCTest
# cases in batches on one process per worker slot (scheduled from the
# per-test durations it records in .build/noirpx-test-timings.tsv) instead of
# `swift test --parallel`'s one process per test. It stops a hung test (see
# its --test-cpu-limit); the one xcodebuild test step has a per-test allowance.
# --ios runs the unit tests in Debug, the other modes in Release: it is the one
# mode in which the `assert` and `#if DEBUG` checks in Sources/ run under the
# tests. Limits on CPU time or instructions are calibrated in Release; a test
# whose limit a Debug build cannot meet asserts it in Release only.
# Hosted test steps run as build-for-testing, then test-without-building under
# scripts/hosted-test-watchdog.py, which stops the step with "test host never
# connected" when no test starts within its bound. It writes the test host's
# memory per test to .build/checks-logs/hosted-memory.tsv (--memory-report).
# Before the hosted step of --full, scripts/memory-headroom-gate.py waits for
# free memory and stops the run with exit 75 when it stays short, or 70 when it
# cannot read the figures.
#
# Package.swift and the Xcode project turn every Swift warning into an error,
# so a Swift warning fails the build that compiles it. Each build writes
# .build/checks-logs/<build>.log, and scripts/warning-gate.py checks that log
# right after the build, failing on a linker or build-tool warning that
# Tests/WarningBaseline.txt lacks. The builds: package-release (--quick,
# --full, --rerun) or package-debug (--ios) is `swift test list` as the
# unit-test step runs it, which then has nothing left to build; its log holds
# SwiftPM's stderr (progress and diagnostics) and the test ids go to
# <build>.tests beside it, off the screen; mac-debug (build-for-testing) runs
# in --full, --merge, --rerun and --ios, and in --quick only with
# NOIRPX_WARNING_GATE=1, which merge-goal.sh sets when it delivers a branch
# that changes code; ios-simulator runs only in --full, which main gets
# periodically, and in --ios, which is run by hand.
#
# A tool prints its warnings only when the step that emits them runs, so a
# build whose log holds a warning the baseline lacks leaves
# .build/checks-logs/<build>.gate-failed, and the next run invalidates that
# build alone before building it: package-<config> removes .build/<config> (the
# files at the root of .build stay); mac-debug and ios-simulator run xcodebuild
# clean on their DerivedData directory. The marker goes when that build's log
# holds no such warning. A gate that fails on the baseline alone (grown,
# malformed or missing; exit 3) leaves no marker, and the log is still judged:
# against the entries that both the file and the branch's fork point on main
# list, or against whichever of the two can be read when the other cannot (none
# when neither can).
#
# Each of these builds runs under scripts/build-limit.py with a wall-clock
# limit of 3600 s (NOIRPX_CHECKS_BUILD_LIMIT overrides it); time queued for a
# loop build slot does not count. The same limit covers the xcodebuild clean
# of an invalidated app build (named "invalidate mac-debug" or "invalidate
# ios-simulator"), the two Release app builds of --full and --rerun (named after
# their steps, "hosted tests macOS Release build" and "headless smoke app
# build"), the ThreadSanitizer build of the phased replay gate
# (phased-replay-gate-build) and the two replay steps (replay-gate,
# phased-replay-gate). On the limit the command's whole process tree is killed
# and the step, and with it checks.sh, exits 124 with a "timeout" error naming
# it. A timed-out build leaves no new marker; a timed-out clean keeps the
# build's existing one, so the next run cleans again. Package invalidation is an
# rm -rf of the configuration directory and runs without a limit. The tree is also killed
# when build-limit.py gets SIGINT, SIGTERM or SIGHUP or this shell (its pid)
# is gone, but not when build-limit.py
# itself gets SIGKILL, sent to it alone or to its whole process group (that of
# checks.sh, or of its lane): the command runs in a session of its own and keeps
# running.
#
# Except with --scripts, the run re-executes itself once, after its arguments
# are checked, as `<slot wrapper> heavy 2 <this script> <args>`, whoever started
# it. The wrapper is $NOIRPX_SLOT_WRAPPER, else the loop's installed
# with-slot.sh under $HOME; with neither, or with NOIRPX_SLOT_WRAPPER set to
# nothing, the run does not queue. It holds one of the machine's heavy slots
# from before its first step to its end, so the wait for that slot is in no
# step's elapsed time, in the total or under any limit. The wrapper must exec
# its command (the pid marks the re-executed run).
#
# --full and --scripts run some of their steps in lanes: --full, once every
# build is done, the hosted tests with the ThreadSanitizer replay after them, the
# run-unit-tests self-test and the other script self-tests; --scripts the last
# two. Lanes run at the same time, the steps of one lane one after another. A
# lane's output goes to .build/checks-logs/lane-<name>.log and is printed whole,
# in the order the lanes are listed, once all have passed; until then a line
# tells of each step that starts or ends. When a lane fails, the others are
# stopped at once, and the failing lane is printed last and gives the exit code.
# Each lane has a process group of its own; scripts/stop-lanes.py stops them,
# also when checks.sh itself gets SIGINT, SIGTERM or SIGHUP, alone or with its
# process group: SIGTERM, then SIGKILL for what is left after 35 s
# (NOIRPX_CHECKS_LANE_GRACE overrides it). stop-lanes.py leaves the process group
# of checks.sh as it starts, so SIGKILL of that group after such a signal does not
# end it: it finishes alone, up to that grace and a few seconds after checks.sh is
# gone. SIGKILL of checks.sh or of its group with no signal before it, or of the
# group before stop-lanes.py has left it, leaves the lanes running.
#
# --full and --rerun set NOIRPX_BENCHMARK_GATE=1: lighting benchmarks take minimal samples.
# --full runs every automated test; main gets it periodically. --merge is the
# merge gate: --full without the iOS Simulator build and without the
# ThreadSanitizer build and replay of the phased schedule, which are named as
# skipped. What else this header says of --full holds for --merge too. --quick is the
# faster check for work in progress: no slow tier, no app host tests. It runs
# the static checks, the test inventory and the declared-read check
# (affected-checks.py reads, in every mode but --ios) first, and the
# hosted-test-watchdog and footprint-run self-tests only when scripts/ differs
# from where the branch left main (committed, uncommitted or untracked), or
# when git cannot tell.
# --rerun is the short gate for a branch that passed --merge before main moved:
# the static checks, the test inventory, the declared-read check, every build
# --merge does (the hosted test bundle included, not run) with the warning gate,
# and all unit tests with the slow tier. No hosted tests, ThreadSanitizer replay
# or script self-tests.
# --scripts is the gate for a branch that changes only files directly in
# scripts/, which no build and no Swift test reads (a subfolder may hold test
# input: hosted tests drive scripts/headless-states/). It runs the static checks,
# the test inventory, the declared-read check and every script self-test. It
# builds nothing of this package (one self-test compiles a small fixture) and
# does not queue for a heavy slot, with one exception: when showcase-videos.sh or
# its self-test changed (or git cannot tell), it builds the CaptureComparison
# that self-test needs, in a slot.
# --affected is --merge without the tests that scripts/affected-checks.py shows no
# change since main can reach: whole unit test targets, the hosted tests, the
# memory headroom gate, the snapshot churn guard, the headless smoke run and
# script self-tests. Each is named as skipped with its reason; every build stays.
# --rerun takes the same unit test targets out, --quick those and the
# self-tests. Any doubt runs everything: a list that fails or does not read as
# complete leaves nothing out, and NOIRPX_AFFECTED_CHECKS=0 never asks for one.
set -eu

wt="${1:?usage: $0 <worktree-path> [--quick|--full|--merge|--affected|--rerun|--scripts|--ios]}"
mode="${2:---quick}"
[ -d "$wt" ] || { echo "error: worktree not found: $wt" >&2; exit 1; }

lane_grace="${NOIRPX_CHECKS_LANE_GRACE-35}"
if ! printf '%s\n' "$lane_grace" | grep -qx '0*[1-9][0-9]*'; then
    echo "error: NOIRPX_CHECKS_LANE_GRACE '$lane_grace' is not a number of seconds, 1 or more" >&2
    exit 2
fi

# Take a heavy slot before any timer or build (an unknown mode falls through to
# its error below).
installed="${HOME:-}/.config/opencode/skills/noirpx-loop-v2/scripts/with-slot.sh"
[ -x "$installed" ] || installed=""
wrapper="${NOIRPX_SLOT_WRAPPER-$installed}"
if [ -n "$wrapper" ] && [ "${NOIRPX_SLOT_SELF:-}" != "$$" ]; then
    case "$mode" in
      --quick|--full|--merge|--affected|--rerun|--ios)
        export NOIRPX_SLOT_SELF="$$"
        exec "$wrapper" heavy 2 /bin/sh "$0" "$@"
        ;;
    esac
fi

cd "$wt"
root_real="$(pwd -P)"

SCRATCH=".build"
LOGS="$SCRATCH/checks-logs"
mkdir -p "$LOGS"

now() { date +%s; }
ts() { date '+%Y-%m-%dT%H:%M:%S'; }

# What affected-checks.py answered, and the steps this run leaves out on its word
# (<step name> TAB <reason>).
selection="$LOGS/selection.tsv"
left_out_list="$LOGS/left-out.tsv"

# left_out <step name>: true when the selection leaves the step out; prints why.
left_out() {
    [ -f "$left_out_list" ] || return 1
    LC_ALL=C awk -F '\t' -v name="$1" '$1 == name { print $2; found = 1; exit } END { exit !found }' "$left_out_list"
}

run_step() {
    step_name="$1"; shift
    step_log="$LOGS/$(printf '%s' "$step_name" | tr -cs 'A-Za-z0-9' '-').log"
    if step_reason="$(left_out "$step_name")"; then
        skip_note "$step_name" "$step_reason"
        # A log of an earlier run must not be counted for this one.
        rm -f "$step_log" "$step_log.rc" "$step_log.times"
        return 0
    fi
    step_start="$(now)"
    step_ts="$(ts)"
    printf '=== %s ===\n' "$step_name"
    printf '    start   %s\n' "$step_ts"
    printf '    run     %s\n' "$*"
    # The output also goes to a per-step log, so a summary step can count
    # tests; the exit code travels in a file because a pipe would hide it.
    rm -f "$step_log.rc" "$step_log.times"
    # `times` goes to a file because a command substitution resets the
    # children's counters; the pipeline's subshell starts them at zero.
    { rc=0; "$@" || rc=$?; times > "$step_log.times"; echo "$rc" > "$step_log.rc"; } 2>&1 | tee "$step_log"
    step_rc="$(cat "$step_log.rc" 2>/dev/null || echo 1)"
    printf '    elapsed %ss\n' "$(( $(now) - step_start ))"
    # User plus system time of the step's reaped children (line 2 of `times`).
    step_cpu="$(awk 'NR == 2 { split($0, t, /[ms ]+/); printf "%.0fs", t[1] * 60 + t[2] + t[3] * 60 + t[4] }' "$step_log.times" 2>/dev/null)" || step_cpu=""
    printf '    cpu     %s\n' "${step_cpu:-unknown}"
    return "$step_rc"
}

# run_step runs its command with set -e off, so every command in the functions
# below handles its own failure.

# build_tool <build> <command...>: run a command under the build limit
# (scripts/build-limit.py), named <build> in its messages; every caller names
# its build.
build_tool() {
    bt_name="$1"; shift
    python3 scripts/build-limit.py "$bt_name" "$$" "$@"
}

# xcodebuild_mac <action> <build>, xcodebuild_ios <action> <build>
xcodebuild_mac() {
    build_tool "$2" xcodebuild -project Noirpx.xcodeproj -scheme Noirpx -configuration Debug \
        -destination 'platform=macOS,arch=arm64' \
        -derivedDataPath DerivedData/mac CODE_SIGNING_ALLOWED=NO "$1"
}

xcodebuild_ios() {
    build_tool "$2" xcodebuild -project Noirpx.xcodeproj -scheme Noirpx -configuration Debug \
        -destination 'generic/platform=iOS Simulator' \
        -derivedDataPath DerivedData/ios-simulator CODE_SIGNING_ALLOWED=NO "$1"
}

# swift_test_list <config> <build>: `swift test list` as the unit-test step
# runs it. SwiftPM writes its build progress and diagnostics to stderr and the
# ~2,000 test ids to stdout; the ids go to
# .build/checks-logs/package-<config>.tests so that only the build output
# reaches the screen and the build log.
swift_test_list() {
    build_tool "$2" swift test list -c "$1" --scratch-path "$SCRATCH" > "$LOGS/package-$1.tests" || return $?
}

# logged <log> <command...>: run the command, print its output and write it to
# the log, and return the command's exit status.
logged() {
    lg_log="$1"; shift
    rm -f "$lg_log" "$lg_log.status" || return 1
    lg_tee_rc=0
    { lg_rc=0; "$@" 2>&1 || lg_rc=$?; echo "$lg_rc" > "$lg_log.status"; } | tee "$lg_log" || lg_tee_rc=$?
    lg_status=""
    [ ! -f "$lg_log.status" ] || lg_status="$(cat "$lg_log.status")" || return 1
    rm -f "$lg_log.status" || return 1
    if [ "$lg_tee_rc" -ne 0 ]; then
        echo "error: could not write build log '$lg_log'" >&2
        return 1
    fi
    case "$lg_status" in
      ''|*[!0-9]*)
        echo "error: no exit status recorded for: $*" >&2
        return 1
        ;;
    esac
    return "$lg_status"
}

# invalidate <build>: make the build's next run cold. Only that build's own
# directory goes (xcodebuild clean for the apps), never .build or DerivedData.
invalidate() {
    case "$1" in
      package-release|package-debug)
        inv_dir="$SCRATCH/${1#package-}"
        [ -e "$inv_dir" ] || return 0
        inv_real="$(cd "$inv_dir" && pwd -P)" || return 1
        case "$inv_real" in
          "$root_real/.build/"?*) ;;
          *)
            echo "error: refusing to remove '$inv_real' (not under '$root_real/.build/')" >&2
            return 1
            ;;
        esac
        rm -rf "$inv_real" || return 1
        ;;
      mac-debug)
        xcodebuild_mac clean "invalidate mac-debug" || return $?
        ;;
      ios-simulator)
        xcodebuild_ios clean "invalidate ios-simulator" || return $?
        ;;
      *)
        echo "error: unknown build '$1'" >&2
        return 1
        ;;
    esac
}

# build_and_gate <build> <command...>: build into .build/checks-logs/<build>.log
# (the command gets <build> as its last argument) and run the warning gate on
# that log; an unbaselined warning in it leaves the build's marker, which
# invalidates it before the next run builds it.
build_and_gate() {
    bg_name="$1"; shift
    bg_log="$LOGS/$bg_name.log"
    bg_marker="$LOGS/$bg_name.gate-failed"
    if [ -e "$bg_marker" ]; then
        run_step "invalidate $bg_name (warning gate failed)" invalidate "$bg_name" || return $?
    fi
    run_step "build $bg_name" logged "$bg_log" "$@" "$bg_name" || return $?
    bg_gate_rc=0
    run_step "warning gate $bg_name" python3 scripts/warning-gate.py --logs "$bg_log" || bg_gate_rc=$?
    # 3: the gate failed on the baseline alone, so a cold build has nothing to
    # repeat. Any other failure (a gate crash included) marks.
    case "$bg_gate_rc" in
      0|3) rm -f "$bg_marker" || return 1 ;;
      *) : > "$bg_marker" || echo "error: cannot write gate failure marker '$bg_marker'; the next run will not rebuild $bg_name cold" >&2 ;;
    esac
    return "$bg_gate_rc"
}

# The two Release app builds of --full and --rerun. The testable one holds the
# hosted test bundle. The plain one is kept apart from it because a build of one
# kind leaves modules the other cannot reuse ("module built without
# '-enable-testing'"); the test host cannot launch on its own anyway (no rpath
# to the embedded frameworks).
build_hosted_release() {
    build_tool "hosted tests macOS Release build" \
        xcodebuild -project Noirpx.xcodeproj -scheme Noirpx \
        -configuration Release -destination 'platform=macOS,arch=arm64' \
        -derivedDataPath DerivedData/mac-release-testable CODE_SIGNING_ALLOWED=NO \
        ENABLE_TESTABILITY=YES build-for-testing
}

build_smoke_app() {
    build_tool "headless smoke app build" \
        xcodebuild -project Noirpx.xcodeproj -scheme Noirpx \
        -configuration Release -destination 'platform=macOS,arch=arm64' \
        -derivedDataPath DerivedData/mac-release CODE_SIGNING_ALLOWED=NO build
}

# unchanged <path...>: true only when git can show that the paths hold no
# committed, uncommitted or untracked change since the branch left main.
unchanged() {
    un_base="$(git merge-base main HEAD 2>/dev/null)" || return 1
    git diff --quiet "$un_base" -- "$@" 2>/dev/null || return 1
    un_new="$(git ls-files --others --exclude-standard -- "$@" 2>/dev/null)" || return 1
    [ -z "$un_new" ]
}

# skip_note <step name> <reason>: say that a step was left out and why.
skip_note() {
    printf -- '--- skipped: %s (%s) ---\n' "$1" "$2"
}

# left_to_main <step name>: true with --merge, which leaves the step to the full
# check of main and says so.
left_to_main() {
    [ "$mode" = --merge ] || return 1
    printf -- '--- skipped: %s (runs in the full check of main) ---\n' "$1"
}

# tsan_step <run_step arguments>: a step of the ThreadSanitizer replay.
tsan_step() {
    left_to_main "$1" || run_step "$@"
}

# lane <name> <function>: run the function's steps in the background, beside the
# other lanes. lanes_wait must follow the last one.
lane_entries=""    # " <name>:<pid>" for each lane, in order
lane() {
    if [ -z "$lane_entries" ]; then
        rm -f "$LOGS/lanes.seen"
        trap 'lanes_exit $?' EXIT
        trap 'lanes_exit 143' TERM
        trap 'lanes_exit 130' INT
        trap 'lanes_exit 129' HUP
    fi
    rm -f "$LOGS/lane-$1.rc" "$LOGS/lane-$1.rc.part"
    : > "$LOGS/lane-$1.log"
    : > "$LOGS/lane-$1.shown"
    # The function is called plainly, so set -e ends the lane at a failing step.
    # Job control, for this one start, gives the lane a process group of its own,
    # led by $!, which still names what the lane started once its parent is gone.
    set -m
    ( lane_done=""; trap 'lane_end '"$1"' $?' EXIT; "$2"; lane_done=1 ) \
        > "$LOGS/lane-$1.log" 2>&1 < /dev/null &
    set +m
    lane_entries="$lane_entries $1:$!"
}

# lane_end <name> <status>: a lane's EXIT trap. The rename makes the exit code
# appear whole. bash 3.2 gives the trap status 0 when set -u ends a subshell.
lane_end() {
    [ -n "$lane_done" ] || [ "$2" -ne 0 ] || set -- "$1" 1
    echo "$2" > "$LOGS/lane-$1.rc.part"
    mv "$LOGS/lane-$1.rc.part" "$LOGS/lane-$1.rc"
}

lane_pids() { for lp_entry in $lane_entries; do echo "${lp_entry#*:}"; done; }

# stop_lanes: end every process of the lanes. $! may be a lane that a signal kept
# out of lane_entries; stop-lanes.py ignores a pid that is no child of this shell.
stop_lanes() {
    [ -n "$lane_entries$!" ] || return 0
    python3 scripts/stop-lanes.py stop --grace "$lane_grace" \
        --seen "$LOGS/lanes.seen" $(lane_pids) $!
}

# lanes_exit <status>: every exit of checks.sh while lanes may run. A signal
# handler calls it too instead of exit: an exit in a handler that a signal starts
# inside the EXIT trap would end the shell there. A child just forked runs the
# handler for a signal that reached it before it reset its traps; $$ names
# checks.sh there too, so only the shell whose own pid it is stops the lanes.
lanes_exit() {
    trap '' TERM INT HUP
    trap - EXIT
    [ "$(exec sh -c 'echo $PPID')" = "$$" ] || exit "$1"
    # +m: the signal may have arrived while lane() had job control on.
    set +eu +m
    stop_lanes
    echo "checks.sh: stopped before its lanes ended; their output is in $LOGS/lane-*.log" >&2
    [ "$1" -ne 0 ] || exit 1
    exit "$1"
}

# lane_progress <name>: print a line for each step that the lane has started or
# ended since the last call.
lane_progress() {
    LC_ALL=C awk -v lane="$1" '
        /^    start   / && header != "" { step = header; print "    lane " lane ": " step " started" }
        /^    elapsed [0-9]+s$/ && step != "" { print "    lane " lane ": " step " ended"; step = "" }
        { header = "" }
        /^=== .* ===$/ { header = substr($0, 5, length($0) - 8) }' \
        "$LOGS/lane-$1.log" > "$LOGS/lane-$1.shown.part"
    tail -n "+$(($(wc -l < "$LOGS/lane-$1.shown") + 1))" "$LOGS/lane-$1.shown.part"
    mv "$LOGS/lane-$1.shown.part" "$LOGS/lane-$1.shown"
}

# print_lane <name>: the lane's output, ended by a newline so that the next
# header starts a line.
print_lane() {
    cat "$LOGS/lane-$1.log"
    [ -z "$(tail -c 1 "$LOGS/lane-$1.log")" ] || echo
}

# lanes_wait: wait for the lanes and print their output; exit if one failed.
lanes_wait() {
    lw_note="$(now)"
    while :; do
        python3 scripts/stop-lanes.py record --seen "$LOGS/lanes.seen" $(lane_pids) || :
        lw_running=""; lw_failed=""
        for lw_entry in $lane_entries; do
            lw_name="${lw_entry%:*}"
            # A lane writes its exit code before it ends, so whether it runs is
            # read before the code: one that is gone without a code was killed.
            lw_alive=1
            kill -0 "${lw_entry#*:}" 2>/dev/null || lw_alive=""
            if [ -e "$LOGS/lane-$lw_name.rc" ]; then
                [ "$(cat "$LOGS/lane-$lw_name.rc")" = 0 ] || lw_failed="$lw_failed $lw_entry"
            elif [ -n "$lw_alive" ]; then
                lw_running="$lw_running $lw_entry"
            else
                lw_failed="$lw_failed $lw_entry"
            fi
            lane_progress "$lw_name"
        done
        [ -z "$lw_failed" ] || lanes_failed
        [ -n "$lw_running" ] || break
        if [ "$(($(now) - lw_note))" -ge 60 ]; then
            echo "    lanes running: $(lane_list $lw_running)"
            lw_note="$(now)"
        fi
        # In the background, so that a signal is handled at once.
        sleep 2 > /dev/null 2>&1 &
        wait "$!" || :
    done
    trap - EXIT TERM INT HUP
    for lw_entry in $lane_entries; do print_lane "${lw_entry%:*}"; done
    lane_entries=""
}

# lane_list <entry...>: "lane a, lane b"
lane_list() {
    ll_text=""
    for ll_entry in "$@"; do ll_text="$ll_text, lane ${ll_entry%:*}"; done
    echo "${ll_text#, }"
}

# lanes_failed: stop the lanes in $lw_running, print every lane, the first one of
# $lw_failed last, and exit with its code.
lanes_failed() {
    stop_lanes || :
    lf_lost=""
    for lf_entry in $lw_failed; do
        [ ! -e "$LOGS/lane-${lf_entry%:*}.rc" ] || continue
        lf_lost="$lf_lost $lf_entry"
        lf_rc=0
        wait "${lf_entry#*:}" || lf_rc=$?
        [ "$lf_rc" -ne 0 ] || lf_rc=1
        echo "$lf_rc" > "$LOGS/lane-${lf_entry%:*}.rc"
    done
    trap - EXIT TERM INT HUP
    lf_first="${lw_failed# }"
    lf_first="${lf_first%% *}"
    for lf_entry in $lane_entries; do
        [ "$lf_entry" != "$lf_first" ] || continue
        lf_name="${lf_entry%:*}"
        lf_rc="$(cat "$LOGS/lane-$lf_name.rc" 2>/dev/null || echo unknown)"
        print_lane "$lf_name"
        case "$lw_failed " in
          *" $lf_entry "*) echo "--- lane $lf_name failed with exit $lf_rc ---" ;;
          *) [ "$lf_rc" = 0 ] || echo "--- stopped: $(lane_list $lw_failed) failed ---" ;;
        esac
    done
    lf_name="${lf_first%:*}"
    lf_reason=""
    case "$lf_lost " in
      *" $lf_first "*) lf_reason="ended without an exit code" ;;
      *) [ -s "$LOGS/lane-$lf_name.shown" ] || lf_reason="failed before its first step" ;;
    esac
    if [ -n "$lf_reason" ]; then
        # The run's last header names what failed: here the lane itself.
        printf '=== lane %s ===\n    start   %s\n    reason  %s\n' "$lf_name" "$(ts)" "$lf_reason"
        print_lane "$lf_name" | LC_ALL=C sed 's/^===/    ===/'
    else
        print_lane "$lf_name"
    fi
    exit "$(cat "$LOGS/lane-$lf_name.rc")"
}

# The lanes of --full; --scripts runs the last two. A new self-test that needs no
# build belongs in script_self_tests.
hosted_lane() {
    run_step "hosted tests macOS Release (all AppleHostTests)" \
        python3 scripts/hosted-test-watchdog.py --host-executable \
        "$PWD/DerivedData/mac-release-testable/Build/Products/Release/Noirpx.app/Contents/MacOS/Noirpx" \
        --memory-report "$LOGS/hosted-memory.tsv" -- \
        xcodebuild -project Noirpx.xcodeproj -scheme Noirpx \
        -configuration Release -destination 'platform=macOS,arch=arm64' \
        -derivedDataPath DerivedData/mac-release-testable CODE_SIGNING_ALLOWED=NO \
        ENABLE_TESTABILITY=YES test-without-building \
        -only-testing:AppleHostTests \
        -parallel-testing-enabled NO \
        -test-timeouts-enabled YES -default-test-execution-time-allowance 1800
    # The phased schedule runs units on several threads: the replay gate under
    # ThreadSanitizer. After the hosted tests, not beside them: the memory
    # headroom gate waits for the hosted tests' need alone, and the peak of
    # the ThreadSanitizer process has not been measured.
    tsan_step "phased replay gate, ThreadSanitizer" \
        build_tool phased-replay-gate sh scripts/phased-replay-gate.sh "$wt" --tsan
}

runner_self_tests() {
    run_step "run-unit-tests self-test" sh scripts/test-run-unit-tests.sh
}

script_self_tests() {
    run_step "diagnose-goal-queue self-test" sh scripts/test-diagnose-goal-queue.sh
    run_step "hosted-test-watchdog self-test" sh scripts/test-hosted-test-watchdog.sh
    run_step "memory-headroom-gate self-test" sh scripts/test-memory-headroom-gate.sh
    run_step "footprint-run self-test" sh scripts/test-footprint-run.sh
    run_step "measure-audio-sink-cost self-test" sh scripts/test-measure-audio-sink-cost.sh
    run_step "bundle-music-assets self-test" sh scripts/test-bundle-music-assets.sh
    run_step "bundle-sfx-assets self-test" sh scripts/test-bundle-sfx-assets.sh
    run_step "bundle audio origin self-test" sh scripts/test-check-bundle-audio-origin.sh
    run_step "legacy-input self-test" sh scripts/test-legacy-input-check.sh
    run_step "affected-checks self-test" sh scripts/test-affected-checks.sh
}

# build_capture_comparison: the one build of --scripts, in a heavy slot of its
# own (the wrapper runs its command as is when a slot is already held).
build_capture_comparison() {
    set -- python3 scripts/build-limit.py "CaptureComparison build" "$$" \
        swift build -c release --product CaptureComparison --scratch-path "$SCRATCH"
    [ -z "$wrapper" ] || set -- "$wrapper" heavy 2 "$@"
    "$@"
}

# selection_is_complete: true when $selection is a whole answer of
# `affected-checks.py list`: its header, well-formed lines with at least one unit
# test target and no name twice, and an end line holding their count.
selection_is_complete() {
    LC_ALL=C awk -F '\t' '
        NR == 1 { if ($0 != "affected-checks 1") bad = 1; next }
        ended { bad = 1 }
        $1 == "end" { if (NF != 2 || $2 != (items + 0) "") bad = 1; ended = 1; next }
        NF != 4 || $1 !~ /^(unit|step|self-test)$/ || $2 !~ /^(run|skip)$/ || $3 == "" || $4 == "" { bad = 1; next }
        $1 == "unit" { if ($3 !~ /^[A-Za-z0-9_]+$/) bad = 1; units++ }
        seen[$1 FS $3]++ { bad = 1 }
        { items++ }
        END { exit bad || !ended || !units }
    ' "$selection"
}

# select_affected: ask what no change since main reaches. Names the unit test
# targets left out, sets unit_filter to the ones left in and writes
# $left_out_list. Any doubt leaves nothing out.
select_affected() {
    if [ "${NOIRPX_AFFECTED_CHECKS:-1}" = 0 ]; then
        echo "--- selection: off (NOIRPX_AFFECTED_CHECKS=0); everything runs ---"
        return 0
    fi
    sa_rc=0
    python3 scripts/affected-checks.py list "$root_real" > "$selection" 2> "$selection.err" || sa_rc=$?
    sa_cause=""
    if [ "$sa_rc" -ne 0 ]; then
        sa_cause="$(sed -n 's/^error: //; $p' "$selection.err")"
        [ -n "$sa_cause" ] || sa_cause="affected-checks.py list failed with exit $sa_rc"
    elif ! selection_is_complete; then
        sa_cause="affected-checks.py list gave an incomplete or malformed answer"
    fi
    if [ -n "$sa_cause" ]; then
        printf -- '--- selection: %s; everything runs ---\n' "$sa_cause"
        return 0
    fi
    # Besides unit test targets, --affected leaves out steps and script
    # self-tests, --quick self-tests, --rerun nothing.
    sa_kinds=" "
    [ "$requested_mode" != --affected ] || sa_kinds=" step self-test "
    [ "$requested_mode" != --quick ] || sa_kinds=" self-test "
    LC_ALL=C awk -F '\t' -v kinds="$sa_kinds" \
        '$2 == "skip" && index(kinds, " " $1 " ") { print $3 "\t" $4 }' "$selection" > "$left_out_list"
    sa_out="$(LC_ALL=C awk -F '\t' \
        '$1 == "unit" && $2 == "skip" { printf "--- skipped: unit tests %s (%s) ---\n", $3, $4 }' "$selection")"
    [ -n "$sa_out" ] || return 0
    printf '%s\n' "$sa_out"
    sa_run="$(LC_ALL=C awk -F '\t' '$1 == "unit" && $2 == "run" { printf "%s%s", bar, $3; bar = "|" }' "$selection")"
    if [ -n "$sa_run" ]; then
        unit_filter="^($sa_run)[./]"
    else
        # No filter matches nothing, so the unit test step itself is left out
        # (under either of its names).
        sa_reason="no changed file reaches any unit test target"
        printf '%s\t%s\n' "unit tests" "$sa_reason" "unit tests, default and slow tier" "$sa_reason" \
            >> "$left_out_list"
    fi
}

overall_start="$(now)"

# --affected runs the --merge body with a selection. A list left by an earlier
# run never leaves a step out.
requested_mode="$mode"
[ "$mode" != --affected ] || mode=--merge
unit_filter=""
rm -f "$selection" "$left_out_list"
if [ "$requested_mode" = --affected ] || [ "$requested_mode" = --rerun ] || [ "$requested_mode" = --quick ]; then
    select_affected
fi

case "$mode" in
  --quick)
    run_step "simcore-layout" sh scripts/simcore-layout.sh
    run_step "edit-convention" sh scripts/edit-convention-check.sh
    run_step "legacy-input" sh scripts/legacy-input-check.sh
    run_step "test inventory" python3 scripts/check-test-inventory.py
    run_step "declared reads" python3 scripts/affected-checks.py reads .
    run_step "warning gate self-test" sh scripts/test-warning-gate.sh
    run_step "checks build gate self-test" sh scripts/test-checks-build-gate.sh
    if [ "${NOIRPX_WARNING_GATE:-0}" = 1 ]; then
        build_and_gate mac-debug xcodebuild_mac build-for-testing
    fi
    build_and_gate package-release swift_test_list release
    run_step "unit tests" python3 scripts/run-unit-tests.py -c release --scratch-path "$SCRATCH" \
        ${unit_filter:+--filter "$unit_filter"}
    run_step "showcase-videos self-test" sh scripts/test-showcase-videos.sh "$SCRATCH/release/CaptureComparison"
    if unchanged scripts; then
        skip_note "hosted-test-watchdog self-test" "scripts/ does not differ from main"
    else
        run_step "hosted-test-watchdog self-test" sh scripts/test-hosted-test-watchdog.sh
    fi
    run_step "memory-headroom-gate self-test" sh scripts/test-memory-headroom-gate.sh
    if unchanged scripts; then
        skip_note "footprint-run self-test" "scripts/ does not differ from main"
    else
        run_step "footprint-run self-test" sh scripts/test-footprint-run.sh
    fi
    run_step "measure-audio-sink-cost self-test" sh scripts/test-measure-audio-sink-cost.sh
    run_step "legacy-input self-test" sh scripts/test-legacy-input-check.sh
    run_step "replay-gate" build_tool replay-gate sh scripts/replay-gate.sh "$wt" --cross-check-only
    ;;
  --full|--merge)
    # Every automated test in the repository except iOSDeviceTests (it needs a
    # physical iPhone) and, with --merge, the ThreadSanitizer replay. --merge
    # leaves out the iOS Simulator build too.
    run_step "warning gate self-test" sh scripts/test-warning-gate.sh
    run_step "checks build gate self-test" sh scripts/test-checks-build-gate.sh
    build_and_gate mac-debug xcodebuild_mac build-for-testing
    left_to_main "build ios-simulator" || build_and_gate ios-simulator xcodebuild_ios build
    build_and_gate package-release swift_test_list release
    # Tests/skip-list.tsv names every file that may skip; the env-gated ones
    # (slow tier, benchmarks) are switched on here.
    run_step "test inventory self-test" sh scripts/test-check-test-inventory.sh
    run_step "test inventory" python3 scripts/check-test-inventory.py
    run_step "declared reads" python3 scripts/affected-checks.py reads .
    run_step "unit tests, default and slow tier" \
        env NOIRPX_SLOW_TESTS=1 NOIRPX_BENCHMARK=1 NOIRPX_BENCHMARK_GATE=1 \
        python3 scripts/run-unit-tests.py -c release --scratch-path "$SCRATCH" \
        ${unit_filter:+--filter "$unit_filter"}
    # Per-tick chunk array reallocation while published snapshots are held, and
    # the total bytes a tick allocates on the publish path (app retention). The
    # budgets sit in Sources/SimBenchmark/SnapshotChurnBenchmark.swift.
    run_step "snapshot churn guard" "$SCRATCH/release/SimBenchmark" --snapshot-churn
    run_step "showcase-videos self-test" sh scripts/test-showcase-videos.sh "$SCRATCH/release/CaptureComparison"
    # The app's Metal shaders compile only at run time, and a Release-only
    # break is the one a Debug build misses, so the hosted tests run against
    # a Release build (ENABLE_TESTABILITY for @testable import).
    run_step "hosted tests macOS Release build" build_hosted_release
    # The smoke test drives a plain Release build in DerivedData/mac-release
    # through the app's headless mode.
    run_step "headless smoke app build" build_smoke_app
    # The phased replay gate of the hosted lane runs in its own scratch path,
    # .build/tsan.
    tsan_step "phased replay gate build, ThreadSanitizer" \
        build_tool phased-replay-gate-build sh scripts/phased-replay-gate.sh "$wt" --tsan-build
    # Waits up to 600 s for free memory, holding the heavy slot meanwhile. It
    # lowers the odds of a low-memory kill of the test host and guarantees nothing.
    run_step "memory headroom gate" python3 scripts/memory-headroom-gate.py
    lane hosted hosted_lane
    lane runner-self-test runner_self_tests
    lane script-self-tests script_self_tests
    lanes_wait
    run_step "replay-gate" build_tool replay-gate sh scripts/replay-gate.sh "$wt" --cross-check-only
    run_step "bundle audio origin" python3 scripts/check-bundle-audio-origin.py \
        DerivedData/mac-release/Build/Products/Release/Noirpx.app --repo "$PWD"
    run_step "headless smoke" sh scripts/headless-smoke.sh
    run_step "simcore-layout" sh scripts/simcore-layout.sh
    run_step "edit-convention" sh scripts/edit-convention-check.sh
    run_step "legacy-input" sh scripts/legacy-input-check.sh
    # A test step that was left out has no log to count.
    counts_left_out=""
    ! left_out "unit tests, default and slow tier" > /dev/null || counts_left_out="--left-out unit"
    ! left_out "hosted tests macOS Release (all AppleHostTests)" > /dev/null ||
        counts_left_out="$counts_left_out --left-out hosted"
    run_step "test counts" python3 scripts/summarize-test-logs.py "$LOGS" $counts_left_out
    ;;
  --rerun)
    run_step "simcore-layout" sh scripts/simcore-layout.sh
    run_step "edit-convention" sh scripts/edit-convention-check.sh
    run_step "legacy-input" sh scripts/legacy-input-check.sh
    run_step "test inventory" python3 scripts/check-test-inventory.py
    run_step "declared reads" python3 scripts/affected-checks.py reads .
    build_and_gate mac-debug xcodebuild_mac build-for-testing
    build_and_gate package-release swift_test_list release
    run_step "hosted tests macOS Release build" build_hosted_release
    run_step "headless smoke app build" build_smoke_app
    run_step "unit tests, default and slow tier" \
        env NOIRPX_SLOW_TESTS=1 NOIRPX_BENCHMARK=1 NOIRPX_BENCHMARK_GATE=1 \
        python3 scripts/run-unit-tests.py -c release --scratch-path "$SCRATCH" \
        ${unit_filter:+--filter "$unit_filter"}
    ;;
  --scripts)
    run_step "simcore-layout" sh scripts/simcore-layout.sh
    run_step "edit-convention" sh scripts/edit-convention-check.sh
    run_step "legacy-input" sh scripts/legacy-input-check.sh
    run_step "test inventory" python3 scripts/check-test-inventory.py
    run_step "declared reads" python3 scripts/affected-checks.py reads .
    run_step "warning gate self-test" sh scripts/test-warning-gate.sh
    run_step "checks build gate self-test" sh scripts/test-checks-build-gate.sh
    run_step "test inventory self-test" sh scripts/test-check-test-inventory.sh
    lane runner-self-test runner_self_tests
    lane script-self-tests script_self_tests
    lanes_wait
    if unchanged scripts/showcase-videos.sh scripts/test-showcase-videos.sh; then
        skip_note "showcase-videos self-test" "scripts/showcase-videos.sh with its self-test does not differ from main"
    else
        run_step "CaptureComparison build" build_capture_comparison
        run_step "showcase-videos self-test" sh scripts/test-showcase-videos.sh "$SCRATCH/release/CaptureComparison"
    fi
    ;;
  --ios)
    run_step "warning gate self-test" sh scripts/test-warning-gate.sh
    run_step "checks build gate self-test" sh scripts/test-checks-build-gate.sh
    run_step "legacy-input self-test" sh scripts/test-legacy-input-check.sh
    build_and_gate mac-debug xcodebuild_mac build-for-testing
    build_and_gate ios-simulator xcodebuild_ios build
    build_and_gate package-debug swift_test_list debug
    run_step "unit tests" python3 scripts/run-unit-tests.py -c debug --scratch-path "$SCRATCH"
    run_step "simcore-layout" sh scripts/simcore-layout.sh
    run_step "edit-convention" sh scripts/edit-convention-check.sh
    run_step "legacy-input" sh scripts/legacy-input-check.sh
    ;;
  *)
    echo "error: unknown mode $mode (use --quick, --full, --merge, --affected, --rerun, --scripts, or --ios)" >&2
    exit 2
    ;;
esac

printf '=== total %ss ===\n' "$(( $(now) - overall_start ))"
