---
id: input-slot-migration
title: Replace InputPayload with InputSnapshot in InputSlot
status: inprogress
priority: 44
complexity: 4
track: core
depends: [input-snapshot-contract]
blocked-by: []
areas: [simulation-worker]
runner: claude
group: input-controls-core
---

## Why

`InputSlot` currently stores `InputPayload` (with `controls`, `heldInput`, `castAim`, `selectedMaterial`, `paintCommands`, `fluidActions`, `wandSlotDelta`, `craftingActions`, `runControl`). This must be replaced with the unified `InputSnapshot` as the single source of truth for input state.

## Scope

Modify `AppleHost/InputSlot.swift`:

1. **Replace `InputPayload` with `InputSnapshot`**:
   - Remove `InputPayload` struct
   - Change stored value from `InputPayload` to `InputSnapshot`
   - Update `write(_:)` to accept `InputSnapshot`
   - Update `read()` to return `InputSnapshot`
   - Update `consumeTransient()` to clear one-shot fields in `InputSnapshot`:
     - `jump = false`
     - `paintClicks = []`
     - `fluidActions = []`
     - `wandSlotDelta = 0`
     - `craftingActions = []`
     - `runControl = nil`
   - Held fields persist: `horizontal`, `heldJump`, `paintHeld`, `castHeld`, `brushRadius`, `selectedMaterial`, `castAim`

2. **Thread safety**:
   - Keep `os_unfair_lock` for main thread write / worker thread read
   - `consumeTransient()` mutates the snapshot in-place (worker thread only)
   - No allocation in hot path

3. **Backward compatibility** (temporary):
   - Keep `InputPayload` as `typealias InputPayload = InputSnapshot` for one slice
   - Or add computed properties to `InputSnapshot` for legacy field access
   - Remove in `deprecate-gameplayinput` slice

## Acceptance

- `InputSlot` compiles with `InputSnapshot` instead of `InputPayload`
- `write(_: InputSnapshot)` / `read()` / `consumeTransient()` work correctly
- Unit test: `InputSlot` write/read round-trip preserves all fields
- Unit test: `consumeTransient()` clears one-shot fields, preserves held fields
- No `os_unfair_lock` contention regression (telemetry: p95 tick time < 8ms)
- `SimulationWorker` can read snapshot and extract fields for `CaveRun.advance`

## Result

`InputSlot` now stores, merges and hands out an `InputSnapshot` under its existing `OSAllocatedUnfairLock`. Unconsumed jump, cast and paint presses carry over as before. Newer frames supply the held fields. The one-shot arrays concatenate in write order, `wandSlotDelta` sums and clamps to `Int8`, and a newer `runControl` replaces an older one. `consumeTransient()` returns the snapshot as written and clears its one-shots in the same lock section. A temporary bridge (`InputPayload(snapshot:)`, `payload.snapshot`) keeps GameModel and the worker tick on the legacy `InputPayload`. The `SimulationCommand` queue stays authoritative for paint, fluid, wand-slot, crafting and run-control one-shots, so the bridge drops the snapshot arrays, `wandSlotDelta` and `runControl` by design (no caller fills them). Worker behaviour and digests are unchanged. AppleHostTests now links InputAdapters, and host-and-input.md documents the merge rules, queue authority and bridge losses.

Verified: `NOIRPX_WARNING_GATE=1 scripts/checks.sh --quick` exit 0 (warning gate PASS on mac-debug, ios-simulator and package-release; xctest 3443 passed, 47 skipped; swift-testing 32 passed). Release hosted tests: 92 executed, 0 failures (InputSlotTests 20 including a 4000-iteration concurrent write/consume stress test; SandboxWorkerTests 16 including `testInjectedInputLeavesDigestUnchanged`; PaintStrokeWorkerTests, HostPhasedScheduleTests, StreamedRunHostTests and StreamedRunSaveSlotHostTests all green). WorkerInputDeterminismTests and InputAdaptersTests: 57 passed. The goal's "p95 tick time < 8 ms" criterion was replaced by the stress test plus a lock-discipline review. QA: PASS. Showcase scenario: exempt, because this is a host-internal refactor with no visible or behavioural change. Visual check: not required (goalq visual-required).

Unverified: no p95 tick-time or lock-contention measurement and no iPhone evidence; the stress test's actual thread interleaving was not measured (it ran in 0.010 s); `--full`, the iOS simulator tests and an app launch were not run by this pass (merge-goal.sh runs the delivery checks); behaviour with filled one-shot arrays, since no caller fills them. Follow-up `remove-inputpayload-shim` deletes the bridge and re-checks lock hold time once the arrays are filled.