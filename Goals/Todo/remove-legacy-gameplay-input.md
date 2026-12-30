---
id: remove-legacy-gameplay-input
title: Delete GameplayInput, HeldInput, GameplayControls and ShimInputAdapter
status: todo
priority: 48
complexity: 5
epic: controls
depends: [deprecate-gameplayinput, remove-inputpayload-shim, keyboard-mouse-held-input, touch-adapter-host-wiring]
blocked-by: []
areas: [game-presentation, input-adapters, host, app-host]
group: input-controls-core
runner: claude
refinement-costs: 1.94
refinement-costs-architect: 0.50
refinement-costs-manager: 1.29
refinement-costs-po: 0.15
---

## Why

Two input paths let a fix land in the unused copy. Once macOS and iOS run held
input through live adapters, the legacy types can go; a deprecation attribute
was not possible because every Swift warning is an error. No player-visible
change (PLAN.md pillar 5, responsive input).

## Scope

- Delete `GameplayInput`, `GameplayInputResult`, `GameplayControls`, `HeldInput`
  and `ShimInputAdapter` with its factory entry. `GameModel.init` defaults to
  the platform adapter.
- `GameplayControl` is also the HUD hit tag (`DisplayList.swift`,
  `HUDAccessibility.swift`) and cannot become `InputAction`, because
  InputAdapters depends on GamePresentation. Rename it to a HUD button type with
  the raw strings `left`, `right` and `jump` unchanged.
- `GameModel`: delete the shim bridge, the `heldInput` accessor and every setter
  and shim branch that only fed the shim (`setKeyboard`, `setTouch`,
  `activateControl`, paint, cast and aim setters, `pushSelectionsToShim`,
  `releaseHeldInput`, `update(at:)`).
- The input views and `MetalSurface`: remove the callbacks that only fed those
  setters; update `HostView`.
- `PaintedBlastTrail.swift`: move its `HeldInput` helpers to snapshot fields.
  Move `BrushFootprint` out of `HeldInput.swift`, or delete it if unused.
- Port behaviour tests to `InputSnapshot`; delete only tests of the shim itself.
- Delete `scripts/legacy-input-check.sh`, `scripts/test-legacy-input-check.sh`,
  `Tests/LegacyInputBaseline.txt` and their lines in `scripts/checks.sh` and
  `scripts/test-checks-build-gate.sh`.
- Update `docs/interfaces/host-and-input.md`, `docs/interfaces/save-format.md`,
  `README.md`, `docs/manual-verification-report.md`, and any other document a
  final search finds.

Non-goals: behaviour, snapshot fields, replay format, bindings.

## Acceptance

- A search of sources, tests, scripts and docs for each deleted identifier
  returns only historical records.
- Hold-to-draw, attack block, cast press, blast trail and brush run each still
  have a passing test on `InputSnapshot`.
- HUD touch tags encode and decode the same strings.
- Replay determinism tests and `Tests/ScenarioFingerprints` pass unchanged.
- The macOS and iOS apps build with zero warnings (iOS with `scripts/checks.sh
  <worktree> --ios`; the merge checks do not build it); a headless run still moves,
  paints and casts, and on the iOS Simulator left, right, jump, paint and cast
  still work (or `## Result` says what could not be driven).
- No showcase scenario: behaviour is unchanged.

## Result

Not started.
