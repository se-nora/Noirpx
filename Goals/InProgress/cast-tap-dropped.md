---
id: cast-tap-dropped
title: A quick right-click casts once instead of being dropped
status: inprogress
priority: 2
complexity: 3
track: noita
depends: []
blocked-by: []
areas: [input]
---

## Why

On macOS a right-click shorter than one frame never casts: `rightMouseDown`
sets cast-held and `rightMouseUp` clears it before the main thread builds
the next input payload, so the worker never sees the press. The same
overwrite loses edges between worker ticks: `InputSlot.write` replaces the
whole payload each frame, so a jump or cast press the worker has not
consumed yet is overwritten by the next frame's payload. The worker also
reads controls and consumes transients in two separate lock acquisitions,
and `consumeTransient` returns the payload after clearing its one-shots.

## Scope

- Add a cast-press edge to `HeldInput`: a press starts a cast even when
  released before the worker's tick; a tap fires one spell.
- `InputSlot.write` keeps unconsumed edges (jump, cast press) instead of
  overwriting them; `consumeTransient` atomically returns the payload as
  written and clears its one-shots for later ticks.
- Non-goals: mana refund semantics of `cancelCast`, touch casting.

## Acceptance

- [ ] A press and release between two frames or two worker ticks casts
      exactly one spell (tested on `HeldInput` and `InputSlot`)
- [ ] A jump press is not lost when two payloads are written before a tick
- [ ] Holding cast still fires the full sequence; releasing still cancels
- [ ] In the macOS Release app a quick right-click shows a projectile
- [ ] `swift test --parallel -c release` passes; AppleHost tests pass
- [ ] Xcode macOS Debug build succeeds and the app launches
