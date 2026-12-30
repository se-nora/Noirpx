---
id: wet-fire-interaction
title: Fire dries a wet body before it can burn
status: todo
priority: 31
complexity: 5
epic: materials
depends: [player-status-effects]
blocked-by: []
areas: [sim-rules, entities, persistence-core, hud]
runner: claude
refinement-costs: 5.85
refinement-costs-architect: 2.02
refinement-costs-manager: 3.83
---

## Why

Today a wet body that touches fire starts burning and stays wet, and the HUD
shows Burning and Wet together (`Creature.applyDamage`; `CaveRun.advance` for the
player). Owner decision (below): wet keeps fire from igniting, fire dries the
body instead, and getting wet puts burning out. The two are never active
together. Serves PLAN.md pillars 3 and 5.

## Scope

**Who.** Every `StatusSlots` holder: creatures (Cave Run and streamed run) and
the Cave Run player. The streamed player has no statuses yet. Spawner nests are
out.

**Numbers** (named constants in `StatusSlots`).

- `waterWetTicks`: 120 -> 600 (10 s). With 120 a body dries by itself long
  before 5 s of fire.
- Fire drying: 1 extra wet tick per fire-contact tick on top of the normal
  countdown, so 300 contact ticks dry a full 600.

**The rule lives in `StatusSlots` only.**

- `apply(_:)` refuses burning while wet, removes burning when wet is applied,
  and returns whether it applied (discardable result). `applyWaterContact()`
  goes through it.
- One drying function, called by creature and player on each fire-contact tick.
  It removes wet at 0.
- `CaveRun.applyPlayerStatus` returns false for burning while wet.
  `Creature.applyDamage` reports `appliedStatus = .burning` only when burning was
  applied.
- Raw slot writes stay only in restore. Status decode and restore, for player and
  creature, reject burning together with wet as corrupt.

**What counts as fire contact.**

- Player: what starts burning today (any fire cell, or damaging lava).
- Creature: any fire or lava cell in the body scan, kept as its own flag, because
  `materialDamage` reports only the heaviest hazard and can hide fire behind acid.
- Raw fire and lava damage is unchanged while wet.
- Fire-type spell and blast hits damage and thaw as today. They neither ignite
  nor dry a wet creature.
- Fire also dries a fire-immune player and `elemental` creatures. For a wet
  immune player the hazard scan runs for drying only: no damage, burning or
  poison.

**Order inside a tick.**

- The burning attempt comes first, then drying, so the tick that dries a body
  never ignites it.
- Player: step 5 of `CaveRun.advance`, before the water check and the countdown.
- Creature: drying runs after hazard step 7, on every contact tick, outside the
  `damageCooldown` gate.
- Water and fire in one tick: water wins. Burning is out, wet is full, no drying
  that tick. This includes the tick the body enters water.
- A creature still takes the periodic burning damage read at the start of the
  extinguishing tick; the player does not. Both as today.

**Ice.** Wet on ice gives frozen on every tick it holds, so a 600-tick wet would
hold a body for about 12 s. The ice freeze consumes wet, as frost hits already
do, unless the body touches water on that tick. Off water, one freeze lasts
120 ticks (player) or 180 (creature). In water on ice the body stays frozen and
wet.

**Versions.** Take the next `SaveCodec.rulesVersion` after `main` (36 when
written), with no migration: older Cave Run saves are refused. No layout change,
so the run format and `digestVersion` stay. The streamed save holds no statuses
and stays. Moved digests, goldens and fingerprints are re-recorded and listed in
`## Result`.

**HUD.** No code change. The `hud-player-statuses` catalog state in
`Sources/HUDRender/UICatalog.swift` and the HUD tests that pair burning with wet
use poisoned instead.

**Docs.** `docs/interfaces/cave-world-and-cave-run.md` (step 5, status table,
the "starts burning and stays wet" sentence), `docs/interfaces/save-format.md`
(version and history), `PLAN.md` (hazard status paragraph).

**Boundaries with other goals.**

- player-harm-step moves this rule unchanged from `CaveRun.advance` into
  `PlayerVitals`. If it has landed, change the rule there; "step 5" above then
  means its material contact step.
- If streamed-run-player-statuses has landed, this goal also covers the streamed
  player and adds the both-statuses check to the streamed save.
- player-body-temperature later deletes the player's ice freeze and only reads
  `wet`. Its "staying wet" cases need water contact to continue, because wet
  alone lasts 10 s.
- material-stains-and-coatings may later change how long wet lasts, not the
  exclusion.

**Non-goals.** Steam, evaporating water cells, partial wetness, new visuals or
sounds, changes to the frost or electric rules.

## Acceptance

- Player and creature, starting at wet 600 with fire contact every tick and no
  water: no burning on contact ticks 1 to 300, and wet is gone after tick 300.
- The player burns on contact tick 301. A creature burns on its first fire damage
  tick from 301 on.
- Without fire, wet from one water contact lasts 600 ticks. Leaving fire midway
  returns to the normal countdown.
- Gaining wet while burning removes burning on that tick, on water entry and
  through a direct `apply`.
- Fire and water in one tick, for player and creature, also on ice: wet and not
  burning.
- A test over every order of `apply` calls and the drying function never finds
  both statuses.
- A wet creature hit by a fire spell takes the damage, does not burn, keeps its
  wet ticks and reports no applied status.
- A creature touching acid and fire together still dries.
- A wet fire-immune player dries in fire with no damage, burning or poison. An
  `elemental` creature dries too.
- Wet on ice off water freezes once (120 player, 180 creature) and removes wet.
  In water on ice the body stays frozen and wet.
- Saves holding both statuses are refused, for player and creature. A run saved
  mid-drying continues to the same digest as the unsaved run.
- The same seed and commands give identical digests twice, through drying,
  ignition and extinguishing.
- The contact step allocates nothing, draws no new random numbers, and adds at
  most one body scan per tick (wet immune player).
- Tests that pin the old rule are rewritten, not deleted, among them
  `testWetPlayerTouchingFireStartsBurningAndStaysWet_existingCreatureRule`,
  `testCreatureWaterStepUnchanged`, `testWetPlayerOnIceFreezesAndStaysWet`,
  `testMidStatusRoundTripMatchesToExpiry` and `SaveRulesVersionGuardTests`.
- New showcase scenario `wet-fire-interaction`, about 360 to 420 ticks: the
  player leaves water, stands in a small fire kept alive by repeated paint, stays
  unburnt for 300 contact ticks, ignites, then steps into water and goes out. A
  test pins each event. The MP4 path is part of the QA evidence.
- `player-status-effects` keeps its pinned event ticks.

## Decision (project owner)

Wet resists fire, fire dries wet, wet extinguishes fire:
- While wet, touching fire starts no burning. Fire contact drains the wet
  duration faster than normal: about 5 seconds of continuous fire contact dries
  a fully wet body (slow drying; owner's choice). Pinned by a test in ticks.
- When wet has run out, the next fire contact starts burning.
- Gaining wet while burning extinguishes the burning immediately.
- Burning and Wet are therefore never active together; the HUD cannot show both.

Assumed in refinement (not asked):
- "About 5 seconds" is 300 contact ticks from a full wet of 600.
- Wet now lasts 10 s instead of 2 s. The 5 s of drying needs it; the HUD row
  stays longer and frost or shock can use the wet for longer.
- The extinguish also applies on the tick wet is gained by entering water.
- Damaging lava dries like fire, since it also ignites.
- The ice freeze consumes wet off water, so the longer wet does not triple the
  freeze.

## Result
