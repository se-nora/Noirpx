---
id: hud-right-click-does-not-cast
title: A right-click on a HUD control never casts into the world
status: inprogress
priority: 5
track: noita
depends: []
blocked-by: []
areas: [input-adapters-macos, app-host]
complexity: 2
runner: claude
---

## Why

A left press that lands on the HUD never reaches the world, but a right-click on a HUD
control still casts. The same click goes to two different places depending on the button.

## Scope

- In the macOS input view, a right `mouseDown` whose position hits a HUD region is
  consumed: it neither casts nor activates the control, and the drag and up of that press
  are swallowed too.
- Right-clicks on the world during a run still cast.
- If the iOS cast path has the same issue, record it as a separate goal.

## Acceptance

- A macOS host test, first shown failing on `main`: during a run, a right
  `mouseDown`/`mouseUp` on a HUD control produces zero cast calls (spy on the cast
  callback) and does not change model state.
- The same test: a right-click on the world during a run still produces at least one cast
  call.
- In Settings opened from the pause menu, a right-click on a slider changes no volume and
  casts nothing.
- Existing host tests pass unmodified.
- `## Result` says whether a showcase scenario fits; expected: none, because it is an
  input-routing change with no simulation effect.
