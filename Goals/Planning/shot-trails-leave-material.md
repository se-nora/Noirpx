---
id: shot-trails-leave-material
title: Shots with a declared trail leave it behind
status: planning
priority: 40
track: noita
depends: []
blocked-by: []
areas: [spells, sim-rules, sandbox-scenarios]
runner: claude
complexity: 4
---

## Why

`lava_lob`, `blood_boil` and `steam_cloud` declare `.leavesTrail` with a secondary
material (fire, fire, water), and `docs/interfaces/spells-crafting.md` lists the
flag as placing it along the path. In play it does not happen. The simulation
never reads the blueprint's `secondaryMaterial`, and the one helper that places
it, `rayCommands` in `Sources/GamePresentation/SpellCasting.swift`, has no caller.
`RenderFrameBuilder` reads the flag only as a drawing hint. A shot that draws a
line of fire or water across the cave is basic Noita-like spellcraft (PLAN.md,
Spellcraft).

## Scope

- The simulation places a flagged shot's secondary material along its flight.
- The amount per shot is capped, only empty cells are written, and the order is
  fixed, so replays are identical.
- Each trail serves a purpose: fire lights flammable material, water puts fire out.
- Remove the dead presentation helpers (`rayCommands`, and `footprintCommands` if
  nothing uses it).
- Correct the spell docs.

Out of scope: new spells, modifiers or recipes; the primary impact footprint;
homing; glow or particle effects; creature trails (`creature-material-trails`);
tuning damage or mana of the three spells beyond what the trail needs.

Open for refinement:
- cap per shot and spacing between trail cells;
- where the trail starts, so a caster is not burned by their own shot;
- behaviour after bounces, and on payload carriers and copies;
- whether digging shots can trail.

## Acceptance

- [ ] A headless test fires each of the three spells through empty air and finds
      its declared material along the path, no more than the cap, and only in
      cells that were empty.
- [ ] A shot without the flag writes no cell along its path.
- [ ] A fire trail passing over flammable material ignites it; a water trail
      passing over fire puts some of it out.
- [ ] Casting each of the three from a standing position on flat ground does not
      harm the caster.
- [ ] Two identical runs give the same digest; `rulesVersion` is bumped.
- [ ] A showcase scenario shows a trail doing its job; its fingerprint is
      committed.
- [ ] No unused trail helper remains, and the docs match the behaviour.
