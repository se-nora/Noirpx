---
id: merge-gate-without-tsan-replay
title: Run the ThreadSanitizer replay in the full check of main, not in every merge
status: inprogress
priority: 1
epic: tooling
depends: [test-suite-profile-and-prune]
areas: [tests-infra]
runner: claude
complexity: 3
---

## Why

Every merge builds the core a second time under ThreadSanitizer and replays the phased schedule with it. In the last
measured full check (loaded machine) that was 632 s of build and 569 s of replay, and only a change to code that
several threads share can make it fail. The project owner decided on 2026-12-30 that the replay leaves the merge gate
and runs in the periodic full check of `main`, knowing that a data race can then be on `main` until that check.

## Scope

- `checks.sh --merge`: `--full` without the ThreadSanitizer build and replay, both named in the output as skipped.
- `--full` stays as it is, and `main-check.py` of the loop keeps using it.
- `check-test-inventory.py` and the self-tests that read the `--full` case accept the shared case label.
- `README.md` and `docs/interfaces/core-grid-commands.md` say which gate runs the replay and when to run it by hand.

`merge-goal.sh` of the noirpx-loop-v2 skill uses `--merge` by itself as soon as the branch's `checks.sh` has it. A
`main-red-*` fix goal still gets `--full`. The change is ready on `agent/merge-gate-without-tsan-replay`, on top of
`agent/test-suite-profile-and-prune`.

## Acceptance

- The checks build gate self-test shows that `--merge` runs the steps of `--full` in the same order, with exactly the two
  ThreadSanitizer steps skipped, and that `--full` still runs both.
- The test inventory still fails for a gate script that `--full` never calls.
- `checks_take merge` in `merge-goal.sh` finds the mode.

## Out of scope

- Leaving out any other step, and `--affected` (goal `affected-tests-merge-gate`).

## Result

`checks.sh --merge` is `--full` without the ThreadSanitizer build and replay of the phased schedule, both named as
skipped. `--full` is unchanged, and the periodic full check of `main` still uses it. `merge-goal.sh` picks `--merge`
up by itself; `main-red-*` fix goals still get `--full`. To replay by hand:
`sh scripts/phased-replay-gate.sh <worktree> --tsan`. A data race in the phased schedule, chunk pregeneration or the
starting run cache can now be on `main` until the next full check of it.

Short chain: complexity 3, no hard area. Code review APPROVE; `scripts/checks.sh --quick` passed (5604 XCTest passed,
68 skipped; 67 Swift Testing passed; checks build gate self-test included).
QA skipped: no visual area or path, and the review plus the checks give evidence for every criterion.
No showcase scenario: tooling only.

Unverified: no real `checks.sh --merge` run yet (the self-test covers its step list with fakes, and this branch's own
delivery gate is the script self-tests), and the time it saves per merge is not measured.
