---
id: creature-knockouts-and-freezing
title: Let stunned, unconscious and frozen creatures fall
status: todo
priority: 10
complexity: 9
epic: creatures
depends: [creature-remains-decay, creature-flight]
blocked-by: []
areas: [entities, ragdoll, creature-ai, sim-rules, streaming, persistence-core, rendering]
runner: claude
group: creature-bodies
---

## Why

A living creature that is stunned, knocked out or frozen keeps standing. It should go limp, or fall as one solid piece when frozen.

## Scope

Rules, numbers and the project owner's decisions are in the parent goal `creature-bodies`; all numbers there are first values.

- `Creature` gains an optional fallen body: a `RagdollBody`, whether it is limp or frozen, and the get-up timers. It exists
  only while the creature is down and reuses `creature-ragdoll-remains`'s saved joint format.
- Limp: `RagdollBody.release` from the current pose. Frozen: a second `RagdollRig` built from the pose at that moment, with
  rods between all joints and no bend limits, so the existing solver keeps it rigid. Joints that share a point need a
  small offset, because a rod must have a length.
- Unconscious is the existing `stunned` status with a longer duration. `StatusSlots.blocks` is shared with the witch, so the
  attack block for stunned creatures goes into `Creature`.
- While down, `Creature.advance` skips AI and movement, `bodyCells` and `bodyShape` give the cells under the body (worms
  already give their segments there), and `position` follows the body wherever the standing box fits.
- Getting up drives the joints from the lying pose back to `CreatureMotion`.
- Blast damage falls off in the outer half of the reach, down to one basic shot at the rim, for every body, the witch
  included (owner, 2026-12-30: the damage system is consistent for everything alive). Whichever of this goal and
  `creature-burn-rate` lands second keeps both rules: one base amount and one falloff for every body.

## Acceptance

- Knockouts: every kind goes limp, lands and gets up in open ground, in a tight tunnel and at a chunk edge; nobody wakes inside terrain; a downed creature never attacks; repeated blasts cannot hold it down; a blast kills a weak creature up close and leaves it alive at its rim; the witch and a creature with no resistance lose the same health at the same distance.
- Freezing: joint distances stay within a quarter cell of the frozen pose while it falls, tips and lands; a frozen flyer drops; fire thaws it; saving mid-fall and loading continues identically.
- Showcases: a group knocked out at a blast's edge that gets up, and a flyer frozen in mid-air that drops and tips over; MP4 paths in the QA evidence.
- The heaviest load this goal allows, of the parent's 162 living creatures plus 64 bodies, once all standing or resting and once all falling, compared with today against the 8 ms p95 tick budget. Local Mac numbers only, not iPhone evidence.
- `rulesVersion` and the save format versions of both codecs are bumped, with no migration code; moved goldens are re-recorded and the reason stated.
- PLAN.md and the affected files in `docs/interfaces/` describe the new state.
