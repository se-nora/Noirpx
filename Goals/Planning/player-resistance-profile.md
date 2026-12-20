---
id: player-resistance-profile
title: Player damage passes through a ResistanceProfile like creatures
status: planning
priority: 70
complexity: 5
track: noita
depends: []
blocked-by: []
areas: [sim-rules]
runner: claude
---

## Why

PLAN.md M5 and the parent goal: the player takes flat HP per DamageType while
creatures apply ResistanceProfile multipliers. Moving the perk immunities (fire,
explosion, melee) onto a player profile gives one damage pipeline.

## Scope

- The player's incoming damage applies `ResistanceProfile.multiplier(for:)`
  using the cause's `damageType`; immunity perks become profile entries.
- The baseline profile is all 1.0, so behaviour without perks is unchanged.
- Out of scope: armor, new perks, creature profile changes.

## Acceptance

- Every existing PlayerDamageTypeTests / immunity test passes unmodified.
- Scenario fingerprints are unchanged (no behavioural move with the base profile).
- A test: an injected 0.5 fire multiplier halves fire and lava damage, rounded
  as documented, deterministically across replay.
