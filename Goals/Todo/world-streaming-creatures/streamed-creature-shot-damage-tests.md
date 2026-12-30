---
id: streamed-creature-shot-damage-tests
title: Pin streamed damage causes across save
status: todo
priority: 55
complexity: 1
epic: creatures
depends: [streamed-creature-simulation, streamed-run-harm-rules]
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
- Tests only. No source behaviour change.
- Explosions of creature projectiles are covered by `streamed-run-harm-rules`,
  which makes them hurt the streamed player.
- Non-goals: roster changes, damage rule changes.

## Acceptance
- A table-driven test over every entry of `StreamedRun.damageCauses` encodes,
  decodes and re-encodes a streamed run to identical bytes with equal vitals,
  for a living run and for a dead one. A cause added to the list without a
  case fails the test.
- `## Result` says no showcase scenario was added because the change is tests
  only.
