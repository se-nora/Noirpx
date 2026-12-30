---
id: creature-shot-sound
title: Enemy shots have their own sound, distinct from the player's firebolt
status: planning
priority: 30
track: noita
depends: []
blocked-by: []
areas: [audio, sim-engine, sim-rules, host]
runner: claude
---

## Why

A player cannot tell by ear whether they fired or were fired at. Spitling,
burstback and turretmoth shoot the `firebolt` blueprint
(`CreatureSpecies.swift:390,428,447`). `Simulation.spawnProjectile` emits
`spellCast` with the blueprint id for every owner, and the host resolves it to
`spellCast-firebolt`, the sound of the player's own firebolt. `creature/spit` is
recorded and marked "needs a hook" in `docs/sfx-plan.md`.

## Scope

In:

- A shot fired as a creature's own attack (aimed bolt, burst, stationary
  turret) plays `creature/spit` at the firing position instead of a wand cast.
- A burst volley is one cue, not one per shot.
- Creatures that cast from a wand (hexmage) keep their spell's cast sound.
- `docs/sfx-plan.md` names all three shooting species.

Out: wind-up and strike cues (`boss-audio-cues`), the melee swipe, how shots
look, new takes. The Streamed Run gets the cue through
`streamed-run-sound-effects`, whichever lands second.

## Acceptance

First cut:

- For every creature kind with a shooting attack (looped over all kinds), one
  attack resolves to exactly one `creature/spit` key at the creature's
  position, and to no `spellCast` key.
- The player's firebolt still resolves to `wand/cast_firebolt`.
- A hexmage cast still resolves to the cast key of its spell.
- The `creature/spit` takes are in the audio manifest with a gain; running the
  bundle script a second time changes nothing.
- Digests, save bytes and `Tests/ScenarioFingerprints` are the same with and
  without an audio sink. Existing audio tests pass.
- Showcase exempt (audio only). Audible quality is not claimed.
