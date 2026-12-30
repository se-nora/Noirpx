---
id: creature-render-test-real-builder
title: Creature rendering tests use the real frame builder
status: todo
priority: 60
complexity: 3
epic: creatures
depends: [creature-oneshot-animation-phase]
blocked-by: []
areas: [rendering]
runner: claude
---

## Why

`Tests/GamePresentationTests/CreatureRenderingTests.swift` keeps a hand copy of the retired death
tracking (`makeRenderFrame`), so its corpse expiry tests check that copy instead of the game's code.

## Scope

- Tests only: build frames through `RenderFrameBuilder.make`, or delete tests that
  `CreatureAnimationPhaseTests` already covers.
- Add the missing case: update the tracking at tick 9, then at tick 5 with the same creature still
  attacking.

## Acceptance

- `CreatureRenderingTests.swift` derives no death or animation state of its own.
- A test expects entry tick 5 and attack frame 0 for the tick 9 then tick 5 case.
- `scripts/checks.sh <worktree> --quick` passes and no production source changes.

## Result
