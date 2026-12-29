---
id: creature-anatomy
title: Give every creature kind a skeleton and poses
status: inprogress
priority: 10
complexity: 7
track: noita
depends: []
blocked-by: []
areas: [entities]
runner: claude
group: creature-bodies
---

## Why

Only the witch has a jointed body. Drawing, ragdoll deaths, knockouts and severing of creatures all need one shared description of each kind's joints and how they move.

## Scope

Rules, numbers and the project owner's decisions are in the parent goal `creature-bodies`; all numbers there are first values.

- New `CreatureAnatomy` in `Sources/SimulationCore/Entities/`: the body plans and one row per kind (joints, rods, bend limits,
  parent of each joint, role, box region and toughness of each part, cells per segment), built on `RagdollRig`. Mirrors
  `WitchRig`. Joints form a tree, so everything beyond a cut is known from the data and a new joint needs no extra code.
- New `CreatureMotion`: a pure function from existing `Creature` fields (state, phase, velocity, wind-up, facing) to joint
  positions. A creature on its feet needs no stored body and no extra tick work.

## Non-goals

Changes to `RagdollRig`, `RagdollBody`, `WitchRig` or any other existing ragdoll code: this goal only builds on them.

## Acceptance

- Anatomy: tests loop over every kind: valid rig, every joint in the tree, at least one that can be cut alive, no two kinds with the same idle figure, finite poses in every state and both facings.
- Simulation digests, saves, fingerprints and every picture are unchanged. No showcase scenario: nothing visible changes.
- PLAN.md and the affected files in `docs/interfaces/` describe the new state.
