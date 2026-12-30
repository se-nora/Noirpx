---
id: burning-liquids-hurt
title: Burning oil, pitch and other fuel hurt whoever touches them
status: todo
priority: 46
epic: materials
depends: [wet-fire-interaction, player-harm-step, shared-status-and-contact-rules]
blocked-by: []
areas: [sim-rules, entities, creature-ai, streaming, persistence-core, rendering]
complexity: 5
runner: claude
refinement-costs: 6.76
refinement-costs-architect: 2.12
refinement-costs-manager: 4.64
---

## Why

A burning oil pool or pitch seam hurts nobody today. A burning fuel cell keeps
its material until it burns out, and the damage rules of the player and the
creatures only look for `.fire`, lava and acid cells. The witch can stand in a
burning pool at full health while the hazard marks drawn over her say she is in
fire. Creatures walk through it too. After this goal, lighting a pool is a real
weapon and a real danger (PLAN.md pillars "Living material world", "Hostile
caves" and "Player survival kit").

## Scope

**Which cells.** A cell burns when its material has a combustion row in the
material catalog (`canBurn`) and its thermal state has `isBurning`. Today that
is oil, pitch, blood, corpse, coal and wood. Read the catalog; write no second
material list. Unlit or merely hot fuel never hurts.

**Touching.** One predicate in `SimulationCore` decides it for any body box:

- A burning cell inside the body touches it.
- A burning cell of a material that blocks characters (pitch, wood, coal,
  corpse) also touches when it shares an edge with a body cell: under the feet,
  above the head, at either side. Corners and one-cell gaps do not touch.
- `.fire`, lava and acid keep today's rule: inside the body only.
- A cell in a non-resident chunk or outside the world never burns.

**Effect.** A touching burning cell counts as one `.fire` cell wherever the
damage rules count fire. No new damage value, death cause or status source.

- Player: the fire rate (`PlayerVitals.fireThousandthsPerTick`, 0.033 health per
  tick, scaled as today) however many cells touch, cause fire, and the burning
  status fire gives. It counts towards the two-cell minimum of lava and acid, as
  fire does.
- Creature: the same as the player, through the shared contact rule of
  `shared-status-and-contact-rules`: the same rate, cause and burning status,
  scaled by the species' resistances. Species immune to fire (emberwing) take
  none.
- The fire immunity perk, sanctuary, wet bodies and water follow the rules
  `wet-fire-interaction` set for a fire cell, unchanged.

**Where.**

- Player: the contact step `player-harm-step` moves into `PlayerVitals`. It gets
  a burning lookup beside its material lookup, so Cave Run and the streamed run
  share the rule. Statuses in a streamed run follow whatever `main` does.
- Creatures: the body scan in `Session/Creature.swift`, with a burning lookup
  passed from `Session/CreatureTick.swift` (both runs). The Chime Warden already
  has its own burning lookup and keeps its rules.
- Marks: `PlayerOverlay.isMarkCell` calls the core predicate instead of naming
  oil and pitch. Burning blood, wood, coal and corpse get marks too, so a mark
  always means harm. How a mark looks does not change.

**Cost.** Read the thermal state only for cells whose material can burn. Scan at
most the body and its edge ring. No allocation.

**Determinism and saves.** No random numbers and no new saved state. Take the
next free `SaveCodec.rulesVersion` after `main`; no migration. The run format,
`digestVersion` and the streamed save format stay. Re-record the replay goldens
and scenario fingerprints that move, and name each with its reason in
`## Result`.

**Balance.** Change no number. Measure before and after with an idle player on
five worlds (`DailyWorld.seeds` if delivered, else five seeds starting from the
day's seed; a throwaway run, not a committed test): creature deaths by fire and
player health after 3,600 ticks. A large rise is reported as a finding, not
tuned here.

**Showcase.** New scenario `burning-fuel-hurts`: a firebolt lights an oil pool
with a creature in it and the creature loses health; the player steps onto
burning wood or coal, loses health and ignites, then enters water and goes out.
Set the length from the measured events.

**Docs.** `docs/interfaces/cave-world-and-cave-run.md` ("Health and damage";
replace the stale "Touches hazard" section, which names a function that no
longer exists), `world-streaming.md` (player damage), `materials-reactions.md`,
`save-format.md` (rules version history), PLAN.md ("Survival kit" row).

**Overlaps.** This goal reads only `isBurning`, so it runs in either order with
the goals below; whichever lands second adapts.

- `material-damage-table`: a touching burning fuel cell uses fire's catalog row,
  and the shared predicate stays the only geometry for it.
- `material-thermal-model`: a cell it puts out stops hurting.
- `witch-hazard-marks-spike`: compare against the marked set on `main`.
- `oil-trail-modifier`: once this lands, a lit trail hurts creatures and the
  player.
- `creature-tick-material-closure-copy`: the burning lookup sits beside
  `materialAt` and follows the same closure rule.

**Non-goals.** Creatures avoiding burning cells (path classes are per material,
not per burning state; follow up only if the balance table shows many creature
fire deaths), ignition, spread and burnout rules, mark style, sounds, new
visuals, damage tuning, nests, the bosses' own damage rules, Beacon Run.

## Acceptance

- [ ] A test loops over every `Material`: for the player and for a creature,
      each `canBurn` material hurts when lit and not when unlit, in Cave Run and
      in the streamed run.
- [ ] Geometry tests: burning pitch, wood, coal and corpse hurt from below,
      above and both sides, not from a corner or across a one-cell gap. Burning
      oil and blood hurt only inside the body.
- [ ] One and many touching burning cells cost the player the same health per
      tick as one `.fire` cell, and a death there reports cause fire.
- [ ] Tests cover the fire immunity perk, an emberwing, a wet player, water on a
      burning player, and sanctuary, each matching the result for a `.fire`
      cell.
- [ ] A test compares the marks with the harm predicate for every material, lit
      and unlit, over the player's body, edge ring and corners: they agree.
- [ ] Tests at a chunk edge, at negative coordinates, at the world edge and
      beside a non-resident chunk neither throw nor hurt from a missing cell.
- [ ] The same seed and commands give equal digests twice and on one and several
      workers, with a player and a creature in burning fuel.
- [ ] A Cave Run saved while the player stands in burning fuel reaches the same
      digest as the unsaved run. A save with the previous rules version is
      refused with the existing error.
- [ ] `SimBenchmark --allocations` shows no added allocations against the base
      build, and `SimBenchmark --tick-passes` for `cave_run_512x256` is recorded
      before and after in `## Result`.
- [ ] `## Result` has the balance table and lists every re-recorded golden and
      fingerprint with its reason.
- [ ] A scenario test pins, within the time box, the pool lighting, the creature
      losing health, the player losing health and igniting, and water putting
      her out.
- [ ] The MP4 of `burning-fuel-hurts` is rendered with `CaptureComparison`, and a
      `--frames` still shows marks on the burning wood or coal at her feet.
- [ ] If `burning-body-ignites` has merged, a witch burning on a finite fuel
      patch stops burning within a pinned tick count once the fuel is gone, and
      the two goals share one body-contact cell walk.
- [ ] `NOIRPX_WARNING_GATE=1 scripts/checks.sh <worktree> --quick` passes.
