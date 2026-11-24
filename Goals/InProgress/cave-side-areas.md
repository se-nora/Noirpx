---
id: cave-side-areas
title: Optional branches, vaults, and secret pockets
status: inprogress
priority: 24
track: noita
depends: [biome-descent, vertical-shaft-generation]
blocked-by: []
areas: [worldgen]
---

## Why
Noita makes the main descent a choice: side biomes, secret rooms, orb chambers, and wand caches reward leaving the shaft. A Cave Run level is one shaft, one spawn corridor, and 3-5 crawlers; there is nothing to find off the route.

## Scope
Generate one to three optional branches per level that leave the main descent and end in a reward room (gold vault, spell cache, flask stash, or a shortcut back up). Add rare sealed pockets that require digging and hold a high-value reward. Placement is seeded, connectivity-checked, and capped so the main route stays readable.

## Acceptance
- Each generated level has its seeded branch count (1-3) and every branch is reachable without digging; sealed pockets are reachable only by digging. - Reward rooms contain the documented reward and cannot overlap the spawn pad, shaft, or sanctuary. - Determinism tests per seed; no branch blocks the main descent. - Screenshots of a branch and a sealed pocket. - MARKETING_VERSION minor bump.
