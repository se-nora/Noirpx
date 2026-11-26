---
id: cave-run-save-load
title: Cave Run save and load
status: todo
priority: 15
track: noita
depends: []
blocked-by: []
areas: [saves, sim-rules]
group: ""
# Previously incorrectly marked as merged (version 0.72.0).
# Worktree and branch exist but were never actually merged to main.
# The branch has a "fake merge commit" (189b5b3 "Merge branch 'main' into agent/cave-run-save-load")
# but no real merge commit on main. The goal was incorrectly marked done.
# Worktree: /Users/nora/Noirpx-worktrees/cave-run-save-load
# Branch: agent/cave-run-save-load
# Last commit: 189b5b3 (ahead of main by N commits)
# Working tree: clean
# Action needed: Rebase branch onto current main, verify work, then run merge-goal.sh
---

## Why

A Cave Run that ends when the app quits has no permadeath stakes and no session
continuity. PLAN.md pillar 4 (Descent and run structure) lists "persistence of
runs (not yet queued)" as missing. Saving a run lets players resume across
launches and makes death meaningful.

## Scope

Extend `SaveCodec` to a v2 format that persists Cave Run state: `Simulation`
seed, tick, and `randomState`; every allocated chunk (position, material cells,
thermal state); queued future commands; and `FixtureCharacter` state
(position, grounded, verticalVelocity, verticalRemainder). Add save/load entry
points on `Simulation`. Spell projectiles, crafting session, and SpellMixRNG
stay unsaved (already documented exclusions). UI save/load slots are out of
scope — a separate goal.

## Acceptance

- A Cave Run advanced to tick M, saved, then loaded advances identically from
  tick M for the same seed and tick-indexed inputs.
- Save file round-trips without changing `digestVersion` or `rulesVersion`.
- Loading a save whose format version is newer than the codec supports throws a
  documented `SaveError`.

## Result

Previously marked as merged but never actually merged to main. Worktree and branch exist at /Users/nora/Noirpx-worktrees/cave-run-save-load with branch agent/cave-run-save-load. Needs rebase and proper merge via merge-goal.sh.

v2 save format added to SaveCodec with Simulation/CaveRun save/load entry points; 26 v2 tests + 41 save-related + 51 CaveRun regression all pass.