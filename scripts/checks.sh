#!/bin/sh
# Run verification checks for a Noirpx goal worktree.
#
# usage: scripts/checks.sh <worktree-path> [--quick|--full|--ios]
#
# Builds reuse this worktree's own directories: .build (SwiftPM's default
# scratch path), DerivedData/mac and DerivedData/ios-simulator (the Debug app
# builds README.md uses day to day) and DerivedData/mac-release (--full's
# hosted tests), so a second run with no source change is incremental. .build/
# and DerivedData/ are git-ignored and unique per worktree, so separate
# worktrees can run checks concurrently; never run two checks at once in one
# worktree (they would contend on the shared .build lock). Checks build the
# macOS app with build-for-testing (adding AppleHostTests) where README.md's
# day-to-day command uses build, into the same directory: never run a
# day-to-day build in a worktree while its checks run (the two contend for the
# build database and one fails), and relaunch an app running from
# DerivedData/mac after checks, whose build replaces its bundle.
#
# The unit tests run through scripts/run-unit-tests.py, which runs the XCTest
# cases in batches on one process per worker slot (scheduled from the
# per-test durations it records in .build/noirpx-test-timings.tsv) instead of
# `swift test --parallel`'s one process per test. It stops a hung test (see
# its --test-cpu-limit); the one xcodebuild test step has a per-test allowance.
# Hosted test steps run as build-for-testing, then test-without-building under
# scripts/hosted-test-watchdog.py, which stops the step with "test host never
# connected" when no test starts within its bound.
#
# Package.swift and the Xcode project turn every Swift warning into an error,
# so a Swift warning fails the build that compiles it. Each build writes
# .build/checks-logs/<build>.log, and scripts/warning-gate.py checks that log
# right after the build, failing on a linker or build-tool warning that
# Tests/WarningBaseline.txt lacks. The builds: package-release (--quick,
# --full) or package-debug (--ios) is `swift test list` as the unit-test step
# runs it, which then has nothing left to build; its log holds SwiftPM's stderr
# (progress and diagnostics) and the test ids go to <build>.tests beside it, off
# the screen; mac-debug (build-for-testing)
# and ios-simulator run in --full and --ios, and in --quick only with
# NOIRPX_WARNING_GATE=1, which merge-goal.sh sets when it delivers a branch
# that changes code.
#
# A tool prints its warnings only when the step that emits them runs, so a
# build that fails the gate leaves .build/checks-logs/<build>.gate-failed, and
# the next run invalidates that build alone before building it: package-<config>
# removes .build/<config> (the files at the root of .build stay); mac-debug and
# ios-simulator run xcodebuild clean on their DerivedData directory. The marker
# goes when that build passes the gate.
#
# --quick also runs scripts/test-showcase-videos.sh against the release
# CaptureComparison that the unit-test step built; --full and --ios do not.
set -eu

wt="${1:?usage: $0 <worktree-path> [--quick|--full|--ios]}"
mode="${2:---quick}"
[ -d "$wt" ] || { echo "error: worktree not found: $wt" >&2; exit 1; }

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
    step_rc=0
    "$@" || step_rc=$?
    printf '    elapsed %ss\n' "$(( $(now) - step_start ))"
    return "$step_rc"
}

# run_step runs its command with set -e off, so every command in the functions
# below handles its own failure.

xcodebuild_mac() {
    xcodebuild -project Noirpx.xcodeproj -scheme Noirpx -configuration Debug \
        -destination 'platform=macOS,arch=arm64' \
        -derivedDataPath DerivedData/mac CODE_SIGNING_ALLOWED=NO "$1"
}

xcodebuild_ios() {
    xcodebuild -project Noirpx.xcodeproj -scheme Noirpx -configuration Debug \
        -destination 'generic/platform=iOS Simulator' \
        -derivedDataPath DerivedData/ios-simulator CODE_SIGNING_ALLOWED=NO "$1"
}

# swift_test_list <config>: `swift test list` as the unit-test step runs it.
# SwiftPM writes its build progress and diagnostics to stderr and the ~2,000
# test ids to stdout; the ids go to .build/checks-logs/package-<config>.tests
# so that only the build output reaches the screen and the build log.
swift_test_list() {
    swift test list -c "$1" --scratch-path "$SCRATCH" > "$LOGS/package-$1.tests" || return $?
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
        xcodebuild_mac clean || return 1
        ;;
      ios-simulator)
        xcodebuild_ios clean || return 1
        ;;
      *)
        echo "error: unknown build '$1'" >&2
        return 1
        ;;
    esac
}

