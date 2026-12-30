---
id: run-discard-confirm
title: A stray R or N key does not discard a living run
status: planning
priority: 30
track: noita
depends: []
blocked-by: []
areas: [app-host, hud, input-adapters-macos]
runner: claude
complexity: 3
---

## Why
On macOS one press of R or N throws away the current run at once: the key handler in
`AppleHost/InputMetalView_macOS.swift` calls `GameModel.restart` or `newRun`, and
neither asks first (`AppleHost/GameModel.swift`). Both also act from the pause and
settings screens, and from the title they start a run. R sits beside T (throw flask) and
near the movement keys. In a permadeath game one slip ends the run with no warning.

## Scope
- While a run is alive (playing or paused), the first R or N press shows a prompt
  ("Press R again to restart", or the N equivalent). A second press of the same key
  within 2 seconds acts. Otherwise the prompt goes away. The 2 seconds are a proposal.
- On the death screen one press acts, as today.
- On the title and settings screens R and N do nothing (assumption; one-line revert).
  Planning checks whether a test or headless route relies on them there.
- The rule sits where key requests reach `GameModel`, so it still holds after
  `keyboard-mouse-host-wiring` moves keys into bindings.
- The window is host time and presentation only; nothing enters the simulation.
- Add a `UICatalog` entry for the prompt and update the key list in
  `docs/interfaces/hud.md`.
- Non-goals: pause menu and death panel buttons, sandbox and playback restart keys, what
  New Run does with modifiers, iOS.

## Acceptance
- A test presses R once in a living run: the same run keeps advancing on the same seed
  and the prompt is shown.
- A second R within the window restarts; a second R after the window only shows the
  prompt again.
- R then N does not discard the run.
- On the death screen a single R or N acts.
- On title and settings, R and N leave the screen and any held run unchanged.
- Existing sandbox and playback restart tests pass unmodified.
- The `HUDRender --catalog` output includes the prompt.
- No sandbox showcase scenario fits a host key rule; `## Result` says so.

## Result
Written at delivery.
