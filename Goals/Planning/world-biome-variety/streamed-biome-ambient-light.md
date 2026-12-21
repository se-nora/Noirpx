---
id: streamed-biome-ambient-light
title: Biome ambient light and colour in streamed runs
status: planning
priority: 46
complexity: 6
track: noita
depends: [world-biome-transitions]
blocked-by: []
areas: [rendering]
runner: claude
group: world-biome-variety
---

## Why

The registry's `ambientColor` and `ambientLight`
(`BiomeRegistryEntry.swift:9-10`, `CaveBiomeBand.swift:21,25`) have no consumer
outside `SimulationCore/World`, so no biome light reaches the screen.
`world-background-biome-blend` covers background styles over 8-16 cells, not
light.

## Scope

- [ ] The renderer applies the focused band's ambient colour and light from
  published state, mixed by the blend-zone weight across the 128-row zone.
- [ ] Integer or fixed-point math only; rendering never mutates the world.
- Out of scope: background pattern tint (`world-background-biome-blend`),
  Cave Run light.

## Acceptance

- [ ] A test shows the ambient value is pure outside blend zones and monotonic
  across a zone.
- [ ] The renderer-proxy benchmark does not regress beyond its spread.
- [ ] A showcase capture (or an update of `streamed-lit-background`) shows the
  light shifting across a boundary.
- [ ] A Release visual check of the running app is done.
- [ ] `swift test --parallel -c release` passes; tests added.

## Result
