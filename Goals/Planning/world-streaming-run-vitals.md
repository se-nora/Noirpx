---
id: world-streaming-run-vitals
title: Health, fall damage, hazards and death for the streamed run
status: planning
priority: 43
complexity: 7
track: noita
depends: [world-streaming-host-integration]
blocked-by: []
areas: [player, sim-rules]
runner: claude
---

## Why
`StreamedRun` owns only a `FixtureCharacter`: the character cannot be hurt,
fall damage does not exist, and a run never ends. The streamed world needs
stakes before descent through it is a game, without tying it to `CaveRun`.

## Scope
Give `StreamedRun` its own vitals: health, fall damage from the character's
fall distance, damage from hazardous materials the body touches (fire, lava,
acid), death, and a respawn or restart rule, using the existing damage and
health constants rather than a copy of `CaveRun`. `StreamedRun` must not
depend on `CaveRun`. Decide how the streamed run's projectile gating relates
to the owner's body (`ownerBodyCells` is empty today). Keep the per-tick
displacement bound that the focus relies on (`maxFocusStepPerTick`). The host
publishes real health and outcome instead of the neutral values. Out of scope:
creatures, perks, gold, saves.

## Acceptance
- A fall past the damage threshold lowers health by the stated amount; a short
  fall does not.
- Standing in lava, fire or acid damages by tick; the damage is deterministic
  for a seed, start and input sequence, and a new golden pins a scripted run.
- Death ends the run with an outcome the HUD shows; restart and respawn work
  from the worker and a worker test.
- `StreamedRun` does not import or reference `CaveRun`; Cave Run digests and the
  existing streamed goldens are unchanged unless a new field is added to a
  digest on purpose.
- A visual check of a death by fall and of a hazard hit, recorded with
  `goalq.py visual`.
- A `StreamedRunDescent` showcase scenario shows a scripted streamed descent with a hazard hit and the resulting health loss.
