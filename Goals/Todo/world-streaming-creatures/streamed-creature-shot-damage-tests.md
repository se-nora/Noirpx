---
id: streamed-creature-shot-damage-tests
title: Pin streamed damage causes across save and creature explosions
status: todo
priority: 55
complexity: 2
track: noita
depends: [streamed-creature-simulation]
blocked-by: []
areas: [creature-ai, streaming]
group: world-streaming-creatures
runner: claude
refinement-costs: 1.74
refinement-costs-architect: 0.57
refinement-costs-manager: 0.97
refinement-costs-po: 0.20
---

## Why
A streamed run killed or hurt by a creature must still say so after save and
resume. Codec round trips cover only the `.contact` and `.fallDamage` causes,
not creature shots or explosions. Serves PLAN.md pillar 3 (Hostile caves).

A shot from a generated ranged creature reaching the streamed character is
already tested (`StreamedRangedCreatureShotTests`), and ranged kinds are in the
streamed roster.

## Scope
- Tests, plus one doc correction. No source behaviour change.
- "Known limits" in `docs/interfaces/world-streaming.md` says explosions of
  creature projectiles never hurt the streamed player and that "generated runs
  meet this path". Every rostered shooter fires `firebolt`, whose explosion
  radius is 0, so no generated creature meets it: correct that sentence.
- Non-goals: roster changes, damage rule changes (including whether projectile
  explosions should hurt the player).

## Acceptance
- A table-driven test over every entry of `StreamedRun.damageCauses` encodes,
  decodes and re-encodes a streamed run to identical bytes with equal vitals,
  for a living run and for a dead one. A cause added to the list without a
  case fails the test.
- A test constructs a creature-owned explosive projectile that explodes with
  the streamed character inside its radius and no direct hit: it adds no
  `.explosion` damage. The same test shows that a queued suicidegrub blast of
  that radius does. The test names this as the documented known limit.
- The corrected sentence is in `docs/interfaces/world-streaming.md`.
- `## Result` says no showcase scenario was added because the change is tests
  and docs only.
