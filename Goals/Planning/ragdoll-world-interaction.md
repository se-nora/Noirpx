---
id: ragdoll-world-interaction
title: Ragdoll pushes liquids and powder
status: planning
priority: 9
complexity: 8
track: noita
depends: [ragdoll-attachments, character-kick-material-impulse]
blocked-by: []
areas: [character, sim-rules, persistence-core]
runner: claude
group: ""
---

## Why

Depends on the outcome of the character-kick-material-impulse spike for the impulse carrier.

The long-term aim: a detailed ragdoll integrated into the simulation with interactions. It shares a design
question with `character-kick-material-impulse` (how a body imparts momentum to sand and water).

## Scope

- Ragdoll joints exchange impulses with cells (displacing liquid, scattering powder, buoyancy) using the decision
  from the kick spike, emitted as tick+1 commands inside the 148-command cap (PLAN.md remains rules).
- Joint contact feeds the world; the world (liquids, explosions) feeds the joints.
- Check `material-horizontal-velocity` and `velocity-pressure-spread` before choosing the carrier.
- The ragdoll and the free hat and wand are cosmetic until here (outside `sessionDigest` and saves). State that
  drives a command becomes authoritative: add it to `sessionDigest`, `SaveCodec` and `StreamedRunCodec` and bump
  `rulesVersion` and the streamed format version in this goal.

## Acceptance

- Deterministic replay with interaction active; command cap never exceeded.
- A falling body displaces water and sand visibly; showcase MP4 path is part of the QA evidence.
