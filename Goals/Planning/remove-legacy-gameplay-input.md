---
id: remove-legacy-gameplay-input
title: Delete GameplayInput, HeldInput, GameplayControls and ShimInputAdapter
status: planning
priority: 47
complexity: 4
track: cleanup
depends: [deprecate-gameplayinput, keyboard-mouse-host-wiring, touch-adapter-host-wiring, remove-inputpayload-shim]
blocked-by: []
areas: [game-presentation, input-adapters, app-host]
group: input-controls-core
runner: claude
---

## Why

`deprecate-gameplayinput` could not use a deprecation attribute, because every Swift warning is an error, so the legacy types can only be removed. Once the live adapters drive input and the worker reads the snapshot directly, nothing needs the legacy types, `ShimInputAdapter` or the legacy setters on `GameModel`. This is the last cut that `gamemodel-adapter` deferred ("No GameplayInput/HeldInput imports in GameModel").

## Scope

- Delete `GameplayInput`, `GameplayInputResult`, `GameplayControl`, `GameplayControls`, `HeldInput`, `ShimInputAdapter` and `HeldInput(snapshot:)`, and the shim entry in `InputAdapterFactory`.
- `GameModel`: delete the `shimInputAdapter` bridge, the `heldInput` accessor, `setKeyboard`, `setTouch`, `activate` and the other legacy setters that only fed the shim; the default adapter is no longer the shim.
- `InputMetalView*` and `MetalSurface`: remove the `onKeyboard: (GameplayControls)` callback; update `HostView`.
- `PaintedBlastTrail.blastThisTick` and the `HeldInput` brush helpers take snapshot fields instead.
- Migrate the tests that use the legacy types to `InputSnapshot` and the live adapters, keeping every behaviour assertion.
- Delete `scripts/legacy-input-check.sh`, its self-test, `Tests/LegacyInputBaseline.txt` and their `checks.sh` lines.
- Update `docs/interfaces/host-and-input.md`, `INTERFACES.md`, `docs/interfaces/save-format.md` and `docs/interfaces/cave-world-and-cave-run.md`.

## Acceptance

- `grep -rnE "\b(GameplayInput|GameplayInputResult|GameplayControls?|HeldInput|ShimInputAdapter)\b" Sources AppleHost Tests AppleHostTests docs INTERFACES.md PLAN.md` returns no hits except cutover records.
- macOS: A/D, arrows, Space, W, mouse paint and cast still work (visual check recorded); iOS Simulator: left/right/jump, paint and cast still work.
- Replay and scenario digests unchanged; zero new warnings.

## Result

Not started.
