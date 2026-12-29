---
id: witch-knockouts-and-severing
title: Let the witch be knocked down, frozen solid and maimed
status: todo
priority: 10
complexity: 9
track: noita
depends: [creature-joint-severing, ragdoll-attachments, ragdoll-death-takeover, ragdoll-world-interaction, ragdoll-lighting]
blocked-by: []
areas: [character, ragdoll, sim-rules, streaming, persistence-core, rendering]
runner: claude
group: creature-bodies
---

## Why

The project owner wants the witch under the same rules as creatures, after her own ragdoll goals.

## Scope

Rules, numbers and the project owner's decisions are in the parent goal `creature-bodies`; all numbers there are first values.

- Starts only after her own ragdoll goals: `ragdoll-attachments`, `ragdoll-death-takeover`, `ragdoll-world-interaction`, `ragdoll-lighting`.
- Stun, unconsciousness and freezing drop her body as `creature-knockouts-and-freezing` does for creatures; her joints can be severed as in `creature-joint-severing`.
- Her ragdoll is looks-only today and those goals say so. This goal changes that for the time she is down, and for lost limbs.
- She gets the same get-up time and protection against being kept down, and always gets up again while alive.

## Acceptance

- Witch: knocked down, frozen and maimed in both run types, she always gets up again, and a lost limb grows back.
- `docs/interfaces/` states when her ragdoll counts for the rules (down, lost limbs) and that it stays looks-only otherwise.
- Showcase: the witch knocked down, frozen and maimed; MP4 path in the QA evidence.
- `rulesVersion` and the save format versions of both codecs are bumped, with no migration code; moved goldens are re-recorded and the reason stated.
- PLAN.md and the affected files in `docs/interfaces/` describe the new state.
