---
id: remove-unused-headroom-npm-dependency
title: Remove the unused headroom-ai npm dependency
status: inprogress
priority: 90
track: infra
depends: []
blocked-by: []
areas: [tooling]
runner: claude
complexity: 1
---

## Why

`package.json` declares `headroom-ai`, a TypeScript client that compresses LLM messages through a local Headroom proxy.
The repository has no JavaScript or TypeScript and nothing tracked imports it. Its only effect is an `npm ci` step in
`scripts/new-goal-worktree.sh`, which can fail worktree creation. The `headroom` command line tool on the development
Mac is a separate pipx installation and does not use this package. `PLAN.md` and `README.md` say the project has no
external dependencies.

## Scope

- Delete `package.json`, `package-lock.json`, the npm block in `scripts/new-goal-worktree.sh` and the `node_modules/`
  line in `.gitignore`.
- AGENTS.md "Files and scratch work": drop the `package-lock.json` exception from the list of allowed top-level files.
- Before deleting, repeat the search for users of the package (`git grep -n headroom-ai`, open goals included). Stop and
  report if anything uses it.
- Leave the loop skill under `~/.config/opencode` and the installed `headroom` tool unchanged.

## Acceptance

- `git ls-files package.json package-lock.json` prints nothing and
  `grep -rnE "npm |node_modules|headroom-ai" scripts .gitignore` finds nothing.
- `scripts/new-goal-worktree.sh --slug <throwaway>` creates a worktree without running npm; remove the worktree and
  branch afterwards.

No showcase scenario: tooling only.

## Result

Removed `package.json`, `package-lock.json`, the npm step in `scripts/new-goal-worktree.sh`, the `node_modules/` line
in `.gitignore` and the `package-lock.json` exception in AGENTS.md. Nothing tracked used `headroom-ai`. A worktree
created with the edited script ran no npm and got no `node_modules`.

Not done, owner follow-up: the acceptance step "remove the worktree and branch afterwards" is not met. The loop's role
guard denies `git worktree remove` in every pass, and the prune script will not collect this worktree. The throwaway
worktree `/Users/nora/Noirpx-worktrees/headroom-removal-throwaway` (294 MB, clean) and its branch
`agent/headroom-removal-throwaway` (no commits of its own) still exist. To remove them:
`git -C /Users/nora/Noirpx-worktrees/integration-main worktree remove /Users/nora/Noirpx-worktrees/headroom-removal-throwaway`
then `git -C /Users/nora/Noirpx-worktrees/integration-main branch -d agent/headroom-removal-throwaway`.

Also for the owner: the untracked directory `/Users/nora/Noirpx-worktrees/integration-main/node_modules` is left over
from the removed package and can be deleted.

Unverified: the app was not launched (no Swift, package or Xcode file changed). `merge-goal.sh` in the loop skill still
allows a top-level `package-lock.json`, which AGENTS.md no longer lists.
