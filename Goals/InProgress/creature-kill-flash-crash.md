---
id: creature-kill-flash-crash
title: Fix the crash when a creature is killed (hit-flash overflow)
status: inprogress
priority: 0
complexity: 2
track: noita
depends: []
blocked-by: []
areas: [creature-rendering]
---

## Why

Nora's report: the game crashes when she kills a creature. Crash reports
(0.204.1) trap in `CreaturePass.renderCreature` with "Not enough bits to
represent the passed value": `UInt8(255 * hitFlashTicks / 4)` assumes a flash
of at most 4 ticks, but `CaveRun` sets `hitFlashTicksRemaining = 6` on every
projectile or explosion hit, so 255 * 6 / 4 = 382 overflows `UInt8`. A kill
always hits it: a dead creature no longer runs `Creature.advance`, so its
flash never counts down from 6.

## Scope

- One flash duration owned by the simulation (`Creature.hitFlashDurationTicks`),
  used by both `CaveRun` hit sites.
- `CreaturePass` scales the flash by that constant and clamps, so no
  published value can trap the renderer.
- Regression tests: a creature with the full flash (and above it) renders
  without trapping; a killed creature renders.

## Acceptance

- Rendering a creature with `hitFlashTicks` of 0 through 255 does not trap.
- Killing a creature in the macOS Release app no longer crashes.
