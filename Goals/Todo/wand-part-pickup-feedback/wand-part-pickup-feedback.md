---
id: wand-part-pickup-feedback
title: Sound and visible cue when a wand part is collected or refused
status: todo
priority: 46
complexity: 2
epic: spells-and-wands
depends: [wand-part-pickup-sound, wand-part-pickup-cue]
blocked-by: []
areas: [audio, hud, sim-engine]
group: wand-part-pickup-feedback
runner: claude
refinement-costs: 0.39
refinement-costs-general-purpose: 0.36
refinement-costs-manager: 0.03
---

## Why

PLAN.md pillar 6. Wand parts drop and are collected silently
(`CaveRun.advancePickups`, `wandPart` case). With `CaveRun.maxCarriedParts` (24)
carried, a part stays on the ground and nothing tells the player why. Parts from
one corpse overlap into one violet blob (`RenderPickup`, a 2x2 block of
`wandPartColor`) that hides the gold next to it.

## Scope

Decisions:

- Collecting plays an existing take set: `pickup/item` (`Assets/audio/sfx/pickup/item_1..4.m4a`
  already exist but are not bundled), so no asset is generated.
- A refusal is a visible cue only, no new sound, so no asset is generated.
- Out of scope: inventory and assembly UI (`wand-sanctuary-assemble-ui`).

Children: `wand-part-pickup-sound`, `wand-part-pickup-cue`.

## Acceptance

- Both children are merged and the seeded simulation digest of a run is unchanged
  by the feedback.
