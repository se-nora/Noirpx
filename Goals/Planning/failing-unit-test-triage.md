---
id: failing-unit-test-triage
title: Triage failing unit tests into bugfix goals
status: planning
priority: 4
track: infra
depends: []
blocked-by: []
areas: [tests-infra]
---

## Why

Failing unit tests erode trust in the suite: a red suite hides real regressions
and trains the team to ignore failures. Instead of silencing or deleting
failures, every failing test must be triaged into an explicit decision — fix
the code, fix the test, or spawn a planning goal for an intentional behavior
change — so the suite stays green and meaningful.

## Scope

For each failing unit test reported by the current suite run (e.g. from
`scripts/checks.sh` / `swift test` on `main`):

1. **Reproduce and isolate.** Run the single failing test, capture the exact
   assertion failure, expected vs actual values, and the code under test.
2. **Decide if the test still makes sense to keep.**
   - If the behavior it pins is obsolete, contradictory, or tests an
     implementation detail that no longer exists, mark it for removal or
     rewrite (record the reason in the bugfix goal).
   - If the test still encodes a valid contract, continue.
3. **For each kept failing test, convert it into a new bugfix goal**
   (`Goals/Todo/<test-name>-bugfix.md`, `track: infra`, `areas: [tests-infra]`,
   plus the area of the code under test). The bugfix goal must classify the
   failure into exactly one of:
   - **Test is broken** — the functionality behaves correctly (or per current
     intended spec) and the test's expectation is wrong. Fix: adjust the test
     to assert the correct behavior, with a comment citing the contract.
   - **Functionality behaves differently than the test expects by design** —
     an intentional behavior change made the old expectation invalid. Fix:
     adjust the test to the new intended behavior; if the change was not
     recorded anywhere, note it in the goal result.
   - **Functionality changed unintentionally (regression)** — the behavior
     drifted from the intended contract without a deliberate decision. Do NOT
     just fix the test. Instead create a new planning goal
     (`Goals/Planning/<area>-regression-analysis.md`) that analyzes the
     caveats of the changed behavior, whether it needs to be fixed, and what
     the correct contract should be. The bugfix goal stays blocked on that
     planning goal's outcome.
4. **Report.** Summarize per failing test: test name, classification, spawned
   goal id (or removal), and whether the suite is green afterwards.

Out of scope: fixing the underlying functionality bugs themselves (those are
the spawned bugfix/planning goals); performance work; adding new test
coverage.

## Acceptance

- Every currently failing unit test has exactly one outcome recorded: removed,
  test adjusted, bugfix goal created, or planning goal created for an
  unintentional behavior change.
- Each spawned bugfix goal file exists under `Goals/Todo/` with a unique id,
  correct `depends`/`blocked-by` links, and an `areas` tag matching the code
  under test plus `tests-infra`.
- After the triage pass (excluding goals still blocked on planning
  decisions), the unit test suite is green or every remaining red test is
  covered by an open bugfix/planning goal.
- The triage summary lists each failing test, its classification, and the
  goal id it produced.

## Non-Goals

- Fixing production code directly in this goal (spawn a goal instead).
- Rewriting the whole test suite or restructuring test targets.
- Investigating flaky/timing-dependent tests (separate goal).

## Result
