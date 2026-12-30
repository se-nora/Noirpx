---
id: cave-run-save-live-wand
title: A resumed Cave Run continues with the wand as it was
status: todo
priority: 36
track: noita
depends: [cave-run-save-one-owner]
blocked-by: []
areas: [persistence-core, spells]
runner: claude
complexity: 6
---

## Why

Saving and loading a **Cave Run** resets part of the wand. A wand that was recharging can fire at once, a spell sequence
that was half cast starts over at the first slot, a modifier waiting for the next spell is gone, and the spread of later
shots differs from the run that was never saved. The player can skip a recharge by saving and loading. PLAN.md asks for
runs that resume as they were left.

The project owner decided on 2026-12-30 that the wand is part of the save. The byte layout already has a place for all
of this state (the wand runtime block in `docs/interfaces/save-format.md`); the save fills it with fixed values.

## Scope

- Save the wand's real cast state, next slot, random stream, modifier queue and pending aim offsets, beside the mana and
  cooldowns that are saved today, and restore all of them on load.
- Wands that are carried but not in use keep today's values. If a wand switch has landed by then, save each wand's own
  state.
- A save now carries values that used to be constant, so check them on decode, each with an explicit `SaveError`:
  - the casting slot is below the wand's capacity;
  - the next slot is at most the capacity, and below it when the wand is idle. `validateNextSlotIndex` refuses a next slot
    equal to the capacity today, but a wand casting its last slot has exactly that, so its save would not load. When the
    wand is idle, `WandController.tryStartCast` reads that slot directly, so a bad value would crash;
  - the delay and recharge are not negative and no longer than the wand can produce;
  - there are as many cooldowns as slots;
  - the queued modifiers and aim offsets are bounded, and every modifier id is known. Today `restoreRuntimeState` skips an
    unknown modifier id silently.
- The layout does not change, and saves written before this goal hold valid idle values, so they still load. Apply the
  version rules in `docs/interfaces/save-format.md`; bump a version only if they require it, and say why in `## Result`.
- Update `docs/interfaces/save-format.md`.

Out of scope: the streamed run save (`streamed-run-save-live-wand`); casters (`creature-wand-state-persistence`); wand
rules and balance.

## Acceptance

- For a wand saved while casting between two slots, while waiting to cast its last slot, while recharging, with a modifier queued, and after shots with
  spread: the loaded run and the run that was never saved get the same input for 300 ticks and have equal
  `sessionDigest`, projectiles, mana and cooldowns on every tick.
- Saving and loading during a recharge does not let the wand fire earlier.
- Each value that decode now checks has a test with a bad value that is refused with its own error.
- A save written before this goal still loads.
- `NOIRPX_WARNING_GATE=1 scripts/checks.sh <worktree> --full` exits 0, and scenario fingerprints do not change.

No showcase scenario: the change shows only across a save and a load, which a scenario does not do.
