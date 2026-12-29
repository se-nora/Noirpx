---
id: keyboard-mouse-held-input
title: Move, jump, paint and cast on macOS through KeyboardMouseAdapter
status: todo
priority: 45
complexity: 6
track: platform
depends: [keyboard-mouse-adapter, input-slot-migration, simulation-worker-input, gamemodel-adapter, pointer-cell-follows-camera]
blocked-by: []
areas: [input-adapters-macos, input-adapters, host, app-host]
runner: claude
group: keyboard-mouse-host-wiring
---

## Why

`KeyboardMouseAdapter` is tested with synthetic events, but the macOS app still
drives movement, paint and cast through `ShimInputAdapter`. Running them through
the same adapter contract as touch and gamepad is the base for rebinding and
controller support (PLAN.md pillar 5, responsive input; pillar 2). The player
notices no change.

## Scope

One rule for every device, here and in the sibling and gamepad goals: an adapter
produces held state, aim and three press edges (`jump`,
`paintPressed`/`paintPressCell`, `castPressed`). Every discrete action stays a
`GameModel` call, and `GameModel` is the only producer of the snapshot's
one-shot arrays.

- `AppleHost/InputMetalView_macOS.swift` forwards movement keys and world
  pointer events to the adapter, after its HUD, panel and modifier checks. The
  view stays the only event source. A press that starts on the HUD forwards
  neither its drag nor its release.
- `HostView.swift` and `Headless/HeadlessHost.swift` build the adapter through
  one shared factory call with `BindingStore.defaults`. Do not call
  `attach(to:)`: it adds a second event monitor that skips the view's checks.
- `GameModel.swift`: what works today only because of the shim must work for any
  adapter: the keyboard, paint and cast setters; material, explosion brush and
  brush radius (seed `previous` with them); the brush outline (read the last
  input snapshot, not `heldInput`); release on level change, load and pause.
  Press edges gathered in menus are discarded when play resumes.
- `InputAdapter.swift` gains a release that clears paint, cast and pending edges
  but keeps movement (default: `reset()`).
- `KeyboardMouseAdapter.swift` keeps the last aim when the pointer leaves the
  view and stops painting there. Delete the outputs nothing consumes
  (`paintClicks`, flask, wand slot, crafting, run control, radius stepping) and
  `attach`/`detach`; update its tests and `InputParityTests`.
- Paint strokes stay as the host sends them today (`onPaintStroke` to
  `GameModel.paintStroke`, moved into the snapshot by
  worker-snapshot-one-shots). The adapter does not fill `paintStrokes`.
- `docs/interfaces/host-and-input.md`.

`touch-adapter-host-wiring` needs the same `GameModel` changes (selections,
outline source, release that keeps movement). Whichever lands first makes them.

Non-goals: loading `bindings.json` or moving discrete keys to bindings
(keyboard-mouse-host-wiring), iOS, gamepad, deleting the legacy types, worker or
snapshot field changes.

## Acceptance

- Hosted tests send view events and read the last input snapshot: A/D and the
  arrows move, Space, W and Up jump, the left button paints, the right button
  casts and aims.
- One press of each of R, N, V, B, T, C, [ and ] does its action exactly once.
  The adapter leaves the snapshot's one-shot arrays and `runControl` empty.
  Every other key and HUD click behaves as before.
- A press that starts on the HUD, is dragged into the world and released never
  paints or casts.
- A fast drag leaves a continuous line, with one stroke per segment and no cell
  painted a second time by the adapter's held paint. The explosion brush places
  no material.
- Holding D across pause and resume, and across a level change, keeps walking.
  Held paint and cast are released there, and a jump pressed in a menu does not
  fire on resume.
- When the window loses focus, all held input is released.
- After the pointer leaves the view, the next cast goes toward the last aim.
  With a moving camera, held paint and aim follow the pointer as
  pointer-cell-follows-camera specifies.
- A headless run shows movement, painted cells and a projectile in opened
  captures (visual check). `state`'s `heldKeys` and `heldButtons` are not
  evidence. AppKit mouse routing, focus loss and OS key repeat are not covered
  headless; `## Result` says which of them were tried by hand.
- SimulationCore and GamePresentation import no AppKit. Replay and scenario
  fingerprints unchanged; zero new warnings. No showcase scenario: sandbox
  playback takes no player input.

## Result

Written at delivery.
