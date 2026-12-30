---
id: creature-ragdoll-remains
title: Let dead creatures fall as ragdolls
status: todo
priority: 10
complexity: 8
epic: creatures
depends: [boss-as-creature, ragdoll-world-response]
blocked-by: []
areas: [entities, ragdoll, sim-rules, streaming, persistence-core, rendering]
runner: claude
group: creature-bodies
---

## Why

A dying creature vanishes into a few cells. Its body should fall, collide, be pushed by blasts and lie in the world.

## Scope

Rules, numbers and the project owner's decisions are in the parent goal `creature-bodies`; all numbers there are first values.

- New `CreatureRemainsBody`, holding a `RagdollBody`, owned by `CaveRun` and `StreamedRun`. Generalise
  `DetachedPieceDefinition`, whose source joints are witch-only today, and share its launch code.
- `CreatureTick` starts these bodies instead of calling `CreatureRemains.layout` at once. Cells are still written through
  `enqueueRemains`, including the rule that keeps a pile away from the creature that bit the victim.
- A resting body is not stepped until a blast, a hit or a change in the cells under it wakes it.
- Joint state goes into digests and both save codecs. A streamed chunk that unloads turns its bodies into cells first.
- Until `creature-remains-decay`, a body falls apart into cells after 300 ticks.
- Depends on `ragdoll-world-response`, already queued, for blasts pushing free joints.

## Acceptance

- Remains: the same seed replays identically; saving mid-flight and loading continues identically; no part ends inside terrain; cell limits hold with severed parts included; the 65th body makes the oldest fall apart.
- Showcase: a blast death; MP4 path in the QA evidence.
- The heaviest load this goal allows, of the parent's 162 living creatures plus 64 bodies, once all standing or resting and once all falling, compared with today against the 8 ms p95 tick budget. Local Mac numbers only, not iPhone evidence.
- `rulesVersion` and the save format versions of both codecs are bumped, with no migration code; moved goldens are re-recorded and the reason stated.
- PLAN.md no longer says that remains have "no corpse entity, body physics or remains budget".
- PLAN.md and the affected files in `docs/interfaces/` describe the new state.
