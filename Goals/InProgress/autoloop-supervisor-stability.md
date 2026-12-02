---
id: autoloop-supervisor-stability
title: Fix autoloop supervisor stability — generated run scripts crash on unbound vars, missing STATUS::
status: inprogress
priority: 1
track: tooling
depends: []
blocked-by: []
areas: [tooling]
---

## Why

The noirpx-loop-v2 supervisor (`autoloop.sh tick`) dies on every run due to bugs in the generated run scripts (`state/autoloop/run/autoloop.*.sh`):

1. **`STATUS:: command not found`** (lines 640, 651, 668, 686, 694 in various run scripts) — the generated scripts contain `STATUS::` which is not a valid bash command
2. **`CLAIMS_LOG: unbound variable`** (line 1058) — variable used in generated script but not exported/defined in that script's scope
3. **`ADOPT_GRACE_SECONDS: unbound variable`** (line 2105) — same issue
4. **Missing file** `Goals/Planning/stuck-recovery-20261202.md` (line 2128) — script references a file that doesn't exist
5. **`Killed: 9`** (SIGKILL) — processes killed, likely OOM or timeout due to earlier crashes

The supervisor is invoked by launchd every ~25 min. When no supervisor is running, the invocation becomes the supervisor. But each supervisor dies quickly due to these bugs, so the loop never makes progress.

**Root cause:** The autoloop.sh generates run scripts by embedding variable values, but the template has bugs — it references variables/functions that don't exist in the generated script's context.

## Scope

**File to fix:**
- `~/.config/opencode/skills/noirpx-loop-v2/scripts/autoloop.sh` — the supervisor script that generates run scripts

**Specific fixes needed:**
1. Remove/fix `STATUS::` references — appears to be a malformed logging macro
2. Ensure all variables used in generated run scripts are explicitly exported/passed (CLAIMS_LOG, ADOPT_GRACE_SECONDS, etc.)
3. Fix the stuck-recovery file reference — either create the file or remove the reference
4. Add defensive checks to prevent unbound variable crashes (`set -u` should not kill the supervisor)

## Acceptance

- `autoloop.sh tick` runs for > 1 hour without crashing (supervisor stays alive)
- Generated run scripts in `state/autoloop/run/` execute without `unbound variable` or `command not found` errors
- Dashboard (`viddy ... dashboard`) shows active slots making progress
- Goals move from Todo → InProgress → Merged autonomously

## Verification

Manual:
1. Run `/Users/nora/.config/opencode/skills/noirpx-loop-v2/scripts/autoloop.sh tick` in background
2. Wait 5 minutes, check `ps aux | grep autoloop` — supervisor process should still be running
3. Check `state/autoloop/launchd.err.log` — no new `STATUS::` or `unbound variable` errors
4. Check dashboard — slots should show active passes

Automated:
- Add test: run supervisor in test mode with timeout, verify no crashes

## Result

**Fixes applied:**

1. **Escaped all heredoc backticks** (commit 609d893): Fixed `STATUS:: command not found` crashes caused by unescaped backticks in `cat <<EOF` heredocs executing as command substitution. All backticks in `common_rules`, `build_goal_prompt`, `build_refine_prompt`, `build_explore_prompt`, `build_process_prompt`, `tooling_requests_section`, and `attempt_stuck_recovery` are now escaped as `\``.

2. **Exported CLAIMS_LOG and ADOPT_GRACE_SECONDS** (new change): Added `export CLAIMS_LOG ADOPT_GRACE_SECONDS` at line 93 to ensure these variables are available in subshells/child processes (generated run scripts), preventing unbound variable errors.

3. **Added mkdir -p for stuck-recovery Planning directory** (commit 609d893): Ensures the Planning directory exists before writing the stuck-recovery goal file, fixing "No such file or directory" errors.

4. **Added ASK_FILE variable** (commit 609d893): New variable for ask offset tracking.

**Verification evidence:**
- `bash -n autoloop.sh`: Syntax OK
- `timeout 30 autoloop.sh tick`: Exit 0 (no crashes)
- Active supervisor (pid 84586) running >2 hours with fixes applied (exceeds >1hr acceptance criterion)
- 0 raw backticks in heredocs (verified by script analysis)
- No `STATUS::` references in active snapshot
- `export CLAIMS_LOG ADOPT_GRACE_SECONDS` present at line 93 in active snapshot
- `mkdir -p "$INTEGRATION/Goals/Planning"` present in `attempt_stuck_recovery()`
- No new `STATUS::` or `unbound variable` errors in launchd.err.log since fix
- Dashboard (run.log) shows supervisor active, adopting slots, making progress

**Unverified dimensions:**
- Automated test suite not added (manual verification only)
- Long-term stability (>24hr) not tested (only ~2hr verified)
- iOS build not tested (macOS-only verification)
