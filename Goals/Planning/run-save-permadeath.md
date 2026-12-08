---
id: run-save-permadeath
title: A run that ends in death clears its save slot
status: planning
priority: 34
track: noita
depends: [run-save-resume]
blocked-by: [nora-decision-permadeath-slot-wipe]
areas: [app-host, persistence-io]
---

## Why

PLAN.md pillar 4 names permadeath, and the opening says runs end in permadeath.
Today a slot written with Save & Quit stays on disk after it is loaded, so a
run that dies can be loaded again from the title screen as often as the player
likes. Nothing in `AppleHost/GameModel.swift` deletes a slot except the
corrupted-slot Delete button.

## Scope

A draft for the refinement pass, once the decision below is made:

- The host remembers which slot the current run was loaded from or last saved
  to, and deletes that slot when the run's outcome becomes a death
  (`GameModel`, `SaveStore.delete(slot:)`).
- Out of scope: the death summary screen (`run-death-summary-screen`), hardcore
  runs (never saved), sandbox scenarios.

## Acceptance

- A draft: load a slot, die, return to the title: the slot is empty and
  Continue is greyed when no other slot is occupied; a run that is saved and
  quit without dying keeps its slot.

## Decision needed

Should loading a save and then dying delete that save (Noita-style permadeath,
no retry from a save), yes or no? If yes: delete at the moment of death, or
already when the slot is loaded (so quitting the app mid-run also loses it)?

## Result

Written at delivery.