# build_and_gate <build> <command...>: build into .build/checks-logs/<build>.log
# and run the warning gate on that log; a gate failure leaves the build's
# marker, which invalidates it before the next run builds it.
build_and_gate() {
    bg_name="$1"; shift
    bg_log="$LOGS/$bg_name.log"
    bg_marker="$LOGS/$bg_name.gate-failed"
    if [ -e "$bg_marker" ]; then
        run_step "invalidate $bg_name (warning gate failed)" invalidate "$bg_name" || return $?
    fi
    run_step "build $bg_name" logged "$bg_log" "$@" || return $?
    bg_gate_rc=0
    run_step "warning gate $bg_name" python3 scripts/warning-gate.py --logs "$bg_log" || bg_gate_rc=$?
    if [ "$bg_gate_rc" -ne 0 ]; then
        : > "$bg_marker" || echo "error: cannot write gate failure marker '$bg_marker'; the next run will not rebuild $bg_name cold" >&2
        return "$bg_gate_rc"
    fi
    rm -f "$bg_marker" || return 1
}

overall_start="$(now)"

case "$mode" in
  --quick)
    run_step "warning gate self-test" sh scripts/test-warning-gate.sh
    if [ "${NOIRPX_WARNING_GATE:-0}" = 1 ]; then
        build_and_gate mac-debug xcodebuild_mac build-for-testing
        build_and_gate ios-simulator xcodebuild_ios build
    fi
    build_and_gate package-release swift_test_list release
    run_step "unit tests" python3 scripts/run-unit-tests.py -c release --scratch-path "$SCRATCH"
    run_step "showcase-videos self-test" sh scripts/test-showcase-videos.sh "$SCRATCH/release/CaptureComparison"
    run_step "hosted-test-watchdog self-test" sh scripts/test-hosted-test-watchdog.sh
    run_step "replay-gate" sh scripts/replay-gate.sh "$wt" --cross-check-only
    run_step "simcore-layout" sh scripts/simcore-layout.sh
    run_step "edit-convention" sh scripts/edit-convention-check.sh
    ;;
  --full)
    run_step "warning gate self-test" sh scripts/test-warning-gate.sh
    build_and_gate mac-debug xcodebuild_mac build-for-testing
    build_and_gate ios-simulator xcodebuild_ios build
    build_and_gate package-release swift_test_list release
    run_step "unit tests" python3 scripts/run-unit-tests.py -c release --scratch-path "$SCRATCH"
    run_step "hosted-test-watchdog self-test" sh scripts/test-hosted-test-watchdog.sh
    # The app's Metal shaders compile only at run time, and a Release-only
    # break is the one a Debug build misses, so the hosted tests run against
    # a Release build (ENABLE_TESTABILITY for @testable import).
    run_step "hosted tests macOS Release build" \
        xcodebuild -project Noirpx.xcodeproj -scheme Noirpx \
        -configuration Release -destination 'platform=macOS,arch=arm64' \
        -derivedDataPath DerivedData/mac-release CODE_SIGNING_ALLOWED=NO \
        ENABLE_TESTABILITY=YES build-for-testing
    run_step "hosted tests macOS Release" \
        python3 scripts/hosted-test-watchdog.py --host-executable \
        "$PWD/DerivedData/mac-release/Build/Products/Release/Noirpx.app/Contents/MacOS/Noirpx" -- \
        xcodebuild -project Noirpx.xcodeproj -scheme Noirpx \
        -configuration Release -destination 'platform=macOS,arch=arm64' \
        -derivedDataPath DerivedData/mac-release CODE_SIGNING_ALLOWED=NO \
        ENABLE_TESTABILITY=YES test-without-building \
        -only-testing:AppleHostTests/MetalRendererTests \
        -only-testing:AppleHostTests/HeadlessStateRouteTests \
        -only-testing:AppleHostTests/GameModelDisplayStateTests \
        -only-testing:AppleHostTests/CraftingDeliveryTests \
        -only-testing:AppleHostTests/SaveFolderIsolationTests \
        -only-testing:AppleHostTests/WorkerWandOwnershipTests \
        -parallel-testing-enabled NO \
        -test-timeouts-enabled YES -default-test-execution-time-allowance 1800
    run_step "simcore-layout" sh scripts/simcore-layout.sh
    run_step "edit-convention" sh scripts/edit-convention-check.sh
    ;;
  --ios)
    run_step "warning gate self-test" sh scripts/test-warning-gate.sh
    build_and_gate mac-debug xcodebuild_mac build-for-testing
    build_and_gate ios-simulator xcodebuild_ios build
    build_and_gate package-debug swift_test_list debug
    run_step "unit tests" python3 scripts/run-unit-tests.py -c debug --scratch-path "$SCRATCH"
    run_step "simcore-layout" sh scripts/simcore-layout.sh
    run_step "edit-convention" sh scripts/edit-convention-check.sh
    ;;
  *)
    echo "error: unknown mode $mode (use --quick, --full, or --ios)" >&2
    exit 2
    ;;
esac

printf '=== total %ss ===\n' "$(( $(now) - overall_start ))"
