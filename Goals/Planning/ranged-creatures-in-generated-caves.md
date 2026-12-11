---
id: ranged-creatures-in-generated-caves
title: Ranged creatures in generated cave rosters
status: planning
priority: 25
complexity: 4
track: noita
depends: []
blocked-by: []
areas: [worldgen]
runner: claude
---

## Why

Creature shots damage the player in Cave Run, but the generated rosters
(`Sources/SimulationCore/World/CaveBiomeRoster.swift`) contain no spitling,
burstback or turretmoth, so a player never meets a ranged shot in normal play.

## Scope

- Add spitling, burstback and turretmoth to Cave Run biome rosters: which
  biome gets which species, at what weight, and from which level.
- Selection stays a pure function of the existing generator inputs; seeded
  worlds remain reproducible, and pinned digests that move are re-recorded with
  the reason stated.

Non-goals: shot damage or cadence tuning (`creature-shot-damage-tuning`), new
species, changes to projectile or damage rules.

## Acceptance

- Each of the three species spawns in at least one generated Cave Run biome,
  pinned by a test over fixed seeds.
- The first biome's difficulty stays survivable: the refinement pass states
  from which level ranged creatures appear and a test pins it.
- A showcase scenario or a headless run on a generated cave shows a ranged
  creature shooting the player.

## Result
