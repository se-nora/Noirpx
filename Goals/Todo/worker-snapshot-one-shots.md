---
id: worker-snapshot-one-shots
title: Worker applies snapshot one-shot actions; queue stops carrying them
status: todo
priority: 46
complexity: 6
epic: controls
depends: [gamemodel-adapter, run-casts-held-input, editing-session]
blocked-by: []
areas: [simulation-worker, app-host, input-adapters]
runner: claude
group: input-controls-core
refinement-costs: 1.79
refinement-costs-architect: 0.90
refinement-costs-manager: 0.89
---

## Why

One-shot actions reach the worker through the `SimulationCommand` queue, which
the replay recorder does not see, so a recording misses painting, fluid,
crafting and wand-slot changes. `InputSnapshot` already has fields for them that
nothing applies. One path per action serves seeded reproducibility (PLAN.md
decisions "Replay recording" and "Replay playback") and the input wiring behind
pillar 2 (spellcraft) and pillar 5 (player survival kit).

## Scope

- GameModel collects fluid, paint, paint stroke, wand-slot and crafting actions
  into the snapshot in `update(at:)` and stops enqueueing them. Brush radius and
  material are stamped at the time of the input event.
- The worker applies them from the consumed snapshot at the point of the tick
  where the command drain applies them today, in one documented order across
  action kinds.
- `CraftingAction.tryCraft` carries the recipe id and request id. A craft that a
  pause or a run start discards is settled as not delivered, so the waiting
  craft in `EditingSession` cannot block later crafting.
- The queue drains while paused but snapshots are not consumed then: list the
  actions that can be sent while paused and keep their behaviour.
- Summed `wandSlotDelta` over several inputs gives the same slot as applying the
  steps one by one.
- The tick that installs a run steps and records `.empty` input, so input
  consumed before the run existed is not part of its recording. That tick already
  passes no cast input to the new run (`run-casts-held-input`).
- Delete the replaced commands, the command the worker ignores (cast aim) and the
  host's duplicate `FluidAction`. `editing-session` already deleted the three
  ignored crafting grid commands.
- Document `runControl` as host-only: GameModel dispatches it and it never
  reaches the worker.
- Non-goals: wiring new input adapters, the replay file format, sanctuary
  commands, wand edit, InputSlot merge rules, `CaveRun`/`StreamedRun`
  signatures.

## Acceptance

- `testWorkerDoesNotApplySnapshotArrays` and
  `testQueueAndSnapshotNeverApplyOneActionTwice`
  (`AppleHostTests/SimulationWorkerInputTests.swift`) are replaced by tests that
  show, per action kind, that a snapshot carrying it changes world or run state
  exactly once.
- Tests cover: several ticks in one frame, several frames before one tick,
  actions sent while paused, the tick that installs a run, and a craft
  interrupted by a run start.
- A search of the sources finds no use of a deleted command.
- A recorded hosted session contains each action on its tick line.
- `writeInput`'s doc comment and `docs/interfaces/host-and-input.md` list no
  ignored field that is not deliberate.
- Replay-gate digests unchanged, or re-recorded with a stated reason.
- `## Result` cites the InputSlot lock measurement in
  `Goals/Merged/0.439.0.remove-inputpayload-shim.md` or gives a new one if the
  lock's work changes.
- Zero new warnings. No showcase scenario: behaviour is unchanged.
