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
