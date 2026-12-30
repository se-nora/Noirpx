---
id: creature-shot-sound
title: Enemy shots have their own sound, distinct from the player's firebolt
status: todo
priority: 30
track: noita
depends: []
blocked-by: []
areas: [audio, sim-engine, sim-rules, entities, host]
runner: claude
complexity: 4
refinement-costs: 2.18
refinement-costs-architect: 0.69
refinement-costs-manager: 1.20
refinement-costs-po: 0.29
---

## Why

A player cannot tell by ear whether they fired or were fired at (PLAN.md
pillar 6, readable presentation). Spitling, burstback and turretmoth shoot the
`firebolt` blueprint (`CreatureSpecies.swift`). `Simulation.spawnProjectile`
emits `spellCast` with the blueprint id for every owner, so the host plays
`wand/cast_firebolt`, the sound of the player's own firebolt. `creature/spit`
is recorded and marked "needs a hook" in `docs/sfx-plan.md`.

## Scope

In:

- A shot fired as a creature's own attack (aimed bolt, burst, stationary
  turret) plays `creature/spit` at the firing origin instead of a wand cast.
  The cue plays only if a projectile actually spawns.
- One cue per creature per tick, so a burst volley is one cue.
- Creatures that cast from a wand (hexmage) keep their spell's cast sound.

Design (from the refinement architect):

- Own attacks mark their `Creature.ProjectileSpawn` with a cue marker; wand
  casts do not. The internal `Simulation.spawnProjectile` gets a way to skip
  the cast cue, and the creature tick emits one new `AudioEvent` for each
  creature that spawned at least one marked shot.
- Ruled out: inferring the cue from the species (a hexmage is a creature
  owner too); clearing the audio sink around the spawn call.
- No new stored state. The Streamed Run uses the same creature tick, so it
  gets the cue once `streamed-run-sound-effects` gives it a sink, in either
  order.
- The new event keeps the priority, ducking and music-intensity values that
  `spellCast` has, so only the take changes.

Wiring the new event needs: its arms in the exhaustive switches
(`AudioEngine.swift` position, velocity, tick and key; `AudioRouter.swift`);
a row in `scripts/bundle-sfx-assets.sh` and a run of it; the key in a level
group in `scripts/measure-sfx-levels.py` and `SoundCatalogTests.swift` (whose
new-event table and bundled-file count also change); the "Plays on" column of
`docs/sfx-plan.md` and the matching `-Event` string in
`scripts/generate-sfx.ps1`, naming spitling, burstback and turretmoth; "Sound
effects" in `docs/interfaces/host-and-input.md`.

Out: wind-up and strike cues (`boss-audio-cues`), the melee swipe, how shots
look, new takes.

## Acceptance

- Looped over every creature kind whose own attack fires a projectile: one
  attack gives exactly one creature-shot event at the firing origin and no
  `spellCast` event.
- A burstback volley of three shots gives one event. Two creatures firing on
  the same tick give two. A shot that does not spawn gives none.
- The event resolves to `creature/spit`. The player's firebolt still resolves
  to `wand/cast_firebolt`, and a hexmage cast to the cast key of its spell.
- The key has takes and a level group, and `SoundCatalogTests` passes,
  including the 48 MiB decoded-memory budget. Running the bundle script a
  second time changes nothing.
- A test runs one scripted run twice, with and without a recording sink. The
  sink hears the new cue, and `stateDigest` and save bytes match.
- No file in `Tests/ScenarioFingerprints` changes. Existing audio tests pass.
- Showcase exempt (audio only). Audible quality is not claimed.

## Result

Not started.
