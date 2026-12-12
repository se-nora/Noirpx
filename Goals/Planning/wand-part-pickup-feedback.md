---
id: wand-part-pickup-feedback
title: Sound and visible cue when a wand part is collected or refused
status: planning
priority: 46
complexity: 4
track: noita
depends: [wand-part-loot-drops]
blocked-by: []
areas: [audio, hud]
runner: claude
---

## Why

Wand parts drop and are collected silently. With `CaveRun.maxCarriedParts`
carried, a part stays on the ground and nothing tells the player why.

## Scope

- A sound and a visible cue when a part is collected, and a different one when
  it is refused because the inventory is full (once per approach, not every
  tick).
- The sound follows the `pickup/item` row of `docs/sfx-plan.md`, which still
  reads "once there are items".
- Parts from one corpse overlap into one violet blob that hides most of the
  gold next to it; make separate drops countable.
- Out of scope: inventory and assembly UI (wand-sanctuary-assemble-ui).

## Acceptance

- Collecting a part produces one audio event and a visible cue.
- A refused part produces the refusal cue once while the character stays on it.
- The simulation digest of a seeded run is unchanged by the cues.
