---
id: streamed-run-save-live-wand
title: A resumed streamed run continues with the wand as it was
status: todo
priority: 32
track: noita
depends: []
blocked-by: []
areas: [persistence-core, spells]
runner: claude
complexity: 6
---

## Why

Continuing a saved streamed run resets part of the wand. A wand that was recharging can fire at once, a spell sequence
that was half cast starts over at the first slot, a modifier waiting for the next spell is gone, and the spread of later
shots differs from the run that was never saved. The player can skip a recharge by saving and continuing. PLAN.md asks
for runs that resume as they were left, and the streamed run is the one that replaces Cave Run, so its save is the one
that lasts.

The project owner decided on 2026-12-30 that the wand's live state belongs in this save too. `cave-run-save-live-wand`
does the same for Cave Run; neither goal waits for the other.

## Scope

- `StreamedRunCodec` saves the wand's cast state, next slot, random stream and modifier queue in the wand section, beside
  the loadout, cooldowns and mana it saves today, and restores them instead of starting idle at slot 0 with a reseeded
  random stream.
- Pending aim offsets and cast events: find out whether either can hold anything when a run is saved between steps. Save
  what can. For what cannot, the encoder refuses a wand that holds some, so nothing is lost silently.
- Check every new value in `StreamedRunSaveLimits`, called by the encoder and the decoder, each with its own
  `invalidWand` field:
  - the casting slot is below the capacity;
  - the next slot is at most the capacity, and below it when the wand is idle: `WandController.tryStartCast` reads that
    slot directly, so a bad value would crash;
  - the cast delay and recharge are not negative and no longer than this wand can produce;
  - the modifier queue is no longer than the wand can fill, and every id is a known modifier.
- Restore every queued modifier or refuse the save. `WandController.restoreRuntimeState` skips an unknown id silently
  today. If `cave-run-save-live-wand` has landed, use its checks instead of writing second ones.
- Raise `StreamedRunCodec.formatVersion` by one from its value on `main`. Older streamed saves are refused with the
  existing message, as after every format change. Update `maximumWandSectionByteCount`, `maximumEncodedByteCount` and the
  tests that pin them.
- Replace `StreamedRunWandSaveTests.testWandCastStateIsNotSaved`, which pins today's loss, with tests that the state is
  kept.
- Update the streamed run part of `docs/interfaces/save-format.md`: layout, limits and errors, saved and dropped state,
  resume claim.

Out of scope: projectiles in flight, creatures and the other dropped state; wand state in the replay header; perks; the
Cave Run save; wand rules and balance.

## Acceptance

- For a wand saved while casting between two slots, while waiting to cast its last slot, while recharging, with a modifier queued, and after shots with
  spread: the resumed run and the run that was never saved get the same input for 300 ticks, and on every tick have equal
  run digest, new projectiles, mana, cooldowns and cast state. Each save is taken with no projectile in flight.
- Saving and continuing during a recharge does not let the wand fire earlier.
- Encoding a decoded run gives the same bytes.
- Each new check has a test with a bad value that is refused with its own error, and a wand section cut short at any
  byte is refused.
- A save in the previous format version is refused with `unknownFormatVersion`.
- Cave Run save bytes do not change.
- `NOIRPX_WARNING_GATE=1 scripts/checks.sh <worktree> --full` exits 0, and scenario fingerprints do not change.

No showcase scenario: the change shows only across a save and a load, which a scenario does not do.
