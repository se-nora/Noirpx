#!/bin/sh
# Run verification checks for a Noirpx goal worktree.
#
# usage: scripts/checks.sh <worktree-path> [--quick|--full|--rerun|--scripts|--ios]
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
# <build>.tests beside it, off the screen; mac-debug (build-for-testing) and
# ios-simulator run in --full, --rerun and --ios, and in --quick only with
# NOIRPX_WARNING_GATE=1, which merge-goal.sh sets when it delivers a branch
# that changes code.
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
# itself gets SIGKILL, sent to it alone or to checks.sh's whole process group:
# the command runs in a session of its own and keeps running.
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
# --full runs every automated test and is the merge gate. --quick is the
# faster check for work in progress: no slow tier, no app host tests. It runs
# the static checks and the test inventory first, and the
# hosted-test-watchdog and footprint-run self-tests only when scripts/ differs
# from where the branch left main (committed, uncommitted or untracked), or
# when git cannot tell.
# --rerun is the short gate for a branch that passed --full before main moved:
# the static checks, the test inventory, every build --full does (the hosted
# test bundle included, not run) with the warning gate, and all unit tests with
# the slow tier. No hosted tests, ThreadSanitizer replay or script self-tests.
# --scripts is the gate for a branch that changes only files directly in
# scripts/, which no build and no Swift test reads (a subfolder may hold test
# input: hosted tests drive scripts/headless-states/). It runs the static checks,
# the test inventory and every script self-test. It builds nothing of this
# package (one self-test compiles a small fixture) and does not queue for a heavy
# slot, with one exception: when showcase-videos.sh or its self-test changed (or
# git cannot tell), it builds the CaptureComparison that self-test needs, in a
# slot.
set -eu

wt="${1:?usage: $0 <worktree-path> [--quick|--full|--rerun|--scripts|--ios]}"
mode="${2:---quick}"
[ -d "$wt" ] || { echo "error: worktree not found: $wt" >&2; exit 1; }

# Take a heavy slot before any timer or build (an unknown mode falls through to
# its error below).
installed="${HOME:-}/.config/opencode/skills/noirpx-loop-v2/scripts/with-slot.sh"
[ -x "$installed" ] || installed=""
wrapper="${NOIRPX_SLOT_WRAPPER-$installed}"
if [ -n "$wrapper" ] && [ "${NOIRPX_SLOT_SELF:-}" != "$$" ]; then
    case "$mode" in
      --quick|--full|--rerun|--ios)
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

