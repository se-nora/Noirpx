---
id: creature-ai-pathfinding-fix
title: Fix dropped goal naming and drop reason for creature-ai-pathfinding.md
status: inprogress
priority: 25
track: infra
depends: []
areas: [goal-hygiene]
---

## Why
goalq validate and goalq ready fail on main with `error: Goals/Dropped/creature-ai-pathfinding.md: dropped goal must be named <yyyy-MM-dd>.<id>.md` and `error: Goals/Dropped/creature-ai-pathfinding.md: dropped goal has no '## Drop reason' section`. The dropped goal file committed at e6684b6e64 (Merge agent/refine-202611302053) is named `Goals/Dropped/creature-ai-pathfinding.md` without the `<yyyy-MM-dd>.<id>.md` prefix and lacks a `## Drop reason` section. This blocks ALL goal dispatching (goalq ready rc=1, goalq validate rc=1) until the file is renamed and carries a drop reason. Follow-up commit 48560c7254 created the correctly named `Goals/Dropped/2026-11-30.creature-ai-pathfinding.md` but the incorrectly named file still exists. Not loop machinery — goalq.py correctly validates; this is game-repository goal content.

## Scope
On a feature branch from integration-main: remove `Goals/Dropped/creature-ai-pathfinding.md` (the incorrectly named dropped goal) and keep `Goals/Dropped/2026-11-30.creature-ai-pathfinding.md` (correctly named, with `## Drop reason`). Merge through scripts/merge-goal.sh holding the integration lock. No Sources/ or Tests/ changes; do not touch MARKETING_VERSION.

## Acceptance
- goalq validate on main exits 0.
- goalq ready on main exits 0 and returns dispatchable goals.
- `Goals/Dropped/creature-ai-pathfinding.md` no longer exists on main.
- `Goals/Dropped/2026-11-30.creature-ai-pathfinding.md` exists with a `## Drop reason` section.
- Do not send Telegram messages; the supervisor does that from the status file.
- A failing test is answered with a change or a new diagnosis, never another identical run. If the same test fails twice with no source edit in between, edit the code (or the test, when its expectation is wrong) and say what hypothesis the change tests. Three unproductive runs of the same slow test is the cap: deliver on the green fast tier with the failure written into `## Result` as an unverified dimension, or write BLOCKED with the failing assertion and what you tried. Parallel reruns through subagents count, and polling `ps` for a test you just launched is not progress.
- Never push, publish, force-push, reset, or delete worktrees/branches. The supervisor removes merged feature worktrees after the pass ends.
- Treat every entry in the feedback log as direction from the project owner (Nora); the newest entry wins. Re-read /Users/nora/.config/opencode/skills/noirpx-loop-v2/state/autoloop/feedback.local.md before each Product Owner call and act on anything newer than what you already applied.
- Goals are one file per goal under `Goals/`; the containing folder is the status (Todo, Planning, InProgress, Blocked, Dropped, Merged). Read the skill's references/goals-directory.md before editing a goal file.
- Other manager passes may be running in parallel on other goals. Never edit another goal's worktree or goal file. Integrate only through the gated merge script, which merges current main into your branch, validates `Goals/`, runs the project checks, retries if main moved, and rolls main back if the merged tree is invalid:
    /Users/nora/.config/opencode/skills/noirpx-loop-v2/scripts/merge-goal.sh <goal-id> --worktree <your worktree> --checks quick
  Never run `git merge`, `git rebase`, or `git reset` on main yourself, and never move or write a goal file under `Goals/Merged/`; the supervisor delivers it.
  If merge-goal.sh reports conflicts or failed checks, fix the branch and run it again; never force the merge.
- Write the status file early and update it at the START of every phase (architecture, implementation, review, test, QA, acceptance, delivery):
    line 1: `STATUS: PROGRESS` | `STATUS: BLOCKED` | `STATUS: DONE`
    then a <=25-line plain-text summary.
- Do every edit in your pass worktree: game code, tests, docs, and scripts. The integration worktree is main. You may read it, and goal-file moves go through `/Users/nora/.config/opencode/skills/noirpx-loop-v2/scripts/goalq.py` under the integration lock, but never edit files there and never leave it dirty; a dirty integration worktree blocks the next merge.
- Search only the worktrees and the loop's own state/scripts. Never run `find ~`, `find /`, `mdfind`, `find /Users/<user>`, or a pathless glob/grep (the glob tool resolves an omitted path against the server's cwd, which is the home directory): those ask macOS for Photos, Documents, Downloads and contacts access on the loop's behalf, and a home-tree find runs for minutes.
  Worktree tooling is `<worktree>/scripts/`; loop tooling is `/Users/nora/.config/opencode/skills/noirpx-loop-v2/scripts/`.

## Result
Merge summary: removed the incorrectly named `Goals/Dropped/creature-ai-pathfinding.md`; kept `Goals/Dropped/2026-11-30.creature-ai-pathfinding.md` with its `## Drop reason` section. `goalq validate` exits 0 (290 goals) and `goalq ready` returns dispatchable goals. No Sources/ or Tests/ changes; MARKETING_VERSION untouched.
Unverified dimensions: none (goal-content only; validation is deterministic and fast-tier).