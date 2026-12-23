---
id: creature-boss-encounters
title: A multi-phase boss with an arena and health bar
status: inprogress
priority: 45
complexity: 9
runner: claude
track: noita
depends: [creature-species-framework, creature-attack-archetypes, creature-pathfinding-unblock, biome-descent]
blocked-by: []
areas: [entities, worldgen, hud]
---

## Why
Noita's bosses anchor a layer: a unique arena, telegraphed phases, adds, and a visible health bar. Noirpx levels end at a shaft goal with no antagonist.

## Scope
Add one original multi-phase boss for a deep biome: a sealed arena generated in that biome, phase transitions at health thresholds, several telegraphed attacks, summoned adds, a boss health bar in the HUD, and a defeat reward that opens the descent. Boss state is session state and must replay deterministically.

## Acceptance
- The boss changes behavior at least twice at health thresholds, with distinct telegraphed attacks per phase. - The HUD shows a boss bar with current/max health only while the boss is engaged. - Defeating the boss opens the descent and drops a reward; dying resets the encounter on a new run. - The arena is sealed, contains no random spawns, and is reachable from the level. - Deterministic replay and a capture of the arena with the boss bar pass.

## Result

Level 8 (Crystal Lab) holds the Facet Regent in a sealed arena: three phases at
two health thresholds, four telegraphed attacks, bounder adds, a boss bar, and a
defeat that opens the exit and grants gold and a core wand part. The encounter
is saved and in the session digest; saves without it load as before. Showcase:
`boss-facet-regent`; headless route: `goto boss-arena`. The world map legend
entry "Sanctuary" now reads "Warded wall" on all levels, because the arena is
built from the same material. In the showcase video, "Facet Regent HP" in the
playback panel is the character's health, not the boss's.

Not verified:
- On screen in the app: only the engaged, full-health first phase was seen. The
  dormant arena, door closing, later phases, adds, defeat, reward and a new run
  are covered by tests and the showcase video only.
- iPhone and touch.
- Balance (follow-up `boss-balance-tuning`). Starting-spell kills were tested
  with the character's health held at 100; survival and mana cost were not.
- Traversal from the spawn to the arena in ordinary play.
- Level 8 takes up to about 4.7 s to build.
- Headless replay of a `boss-arena` run would start at the normal spawn.

Follow-ups: `boss-audio-cues`, `boss-balance-tuning`, `streamed-run-boss`,
`level-build-indicator`.
