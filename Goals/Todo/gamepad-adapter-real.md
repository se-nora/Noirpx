---
id: gamepad-adapter-real
title: Map game controller state to InputSnapshot
status: todo
priority: 50
complexity: 4
track: platform
depends: [gamepad-adapter-stub, keyboard-mouse-held-input]
blocked-by: []
areas: [input-adapters]
runner: claude
refinement-costs: 1.94
refinement-costs-architect: 0.50
refinement-costs-manager: 1.29
refinement-costs-po: 0.15
---

## Why

`GamepadAdapter` is a stub that returns an empty snapshot. This goal turns
controller state into movement, jump, aim, paint and cast, which the player sees
once gamepad-host-wiring lands (PLAN.md pillar 5, responsive input; pillar 2).

## Scope

- `GamepadAdapter.swift` with a platform-free `GamepadState` value (sticks,
  triggers, pressed buttons). Press edges come from state changes. It takes a
  closure giving the witch's centre cell and facing, and a callback for discrete
  buttons. It produces only held state, aim and the three press edges.
- Left stick X (and `moveLeft`/`moveRight` past the dead zone) moves.
- Right stick: radial dead zone 0.15, the rest rescaled to 0...1 as `m`; the aim
  is `16 + 80 * m` cells from the centre in the stick's direction, stick up
  being world up. Cast and paint share it, recomputed each tick.
- With the stick centred, a held cast or paint keeps the last offset as the
  witch moves; before any deflection it is 16 cells along the facing. A tick
  with cast or paint held or pressed always has an aim.
- Check how casting uses aim distance and direction before fixing 16 and 96, and
  report it.
- `BindingStore.swift`: replace the placeholder X paint and Y cast defaults with
  right trigger cast, left trigger paint, A jump, shoulders previous and next
  wand slot, Menu pause.
- `reset()`, the release that keeps movement, and `updateBindings`.
- The adapter section of `docs/interfaces/host-and-input.md`.

Non-goals: importing GameController, app wiring, combining devices, menu
navigation, flask aiming, rumble, rebinding screen; map, inventory, flasks,
crafting and run control on the controller.

## Acceptance

- Deflection below 0.15 gives no movement and no aim; just above it aims about
  16 cells away and full deflection 96, in all four quadrants, up being
  positive y.
- Cast held and stick released keeps the offset as the origin moves; before any
  deflection the aim is 16 cells along the facing.
- A press and release between two ticks gives one `jump`, `paintPressed` or
  `castPressed` edge with an aim; a held button gives one edge.
- Each discrete button press calls the callback once; the one-shot arrays and
  `runControl` stay empty.
- `reset()` clears everything; releasing paint and cast keeps movement; a
  rebinding changes the mapping.
- `PlatformBoundaryTests` passes with no new allowed entry; zero new warnings.
- `## Result` says the aim range is unverified until a person has played with a
  physical controller. No showcase scenario: nothing uses the adapter yet.

## Result

Written at delivery.
