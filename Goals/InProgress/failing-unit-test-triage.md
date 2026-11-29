---
id: failing-unit-test-triage
title: Triage failing unit tests into bugfix goals
status: inprogress
priority: 4
track: infra
depends: [fix-crawler-tests, initial-thermal-state-path-bugfix]
blocked-by: []
areas: [tests-infra]
group: failing-unit-test-triage
---

## Why

Failing unit tests erode trust in the suite: a red suite hides real regressions
and trains the team to ignore failures. Every failing test must be triaged into
an explicit decision — fix the code, fix the test, or spawn a planning goal for
an intentional behavior change — so the suite stays green and meaningful.

## Scope

This refinement pass triages the three tests currently red on `main`:

1. **CrawlerTests.testSpawnGenerationAtSmallWorldSize** — expected 5–7
   creatures at 256×128, got 2 (seed 1).
2. **CrawlerTests.testSpawnGenerationDeterministicAndValid** — expected 5–7,
   got 2 (seed 42).
3. **InitialThermalStateTests.testSetMethodsUseHookNotHardcodedLiterals** —
   reads a stale hardcoded worktree path (`/Users/nora/Noirpx-worktrees/material-initial-values/`)
   that no longer exists.

Outcome per test:

- Test 1+2: **Unintentional regression**. The biome roster at level 1 budgets 7
  creatures (crawler 3 + scuttler 2 + bounder 1 + slimeskimmer 1), but
  `CreatureSpawn.computeEffectiveBudgets()` compounds `budgetDepthScaling=0.5`
  (level 1–2) with an `avgWeight` factor and integer truncation, collapsing the
  effective budget to 2. **Already covered by existing goal
  `fix-crawler-tests` (Goals/Todo/fix-crawler-tests.md)** which specifies
  raising `budgetDepthScaling` to 1.0 for levels 1–2 and fixing the
  multiply-then-divide truncation in `computeEffectiveBudgets`. No new goal
  needed.

- Test 3: **Test is broken**. The functionality (using `initialThermalState(mode:)`
  in `Simulation.set` / `ResidentSimulation.set`) is correct — all other tests
  in `InitialThermalStateTests` pass. Fix the stale file path in the test.
  Spawned as `initial-thermal-state-path-bugfix`.

Out of scope: fixing production code directly in this goal (spawn a goal
instead), rewriting the whole test suite, investigating flaky/timing tests.

## Acceptance

- Each failing test has exactly one outcome recorded: test adjusted, bugfix
  goal created, or planning goal created for an unintentional behavior change.
- The existing goal `fix-crawler-tests` (id: `fix-crawler-tests`) covers Tests
  1+2. It remains in `Goals/Todo/` with correct `areas: [tests-infra, creatures, worldgen]`.
- New bugfix goal `initial-thermal-state-path-bugfix.md` created under
  `Goals/Todo/failing-unit-test-triage/` with `group: failing-unit-test-triage`,
  correct `depends`/`blocked-by` links, and `areas: [tests-infra, sim-rules]`.
- After triage, the unit test suite is green or every remaining red test is
  covered by an open bugfix/planning goal.
- The triage summary below lists each failing test, its classification, and the
  goal id it produced.

## Non-Goals

- Fixing production code directly in this goal (spawn a goal instead).
- Rewriting the whole test suite or restructuring test targets.
- Investigating flaky/timing-dependent tests (separate goal).

## Result

Triage summary:
- `CrawlerTests.testSpawnGenerationAtSmallWorldSize` — unintentional regression
  in spawn budget formula → covered by existing `fix-crawler-tests`
- `CrawlerTests.testSpawnGenerationDeterministicAndValid` — same root cause,
  covered by `fix-crawler-tests`
- `InitialThermalStateTests.testSetMethodsUseHookNotHardcodedLiterals` — test
  is broken (stale hardcoded path) → new goal `initial-thermal-state-path-bugfix`

Planning goals: none needed — the regression fix direction is specified in
`fix-crawler-tests` and the thermal test fix is a direct test edit.

Status file:
/Users/nora/.config/opencode/skills/noirpx-loop-v2/state/autoloop/slots/_refine/status.local.md