---
id: keyboard-mouse-paint-strokes
title: Fill paintStrokes from KeyboardMouseAdapter drags
status: planning
priority: 47
complexity: 5
track: platform
depends: [keyboard-mouse-host-wiring]
blocked-by: []
areas: [input-adapters-macos]
runner: claude
---

## Why

`KeyboardMouseAdapter` reports held paint and the latest cell, but leaves
`paintStrokes` empty. A fast drag that crosses several cells between two ticks
then paints only the last one.

## Scope

- Record the cells a drag crosses between ticks as `paintStrokes`, with the
  brush radius in effect, and clear them each tick.
- Out of scope: any change to how the simulation applies strokes.

## Acceptance

- A drag across N cells within one tick yields one stroke through those cells,
  in order; a click yields none.
- Strokes are deterministic for the same event sequence.

## Result

Written at delivery.
