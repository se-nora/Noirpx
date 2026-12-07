---
id: restore-gitignore-entries
title: Restore the .gitignore entries that keep scratch files out of commits
status: inprogress
priority: 5
track: infra
complexity: 1
depends: []
blocked-by: []
areas: [repo-hygiene]
---

## Why

Commit `b81b251a` (perf-phased-device-measure) replaced `.gitignore` with a
single scratch-test entry. Later commits restored `.build/`, `DerivedData/` and
`.DS_Store` only, so `.goal/`, `HANDOFF.md` and `build/` show as untracked in
goal worktrees, although AGENTS.md says they are ignored.

## Scope

- Restore the entries removed by `b81b251a` (`*.xcuserstate`, `xcuserdata/`,
  `node_modules/`, `build/`, `.goal/`, `/HANDOFF.md`, with their comments) and
  keep the entries added since.

## Acceptance

- `git check-ignore .goal/x HANDOFF.md build/x node_modules/x x.xcuserstate`
  lists all five paths.
- The `DevicePhasedBenchmarkScratchTests.swift` entry is still present.
- `git ls-files .goal build HANDOFF.md` prints nothing.

## Result

Commit `8ba739e9` restores the entries on `main`. All three acceptance checks pass on that commit.
