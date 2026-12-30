---
id: scenario-list-merges-cleanly
title: Two goals that each add a Cave Run scenario merge without a conflict in the pinned list
status: todo
priority: 20
epic: tooling
depends: []
blocked-by: []
areas: [tests-infra, sandbox-scenarios]
complexity: 3
runner: claude
refinement-costs: 4.63
refinement-costs-architect: 1.47
refinement-costs-manager: 3.16
---

## Why

Goals that add a showcase scenario at the same time append to the same two
hand-kept lists: `SandboxCatalog.all` in
`Sources/SandboxScenarios/SandboxCatalog.swift` and the id literal that
`Tests/SandboxScenariosTests/SandboxCatalogOrderTests.swift` pins
`appPlayable` against. The later goal stops at a merge conflict in delivery and
repeats its checks. This is delivery throughput for the scenarios every visible
change adds (`AGENTS.md`, "Showcase scenarios").

Evidence from the per-goal journals of the merges since 6aca49eebc:

- creature-summoner-spawn-logic: six merge-goal runs. "the pinned scenario list
  in SandboxCatalogOrderTests.swift and its predecessor conflicted with
  concurrent scenario merges".
- material-terrain-tiers: seven merge-goal runs, "conflicts in hand-kept
  scenario lists" named first among the causes.

## Scope

Both lists stay hand-kept and in listing order, and git takes both sides of two
appends (`merge=union`). Union merge applies to whole files, so each file under
it holds only a list.

- `SandboxCatalog.swift` keeps the `all` array, one entry per line with a
  trailing comma, so branches already in flight still merge their catalog line.
  `appPlayable`, `scenario(id:)` and `validate(_:)` move to a new
  `SandboxCatalog+Queries.swift`.
- The pin moves to `Tests/SandboxCatalogOrder.txt`: one Cave Run id per line,
  trailing newline, outside the test target and outside
  `Tests/ScenarioFingerprints/`. `SandboxCatalogOrderTests` compares the whole
  file byte for byte with the `appPlayable` ids.
- `Sources/.gitattributes` and `Tests/.gitattributes` each name their one list
  file with `merge=union`. Not a root `.gitattributes`: `merge-goal.sh` refuses
  a new top-level file.
- New `scripts/test-scenario-list-merge.sh`, run by `scripts/checks.sh`.
- `AGENTS.md` ("Showcase scenarios"): a Cave Run scenario adds one line at the
  end of each list, and its tests go in their own test file rather than at the
  end of `SandboxShowcaseTests.swift`. Update the `SandboxCatalog` doc comment
  and the catalog paragraph in `PLAN.md` to match.
- Out of scope: the scenarios themselves, the order players see, per-scenario
  fingerprint files, the version bump in `project.pbxproj`, and the loop's own
  scripts outside this repository.

## Acceptance

- `scripts/test-scenario-list-merge.sh` passes: in a temporary repository built
  from the real two `.gitattributes` files and the two list files, two branches
  that append different entries merge with both `git rebase` and
  `git merge-tree --write-tree`, without conflict, and each entry appears once.
  After the rebase the entry already on the base comes first.
- The same script fails when `git check-attr merge` for either list file is not
  `union`. `scripts/checks.sh` runs it in `--quick`, `--full` and `--rerun`.
- With two throwaway Cave Run scenarios applied as a merged result would hold
  them (both catalog lines, both pin lines), `SandboxCatalogOrderTests` and
  `SandboxValidationTests` pass. The throwaway scenarios are not committed.
- Temporarily removing a Cave Run scenario from the catalog, and separately
  swapping two, each fails `SandboxCatalogOrderTests`.
- The ids and order of `SandboxCatalog.all` and `appPlayable` are the same
  before and after, and no file under `Tests/ScenarioFingerprints/` changes.
- `scripts/checks.sh --quick` passes and runs `SandboxCatalogOrderTests`.

## Notes

- A union merge can bring back a line one side removed. That fails loudly: a
  deleted scenario does not compile, a delisted one fails the fingerprint set
  test, a duplicate fails `validate` or the pin.
- A branch already in flight that edited the old Swift pin conflicts once more.
- Known limit outside this repository: the merge script's review and visual
  gate (`goalq.py` `record_gap`) merges the reviewed commit before `main`, so
  a union-merged list comes out in the other order than after the rebase and
  the record reads as "changed", costing one more review. Passing `main` first
  there removes it. It is loop tooling, not part of this goal's branch or
  acceptance.
- Rejected: pinning only relative order (a swap among unpinned entries passes,
  and the catalog still conflicts), an order key per scenario (Swift cannot
  discover the statics; alphabetical order only makes conflicts rarer), a
  generator or build plugin (new build machinery), dropping the pin.
- Showcase exempt: tooling and refactor, nothing visible changes.
