---
id: creature-oneshot-animation-phase
title: Creature attack and death animations start at their first frame
status: inprogress
priority: 25
complexity: 4
track: noita
depends: [rendering-pipeline-foundation]
blocked-by: []
areas: [rendering]
runner: claude
---

## Why

The creature sprite pass picks the animation frame from the global tick, so a one-shot animation
(attack, death) can begin in the middle of its sequence and wrap around.

## Scope

- Publish the tick at which a creature entered its animation state and index frames from it.
- One-shot animations hold their last frame; looping animations keep cycling.

## Acceptance

- A headless test starting an attack and a death at several different global ticks shows the first
  animation frame on the first draw each time.
- A one-shot animation holds its last frame after finishing.
- `scripts/checks.sh <worktree> --full` passes.

## Result
