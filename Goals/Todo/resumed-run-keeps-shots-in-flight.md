---
id: resumed-run-keeps-shots-in-flight
title: Shots in the air survive a save and load
status: todo
priority: 70
complexity: 6
epic: saves
depends: [resumed-run-keeps-creature-paths]
blocked-by: []
areas: [persistence-core, sim-rules]
runner: claude
refinement-costs: 8.24
refinement-costs-architect: 3.38
refinement-costs-manager: 3.76
refinement-costs-po: 1.10
---

## Why

PLAN.md: fixed ticks and seeded reproducibility, and a save resumes a run. A save holds no projectile
(`docs/interfaces/save-format.md`), so Save & Quit mid-fight and load removes every shot in the air at no cost, and an
enemy shot about to hit is gone. A creature blast queued for the next tick (`suicidegrub`) is lost the same way. It is
the same kind of escape as skipping a wand recharge (`cave-run-save-live-wand`). After
`resumed-run-keeps-creature-paths` this is the largest remaining cause of a resumed fight differing.

Decided at refinement: the Cave Run save keeps them. A player can notice that a save made just before a lethal hit now
kills on load, and death deletes the run's saves.

## Scope

- Cave Run saves (NRSV) only. Save each live projectile, the next projectile id, which shots already hit the player
  (`CaveRun.playerHitProjectileIds`) or the boss (`BossEncounter.hitProjectileIds`), and the queued explosions
  (`Simulation.pendingExplosions`) in queue order.
- Field list as read from the code on 2026-12-31: id, blueprint id, position, velocity, maximum speed, remaining
  lifetime, age, damage bonus, owner (with creature id and kind), payload trigger, payload blueprint id, payload
  modifiers, nested payload chain, payload depth and whether the payload fired. Gravity and flags come from the registry
  blueprint. Take the list again from the code as delivered.
- No shipped blueprint has a maximum range: refuse by a named error to encode a shot that has one, or save range,
  distance travelled and last path as well.
- A test fails when `ProjectileEntity` gains a stored field that the save neither writes nor lists as derived, and
  `save-format.md` states the rule. `homing-shots-steer`, `shot-trails-leave-material`, `spell-hit-damage` and other
  goals that add a shot field were written for unsaved shots: whichever merges after this goal saves its field.
- Format: the next free NRSV version. Shots, hit marks and queued explosions are one optional block behind a free header
  flag, absent when none is live; the next projectile id is always saved. One validator serves encode, decode and
  restore (counts fit the bytes, ids ascend and stay below the next id, known blueprint, position in the world, values in
  range, bounded payload chain and modifier lists). Older saves are refused as incompatible, without marking the slot
  damaged.
- One named limit on saved shots (suggested 16,384, about 2 MB) for encoder and decoder. Play itself has no cap. Past it
  the save fails with a named error, drops nothing, and shows the existing "Save failed: resume a moment, then retry"
  (`RunPersistenceMessages`), not "could not write the file". Every shot runs out its lifetime, so retrying works.
- `rulesVersion`, `digestVersion`, `sessionDigest` and `maximumPayloadBytes` (16 MiB) do not change. Saving does not
  alter the live run.
- Boss attacks stay danger rects; only the reason given in PLAN.md changes.
- No showcase scenario: a scenario cannot show a save and reload.
- Out of scope:
  - the streamed run: its save drops every creature, so a saved creature shot would have no owner. Reopen when a
    streamed save keeps live creatures.
  - rigid bodies: nothing in play spawns one. The first goal that spawns them in a run decides about saving them.
  - live wand state (`cave-run-save-live-wand`), casting creatures (`creature-wand-state-persistence`), the kick timer,
    the liquid remainder, a cap on shots in play, and starting a loaded run paused.

## Acceptance

Equality means the same per-tick `sessionDigest`, projectiles, hit marks (compared as sets) and queued explosions as in
the run played on, for at least 120 ticks. `sessionDigest` covers neither shots nor hit marks, so tests compare them
directly. Each test asserts that the state it is about is live at the save tick, and that no cast is pending or made
after it and no kick cooldown or liquid remainder is live.

- [ ] A run saved with an enemy shot a few ticks from the witch resumes equal: the witch loses the same health on the
      same tick. A control whose saved shots are removed takes no hit.
- [ ] Over the day's worlds (`DailyWorld.seeds`), a fight saved with a creature shot and a player shot in the air
      resumes equal, and the player shot hits the same target on the same tick.
- [ ] A piercing shot that overlaps the player or the boss and has already hit does not hit again after the load.
- [ ] Payload carriers resume equal when saved before and after release, for each trigger, with modifiers and a two-hop
      chain.
- [ ] A save made on the tick a `suicidegrub` bursts resumes with the same blast, damage and terrain.
- [ ] A shot whose shooter died before the save resumes equal.
- [ ] A shot spawned after the load gets the same id as in the run played on.
- [ ] Loading the same save twice gives the same per-tick `sessionDigest` and projectiles.
- [ ] The snapshot published after a load, before the first tick, holds every saved shot with the same id, kind,
      position and velocity.
- [ ] Encoding a run leaves it equal to an unsaved copy, and encode, decode, encode gives identical bytes.
- [ ] Each validator rule, a truncated block, a count past the limit and an older version are each refused with a named
      error. The older save shows "save is from another game version" and the slot is not marked damaged.
- [ ] A save at the shot limit round-trips within `maximumPayloadBytes`. One shot more is refused with its named error,
      maps to the retry message, leaves the slot's earlier save byte-identical and the run playable.
- [ ] The field test fails when `ProjectileEntity` gains a stored field that is neither written nor listed as derived.
- [ ] NRSW bytes and `maximumEncodedByteCount` are unchanged, and `testSaveWithProjectileInFlightDropsIt` still passes.
- [ ] `## Result` states that loading no longer removes incoming shots, and the measured growth of a save in bytes: no
      shots, a typical fight and the limit.
- [ ] `save-format.md`, `cave-world-and-cave-run.md`, `rigid-bodies.md` and PLAN.md (the reason for boss danger rects)
      no longer say that a Cave Run save drops projectiles, and `save-format.md` says what still is not saved.

## Result

Written at delivery.
