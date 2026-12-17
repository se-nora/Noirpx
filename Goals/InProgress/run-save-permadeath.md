---
id: run-save-permadeath
title: A run that ends in death deletes its saves
status: inprogress
priority: 20
complexity: 4
track: noita
depends: [run-save-resume]
blocked-by: []
areas: [app-host, persistence-io]
---

## Why

PLAN.md pillar 4 names permadeath, and the opening says runs end in permadeath.
Today a slot written with Save & Quit stays on disk after it is loaded, so a
run that dies can be loaded again from the title screen as often as the player
likes. Nothing in `AppleHost/GameModel.swift` deletes a slot except the
corrupted-slot Delete button.

## Scope

Owner decision: dying deletes the run's save, at the moment of death. Loading
does not delete it, so a crash or quit keeps the run.

- When the run's outcome becomes a death, the host deletes every slot that
  holds that run (`GameModel`, `SaveStore.delete(slot:)`), including a run saved
  to more than one slot and across an app restart.
- Recognising copies of a run needs a run identity stored with each save (the
  seed is not enough: different runs can share it). A save made without one is
  treated as its own run, so only the slot the run was loaded from or saved to
  is deleted.
- Out of scope: the death summary screen (`run-death-summary-screen`), hardcore
  runs (never saved), sandbox scenarios.

Assumption: "the run's save" means all copies of the run, since an older copy
would allow the retry the rule removes.

## Acceptance

- Load a slot, die, return to the title: the slot is empty and Continue is
  greyed when no other slot is occupied.
- Save to two slots, quit, load one, die: both are empty; a slot holding a
  different run is untouched.
- A run that is saved and quit without dying keeps its slot.
- PLAN.md pillar 4 matches the behaviour.

## Result

Written at delivery.
