---
id: creature-segmented-worms
title: Multi-segment burrowers that tunnel through terrain
status: inprogress
priority: 43
track: noita
depends: [creature-species-framework, creature-mobility-archetypes]
blocked-by: []
areas: [entities]
---

## Why
Noita's worms are moving terrain events: they tunnel through rock, have segmented bodies, and force the player to move. Noirpx has no burrowing creature and no body that spans more than one collision box.

## Scope
Add a segmented creature body with a head and following segments, each with its own collision and contact damage. The head tunnels through materials by hardness, with small and large size tiers and per-tick terrain-write caps. Segments follow the head's trail and can be blocked or left behind. Route terrain removal through the existing command path and keep the creature bounds-safe.

## Acceptance
- A small worm tunnels through sand and soft rock but is blocked by hard rock; a large worm tunnels through hard rock. - Segments follow the head, deal contact damage, and never occupy the same cell twice. - Terrain writes are capped per tick and per worm, and the world cannot be fully consumed by one worm. - Deterministic replay and a steady tick-time benchmark pass.
