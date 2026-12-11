---
id: creature-shot-damage-tuning
title: Tune creature shot damage against the player
status: planning
priority: 30
complexity: 4
track: noita
depends: [ranged-creatures-in-generated-caves]
blocked-by: []
areas: [sim-rules, entities]
runner: claude
---

## Why

A spitling or turretmoth shot costs the player 60 of 100 health and a burstback
shot 30, so two hits end a run. These numbers fall out of a value chosen for
creature hits, not out of play.

## Scope

- Split the species field `projectileDamage` (`CreatureSpecies.swift`). It
  means both the damage that species takes per projectile hit as a victim and
  the damage its own shot deals to the player; each gets its own field.
- Decide whether a creature shot stops on the player body. It passes through
  today and goes on to hit what is behind the player.
- Tune the player-facing damage after play testing generated caves with ranged
  creatures in them.

Non-goals: roster placement (`ranged-creatures-in-generated-caves`), contact,
explosion or hazard damage, new attack modes.

## Acceptance

- Damage taken by a creature and damage dealt to the player are separate
  species values; creature-versus-projectile behaviour is unchanged by the
  split, pinned by tests.
- The chosen player damage per species and the stop-or-pass decision are
  recorded with the play-test evidence and pinned by tests.
- The `turretmoth-bolt-hits-player` showcase matches the tuned values.

## Result
