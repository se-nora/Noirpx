---
id: cloudburst-perk
title: A perk that drenches the witch in water when she is hurt
status: todo
priority: 55
complexity: 5
track: noita
depends: [player-harm-step, streamed-perks-core]
blocked-by: []
areas: [sim-rules, streaming, persistence-core, hud, sandbox-scenarios]
refinement-costs: 7.14
refinement-costs-architect: 2.27
refinement-costs-manager: 4.31
refinement-costs-po: 0.56
---

## Why

Most perks change a number or switch a harm off. Few make the world react to her. A burst of water puts her out, can
quench fire around her or harden lava, and can leave her wet on ice, so it has uses and risks. PLAN.md pillars 1
(living world) and 5 (survival kit).

## Scope

Perk:

- `PerkType.cloudburst`, name "Cloudburst", effect "Water when hurt, 10 s wait". The case goes last, because saves
  encode perks by index. It only changes a rule (compare `GlassCannonEffect`: nothing to apply or revert). Offered in
  both runs, with the same draw and price range as the other perks.

Trigger:

- Causes that trigger: `contact` (bite), `creatureProjectile` (boss shots included), `explosion` (her own included),
  `fire` (contact and burning ticks) and `lava`. Causes that do not: `acid`, `poison`, `fallDamage`, `fellBelowLimit`,
  `fallingIce`. Classify with an exhaustive switch, so a new cause must be placed.
- Only health that really went down counts, so an immunity blocks the burst with no second check.
- The two harm steps of `PlayerVitals` return the set of causes that lowered health, as a small bit set without
  allocation. Do not use `lastDamageCause`, which is overwritten within a tick. `PlayerVitals` learns nothing about
  perks or worlds.
- The run collects the set over the tick and decides once, at the end, only if she is alive: in Cave Run after the
  fall limit check, beside `queueBodySplash`; in the streamed run beside the body splash. The set is neither saved nor
  digested.

Water:

- Area, relative to the body origin (bottom left): `x` from -2 to `width + 1`, `y` from 0 to `height + 1`. That is the
  body rectangle grown by 2 cells left, right and up. It includes the body, because only water touching the body puts
  her out. Use the current `FixtureCharacter.width` and `height`, never literals (`larger-witch-body` changes them).
- Collect the empty cells first, `y` ascending then `x` ascending, then write only those. No randomness. No line of
  sight check.
- Cave Run writes only inside `worldCells`. The streamed run writes only resident cells (a non-resident cell reads as
  empty) and allocates no chunk.
- Write directly with `Simulation.sealCells`, not as simulation commands: the area can exceed
  `maxSpellCommandsPerTick` and would crowd out her spells. `StreamedWorld` gets a small wrapper, and `StreamedRun`
  refreshes its stored `snapshot` afterwards, or the digest and the next move read a stale one.
- With no empty cell nothing happens and the wait does not start.
- Afterwards the water follows the ordinary rules. In Cave Run she is out and wet on the next tick, before the burning
  countdown.

Wait:

- Remaining ticks, 0 to 600, not an absolute tick (Cave Run's tick restarts with each level). Every playing tick counts
  down first, then decides. A burst on tick T allows the next on T + 600.
- Cave Run clears it on sanctuary entry and on a new level, as statuses are. The streamed run keeps counting
  everywhere.
- It enters each run digest only while above 0, so runs without the perk keep their digests.

Save:

- Cave Run: an optional block under the next free header flag, present only while the wait is above 0. Streamed: a
  field in the perk section, the next free `StreamedRunCodec.formatVersion`, with the pinned maximum size updated.
- Bump `rulesVersion` (main's value plus 1); older saves are refused, no migration.
- Refuse on load: a wait above 600, a nonzero wait without the perk, a Cave Run block holding 0, and a Cave Run block
  in a sanctuary save.

Offers, catalog and docs:

- Perk offers change for existing seeds (free choice and shop), because the pool grows by one. Update the tests and
  catalog pictures that depend on them and list them in `## Result`.
- Seed 42's offers may not contain the perk, so add a `UICatalog` entry that builds a choice with `.cloudburst`.
- Update `docs/interfaces/cave-world-and-cave-run.md`, `docs/interfaces/world-streaming.md`,
  `docs/interfaces/save-format.md` and `PLAN.md`.

Streamed statuses:

- `streamed-run-player-statuses` is not a dependency. Without it the streamed burst still acts on fire and lava, and
  there is no wet or burning on her; `PLAN.md` says so. Whichever of the two goals lands second adds the test that a
  streamed burst puts her out and leaves her wet.

Known limits, not defects: wet on ice freezes her (the perk's risk); water beside fire or lava turns to steam or
hardens it; a body completely filled with fire or other material gets no water there; water can appear behind a wall
one cell thick.

Out of scope: other perks, other liquids, stacking, electricity, sounds, perk art, a HUD display of the wait.

## Acceptance

Use hand-built worlds. Any test that generates a world uses only `DailyWorld.seeds`.

- [ ] Cave Run, one test per trigger (bite, creature shot, creature blast, own blast, fire contact, burning tick,
      lava): exactly the empty cells of the area become water; sand, oil and wall cells already in it are unchanged.
- [ ] Streamed run, the same for bite, creature shot, creature blast, own blast, fire contact and lava contact.
      Non-resident cells are skipped and none is allocated.
- [ ] Acid, poison, a fall, falling ice (Cave Run), a harm blocked by an immunity and the killing blow place nothing
      and start no wait.
- [ ] A bite and poison in the same tick still trigger. Several listed harms in one tick give one burst.
- [ ] Cave Run, burning applied with `applyPlayerStatus`: with the perk, burning is gone and wet is set on the tick
      after the first burning damage; without it she still burns then.
- [ ] Under constant harm, bursts happen on T and T + 600 and on no tick between.
- [ ] An area with no empty cell places nothing, and the next harm with room bursts.
- [ ] At the level edge no cell outside the level is written.
- [ ] The wait is 0 after entering a Cave Run sanctuary and on a new level, and keeps counting through a streamed
      sanctuary.
- [ ] Save and load on the burst tick and in the middle of the wait, in both runs: equal digest at once and after 700
      more ticks. Each invalid value listed under Save is refused.
- [ ] Runs without the perk keep their existing digests. Runs with it give equal digests on 1, 2 and 4 workers.
- [ ] The perk can be offered and taken in both runs, and the streamed every-perk effect test covers it.
- [ ] The perk text tests pass and the catalog picture shows its name and effect, unclipped.
- [ ] The harm steps still allocate nothing.
- [ ] A time-boxed Cave Run showcase `cloudburst-douses-fire` (`perks: [.cloudburst]`, `showsPlayerHealth: true`, a
      `sanctuaryWall` floor): she walks into a short strip of fire before it burns out, loses health, is drenched, the
      fire beside the water steams and she walks out with health steady. About 120 ticks, set from the measured events.
      A test pins the health loss, the burst and the end of burning within the time box, and shows that the same
      layout without the perk still burns well after contact and ends with less health. The fingerprint is committed.
- [ ] `NOIRPX_WARNING_GATE=1 scripts/checks.sh <worktree> --quick` passes.

## Result
