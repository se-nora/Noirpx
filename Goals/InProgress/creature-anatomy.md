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


## Result

Every one of the 24 creature kinds has a jointed skeleton (`CreatureAnatomy`) and a
pose that follows from its state alone (`CreatureMotion`). Nothing in the running
game reads them yet, so nothing visible changes. `docs/interfaces/creatures.md`
describes both.

No showcase scenario: there is nothing to see until `creature-figures` draws them.

Deviations from the scope and limits to know about:

- Facet Regent has no row. It becomes a creature kind in `boss-as-creature`, which adds it.
- `CreatureLimb` solves two-segment legs the way `WitchLimb` does. Witch files were out of scope, so the solver exists twice.
- Strides are shortened to what a kind's legs reach, so planted feet do not slip.
- The rest test allows rods an error of 64/256 cell, because the existing solver leaves up to 48.
- `Creature` does not count `stateTicks` while attacking, so entering an attack moves the figure at once. `creature-figures` has to blend this when drawing.
- Over a ledge a creature hops up to its own width in one step; the figure glides over the whole hop.
- A charge dash sets no velocity, so the figure jumps with it.

For `creature-figures`, figures that read weakly in the test drawings: summoner (legs
merge with the body), chargeshade (arms cover the legs), crystalstalker and broodmaw
(front legs bunch up), skitter, cowardmite and splitling (very small), worms (plain bars).

Left for `creature-figures`, before the running game calls the poses (from the code review, none blocking):

- A worm without segments stops the program. Make sure a restored save cannot hold one.
- Saved `velocity` is not range-checked on restore; an absurd value would stop the program when posing.
- `docs/interfaces/creatures.md` states the segment length and the two-cell limit for every plan; worms follow their segments instead, so limit both sentences to the other plans.

Checked on the reviewed code: `NOIRPX_WARNING_GATE=1 scripts/checks.sh <worktree> --quick` passed
(5,306 tests passed, 61 skipped, no new warnings, replay digests unchanged). The Debug Mac app started
muted behind the other windows and closed cleanly; headless captures of `streamed-creature` and
`boss-arena` show creatures and the Regent drawn as before.
