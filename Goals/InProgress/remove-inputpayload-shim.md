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
