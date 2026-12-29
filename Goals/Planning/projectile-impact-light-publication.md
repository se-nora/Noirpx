---
id: projectile-impact-light-publication
title: Publish projectile impacts so spell-impact lights and emitters appear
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
`impactedEntities` collection and `projectiles = stillActive`). So spell-impact lights and particles
never appear in the app or in scenario captures.

## Scope

- Publish the tick's impacts as presentation data (for example an impacts list in
  `SimulationSnapshot`), left out of the snapshot digest, so the builder's impact emitters are
  reachable in the app and in captures.
- Update the `magic == []` anchor of
  `ScenarioCaptureLightingTests.testCatalogSweepReportsFrameLightSourceKinds`.
- Update the same test's per-frame check "an explosion emitter without a blast flash", which will
  fail once impacts are published: impacts without a trail become `.explosion` emitters
  (`Sources/GamePresentation/RenderFrameBuilder.swift:297-299`).
- Owner rule (2026-12-29): effects are welcome and each needs a purpose; giving light is one. Keep
  the impact effects and their light. What each magic type does beyond light is spell-impact-effects.
- Out of scope: changing how impacts affect the world, or the light formula.

## Acceptance

- A scenario with a spell impact shows a `.spell` light and its emitter on the impact tick, in the
  app's render frame and in the capture.
- Snapshot digests and `Tests/ScenarioFingerprints` are unchanged.
- A showcase scenario shows the impact and its rendered MP4 path is part of the QA evidence.
- `scripts/checks.sh --full` passes.

## Result
