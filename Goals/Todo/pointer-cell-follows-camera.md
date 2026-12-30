---
id: pointer-cell-follows-camera
title: Keep held paint, aim and the hover label on the cell under a still pointer
status: todo
priority: 20
complexity: 4
epic: controls
depends: [brush-radius-preview]
blocked-by: []
areas: [app-host, hud]
runner: claude
refinement-costs: 2.19
refinement-costs-architect: 0.84
refinement-costs-manager: 1.22
refinement-costs-po: 0.13
---

## Why

PLAN.md, pillar 5 (responsive input): when the camera scrolls under a still
pointer, held paint and aim stay on the old world cell and the hover label keeps
naming it, because `hoverCell`, the held paint and aim cells change only on
pointer events. The brush outline is drawn around the same stale paint cell, so
outline and paint drift away from the pointer together. Separately, the hover
label reads the world cell hidden under the open material picker ("Empty").

## Scope

- In both input views (`InputMetalView_macOS`, `InputMetalView_iOS`), with one
  shared helper: when the renderer sets `renderViewport`, map the stored pointer
  location again. If the cell changed, emit what a pointer move would: hover;
  while painting, a stroke from the last cell to the new one plus the new held
  cell; on macOS with the world pressed, aim.
- The stroke is required (a fall of 3 cells per tick would leave gaps), and
  updating the last cell stops the next mouse move drawing a line from the old
  one. Respect the HUD press tag, HUD-owned right press and the iOS active
  touch.
- No world hover while the pointer is over a HUD element, the open material
  picker's background included: the label disappears. Flask actions keep using
  the last world hover cell (`GameModel`).
- No change to the simulation, command formats, replays or saves.

Out of scope: where a screen point maps under a sub-cell scroll
(`camera-subpixel-follow`).

No showcase scenario: playback has no cursor.

## Acceptance

- With a still pointer and a scrolled viewport, hover, held paint and held aim
  move to the new cell on both platforms.
- Falling 3 cells per tick with brush radius 1 and paint held leaves no gaps.
- The first pointer move after a scroll draws no line from the old cell.
- A press begun on the HUD never paints or aims.
- With the pointer over a HUD element, including the open picker's background,
  no hover label is shown.
- A viewport update that leaves the cell unchanged emits nothing.

## Result
