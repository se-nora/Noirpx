#!/bin/sh
# Run verification checks for a Noirpx goal worktree.
#
# usage: scripts/checks.sh <worktree-path> [--quick|--full|--ios]
#
# Builds reuse this worktree's own .build directory (SwiftPM's default scratch
# path) and DerivedData/{mac,ios-simulator}, so a second run with no source
# change is incremental. .build/ and DerivedData/ are git-ignored and unique
# per worktree, so separate worktrees can run checks concurrently; never run
# two checks at once in one worktree (they would contend on the shared .build
# lock). Different worktrees are independent.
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

# Check Release launch for HUD errors not in logs/app-errors.log
check_release_launch_errors() {
    echo "  Building Release..."
    xcodebuild -project Noirpx.xcodeproj -scheme Noirpx \
        -configuration Release -destination 'platform=macOS,arch=arm64' \
        -derivedDataPath DerivedData/mac-release CODE_SIGNING_ALLOWED=NO build \
        >/dev/null 2>&1 || { echo "error: Release build failed" >&2; return 1; }

    APP="DerivedData/mac-release/Build/Products/Release/Noirpx.app/Contents/MacOS/Noirpx"
    [ -x "$APP" ] || { echo "error: Release app not found at $APP" >&2; return 1; }

    echo "  Launching Release app (5s timeout)..."
    # Run app with timeout, capture stderr
    LAUNCH_LOG=$(mktemp)
    timeout 5 "$APP" 2>"$LAUNCH_LOG" || true
    LAUNCH_STDERR=$(cat "$LAUNCH_LOG")
    rm -f "$LAUNCH_LOG"

    # Check for renderer initialization errors or Metal errors
    if printf '%s\n' "$LAUNCH_STDERR" | grep -q "Could not initialize renderer"; then
        echo "error: Release launch failed: 'Could not initialize renderer'" >&2
        printf '%s\n' "$LAUNCH_STDERR" | grep "Could not initialize renderer" >&2
        return 1
    fi
    if printf '%s\n' "$LAUNCH_STDERR" | grep -q "error:"; then
        # Filter known errors from logs/app-errors.log
        if [ -f "logs/app-errors.log" ]; then
            # Extract known error patterns from log (lines with "Error:" or similar)
            KNOWN_ERRORS=$(grep -E "(Error:|error:)" logs/app-errors.log 2>/dev/null | sed 's/.*Error: *//' | sed 's/.*error: *//' || true)
            UNKNOWN=0
            if printf '%s\n' "$LAUNCH_STDERR" | grep -q "error:"; then
                # Check each error line against known patterns
                printf '%s\n' "$LAUNCH_STDERR" | grep "error:" | while IFS= read -r err; do
                    MATCH=0
                    for known in $KNOWN_ERRORS; do
                        if printf '%s\n' "$err" | grep -q "$known"; then
                            MATCH=1
                            break
                        fi
                    done
                    if [ $MATCH -eq 0 ]; then
                        echo "error: New undocumented Release error detected: $err" >&2
                        echo "       Add to logs/app-errors.log or fix the error" >&2
                        UNKNOWN=1
                    fi
                done
                if [ $UNKNOWN -eq 1 ]; then
                    return 1
                fi
            fi
        else
            echo "error: Release launch produced errors but logs/app-errors.log is missing" >&2
            printf '%s\n' "$LAUNCH_STDERR" | grep "error:" >&2
            return 1
        fi
    fi

    # Verify no leftover Noirpx processes from this test
    sleep 1
    LEFTOVER=$(pgrep -fl "Noirpx" | grep -v "opencode" | grep -v "git " | grep -v "swift " | grep -v "xcodebuild" || true)
    if [ -n "$LEFTOVER" ]; then
        echo "warning: Leftover Noirpx processes detected after launch test:" >&2
        echo "$LEFTOVER" >&2
        # Don't fail on warning, but report it
    fi

    echo "  Release launch check passed"
    return 0
}

case "$mode" in
  --quick)
    run_step "swift test" swift test --parallel -c release --scratch-path "$SCRATCH"
    run_step "simcore-layout" sh scripts/simcore-layout.sh
    run_step "edit-convention" sh scripts/edit-convention-check.sh
    ;;
  --full)
    run_step "swift test" swift test --parallel -c release --scratch-path "$SCRATCH"
    run_step "xcodebuild macOS Debug" \
        xcodebuild -project Noirpx.xcodeproj -scheme Noirpx \
        -configuration Debug -destination 'platform=macOS,arch=arm64' \
        -derivedDataPath DerivedData/mac CODE_SIGNING_ALLOWED=NO build
    run_step "Release launch error check" check_release_launch_errors
    run_step "simcore-layout" sh scripts/simcore-layout.sh
    run_step "edit-convention" sh scripts/edit-convention-check.sh
    ;;
  --ios)
    run_step "swift test" swift test --parallel --scratch-path "$SCRATCH"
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