run_step() {
    step_name="$1"; shift
    step_start="$(now)"
    step_ts="$(ts)"
    printf '=== %s ===\n' "$step_name"
    printf '    start   %s\n' "$step_ts"
    printf '    run     %s\n' "$*"
    # The output also goes to a per-step log, so a summary step can count
    # tests; the exit code travels in a file because a pipe would hide it.
    step_log="$LOGS/$(printf '%s' "$step_name" | tr -cs 'A-Za-z0-9' '-').log"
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

# skip_note <step name> <what>: say that a step was left out because <what> does
# not differ from main.
skip_note() {
    printf -- '--- skipped: %s (%s does not differ from main) ---\n' "$1" "$2"
}

# script_self_tests: the self-tests that need no build and that only --full and
# --scripts run whole. A new self-test belongs here.
script_self_tests() {
    run_step "run-unit-tests self-test" sh scripts/test-run-unit-tests.sh
    run_step "diagnose-goal-queue self-test" sh scripts/test-diagnose-goal-queue.sh
    run_step "hosted-test-watchdog self-test" sh scripts/test-hosted-test-watchdog.sh
    run_step "memory-headroom-gate self-test" sh scripts/test-memory-headroom-gate.sh
    run_step "footprint-run self-test" sh scripts/test-footprint-run.sh
    run_step "measure-audio-sink-cost self-test" sh scripts/test-measure-audio-sink-cost.sh
    run_step "bundle-music-assets self-test" sh scripts/test-bundle-music-assets.sh
    run_step "bundle-sfx-assets self-test" sh scripts/test-bundle-sfx-assets.sh
    run_step "bundle audio origin self-test" sh scripts/test-check-bundle-audio-origin.sh
    run_step "legacy-input self-test" sh scripts/test-legacy-input-check.sh
}

# build_capture_comparison: the one build of --scripts, in a heavy slot of its
# own (the wrapper runs its command as is when a slot is already held).
build_capture_comparison() {
    set -- python3 scripts/build-limit.py "CaptureComparison build" "$$" \
        swift build -c release --product CaptureComparison --scratch-path "$SCRATCH"
    [ -z "$wrapper" ] || set -- "$wrapper" heavy 2 "$@"
    "$@"
}

overall_start="$(now)"

case "$mode" in
  --quick)
    run_step "simcore-layout" sh scripts/simcore-layout.sh
    run_step "edit-convention" sh scripts/edit-convention-check.sh
    run_step "legacy-input" sh scripts/legacy-input-check.sh
    run_step "test inventory" python3 scripts/check-test-inventory.py
    run_step "warning gate self-test" sh scripts/test-warning-gate.sh
    run_step "checks build gate self-test" sh scripts/test-checks-build-gate.sh
    if [ "${NOIRPX_WARNING_GATE:-0}" = 1 ]; then
        build_and_gate mac-debug xcodebuild_mac build-for-testing
        build_and_gate ios-simulator xcodebuild_ios build
    fi
    build_and_gate package-release swift_test_list release
    run_step "unit tests" python3 scripts/run-unit-tests.py -c release --scratch-path "$SCRATCH"
    run_step "showcase-videos self-test" sh scripts/test-showcase-videos.sh "$SCRATCH/release/CaptureComparison"
    if unchanged scripts; then
        skip_note "hosted-test-watchdog self-test" scripts/
    else
        run_step "hosted-test-watchdog self-test" sh scripts/test-hosted-test-watchdog.sh
    fi
    run_step "memory-headroom-gate self-test" sh scripts/test-memory-headroom-gate.sh
    if unchanged scripts; then
        skip_note "footprint-run self-test" scripts/
    else
        run_step "footprint-run self-test" sh scripts/test-footprint-run.sh
    fi
    run_step "measure-audio-sink-cost self-test" sh scripts/test-measure-audio-sink-cost.sh
    run_step "legacy-input self-test" sh scripts/test-legacy-input-check.sh
    run_step "replay-gate" build_tool replay-gate sh scripts/replay-gate.sh "$wt" --cross-check-only
    ;;
  --full)
    # The merge gate: every automated test in the repository except
    # iOSDeviceTests (it needs a physical iPhone).
    run_step "warning gate self-test" sh scripts/test-warning-gate.sh
    run_step "checks build gate self-test" sh scripts/test-checks-build-gate.sh
    build_and_gate mac-debug xcodebuild_mac build-for-testing
    build_and_gate ios-simulator xcodebuild_ios build
    build_and_gate package-release swift_test_list release
    # Tests/skip-list.tsv names every file that may skip; the env-gated ones
    # (slow tier, benchmarks) are switched on here.
    run_step "test inventory self-test" sh scripts/test-check-test-inventory.sh
    run_step "test inventory" python3 scripts/check-test-inventory.py
    run_step "unit tests, default and slow tier" \
        env NOIRPX_SLOW_TESTS=1 NOIRPX_BENCHMARK=1 \
        python3 scripts/run-unit-tests.py -c release --scratch-path "$SCRATCH"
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
    # The phased replay gate below runs under ThreadSanitizer in its own scratch
    # path, .build/tsan.
    run_step "phased replay gate build, ThreadSanitizer" \
        build_tool phased-replay-gate-build sh scripts/phased-replay-gate.sh "$wt" --tsan-build
    # Waits up to 600 s for free memory, holding the heavy slot meanwhile. It
    # lowers the odds of a low-memory kill of the test host and guarantees nothing.
    run_step "memory headroom gate" python3 scripts/memory-headroom-gate.py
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
    # ThreadSanitizer.
    run_step "phased replay gate, ThreadSanitizer" \
        build_tool phased-replay-gate sh scripts/phased-replay-gate.sh "$wt" --tsan
    script_self_tests
    run_step "replay-gate" build_tool replay-gate sh scripts/replay-gate.sh "$wt" --cross-check-only
    run_step "bundle audio origin" python3 scripts/check-bundle-audio-origin.py \
        DerivedData/mac-release/Build/Products/Release/Noirpx.app --repo "$PWD"
    run_step "headless smoke" sh scripts/headless-smoke.sh
    run_step "simcore-layout" sh scripts/simcore-layout.sh
    run_step "edit-convention" sh scripts/edit-convention-check.sh
    run_step "legacy-input" sh scripts/legacy-input-check.sh
    run_step "test counts" python3 scripts/summarize-test-logs.py "$LOGS"
    ;;
  --rerun)
    run_step "simcore-layout" sh scripts/simcore-layout.sh
    run_step "edit-convention" sh scripts/edit-convention-check.sh
    run_step "legacy-input" sh scripts/legacy-input-check.sh
    run_step "test inventory" python3 scripts/check-test-inventory.py
    build_and_gate mac-debug xcodebuild_mac build-for-testing
    build_and_gate ios-simulator xcodebuild_ios build
    build_and_gate package-release swift_test_list release
    run_step "hosted tests macOS Release build" build_hosted_release
    run_step "headless smoke app build" build_smoke_app
    run_step "unit tests, default and slow tier" \
        env NOIRPX_SLOW_TESTS=1 NOIRPX_BENCHMARK=1 \
        python3 scripts/run-unit-tests.py -c release --scratch-path "$SCRATCH"
    ;;
  --scripts)
    run_step "simcore-layout" sh scripts/simcore-layout.sh
    run_step "edit-convention" sh scripts/edit-convention-check.sh
    run_step "legacy-input" sh scripts/legacy-input-check.sh
    run_step "test inventory" python3 scripts/check-test-inventory.py
    run_step "warning gate self-test" sh scripts/test-warning-gate.sh
    run_step "checks build gate self-test" sh scripts/test-checks-build-gate.sh
    run_step "test inventory self-test" sh scripts/test-check-test-inventory.sh
    script_self_tests
    if unchanged scripts/showcase-videos.sh scripts/test-showcase-videos.sh; then
        skip_note "showcase-videos self-test" "scripts/showcase-videos.sh with its self-test"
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
    echo "error: unknown mode $mode (use --quick, --full, --rerun, --scripts, or --ios)" >&2
    exit 2
    ;;
esac

printf '=== total %ss ===\n' "$(( $(now) - overall_start ))"
