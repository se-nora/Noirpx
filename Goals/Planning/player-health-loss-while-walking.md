---
id: player-health-loss-while-walking
title: Explain the player's health loss while walking
status: planning
priority: 61
complexity: 4
track: noita
depends: []
blocked-by: []
areas: [sim-engine, character]
runner: claude
---

## Why

The manual verification (docs/manual-verification-report.md, row M3 and
Findings) found the player's health falling during short walks on a Cave Run
with no deliberate hazard: in Release, health went 100 -> 82 over four short
walks; in Debug, 100 -> 94 -> 88. Nothing says whether this is intended
damage or a bug.

## Scope

- Reproduce the headless M3 walk on seed 42 (the same A/D and Left/Right key
  holds) and record the health after each walk.
- Name the damage source from the simulation's damage events: fall, contact
  material, creature, or status effect. Say why Release and Debug differ in
  the numbers, if they do.
- Out of scope: new damage sources, healing (player-healing-sources) and
  knockback (player-knockback).

## Acceptance

- Either a test that pins the loss as intended behavior with the damage source
  named, or a bug fix with a regression test that fails before the fix and
  passes after it.
- The reproduced walk and its per-walk health values are named in Result.
- Zero new warnings; replay-gate digests unchanged unless the fix is
  intended to move them.
