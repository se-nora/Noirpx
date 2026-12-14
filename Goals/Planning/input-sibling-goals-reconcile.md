---
id: input-sibling-goals-reconcile
title: Reconcile input-controls sibling goals with the landed InputSnapshot contract
status: planning
priority: 39
complexity: 2
track: infra
depends: [input-snapshot-contract]
blocked-by: []
areas: [input-adapters]
runner: claude
---

## Why

input-snapshot-contract landed a contract that differs from what several
queued input goals assume, and one queued goal conflicts with the zero-warning
policy. Dispatching them as written would make agents recreate existing files,
emit enum cases that do not compile, or add warnings that fail every build.
Do this before dispatching binding-store, keyboard-mouse-adapter or
deprecate-gameplayinput.

## Scope

Goal-file edits only (refinement), no source changes. The landed contract is
in `Sources/InputAdapters/` and docs/interfaces/host-and-input.md.

1. deprecate-gameplayinput: its acceptance "code compiles with deprecation
   warnings" breaks the warnings-as-errors rule (AGENTS.md "Build warnings").
   Restate it as removing the `GameplayInput`/`HeldInput` use and deleting
   `ShimInputAdapter` (which depends on both) in one change, with no warnings.
2. binding-store: `Sources/InputAdapters/BindingStore.swift` already exists
   (`bindings: [InputAction: [String]]`, a JSON object keyed by action name).
   Restate the scope as extending it, and change `areas` from
   `[game-presentation]` to `[input-adapters]`.
3. keyboard-mouse-adapter: new run is `.newRun(seed:modifiers:)`; the brush
   radius range is 1...`InputSnapshot.maxBrushRadius` (128); registering the
   adapter in the factory is this goal's job (only `shim` is registered).
4. gamepad-adapter-stub: its premise that the factory needs a stub to compile
   is false. Drop it (and remove it from gamemodel-adapter `depends`) or state
   a reason that holds.
5. caverun-advance-signature: `SimulationCore` cannot take `InputSnapshot`,
   because `InputAdapters` depends on `SimulationCore` (a cycle). Restate the
   signature with `SimulationCore` types, or say which types move.
6. input-slot-migration: its list of fields cleared by `consumeTransient()`
   must match `InputSnapshot.clearOneShots()`.
7. touch-adapter, gamemodel-adapter, input-controls, simulation-worker-input,
   replay-recorder: check each reference to snapshot fields, brush range,
   paint clicks, `RunControlRequest` cases and factory behavior against the
   landed contract.

## Acceptance

- Each listed Todo goal file names only types, cases and fields that exist on
  main, or says that it adds them.
- No queued goal's acceptance permits a new build warning.
- binding-store `areas` includes `input-adapters`.
- gamepad-adapter-stub is dropped with a reason, or its Why states a reason
  that holds.
