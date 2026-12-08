#!/bin/sh
# Run verification checks for a Noirpx goal worktree.
#
# usage: scripts/checks.sh <worktree-path> [--quick|--full|--ios]
#
# Builds reuse this worktree's own .build directory (SwiftPM's default scratch
# path) and DerivedData/{mac,mac-release,ios-simulator}, so a second run with
# no source change is incremental. .build/ and DerivedData/ are git-ignored and unique
# per worktree, so separate worktrees can run checks concurrently; never run
# two checks at once in one worktree (they would contend on the shared .build
# lock). Different worktrees are independent.
#
# The unit tests run through scripts/run-unit-tests.py, which runs the XCTest
# cases in batches on one process per worker slot (scheduled from the
# per-test durations it records in .build/noirpx-test-timings.tsv) instead of
# `swift test --parallel`'s one process per test. It stops a hung test (see
# its --test-cpu-limit); the one xcodebuild test step has a per-test allowance.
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
    run_step "unit tests" python3 scripts/run-unit-tests.py -c release --scratch-path "$SCRATCH"
    run_step "showcase-videos self-test" sh scripts/test-showcase-videos.sh "$SCRATCH/release/CaptureComparison"
    run_step "xcodebuild iOS Simulator Debug" \
        xcodebuild -project Noirpx.xcodeproj -scheme Noirpx \
        -configuration Debug -destination 'generic/platform=iOS Simulator' \
        -derivedDataPath DerivedData/ios-simulator CODE_SIGNING_ALLOWED=NO build
    run_step "replay-gate" sh scripts/replay-gate.sh "$wt" --cross-check-only
    run_step "simcore-layout" sh scripts/simcore-layout.sh
    run_step "edit-convention" sh scripts/edit-convention-check.sh
    ;;
  --full)
    run_step "unit tests" python3 scripts/run-unit-tests.py -c release --scratch-path "$SCRATCH"
    run_step "xcodebuild macOS Debug" \
        xcodebuild -project Noirpx.xcodeproj -scheme Noirpx \
        -configuration Debug -destination 'platform=macOS,arch=arm64' \
        -derivedDataPath DerivedData/mac CODE_SIGNING_ALLOWED=NO build
    # The app's Metal shaders compile only at run time, and a Release-only
    # break is the one a Debug build misses, so the renderer test runs against
    # a Release build (ENABLE_TESTABILITY for @testable import).
    run_step "MetalRendererTests macOS Release" \
        xcodebuild -project Noirpx.xcodeproj -scheme Noirpx \
        -configuration Release -destination 'platform=macOS,arch=arm64' \
        -derivedDataPath DerivedData/mac-release CODE_SIGNING_ALLOWED=NO \
        ENABLE_TESTABILITY=YES test -only-testing:AppleHostTests/MetalRendererTests \
        -test-timeouts-enabled YES -default-test-execution-time-allowance 1800
    run_step "simcore-layout" sh scripts/simcore-layout.sh
    run_step "edit-convention" sh scripts/edit-convention-check.sh
    ;;
  --ios)
    run_step "unit tests" python3 scripts/run-unit-tests.py -c debug --scratch-path "$SCRATCH"
    run_step "xcodebuild iOS Simulator Debug" \
        xcodebuild -project Noirpx.xcodeproj -scheme Noirpx \
        -configuration Debug -destination 'generic/platform=iOS Simulator' \
        -derivedDataPath DerivedData/ios-simulator CODE_SIGNING_ALLOWED=NO build
    run_step "simcore-layout" sh scripts/simcore-layout.sh
    run_step "edit-convention" sh scripts/edit-convention-check.sh
    ;;
  *)
    echo "error: unknown mode $mode (use --quick, --full, or --ios)" >&2
    exit 2
    ;;
esac

printf '=== total %ss ===\n' "$(( $(now) - overall_start ))"