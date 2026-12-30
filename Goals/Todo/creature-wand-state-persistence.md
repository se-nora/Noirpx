---
id: creature-wand-state-persistence
title: Save and restore creature wand state
status: todo
priority: 34
complexity: 6
track: noita
depends: [creature-wand-casting-core, cave-run-save-one-owner]
blocked-by: []
areas: [persistence-core, entities, spells]
runner: claude
---

## Why

A living hexmage makes the run unsaveable
(`SaveError.invalidGameplayField(.creatureWand)`), which blocks spawning
casters in normal play.

`cave-run-save-one-owner` comes first: it leaves one module and one copy of the checks to change.

## Scope

Store the wand runtime (mana, cooldowns, cast state, next slot, RNG state) per
living caster. Validate it on decode and restore, and remove both refusals.
Apply the version rule in `docs/interfaces/save-format.md`, and update that
file and PLAN.md.

## Acceptance

- A save taken mid-wind-up, mid-volley and during cooldown restores to an equal
  `sessionDigest`, and stays equal for 300 more ticks.
- Corrupt wand state throws an explicit error.
- Runs without casters behave as before.
