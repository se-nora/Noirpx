---
id: creature-joint-severing
title: Let creatures lose limbs at any joint
status: todo
priority: 10
complexity: 9
epic: creatures
depends: [creature-knockouts-and-freezing]
blocked-by: []
areas: [entities, ragdoll, creature-ai, sim-rules, streaming, persistence-core, rendering]
runner: claude
group: creature-bodies
---

## Why

Hits should be able to take a creature apart at any joint while it lives on, weaker, or after its death.

## Scope

Rules, numbers and the project owner's decisions are in the parent goal `creature-bodies`; all numbers there are first values.

- `Creature` gains damage per joint, the set of cut joints and the blood it has left, saved and in digests.
- One shared cut splits a body in two: the joint stays on the stump and is copied to the loose part. The smaller rigs are
  derived from `CreatureAnatomy` once per kind and cut, then reused by loose parts, fallen bodies and corpses; an individual's
  size and leg length are applied as a scale.
- Joint hits go into the projectile, blast and bite sections of `CreatureTick.swift`. Effects go into the movement counter,
  `updateAttackState`, `updateCaster` and the summon step of `Creature.swift`.
- `CreatureMotion` limps or drags according to what is missing. Fallen bodies leave the missing parts out.

## Acceptance

- Severing: tests cut every joint of every kind, and exactly the part beyond it comes off; a second, higher cut works; sturdier kinds and stronger individuals need more force; a hit that is too weak leaves no mark; neck and spine never part on a survivor; each role has its stated effect; fire and poison never sever; both run types and a save and load keep every cut.
- Showcases: a crawler that loses a lower leg, then the whole leg, and still limps after the witch, and a Regent losing an arm; MP4 paths in the QA evidence.
- The heaviest load this goal allows, of the parent's 162 living creatures plus 64 bodies, once all standing or resting and once all falling, compared with today against the 8 ms p95 tick budget. Local Mac numbers only, not iPhone evidence.
- `rulesVersion` and the save format versions of both codecs are bumped, with no migration code; moved goldens are re-recorded and the reason stated.
- PLAN.md and the affected files in `docs/interfaces/` describe the new state.
