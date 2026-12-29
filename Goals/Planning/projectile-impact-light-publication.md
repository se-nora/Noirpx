---
id: projectile-impact-light-publication
title: Publish projectile impacts so spell-impact lights appear
status: planning
priority: 30
complexity: 4
track: noita
depends: [scenario-capture-lighting]
blocked-by: []
areas: [sim-rules, rendering]
runner: claude
---

## Why

`RenderFrameBuilder.computeParticleEmitters` turns a projectile with `hasImpacted` into an
explosion or magic emitter, and `computeLightSources` lights those emitters. The simulation never
publishes such a projectile: `Simulation` moves impacted entities out of the active list before the
tick's snapshot is built (`Sources/SimulationCore/Session/Simulation.swift`, around the
`impactedEntities` collection and `projectiles = stillActive`). So spell-impact lights
never appear in the app or in scenario captures.

## Scope

- Publish the tick's impacts as presentation data (for example an impacts list in
  `SimulationSnapshot`), left out of the snapshot digest, and derive the spell-impact light from
  them directly. Remove the spell-impact emitter branch from `computeParticleEmitters`: its
  particles would exist only on screen (particle rule, particle-purpose-cleanup).
- Update `ScenarioCaptureLightingTests` to find spell impacts by their light, not by an emitter.
- Out of scope: changing how impacts affect the world, or the light formula.

## Acceptance

- A scenario with a spell impact shows a `.spell` light on the impact tick, in the app's render
  frame and in the capture, and no impact emitter.
- Snapshot digests and `Tests/ScenarioFingerprints` are unchanged.
- A showcase scenario shows the impact and its rendered MP4 path is part of the QA evidence.
- `scripts/checks.sh --full` passes.

## Result
