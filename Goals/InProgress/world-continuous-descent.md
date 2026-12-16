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

## Result
Slice 1 delivered in the Streamed Run only: a sanctuary sits in the world at each of the 7 biome boundaries (indestructible shell, entry from the corridor above, exit hole in the floor). Landing inside deals no fall damage; the first visit heals to full, once per sanctuary per run. The HUD shows biome name and depth, or "Sanctuary" inside. Dug and built terrain survives a trip to the deepest band and back; one scripted crossing replays to the same digest at 1 and 4 workers. Cave Run is unchanged and still the default. Gold, shop, perks, flask and level counting are not in the streamed run yet (follow-up goals).

Breaking: streamed saves from earlier versions are refused ("save is from another game version"). The new sanctuary wall colours also change Cave Run sanctuaries and sandbox borders (intended).

Known gap: the fall below a sanctuary exit can hurt. An earlier stage of this goal measured a damaging fall below all 112 sampled sanctuaries, 20 of them lethal from full health. This was not re-measured on the delivered build. Tracked by streamed-descent-survivable-route.

Not verified: windowed app launch (it ran headless only), showcase video frames (never viewed), the crossing on seeds and sanctuaries other than one, iOS Simulator runtime, iPhone, touch, and device performance or memory. Local benchmark only: peak 92/256 acting cells, P99 4.6 ms.
