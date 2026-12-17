---
id: worker-snapshot-one-shots
title: Worker applies snapshot one-shot actions; queue stops carrying them
status: planning
priority: 46
complexity: 5
track: core
depends: [gamemodel-adapter]
blocked-by: []
areas: [simulation-worker, app-host]
runner: claude
group: input-controls-core
---

## Why

simulation-worker-input left the SimulationCommand queue authoritative for paint clicks, fluid, crafting, wand-slot and run-control actions because no caller filled the InputSnapshot arrays. Once gamemodel-adapter has the adapters filling them, one path must own each action, or the arrays are dead contract fields.

## Scope

- For each of paintClicks, paintStrokes, fluidActions, craftingActions, wandSlotDelta, runControl: the worker applies it from the consumed snapshot, and GameModel stops enqueueing the same action as a SimulationCommand (or the field is removed from InputSnapshot with a reason recorded in PLAN.md).
- Replace the negative test testWorkerDoesNotApplySnapshotArrays in SimulationWorkerInputTests with tests showing each action applies exactly once per tick of input.
- Out of scope: merge rules of InputSlot, CaveRun/StreamedRun signatures.

## Acceptance

- A hosted test per action kind shows that a snapshot carrying it changes world or run state exactly once, and that a queue command for the same action is no longer emitted by GameModel.
- Replay gate digests unchanged, or re-recorded with a stated reason.
- writeInput's doc comment and docs/interfaces/host-and-input.md list no ignored fields that are not deliberate.
- Lock hold time of InputSlot.write/consumeTransient with filled arrays is measured and recorded in ## Result (or done by remove-inputpayload-shim if it lands first; cite it).
- Zero new warnings.
