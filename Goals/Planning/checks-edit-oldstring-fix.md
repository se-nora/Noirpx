---
id: checks-edit-oldstring-fix
title: Fix edit oldString mismatch in scripts/checks.sh Release launch check
status: planning
priority: 35
track: infra
depends: []
blocked-by: []
areas: [tests-infra]
---

## Why

The tooling digest reports `pass-tool :: edit :: Could not find oldString in .../revert-hud-error-release-launch-direct-commit/scripts/checks.sh. It must match exactly, including whitespace and indentation.` (3 occurrences since last mark, all inside one goal pass, hard: false). The implementer's edit oldString did not match the actual file content in `scripts/checks.sh`, burning pass time without progress. This is game-repository tooling (`scripts/checks.sh`), handled by filing a dev-loop goal; the process engineer never edits the game repository.

## Scope

Game-repository tooling `scripts/checks.sh` (the Release launch HUD-error check). The implementer should qualify the edit oldString with enough surrounding context to match exactly one location. Loop machinery (autoloop.sh, goalq.py, toolreview.py, prompts, agents) is unchanged; this pass makes no config change.

## Acceptance

- scripts/checks.sh edit applies without "Could not find oldString" errors.
- Edit tool oldString matches exactly one location; no duplicate or missing re-application.
- Tooling digest no longer reports this pass-tool edit signature for checks.sh.
- Do not send Telegram messages; the supervisor does that from the status file.
- A failing test is answered with a change or a new diagnosis, never another identical run. If the same test fails twice with no source edit in between, edit the code (or the test, when its expectation is wrong) and say what hypothesis the change tests. Three unproductive runs of the same slow test is the cap: deliver on the green fast tier with the failure written into `## Result` as an unverified dimension, or write BLOCKED with the failing assertion and what you tried. Parallel reruns through subagents count, and polling `ps` for a test you just launched is not progress.
- Never push, publish, force-push, reset, or delete worktrees/branches. The supervisor removes merged feature worktrees after the pass ends.
- Treat every entry in the feedback log as direction from the project owner (Nora); the newest entry wins. Re-read /Users/nora/.config/opencode/skills/noirpx-loop-v2/state/autoloop/feedback.local.md before each Product Owner call and act on anything newer than what you already applied.
- Goals are one file per goal under `Goals/`; the containing folder is the status (Todo, Planning, InProgress, Blocked, Dropped, Merged). Read the skill's references/goals-directory.md before editing a goal file.
- Other manager passes may be running in parallel on other goals. Never edit another goal's worktree or goal file. Integrate only through the gated merge script, which merges current main into your branch, validates `Goals/`, runs the project checks, retries when main moves, and rolls main back if the merged tree is invalid:
    /Users/nora/.config/opencode/skills/noirpx-loop-v2/scripts/merge-goal.sh <goal-id> --worktree <your worktree> --checks quick
  Never run `git merge`, `git rebase`, or `git reset` on main yourself, and never move or write a goal file under `Goals/Merged/`; the supervisor delivers it. If merge-goal.sh reports conflicts or failed checks, fix the branch and run it again; never force the merge.
- Write the status file early and update it at the START of every phase (architecture, implementation, review, test, QA, acceptance, delivery):
    line 1: `STATUS: PROGRESS` | `STATUS: BLOCKED` | `STATUS: DONE`
    then a <=25-line plain-text summary.
- Do every edit in your pass worktree: game code, tests, docs, and scripts. The integration worktree is main. You may read it, and goal-file moves go through `/Users/nora/.config/opencode/skills/noirpx-loop-v2/scripts/goalq.py` under the integration lock, but never edit files there and never leave it dirty; a dirty integration worktree blocks the next merge.
- Search only the worktrees and the loop's own state/scripts. Never run `find ~`, `find /`, `mdfind`, `find /Users/<user>`, or a pathless glob/grep (the glob tool resolves an omitted path against the server's cwd, which is the home directory): those ask macOS for Photos, Documents, Downloads and contacts access on the loop's behalf, and a home-tree find runs for minutes. Worktree tooling is `<worktree>/scripts/`; loop tooling is `/Users/nora/.config/opencode/skills/noirpx-loop-v2/scripts/`.