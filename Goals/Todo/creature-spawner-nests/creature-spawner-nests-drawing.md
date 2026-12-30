---
id: creature-spawner-nests-drawing
title: Draw spawner nests
status: todo
priority: 43
complexity: 5
epic: creatures
depends: [creature-spawner-nests-integration, creature-figures]
blocked-by: []
areas: [rendering, renderer, entities]
runner: claude
group: creature-spawner-nests
---

## Why

`creature-spawner-nests-integration` puts nests into play but draws nothing. An invisible nest cannot be found, aimed
at or understood.

## Scope

- `RenderFrameBuilder` reads the nests from the published run state and hands them to the renderer. Drawing never
  changes the simulation.
- Nests use the shared figure layer from `creature-figures`, in the Metal and the CPU path. No second atlas or pass.
- One original figure per kind: organic, a pulsing sac with an opening; crystal, a cluster of shards around a dark
  core; mechanical, a riveted hatch with a lamp.
- The figure covers the nest's cells and at most one cell more on each side. Why: what the player sees is what can be
  hit.
- States: idle; about to spawn, a glow that grows over the last 60 ticks of `spawnTimer`; hit, the same white flash as
  creatures; damaged, cracks below half health. A destroyed nest is not drawn. Its remains are real cells from
  `creature-spawner-nests-destruction`.
- Animation depends on the tick only, so a paused game stands still and captures repeat.
- One time-boxed showcase scenario with all three kinds: one spawns a creature, one is hit and destroyed.
- Non-goals: health bars, map markers, sounds, new nest kinds, sizes or balance.

## Acceptance

- [ ] All three kinds are visible and differ in shape, not only in colour, at the game's normal view size.
- [ ] A nest about to spawn, a hit nest and a nest below half health each look different from an idle one.
- [ ] Metal and CPU pictures agree within the limit used for creature figures.
- [ ] Drawing changes no simulation digest, and frames without nests are byte-identical to before.
- [ ] While paused, two captures of a nest are identical.
- [ ] After save and restore a nest looks as before. After its destruction it is gone in the next frame.
- [ ] The showcase MP4 is rendered, opened and described.

## Result
