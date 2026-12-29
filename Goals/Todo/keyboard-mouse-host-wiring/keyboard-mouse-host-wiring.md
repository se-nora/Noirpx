---
id: keyboard-mouse-host-wiring
title: Let the player rebind the macOS keys through bindings.json
status: todo
priority: 46
complexity: 4
track: platform
depends: [keyboard-mouse-held-input]
blocked-by: []
areas: [input-adapters-macos, input-adapters, host, app-host]
runner: claude
group: keyboard-mouse-host-wiring
refinement-costs: 1.94
refinement-costs-architect: 0.50
refinement-costs-manager: 1.29
refinement-costs-po: 0.15
---

## Why

The idea is that the macOS app takes its keyboard and mouse input from
`KeyboardMouseAdapter` and the player's `BindingStore`.
keyboard-mouse-held-input does the first half for held input. This goal reads
the bindings file, so a player can change keys (PLAN.md pillar 5, responsive
input). Today the app never reads it.

## Scope

- The shared adapter factory loads `BindingStore` once at launch and gives it to
  the adapter and the view.
- The app never writes `bindings.json`. At each launch on macOS it writes
  `bindings.default.json` beside it with the current defaults, a template the
  player copies and edits; the app never reads it. A failed write is logged and
  does not stop the launch.
- Loading: an action absent from a section takes its default; an explicit empty
  list leaves it unbound. A missing section or an unknown key or action still
  rejects the file. One input listed for two actions in the file's own section
  rejects it too; an input the file gives to one action is removed from another
  action's default, and that is logged.
- A rejected file: the app plays on the defaults, leaves the file byte for byte,
  logs the reason and shows a notice that blocks nothing. It does not set
  `errorMessage`, which disables painting and flasks.
- `GameModel.perform(_ action: InputAction)`: an exhaustive switch over the
  existing calls (`.pause` calls `handleEscape()`; held and axis actions are
  explicit no-ops). The gamepad goals use it too.
- `InputMetalView_macOS.swift` looks up every digital action in the bindings
  instead of fixed key codes, pause, map and inventory included. The buttons
  bound to paint and cast also choose the stroke and cast paths.
- Fixed keys without an `InputAction`: a player's binding wins over F, Q, the
  debug keys and 1-0 (logged). Sanctuary panel keys keep precedence while their
  panel is open.
- `docs/interfaces/host-and-input.md`, and PLAN.md's "Keyboard and mouse
  adapter" decision, which says an empty section unbinds everything.

Non-goals: a rebinding screen, live reload, new `InputAction` cases for F, Q,
debug, 1-0 or panel keys, painting from a keyboard key, loading a player file on
iOS.

## Acceptance

- With no `bindings.json`, every default key and button works as before, the app
  creates no `bindings.json`, and `bindings.default.json` holds the defaults.
- A file that moves jump to another key: the new key jumps and the old one does
  nothing (also shown by a headless run with `<out>/saves/bindings.json` placed
  beforehand).
- A rebound discrete action (`collectFluid`, `pause`, `toggleMap`,
  `toggleInventory` at least) works on every screen where its old key worked,
  and the old key no longer does it.
- A file naming only jump leaves every other action on its default; `[]` for an
  action unbinds it. Swapping `paint` and `cast` swaps the buttons.
- A malformed file, and one listing an input twice: playable on the defaults,
  file unchanged, reason logged, notice visible, `errorMessage` nil.
- A test loops over every `InputAction` and checks that `perform` handles it
  explicitly.
- Tests and headless runs read and write only under `NOIRPX_SAVE_DIR`.
- Replay and scenario fingerprints unchanged; zero new warnings. No showcase
  scenario: sandbox playback takes no player input.

## Result

Written at delivery.
