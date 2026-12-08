#!/bin/sh
# Run verification checks for a Noirpx goal worktree.
#
# usage: scripts/checks.sh <worktree-path> [--quick|--full|--ios]
#
# The unit-test and hosted-test builds reuse this worktree's own .build
# directory (SwiftPM's default scratch path) and DerivedData/mac-release, so a
# second run with no source change is incremental. The warning gate's three
# builds are always clean and live in .build/warning-gate/. .build/ and
# DerivedData/ are git-ignored and unique per worktree, so separate worktrees
# can run checks concurrently; never run two checks at once in one worktree
# (they would contend on the shared .build lock). Different worktrees are independent.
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
# scripts/warning-gate.py makes clean builds of the package with its tests, the
# macOS app and the iOS app, and fails when their warnings differ from
# Tests/WarningBaseline.txt. --full and --ios always run it first. --quick runs
# it only with NOIRPX_WARNING_GATE=1, which merge-goal.sh sets when it delivers
# a branch that changes code.
#
# --quick also runs scripts/test-showcase-videos.sh against the release
# CaptureComparison that the unit-test step built; --full and --ios do not.
set -eu

wt="${1:?usage: $0 <worktree-path> [--quick|--full|--ios]}"
mode="${2:---quick}"
[ -d "$wt" ] || { echo "error: worktree not found: $wt" >&2; exit 1; }

cd "$wt"

SCRATCH=".build"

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

overall_start="$(now)"

case "$mode" in
  --quick)
    run_step "warning gate self-test" sh scripts/test-warning-gate.sh
    if [ "${NOIRPX_WARNING_GATE:-0}" = 1 ]; then
        run_step "warning gate" python3 scripts/warning-gate.py
    fi
    run_step "unit tests" python3 scripts/run-unit-tests.py -c release --scratch-path "$SCRATCH"
    run_step "showcase-videos self-test" sh scripts/test-showcase-videos.sh "$SCRATCH/release/CaptureComparison"
    run_step "hosted-test-watchdog self-test" sh scripts/test-hosted-test-watchdog.sh
    run_step "replay-gate" sh scripts/replay-gate.sh "$wt" --cross-check-only
    run_step "simcore-layout" sh scripts/simcore-layout.sh
    run_step "edit-convention" sh scripts/edit-convention-check.sh
    ;;
  --full)
    run_step "warning gate self-test" sh scripts/test-warning-gate.sh
    run_step "warning gate" python3 scripts/warning-gate.py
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
        -parallel-testing-enabled NO \
        -test-timeouts-enabled YES -default-test-execution-time-allowance 1800
    run_step "simcore-layout" sh scripts/simcore-layout.sh
    run_step "edit-convention" sh scripts/edit-convention-check.sh
    ;;
  --ios)
    run_step "warning gate self-test" sh scripts/test-warning-gate.sh
    run_step "warning gate" python3 scripts/warning-gate.py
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