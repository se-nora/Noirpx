---
id: fix-crawler-tests
title: Fix CrawlerTests spawn-count failure
status: inprogress
priority: 3
track: infra
depends: []
blocked-by: []
areas: [tests-infra]
---

## Why
`testSpawnGenerationDeterministicAndValid` and `testSpawnGenerationAtSmallWorldSize` fail: both expect 5–7 creatures at 256×128 but get 2. Root cause (CreatureSpawn.swift): `buildBiomeSpawnTable()` sets `budgetDepthScaling = 0.5` for levels 1–2 (line 317), and `computeEffectiveBudgets()` (line 499) multiplies by `budgetCost` then divides by it, causing integer truncation that collapses level 1 Mossy Surface roster (countBudget total 7) to crawler=1 + scuttler=1 = 2 creatures. PO policy: fix failing tests with code changes, not lowered expectations — the test expectation matches the roster design. Fixing this unblocks `audio-spatial-3d-doppler`.

## Scope
- Raise `budgetDepthScaling` for levels 1–2 from 0.5 to 1.0 in `buildBiomeSpawnTable` (CreatureSpawn.swift lines 313–321)
- Fix the multiply-then-divide rounding truncation in `computeEffectiveBudgets` (CreatureSpawn.swift line 499) so effective budget is computed without spurious truncation
- Do NOT change `CreatureRosterEntry` values or test expectations (5–7 stays)
- Verify levels 3+ budgetDepthScaling unchanged (0.75 / 1.0 / 1.25)
- Verify global cap of 20 still holds

## Acceptance
- [ ] `CrawlerTests` pass 10× in a row (Release, parallel)
- [ ] `CreatureTests`, `BeaconCourseTests`, `CreatureSpawnTests` no regression
- [ ] Full `swift test --parallel -c release` green
- [ ] `audio-spatial-3d-doppler` unblocked (moves to Todo/Planning)