---
id: scenario-list-merges-cleanly
title: Two goals that each add a Cave Run scenario merge without a conflict in the pinned list
status: planning
priority: 20
track: infra
depends: []
blocked-by: []
areas: [tests-infra]
runner: claude
---

## Why

`Tests/SandboxScenariosTests/SandboxCatalogOrderTests.swift` pins the ids of
`SandboxCatalog.appPlayable` in one array literal with several ids per line, and
new ids go at its end. Goals that add a showcase scenario at the same time edit
the same lines, so the later one stops at a merge conflict in delivery and
repeats its checks.

Evidence from the per-goal journals of the merges since 6aca49eebc:

- creature-summoner-spawn-logic: six merge-goal runs. "the pinned scenario list
  in SandboxCatalogOrderTests.swift and its predecessor conflicted with
  concurrent scenario merges".
- material-terrain-tiers: seven merge-goal runs, "conflicts in hand-kept
  scenario lists" named first among the causes.

## Scope

- The pinned list in `SandboxCatalogOrderTests.swift`, and any other hand-kept
  list that a new scenario must extend in the same place.
- One id per line alone is not enough: two goals that both append after the last
  entry still conflict. Pick a form in which independent additions merge.
- Keep what the test protects: an accidental removal or reorder of a scenario
  still fails it.
- Out of scope: the scenarios themselves and the order players see.

## Acceptance

- In a scratch repository or branch pair, two branches that each add a different
  scenario merge with git and no conflict in the pinned list, and the test
  passes on the merged result.
- Removing a scenario from the catalog, or swapping two, still fails the test.
- `scripts/checks.sh --quick` still runs the test.

## Notes for refinement

- `SandboxCatalog.all` in `Sources/SandboxScenarios/SandboxCatalog.swift` is a
  second hand-kept list, one entry per line. Two branches that both append at
  its end conflict too, so fixing only the test's list would leave the delivery
  conflict in place. Refinement decides how the catalog takes independent
  additions while the listing order stays the same.
- `AGENTS.md` ("Showcase scenarios") and the comment on `SandboxCatalog` tell
  contributors to add one line to `SandboxCatalog.all`; update both if the way
  to add a scenario changes.
