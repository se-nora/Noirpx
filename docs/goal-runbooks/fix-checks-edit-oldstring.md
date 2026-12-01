# Goal runbook: fix-checks-edit-oldstring

Pre-read-verified edit-anchor runbook for the `checks-edit-oldstring-fix` goal's `scripts/checks.sh` pass. Consumed by the implementer so its edit `oldString` values match the current file content on main and avoid `pass-tool :: edit :: N: ...` failures.

Status: committed deliverable of goal `checks-edit-oldstring-fix` (infra/tests-infra fix only, no gameplay effect).

## Target file

`scripts/checks.sh` — target path relative to the repo root.

Reference (current main): `/Users/nora/Noirpx-worktrees/integration-main/scripts/checks.sh` — verified 70 lines in this session, file ends with a newline.

## Self-check grep table (run against the current main file before any edit)

```sh
F=/Users/nora/Noirpx-worktrees/integration-main/scripts/checks.sh
grep -c '' "$F"                                          # 70 (file ends with newline)
grep -n '^#!/bin/sh' "$F"                                # line 1 (single occurrence)
grep -n '^wt="${1:' "$F"                                 # line 15 (single occurrence)
grep -n '^mode="${2:' "$F"                               # line 16 (single occurrence)
grep -n '^SCRATCH=' "$F"                                 # line 20 (single occurrence)
grep -n '^now() {' "$F"                                  # line 22 (single occurrence)
grep -n '^ts() {' "$F"                                   # line 23 (single occurrence)
grep -n '^run_step() {' "$F"                             # line 25 (single occurrence)
grep -n 'overall_start="\$(now)"' "$F"                   # line 38 (single occurrence)
grep -n 'case "\$mode" in' "$F"                          # line 40 (single occurrence)
grep -n '\-\-quick)' "$F"                                # line 41 (single occurrence)
grep -n '\-\-full)' "$F"                                 # line 46 (single occurrence)
grep -n '\-\-ios)' "$F"                                  # line 55 (single occurrence
grep -n 'swift test --parallel -c release' "$F"          # line 42, 47 (two occurrences)
grep -n 'xcodebuild.*macOS.*Debug' "$F"                  # line 48 (single occurrence)
grep -n 'xcodebuild.*iOS Simulator.*Debug' "$F"          # line 57 (single occurrence)
grep -n 'simcore-layout' "$F"                            # line 43, 52, 61 (three occurrences)
grep -n 'edit-convention' "$F"                           # line 44, 53, 62 (three occurrences)
grep -n 'total' "$F"                                     # line 70 (single occurrence)
```

Line numbers above are guidance only; verbatim strings are the anchors.

## Mandatory pre-read mandate

Before every `edit`, re-`read` the file immediately before editing and copy `oldString` exactly from the fresh read (whitespace, indentation, line endings). Line numbers above are guidance only; verbatim strings are the anchors. After a failed edit, re-read before retrying. Never call `edit` with `oldString == newString` (AGENTS.md: a no-op is forbidden). No `oldString`/`newString` block in this runbook may contain an ellipsis — every block is complete text, character-for-character.

## Verbatim anchor strings (copied verbatim from current main)

### Anchor 1 — Shebang and header (lines 1–12) — SINGLE occurrence (unique block)

```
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
```

### Anchor 2 — Argument parsing and worktree check (lines 14–18) — SINGLE occurrence (unique block)

```
wt="${1:?usage: $0 <worktree-path> [--quick|--full|--ios]}"
mode="${2:---quick}"
[ -d "$wt" ] || { echo "error: worktree not found: $wt" >&2; exit 1; }

cd "$wt"
```

### Anchor 3 — SCRATCH variable and timestamp helpers (lines 20–24) — SINGLE occurrence (unique block)

```
SCRATCH=".build"

now() { date +%s; }
ts() { date '+%Y-%m-%dT%H:%M:%S'; }
```

### Anchor 4 — run_step function (lines 25–36) — SINGLE occurrence (unique block)

```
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
```

### Anchor 5 — Overall start timestamp (line 38) — SINGLE occurrence (unique)

```
overall_start="$(now)"
```

### Anchor 6 — Case statement with three modes (lines 40–68) — SINGLE occurrence (unique block)

```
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
```

### Anchor 7 — Total elapsed time print (line 70) — SINGLE occurrence (unique)

```
printf '=== total %ss ===\n' "$(( $(now) - overall_start ))"
```

## Verification script reference

Run the in-repo verification script after edits to confirm anchors still match:

```sh
./scripts/verify-checks-anchors.sh
```

The script checks the anchors against the current `scripts/checks.sh` and exits non-zero on any mismatch.

## What this goal does NOT do

- No change to `scripts/checks.sh` on main or in this worktree (`git diff main...HEAD -- scripts/checks.sh` empty at merge).
- No change to any game source or `Tests/` file (`git diff main...HEAD -- Sources/` empty at merge; `git diff main...HEAD -- Tests/` empty at merge).
- No gameplay, build, or test logic change (only anchors are recorded; `scripts/checks.sh` behavior is untouched).
- No version bump (this goal is docs-only, no visual/gameplay effect; `MARKETING_VERSION` unchanged by this goal, matching the `fix-levitation-edit-failures` precedent).
- No loop-machinery or implementer-agent edits (`autoloop.sh`, `goalq.py`, `toolreview.py` untouched).
- No no-op `edit` calls.

## What the parent `checks-edit-oldstring-fix` pass must still do

Re-run its edit operations on `scripts/checks.sh` using these verbatim anchors (not stale line numbers or text from prior commits). Re-read `/Users/nora/Noirpx-worktrees/integration-main/scripts/checks.sh` fresh before every edit and copy `oldString` exactly. Before each edit, search the fresh read for `newString`; if `newString` is already present, skip the edit rather than re-applying it (AGENTS.md conventions rule #3). After a failed edit, re-read before retrying (rule #5). No `oldString == newString` no-op edits.