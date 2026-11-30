#!/bin/bash
# diagnose-goal-queue.sh — read-only goal queue diagnostic
# Prints: [VALIDATION], [SCHEDULER], [GOALS-LOG], [CLAIMS], [WORKTREES]
# Always exits 0; reports errors in output sections, never via exit code;
# never mutates worktree. SKIPs cleanly when goalq unavailable.

set -euo pipefail

# Locate goalq
GOALQ="${NOIRPX_GOALQ:-}"
if [ -z "$GOALQ" ]; then
    # Default skill path
    GOALQ="$HOME/.config/opencode/skills/noirpx-loop-v2/scripts/goalq.py"
fi
if [ ! -f "$GOALQ" ] && ! command -v "$GOALQ" >/dev/null 2>&1; then
    if ! command -v python3 >/dev/null 2>&1; then
        echo "SKIP: goalq not available at $GOALQ and python3 not in PATH"
        exit 0
    fi
    echo "SKIP: goalq not available at $GOALQ"
    exit 0
fi

# Resolve repo root (git worktree root)
REPO_ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
cd "$REPO_ROOT"

# Allow --goals-dir override for testing
GOALS_DIR_ARGS=()
if [ $# -gt 0 ] && [ "$1" = "--goals-dir" ]; then
    GOALS_DIR_ARGS=("--goals-dir" "$2")
    shift 2
fi

run_goalq() {
    python3 "$GOALQ" "$@" ${GOALS_DIR_ARGS[@]+"${GOALS_DIR_ARGS[@]}"} 2>&1
    return $?
}

print_section() {
    echo "=== [$1] ==="
}

# [VALIDATION]
print_section "VALIDATION"
# Disable exit-on-error for command substitution that may return non-zero
set +e
VALIDATION_OUT="$(run_goalq validate)"
VALIDATION_RC=$?
set -e
echo "$VALIDATION_OUT"
if [ "$VALIDATION_RC" -ne 0 ]; then
    echo "(validation failed, rc=$VALIDATION_RC)"
fi
echo

# [SCHEDULER]
print_section "SCHEDULER"
set +e
SCHEDULER_JSON="$(run_goalq list --json)"
SCHEDULER_RC=$?
set -e
echo "$SCHEDULER_JSON" | python3 -c '
import json, sys
try:
    data = json.load(sys.stdin)
    goals = data.get("goals", [])
    for g in goals:
        state = g.get("state", "?")
        reason = g.get("reason", "")
        rid = g.get("id", "?")
        pri = g.get("priority", "?")
        areas = ",".join(g.get("areas", []))
        pri_str = str(pri)
        if reason:
            print(f"  {state:10s} p{pri_str:<3s} {rid:<40s} [{areas}] {reason}")
        else:
            print(f"  {state:10s} p{pri_str:<3s} {rid:<40s} [{areas}]")
    counts = data.get("counts", {})
    print("")
    print("  Counts:", ", ".join(f"{k}={v}" for k,v in sorted(counts.items())))
except Exception as e:
    print(f"  (parse error: {e})")
'
if [ "$SCHEDULER_RC" -ne 0 ]; then
    echo "(scheduler list failed, rc=$SCHEDULER_RC)"
fi
echo

# [GOALS-LOG]
print_section "GOALS-LOG"
git log -10 --oneline -- Goals/ 2>/dev/null || echo "(no Goals/ history)"
echo

# [CLAIMS]
print_section "CLAIMS"
set +e
CLAIMS_OUT="$(python3 "$GOALQ" claims --json 2>&1)"
CLAIMS_RC=$?
set -e
echo "$CLAIMS_OUT" | python3 -c '
import json, sys
try:
    data = json.loads(sys.stdin.read())
    claims = data if isinstance(data, list) else data.get("claims", [])
    if not claims:
        print("  (no live claims)")
    else:
        for c in claims:
            pid = c.get("pid", "?")
            kind = c.get("kind", "?")
            since = c.get("since", "?")
            gid = c.get("goal", "?")
            print(f"  {gid:<40s} kind={kind:<10s} pid={pid} since={since}")
except Exception:
    print("  (claims parse error or unavailable)")
'
if [ "$CLAIMS_RC" -ne 0 ]; then
    echo "(claims list failed, rc=$CLAIMS_RC)"
fi
echo

# [WORKTREES]
print_section "WORKTREES"
git worktree list --porcelain 2>/dev/null | awk '
/^worktree / { wt=$2 }
/^branch / { br=$2; gsub("refs/heads/", "", br); print "  " wt " -> " br }
' | grep -E "Noirpx-worktrees|refine-" || echo "  (no Noirpx worktrees found)"

# Always exit 0: diagnostic reports errors in output sections, never via exit code.
# callers inspect [VALIDATION] section for validation failures.
exit 0