---
id: world-continuous-descent
title: One continuous world per run
status: inprogress
priority: 2
complexity: 10
runner: claude
track: noita
depends: [world-streaming, world-scale-baseline, biome-roster-expansion, world-streaming-run-vitals, world-streaming-creatures, world-streaming-biome-content, world-streaming-modified-chunk-persistence]
blocked-by: []
areas: [sim-engine, worldgen]
---

## Why
Noita is one contiguous map from the forest to the laboratory; going deeper never reloads the world or teleports the player. Cave Run replaces the whole world and simulation on every level transition, with a separate sanctuary room in between, so depth is an abstraction and nothing the player builds, digs, or leaves behind persists.

## Scope
Stack the biome roster in a single tall streamed world, place sanctuaries in-world at band boundaries instead of swapping to a separate sanctuary world, and make level completion mean reaching the next biome. Preserve the character, wands, perks, health, gold, flask, and modifications to already-visited terrain across the whole run. Keep fixed-tick determinism and bounded resident memory through `world-streaming`.

## Acceptance
- A run owns exactly one world and one simulation from start to death; no regeneration or world swap occurs at a biome boundary. - Walking downward crosses biome bands and in-world sanctuaries without a loading step, and the HUD reports the current biome. - Terrain the player dug or built at the top is still there after reaching the bottom. - Deterministic replay of the same seed and inputs produces the same final digest. - Screenshots of a boundary crossing and an in-world sanctuary.
