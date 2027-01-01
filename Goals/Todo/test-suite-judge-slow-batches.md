---
id: test-suite-judge-slow-batches
title: Judge the value of the thirteen slowest unjudged test batches
status: todo
priority: 10
epic: testing
depends: [test-suite-fable-verdicts]
blocked-by: []
areas: [tests-infra]
runner: claude
complexity: 8
---

## Why

Thirteen batches of test classes that take 5 s or more have no value verdict, so nobody knows which of that gate time
buys a guarantee. The verdicts are the input for shortening the merge gate further.

## Scope

- Judge the batches saves-2, presentation-2, presentation-3, presentation-5, presentation-7, hosted-io-1, hosted-run-4,
  saves-3, hosted-io-2, presentation-8, saves-5, hosted-run-5 and replay-1, as listed in
  `docs/test-suite-audit/fable-batches.tsv` (510 tests), in that order.
- Follow `docs/test-suite-audit/fable-packet-recipe.md`. Packets are scratch: build them again from the current tree
  and one current gate run.
- Put the reports under `docs/test-suite-audit/verdicts/`, set each batch's status in `fable-batches.tsv`, and update
  the unjudged tables of `docs/test-suite-audit.md`. Commit batch by batch.
- The pass ends by filing one goal that carries out the non-keep verdicts.
- Out of scope: changing or deleting any test, and the other unjudged batches.

## Acceptance

- Each of the thirteen batches has a report that names every test in it with exactly one verdict, with the covering
  test for `duplicate` and `covered`, what is lost for `cheaper` and `low value`, and the change for `cheaper`; or the
  batch is listed with the reason it has none.
- A verdict the code shows to be factually wrong is sent back once and both answers are recorded.
- `fable-batches.tsv` and `docs/test-suite-audit.md` agree on which batches are judged.
- `git diff main...HEAD` changes nothing outside `docs/` and `Goals/`.

## Result

Written at delivery.
