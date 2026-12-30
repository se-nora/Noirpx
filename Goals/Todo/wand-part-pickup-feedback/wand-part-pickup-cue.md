---
id: wand-part-pickup-cue
title: Visible cue for a collected or refused wand part and countable drops
status: todo
priority: 46
complexity: 5
epic: spells-and-wands
depends: [wand-part-loot-drops]
blocked-by: []
areas: [hud, sim-engine, rendering]
group: wand-part-pickup-feedback
runner: claude
---

## Why

PLAN.md pillar 6. A wand part left on the ground because 24 parts are carried
(`CaveRun.maxCarriedParts`) looks like a bug, and parts dropped by one corpse draw
as one violet 2x2 blob (`Sources/GamePresentation/RenderPickup.swift`,
`wandPartColor`) that hides the gold beside it.

## Scope

Files: `Sources/SimulationCore/Session/CaveRun.swift` (`advancePickups`, a
presentation-only edge record in the style of `pendingPlayerAudio`),
`Sources/GamePresentation/RenderPickup.swift`, `RenderFrame.swift` /
`RenderFrameBuilder.swift` for the cue, `Tests/GamePresentationTests/`,
`Tests/SimulationCoreTests/`.

1. Collected cue: a short flash at the character when a part is appended to
   `carriedParts`; one per tick.
2. Refused cue: when a part is within reach and `carriedParts.count` equals
   `maxCarriedParts`, a different cue (a red pulse on that part) fires once on the
   tick the part enters reach, not again until it has left reach; tracked per
   pickup id in presentation-only state that is not saved, digested or carried.
3. Countable drops: `RenderPickup` draws wand parts with a deterministic per-id
   horizontal offset of 0 to 2 cells and a colour per `WandPartType`
   (core, grip, emitter), so a pile of N parts shows N distinguishable glyphs;
   render-only, simulation positions unchanged.

Non-goals: sound (`wand-part-pickup-sound`), inventory and assembly UI
(`wand-sanctuary-assemble-ui`), changing the carry cap or pickup physics.

## Acceptance

- Test: collecting one part sets the collected cue for one tick; a part in reach
  with 24 carried sets the refused cue on the first tick and not on the following
  ticks while in reach; leaving and re-entering reach sets it again.
- Test: 3 parts at one cell produce 3 glyphs whose cells are not all equal and
  whose colours follow the part types; positions in `PickupEntity` are unchanged.
- The seeded simulation digest and the save codec output of a run with refusals
  are identical to before the change.

## Result
