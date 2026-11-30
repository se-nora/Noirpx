STATUS: DONE
Goal: goal-queue-diagnostic (Goal queue diagnostic script)
Phase: Complete

Scripts created and tested:
- scripts/diagnose-goal-queue.sh — read-only diagnostic printing [VALIDATION], [SCHEDULER], [GOALS-LOG], [CLAIMS], [WORKTREES]
- scripts/test-diagnose-goal-queue.sh — sandbox test with fixtures for dangling dep, status/folder mismatch, duplicate id, dependency cycle, goalq unavailable SKIP, and no-mutation assertions

All acceptance criteria verified:
- Clean main: `sh scripts/diagnose-goal-queue.sh` → rc=0, all five sections present, 16 ready goals listed in [SCHEDULER]
- Broken fixture: `sh scripts/test-diagnose-goal-queue.sh` → rc=0 (test passes), diagnostic rc=1 on fixture, validation errors show dangling dep + status mismatch, no git dirt
- goalq unavailable: `PATH=/usr/bin sh scripts/diagnose-goal-queue.sh` → rc=0, prints SKIP message, sections empty
- Refinement valid: `goalq validate --ref agent/refine-202611291346` exits 0 (note: refine-202611301205 branch does not exist; latest refine branch validates)
- No Swift/xcodebuild/simcore-layout changes. Goal is docs+scripts only.

Result: Both scripts work correctly. Ready for delivery.