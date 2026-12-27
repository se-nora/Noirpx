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
sprite disappears after 6 ticks. Before, in cave runs the corpse was never removed: it was drawn
white if the killing hit left a flash and otherwise looped the death frames. Remains cells are
unchanged.

Visible change to attacks: a creature in continuous melee contact now holds the last attack frame
(before, it kept cycling), so it stops animating while in contact.

No showcase scenario: scenario capture draws creatures as flat rectangles and skips dead ones, so a
video would show none of this change.

Unverified and known limits:

- Attack and death were not captured in the running app. The evidence is before/after strips rendered
  through the creature pass before the rebase, plus headless and host tests.
- That the new tests fail on the old code was shown before the rebase and not repeated after it.
- The held attack frame looks like the first one for the species in the strips; others not compared.
- Only the cave path has a test for entry-tick continuity across publishes; the streamed and sandbox
  paths have none.
- A cave save made in the middle of a death loses the remaining death frames.
- A cave-slot load that fails also resets the tracking of the run that continues: an attack restarts
  and a corpse in its 6-tick window disappears early.
- The Release build of the rebased branch was launched into a cave and the streamed creature gallery
  without error text. No creature could be clearly identified in those captures, so idle and walk
  cycling were not judged visually.
- Blood emitters still repeat for cave corpses (`diedThisTick` stays true; follow-up
  `creature-died-flag-one-tick`).
- No physical-iPhone run.
