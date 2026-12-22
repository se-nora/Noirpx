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

Attack and death animations now start at their first frame and hold their last one. The frames are
counted from the tick the creature entered the state, tracked by GamePresentation across publishes
and reset when the run changes. Idle, walk and hurt are unchanged; nothing in SimulationCore, saves
or digests changed.

Visible changes to corpses: the death frames play once without the white hit flash, and the corpse
sprite disappears after 6 ticks (before: drawn white and never removed). Remains cells are unchanged.

No showcase scenario: scenario capture draws creatures as flat rectangles and skips dead ones, so a
video would show none of this change.

Unverified and known limits:

- Attack and death were not seen in the running app: no creature could be driven into either. The
  evidence is before/after strips rendered through the creature pass, plus headless and host tests.
- A creature in continuous melee contact holds the last attack frame, which looks like the first.
- A cave save made in the middle of a death loses the remaining death frames.
- Blood emitters still repeat for cave corpses (`diedThisTick` stays true; follow-up
  `creature-died-flag-one-tick`).
- No physical-iPhone run.
