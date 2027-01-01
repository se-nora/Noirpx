---
id: witch-feet-land-after-step
title: Her feet meet the ledge sooner after a 3-cell step
status: todo
priority: 30
complexity: 3
epic: player
depends: [larger-witch-body]
blocked-by: []
areas: [character, ragdoll]
runner: claude
---

## Why

Walking up a 3-cell ledge, the 7 x 16 witch rises 1.9 cells in one tick, and both feet then hang 0.6 to 1.5 cells above
the ledge for about 10 ticks. It reads as a small hop. Seen in frames 33 to 37 of the `witch-walk-step-jump` showcase
(one frame is two ticks) while `larger-witch-body` was accepted. Whether the 5 x 9 witch did the same was not checked:
her showcase had no 3-cell ledge.

A second case to look at, seen once in a still: standing at rest with only the edge of her box on a one-cell peak (a speck of
gold), her boots hang about 1 cell above the rock. Find out whether it has the same cause; if not, name it in the Result.

## Scope

- `Sources/SimulationCore/Entities/WitchMotion.swift`: the spring that absorbs `stepUpCells` and the feet that follow it.
  Find out first which of the two keeps the feet up.
- Picture only: her box, the step height, the walking speed and the gait's length stay as they are.
- Her joints are part of the saved and fingerprinted state: if they move, record the fingerprints again and raise the save
  versions that the move makes wrong.
- Non-goal: the flight phase in the middle of a running stride.

## Acceptance

- A test walks her up ledges of 1, 2 and 3 cells in both directions and measures the lower foot against the ground each
  tick. After a step it is above the ground for no longer than the longest flight phase of a stride on flat ground.
- No foot is drawn inside the rock during or after the step.
- Flat walking, jumping and landing give the same joints as before, tick by tick.
- The `witch-walk-step-jump` showcase is rendered again and its frames after the ledge are looked at.
