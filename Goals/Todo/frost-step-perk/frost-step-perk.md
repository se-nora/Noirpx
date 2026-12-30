---
id: frost-step-perk
title: A perk that freezes water under the player's feet
status: todo
priority: 53
track: noita
depends: [ice-rests-on-water, material-thermal-model, cave-water-pools]
blocked-by: []
areas: [sim-rules, character, persistence-core, hud, sandbox-scenarios]
group: frost-step-perk
runner: claude
complexity: 5
refinement-costs: 7.59
refinement-costs-architect: 2.64
refinement-costs-manager: 4.95
---

## Why

Every current perk is an immunity, a stat, an economy bonus or crafting access. None changes how the world reacts to
the player, which is where Noita-like perks create new routes and tactics (PLAN.md, pillar 5, Player survival kit).
With Frost Step the witch walks across a pool on a crust of ice that forms ahead of her and melts behind her.

The benefit is mostly staying dry: planned pools are 2 to 3 cells deep, so she could wade them. Dry matters because a
wet player on ice is frozen.

## Scope

- One new perk, case `frostStep`, name "Frost Step", text "Water freezes underfoot". The case goes last in `PerkType`,
  because saves encode perks by index. It only changes a rule (compare `GlassCannonEffect`). It is offered with the same
  weight as the other perks and priced like the common ones.
- When it acts: in a Cave Run that is playing, when the perk is held, the character was grounded at the start of the
  tick, no cell of the body is water and the player is not wet. It runs after the material tick and the biome hazards and
  before the character moves (`CaveRun.advance`).
- Which cells: the columns under the body plus 4 columns ahead in the direction of movement input (only the columns under
  the body without input). In each column, the topmost water cell that has an empty cell above it, searched from 4 rows
  below the feet to 2 rows above them. One cell thick. At most 8 cells per tick, columns under the body first, then
  outward. No randomness. Cells inside the player, a creature body (dead and segmented ones included) or a rigid body,
  and cells out of bounds or not resident, are skipped.
- Use the character's current width and height, never literal sizes (`larger-witch-body` changes them).
- Keep the cell selection in one pure function (character rectangle and material lookup), so the streamed run can reuse
  it.
- The ice is a transmutation, like a magic liquid product: it starts at the temperature of painted ice and its creation
  is not heat exchange. From then on it follows the ordinary ice rules of the thermal model (heat exchange, melting,
  digging). No pinned temperature and no exemption from melting. Seal the cells through one helper that also sets their
  thermal state (`Simulation.sealCells` sets none).
- Bump `rulesVersion` (main's value plus 1); older saves are refused, no migration. Update
  `docs/interfaces/cave-world-and-cave-run.md` and `docs/interfaces/save-format.md`.
- Perk offers change for existing seeds (free choice and shop). Update the tests and catalog pictures that depend on
  them and list them in `## Result`.
- The streamed run has no perks today. If `streamed-perks-core` has merged first, add the streamed effect here.

Known limits, not defects: the perk is off for the 2 seconds after a swim, a long jump off the crust lands in water, and
a wet player who climbs onto old ice can still be frozen by the existing rule.

Out of scope: freezing lava, blood, acid or oil; freezing creatures; damage or resistance changes; changes to the
freezing of wet players or to ice friction; other new perks.

## Acceptance

Use hand-built pools. Any test that generates a world uses only `DailyWorld.seeds`.

- [ ] With the perk, holding one direction crosses a pool 40 columns wide and 3 deep, at 20 C and at 35 C: no body cell
      is ever water and the player never gets wet.
- [ ] The same works in both directions with banks 0, 1, 2 and 3 cells above the water surface, including climbing out.
- [ ] Standing still in the middle of the pool for 600 ticks leaves the player grounded and dry.
- [ ] Without the perk, the same inputs give the same digests as before this goal.
- [ ] A submerged, airborne or wet player freezes nothing, and a submerged player can still swim out.
- [ ] No tick freezes more than the cap, only water cells change (each frozen cell is one water cell fewer), and no cell
      inside the player, a creature or a rigid body freezes. The selection works across chunk borders and at the world
      edge.
- [ ] Left alone at 20 C the crust melts again and the water count returns. The time is reported, not asserted.
- [ ] The thermal model's closed-box heat tests pass unchanged.
- [ ] Equal digests with 1, 2 and 4 workers, and after save and load in the middle of a crossing.
- [ ] The perk is offered with its name and text, can be taken, and survives save and load; `rulesVersion` is bumped.
- [ ] A time-boxed showcase shows the crossing (the scenario format gets a way to start with a perk if it has none); its
      fingerprint is committed and the rendered MP4 is opened and described.
- [ ] `NOIRPX_WARNING_GATE=1 scripts/checks.sh <worktree> --quick` passes.
- [ ] `## Result` states measured figures: how long the crust lasts (middle and edge cells) at 35, 20, 12 and -5 C while
      walking, standing and turning back, how it behaves on a sloshing surface, and the tick cost of standing on a pool.

## Result

Written at delivery: a short merge summary and the unverified dimensions.
