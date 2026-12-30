---
id: sanctuary-entry-sound
title: Reaching the sanctuary is heard
status: planning
priority: 42
track: noita
depends: []
blocked-by: []
areas: [audio, app-host, host]
runner: claude
---

## Why

Finishing a level has no sound cue at the moment it happens.
`CaveRun.enterSanctuary` only stops the ambient bed, and the `level_complete`
stinger plays later, at sanctuary exit (`docs/interfaces/host-and-input.md`,
stinger table). `world/sanctuary_enter` is recorded and marked "needs a hook" in
`docs/sfx-plan.md`.

## Scope

In: the take plays once when a Cave Run enters the sanctuary, on the effects
volume.

Out: moving the level-complete stinger, `world/level_exit` (the same moment, so
one cue is enough), sanctuary music, flow tests of the existing stingers
(`music-stinger-host-flow-tests`), the Streamed Run.

## Acceptance

First cut:

- A run that reaches the sanctuary plays `world/sanctuary_enter` exactly once.
- Buying, rerolling, taking a perk and leaving play it no more.
- Loading a save made inside the sanctuary plays nothing.
- Entering the sanctuary after the next level plays it once again.
- The key is bundled with a gain; running the bundle script again changes
  nothing.
- Showcase exempt (audio only). Audible quality is not claimed.
