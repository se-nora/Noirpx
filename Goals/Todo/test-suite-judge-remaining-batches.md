---
id: test-suite-judge-remaining-batches
title: Judge the value of the remaining unjudged tests
status: todo
priority: 20
epic: testing
depends: [test-suite-fable-verdicts]
blocked-by: []
areas: [tests-infra]
runner: claude
complexity: 7
---

## Why

The value audit of the test suite is complete only when every test has a verdict or a stated reason for having none.
This takes the part that the other judging goals leave.

## Scope

- First, the 19 batches worldgen-4, streamed-4, streamed-5, saves-4, saves-6, saves-7, saves-8, saves-9, replay-2,
  presentation-6, presentation-9, presentation-10, presentation-11, hosted-run-3, hosted-run-6, hosted-io-3,
  hosted-io-4, hosted-io-5 and hosted-io-6 of `docs/test-suite-audit/fable-batches.tsv`, `HeadlessWatchdogTests`
  (4 tests) and `BossArenaGenerationTests/testAWitchStandingUnderTheBossDoesNotOverlapIt` (1 test, added to the class
  after `worldgen-1` was judged).
- Then the classes under 5 s, which have no packet yet (416 classes, 4,471 tests, 251.7 s in the baseline), in order of
  class time until the goal's spending cap. At the first round's rate they are about 100 more packets, so not all of
  them are expected to fit.
- Follow `docs/test-suite-audit/fable-packet-recipe.md`. Put the reports under `docs/test-suite-audit/verdicts/`,
  update `fable-batches.tsv` and `docs/test-suite-audit.md`, and commit batch by batch.
- The pass ends by filing one goal that carries out the non-keep verdicts.
- Out of scope: changing or deleting any test.

## Acceptance

- Each of the 19 batches, `HeadlessWatchdogTests` and the one `BossArenaGenerationTests` test has a report naming every
  test with one verdict in the recipe's columns, or is listed with the reason it has none.
- The classes under 5 s that were judged are added to `fable-batches.tsv` as batches; the rest are stated in
  `docs/test-suite-audit.md` with their class count, test count, time and the reason.
- `git diff main...HEAD` changes nothing outside `docs/` and `Goals/`.

## Result

Written at delivery.
