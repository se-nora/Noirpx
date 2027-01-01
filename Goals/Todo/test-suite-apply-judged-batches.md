---
id: test-suite-apply-judged-batches
title: Carry out the test verdicts that are recorded but not applied
status: todo
priority: 9
epic: testing
depends: [test-suite-fable-verdicts]
blocked-by: []
areas: [tests-infra, tooling]
runner: claude
complexity: 6
---

## Why

The merge gate still spends time on tests that a value verdict marked as cheaper, duplicate, covered, outdated or low
value. Carrying those verdicts out shortens every merge without losing a guarantee.

## Scope

- The non-keep verdicts of the second worldgen-1 judgement that were neither carried out nor on the deferred list. This
  includes `BossArenaGenerationTests/testBossArenaKeepsShaftExitOpen`
  (`docs/test-suite-audit/verdicts/worldgen-1.md`, "Re-judgement"): `cheaper`, which gives up the shaft exit check on
  the forced-arena worlds of levels 1 to 7 that no run generates.
- The non-keep verdicts of the batches worldgen-2, worldgen-3, saves-1 and presentation-1 (reports under
  `docs/test-suite-audit/verdicts/`).
- One revertible commit per verdict. A `duplicate` or `covered` deletion is proved first by running the covering test
  under a deliberate break that is never committed; without that failing assertion the test stays.
- A verdict the code shows to be wrong goes back to the reviewer with the facts, as
  `docs/test-suite-audit/fable-packet-recipe.md` says, or is recorded as not done with the reason.
- Out of scope: game behaviour, the save format, `Tests/ScenarioFingerprints`, weakening an assertion or a time limit,
  and any subset selection or tier the gate skips. Judging further batches.

## Acceptance

- `docs/test-suite-audit.md` gives every non-keep verdict in scope one state: done (commit subject), overtaken (commit)
  or not done (reason).
- Each deletion lists its verdict, reason and saving; `duplicate` and `covered` also list the covering test, the break
  and the assertion that failed under it.
- Determinism, replay, save and resume, and thread safety each keep a test that fails when they break: every surviving
  test relied on for one of these is shown failing under a break.
- No committed test generates worlds from more than the five `DailyWorld.seeds`.
- The package and hosted test counts before and after reconcile with the deleted, folded and added methods.
- `scripts/checks.sh --full` passes with no new warning, and `git diff main...HEAD -- Tests/ScenarioFingerprints` is
  empty.

## Result

Written at delivery.
