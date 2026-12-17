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

Delivered: dying deletes every save slot of the run. The run identity (an
optional UUID) lives only in the JSON sidecar, outside the NRSV payload, so the
save format stays v7 and same-seed runs encode byte-identically. The worker
mints it on new run, daily run and Cave restart, keeps it across saves, loads
and level transitions, and at death deletes every slot holding it plus known
corrupted slots of that run. A dead run's save is refused for Cave and Streamed
runs. New GamePresentation types: `RunSaveLedger`, `RunSaveDeletion`.

Accepted and unverified:

- A failed delete may leave the save loadable (when removing the data file
  fails), is not retried, and its message shows only on the title and pause
  status line.
- Streamed Runs have no identity (follow-up goal `streamed-run-identity`), so a
  streamed run saved in an earlier session and loaded from another slot keeps
  the other slot. Follow-up `session-best-death-latch` covers the session-best
  latch.
- No iPhone-device evidence; hosted tests ran in Debug locally, Release only in
  the merge gate.
- Showcase scenario: none, exempt: persistence and host behaviour with no new
  visible simulation behaviour.
