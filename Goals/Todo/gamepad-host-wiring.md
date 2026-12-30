---
id: gamepad-host-wiring
title: Play with a game controller on macOS and iOS
status: todo
priority: 51
complexity: 6
epic: controls
depends: [gamepad-adapter-real, keyboard-mouse-held-input, keyboard-mouse-host-wiring, touch-adapter-host-wiring]
blocked-by: []
areas: [input-adapters, host, app-host]
runner: claude
refinement-costs: 1.94
refinement-costs-architect: 0.50
refinement-costs-manager: 1.29
refinement-costs-po: 0.15
---

## Why

After gamepad-adapter-real a controller still does nothing in the app. A player
connects one on Mac or iPhone and plays a run, mixing it freely with keyboard or
touch (PLAN.md pillar 5, responsive input; pillar 2).

## Scope

- A new AppleHost file bridges `GCController` to `GamepadState`, with connect and
  disconnect, and gets its entry in the allowed table of
  `PlatformBoundaryTests`.
- Devices are combined, never switched. `GameModel` keeps its keyboard-mouse or
  touch adapter and adds an optional `GamepadAdapter`. A pure merge function in
  InputAdapters runs each tick: horizontal summed and clamped to -1...1; held
  flags and press edges OR; the paint cells from the primary while it paints,
  else from the pad; `castAim` from the pad if it has one, else the primary's;
  material, brush and radius once. Reset, release and bindings updates go to
  both.
- Discrete buttons call `GameModel.perform` at once, not through the snapshot,
  so Menu also resumes while the adapters are not ticked.
- Moving pad paint goes through `GameModel.paintStroke` segments.
- Disconnecting resets the pad and pauses if playing. One pad at a time: the
  first connected, then the next when it leaves.
- `HostView.swift`, documents, and the project file if the framework must be
  linked.

Non-goals: starting a run or navigating menus by controller, several pads,
button glyphs, rumble, rebinding screen, new snapshot fields; map, inventory,
flasks, crafting and run control on the controller.

## Acceptance

- Merge tests: opposite directions cancel; the same action pressed on both
  devices in one tick is one edge; a keyboard hold survives pad activity; the
  pad's aim wins only while it has one.
- Hosted tests with injected pad state: it moves, jumps, casts toward the stick,
  and a moving paint aim leaves no gap.
- Menu pauses and resumes, one toggle per press; a shoulder press moves one wand
  slot.
- Connecting during a run works. Disconnecting while moving and casting pauses
  and nothing stays held after resume; disconnecting in a menu changes nothing.
- Without a controller the merged snapshot equals the primary's, and replay and
  scenario fingerprints are unchanged.
- No GameController type reaches SimulationCore or GamePresentation; both apps
  build with zero warnings (iOS with `scripts/checks.sh <worktree> --ios`; the
  merge checks do not build it).
- `## Result` says whether a physical controller was tried on macOS and iOS; the
  aim range stays unverified until one has been. No showcase scenario: sandbox
  playback takes no player input.

## Result

Written at delivery.
