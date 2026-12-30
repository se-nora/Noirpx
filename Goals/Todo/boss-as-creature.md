---
id: boss-as-creature
title: Make the Facet Regent an ordinary, sturdier creature
status: todo
priority: 10
complexity: 8
epic: creatures
depends: [creature-individuals]
blocked-by: []
areas: [entities, sim-rules, rendering, renderer, hud, persistence-core]
runner: claude
group: creature-bodies
---

## Why

The boss is a separate system with its own hit, health and drawing code. The project owner wants no special boss: a boss is a sturdier creature under the same rules.

## Scope

Rules, numbers and the project owner's decisions are in the parent goal `creature-bodies`; all numbers there are first values.

- New kind `facetRegent` in `CreatureSpecies.swift`, 240 health, with its body, blood-free remains and toughness.
- Its four attacks become ordinary creature attacks: a kind may list wind-up area attacks and health phases as data, so another
  sturdy kind can use them later. It follows the shared rules for status effects, blasts, factions and terrain.
- Delete `BossEncounter`, `RenderBoss`, `BossSaveState` and the boss branches in `CaveRun.swift`. What stays is a small guarded
  arena: the room, its door, the ids of its guards and the reward. The exit opens when no guard is left alive.
- Each attack keeps one wind-up start, one landing point and an attack id, and the current wind-up's full length is readable
  from published state. `boss-audio-cues` and `creature-windup-cue` build on this.
- Update `boss-encounter-stingers`, `boss-balance-tuning` and `streamed-run-boss` to the new shape.

## Acceptance

- Regent: it wins and loses through the ordinary creature code; the arena still closes, opens and pays out; a grep finds no `BossEncounter` left.
- The health bar shows for any kind marked to have one.
- Showcase: `boss-facet-regent` still shows the fight, now with an ordinary creature; MP4 path in the QA evidence.
- `rulesVersion` and the save format versions of both codecs are bumped, with no migration code; moved goldens are re-recorded and the reason stated.
- PLAN.md and the affected files in `docs/interfaces/` describe the new state.
