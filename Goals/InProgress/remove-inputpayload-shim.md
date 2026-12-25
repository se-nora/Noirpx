---
id: remove-inputpayload-shim
title: Remove the legacy InputPayload bridge
status: inprogress
priority: 45
complexity: 3
track: core
depends: [gamemodel-adapter, simulation-worker-input]
blocked-by: []
areas: [simulation-worker, app-host]
runner: claude
group: input-controls-core
---

## Why

`input-slot-migration` made `InputSlot` store an `InputSnapshot` and kept a temporary bridge (`InputPayload`, `InputPayload(snapshot:)`, `payload.snapshot`) so `GameModel` and the worker could stay on the legacy payload. `simulation-worker-input` moves the worker to `InputSnapshot` and `gamemodel-adapter` moves `GameModel`; once both have landed nothing needs the bridge, and it still drops the snapshot arrays, `wandSlotDelta` and `runControl`.

## Scope

- Delete `InputPayload`, `InputPayload(snapshot:)` and `payload.snapshot` from `AppleHost/InputSlot.swift`, and every remaining use in `AppleHost/GameModel.swift` and `AppleHost/SimulationWorker.swift`.
- Delete the worker's `HeldInput` reconstruction and wrapping: the worker reads the `InputSnapshot` fields directly.
- Update `docs/interfaces/host-and-input.md` ("Temporary bridge") and `INTERFACES.md` where they name the bridge.
- Delete the bridge tests in `AppleHostTests/InputSlotTests.swift` ("Legacy bridge") and keep the slot merge and consume tests.
- Out of scope: changing the merge rules, the `SimulationCommand` queue contract or any gameplay behaviour.

## Acceptance

- `grep -rn InputPayload AppleHost AppleHostTests Sources` returns no hits.
- `HeldInput` is no longer rebuilt in the worker.
- The lock hold time of `InputSlot.write` and `consumeTransient` is measured once callers fill the one-shot arrays (name the measuring tool or test in `## Result`), and the number is recorded in `## Result`.
- The `SimulationCommand` queue and the snapshot arrays never apply one action twice; a test checks this.
- Docs are current, there are zero new warnings, and existing digests are unchanged.

## Result

The legacy input bridge is gone: `InputPayload`, `InputPayload(snapshot:)`, `payload.snapshot` and `HeldInput(snapshot:)` are deleted, and the worker applies the held cast and brush rules to the consumed `InputSnapshot`. The rules moved out of `HeldInput` into `HeldCastRule` (new) and `BrushAction.held`; `HeldInput` delegates to them, and its rule methods remain only for the legacy tests until `remove-legacy-gameplay-input`. The unused `TickInput` struct in `InputSlot.swift` is deleted too. No behavior change is intended, and no scenario fingerprint file changed.

The four bridge tests were deleted with the bridge. `Tests/GamePresentationTests/HeldRuleTests.swift` covers the rules, and `SimulationWorkerInputTests.testQueueAndSnapshotNeverApplyOneActionTwice` checks that the queue and the snapshot arrays never apply one action twice.

Lock timing, from `InputSlotTests.testLockTimingWithFilledArrays` (Release, Mac15,12, macOS 27.3.1), on the finished code:

| Load | Stored elements | Samples | `write` median / max | `consumeTransient` median / max |
|---|---|---|---|---|
| one tick | 16 clicks, 8 strokes, 4 fluid, 4 crafting | 2000 | 542 / 20834 ns | 83 / 292 ns |
| backlog of 600 frames | 4808 clicks, 2404 strokes, 1202 fluid, 1202 crafting | 50 | 8250 / 9875 ns | 125 / 917 ns |

Medians on the unchanged code, two runs: one-tick `write` 625 and 542 ns, `consumeTransient` 83 ns; backlog `write` 9292 and 8583 ns, `consumeTransient` 208 and 125 ns. An earlier run on the finished code, inside the larger host test run, had lower medians (375, 42, 4458 and 83 ns). This goal does not touch the slot's methods, so that spread is between runs, not a speedup. Uncontended whole-call time, standing in for lock hold time as an upper bound; the arrays were filled by the test, since no caller fills them.

Showcase scenario: exempt (pure refactor).

Visual check: UNVERIFIED. A headless Release session showed the explosion brush blasting at the pressed cells. The held material brush and the tapped and held wand cast were driven, but the captures do not show them clearly enough to count. Hosted worker tests check cast start, stop and mana use and the brush's world digests, not what is drawn on screen. In one headless session on this branch, the worker tick p95 read about 13 ms before the brush was pressed, about 40 ms in the next reading and about 24 ms in the last. This is not a before/after comparison of this change; `main` was not measured (`Goals/Planning/brush-held-tick-cost.md`).

Not verified: input feel by a human, a launch of the built app window (the permission mode denied the muted launch), iPhone/iOS device behavior, timing under contention.

Follow-ups: `Goals/Planning/remove-legacy-gameplay-input.md` lists `HeldInput(snapshot:)`, which no longer exists, `Goals/Todo/touch-virtual-stick.md:43` names `InputPayload.controls`, and `Goals/Todo/input-controls.md` (lines 26 and 39) names `InputPayload`. For `remove-legacy-gameplay-input`: the comment at `Tests/GamePresentationTests/BrushActionRunTests.swift:5` still calls `HeldInput.brushAction` the app worker's path (the worker calls `BrushAction.held`), and the one at `HeldRuleTests.swift:59` states a fixed 70 cells per tick for a step that is a parameter.
