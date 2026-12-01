#!/usr/bin/env bash
# Verification script for fix-checks-edit-oldstring goal
# Checks seven verbatim anchor strings against the CURRENT scripts/checks.sh (main branch)
# Exits non-zero on any mismatch.

set -euo pipefail

REF_FILE="/Users/nora/Noirpx-worktrees/integration-main/scripts/checks.sh"

if [[ ! -f "$REF_FILE" ]]; then
    echo "ERROR: Reference file not found: $REF_FILE" >&2
    exit 1
fi

echo "Verifying checks.sh anchors against current main: $REF_FILE"
echo

# Use Python for reliable multiline matching
python3 << 'PYEOF'
import sys

with open("/Users/nora/Noirpx-worktrees/integration-main/scripts/checks.sh") as f:
    content = f.read()

# Anchor 1: Shebang and header (lines 1-12)
anchor1 = '''#!/bin/sh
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
set -eu'''
if anchor1 in content:
    print("✓ Anchor 1 (Shebang and header) matches current main")
else:
    print("✗ Anchor 1 (Shebang and header) MISMATCH in current main", file=sys.stderr)
    sys.exit(1)

# Anchor 2: Argument parsing and worktree check (lines 14-18)
anchor2 = '''wt="${1:?usage: $0 <worktree-path> [--quick|--full|--ios]}"
mode="${2:---quick}"
[ -d "$wt" ] || { echo "error: worktree not found: $wt" >&2; exit 1; }

cd "$wt"'''
if anchor2 in content:
    print("✓ Anchor 2 (Argument parsing and worktree check) matches current main")
else:
    print("✗ Anchor 2 (Argument parsing and worktree check) MISMATCH in current main", file=sys.stderr)
    sys.exit(1)

# Anchor 3: SCRATCH variable and timestamp helpers (lines 20-24)
anchor3 = '''SCRATCH=".build"

now() { date +%s; }
ts() { date '+%Y-%m-%dT%H:%M:%S'; }'''
if anchor3 in content:
    print("✓ Anchor 3 (SCRATCH variable and timestamp helpers) matches current main")
else:
    print("✗ Anchor 3 (SCRATCH variable and timestamp helpers) MISMATCH in current main", file=sys.stderr)
    sys.exit(1)

# Anchor 4: run_step function (lines 25-36)
anchor4 = r'''run_step() {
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
}'''
if anchor4 in content:
    print("✓ Anchor 4 (run_step function) matches current main")
else:
    print("✗ Anchor 4 (run_step function) MISMATCH in current main", file=sys.stderr)
    sys.exit(1)

# Anchor 5: Overall start timestamp (line 38)
anchor5 = 'overall_start="$(now)"'
if anchor5 in content:
    print("✓ Anchor 5 (Overall start timestamp) matches current main")
else:
    print("✗ Anchor 5 (Overall start timestamp) MISMATCH in current main", file=sys.stderr)
    sys.exit(1)

# Anchor 6: Case statement with three modes (lines 40-68)
anchor6 = '''case "$mode" in
  --quick)
    run_step "swift test" swift test --parallel -c release --scratch-path "$SCRATCH"
    run_step "simcore-layout" sh scripts/simcore-layout.sh
    run_step "edit-convention" sh scripts/edit-convention-check.sh
    ;;
  --full)
    run_step "swift test" swift test --parallel -c release --scratch-path "$SCRATCH"
    run_step "xcodebuild macOS Debug" \\
        xcodebuild -project Noirpx.xcodeproj -scheme Noirpx \\
        -configuration Debug -destination 'platform=macOS,arch=arm64' \\
        -derivedDataPath DerivedData/mac CODE_SIGNING_ALLOWED=NO build
    run_step "simcore-layout" sh scripts/simcore-layout.sh
    run_step "edit-convention" sh scripts/edit-convention-check.sh
    ;;
  --ios)
    run_step "swift test" swift test --parallel --scratch-path "$SCRATCH"
    run_step "xcodebuild iOS Simulator Debug" \\
        xcodebuild -project Noirpx.xcodeproj -scheme Noirpx \\
        -configuration Debug -destination 'generic/platform=iOS Simulator' \\
        -derivedDataPath DerivedData/ios-simulator CODE_SIGNING_ALLOWED=NO build
    run_step "simcore-layout" sh scripts/simcore-layout.sh
    run_step "edit-convention" sh scripts/edit-convention-check.sh
    ;;
  *)
    echo "error: unknown mode $mode (use --quick, --full, or --ios)" >&2
    exit 2
    ;;
esac'''
if anchor6 in content:
    print("✓ Anchor 6 (Case statement with three modes) matches current main")
else:
    print("✗ Anchor 6 (Case statement with three modes) MISMATCH in current main", file=sys.stderr)
    sys.exit(1)

# Anchor 7: Total elapsed time print (line 70)
anchor7 = r"""printf '=== total %ss ===\n' "$(( $(now) - overall_start ))"""
if anchor7 in content:
    print("✓ Anchor 7 (Total elapsed time print) matches current main")
else:
    print("✗ Anchor 7 (Total elapsed time print) MISMATCH in current main", file=sys.stderr)
    sys.exit(1)

print()
print("All seven anchors verified successfully against current main!")
PYEOF