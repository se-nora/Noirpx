---
id: run-discard-confirm
title: A stray R or N key does not discard a living run
status: todo
priority: 23
track: noita
depends: []
blocked-by: []
areas: [app-host, game-presentation, hud, input-adapters-macos]
runner: claude
complexity: 3
refinement-costs: 3.99
refinement-costs-architect: 1.64
refinement-costs-manager: 2.00
refinement-costs-po: 0.35
---

## Why
PLAN.md pillar 4 (run structure): in a permadeath game one slip must not end a run. On
macOS one press of R or N discards the current run at once: the key handler in
`AppleHost/InputMetalView_macOS.swift` calls `GameModel.restart` or `newRun`
(`AppleHost/HostView.swift` wires them), and neither asks first. R sits beside T (throw
flask). Both keys also act from the pause screen, and from the title and settings they
start a run. The handler does not check modifiers, so Cmd+R and Cmd+N discard the run
too, against `docs/interfaces/hud.md`.

## Scope
Keys only, on macOS:

| Screen | R or N |
|---|---|
| Living run: playing (with its crafting, map and sanctuary overlays) or paused | First press shows a prompt ("Press R again to restart", or the N equivalent). A second press of the same key within 2 s acts. |
| Death screen | One press acts, as today |
| Title, settings | Nothing |
| Sandbox list, scenario playback | As today |

- The other key replaces the prompt with its own. The armed key is cleared after 2 s, on
  a screen change and on a run reset. A press while a run is loading neither arms nor
  acts. Key repeat from a held key never counts as the second press.
- With Command, Control or Option the key does nothing to the run and is passed on to
  the system. Shift+R counts as R.
- The rule sits in one new key entry point on `GameModel`, called from `HostView`, not
  inside `restart`, `newRun` or the input adapter's run control (buttons and tests call
  those). `keyboard-mouse-host-wiring` moves keys into bindings and plans a
  `GameModel.perform` over "the existing calls": if it has landed, send its restart and
  new run actions from keys through this entry point. If it lands later, it must keep
  them there; this goal's real-key-event test guards that.
- The decision is a small value type in `Sources/GamePresentation`, tested with an
  injected time. The window is host time; nothing enters the simulation. `update` returns
  early while paused, so the expiry check comes before that return. The prompt draws over
  the pause menu (`HostErrorBannerComponent` is a pattern).
- Add a `UICatalog` entry for the prompt. Update the key lists in
  `docs/interfaces/hud.md`, `docs/interfaces/host-and-input.md` and the README, and fix
  the title-screen hotkey wording in `GameModelTitleScreenTests` and
  `docs/manual-verification-report.md` (M12).
- Non-goals: pause menu and death panel buttons, sandbox and playback restart keys, iOS.

## Acceptance
- [ ] Tests go through the key entry point, with at least one real R key event through
      the view.
- [ ] One R in a living run while playing: the same run keeps advancing on the same seed
      and the prompt is shown. While paused: the run stays held and unchanged and the
      prompt shows over the menu.
- [ ] A second R within the window restarts, and a second N starts a new run. After the
      window, also when it ran out while paused, the prompt is gone and a press only
      shows it again.
- [ ] R then N discards nothing and shows the N prompt; a second N then acts.
- [ ] A held key (repeat) never discards the run.
- [ ] A first press does not count in a later run, after death or after leaving the run.
- [ ] Cmd, Ctrl or Option with R or N leaves the run unchanged.
- [ ] On the death screen a single R or N acts, in both run kinds.
- [ ] On title and settings, R and N leave the screen and any held run unchanged.
- [ ] Pause and death buttons still act on one press. Existing sandbox and playback
      restart tests pass unmodified.
- [ ] The `HUDRender --catalog` output includes the prompt.
- [ ] `## Result` says that no sandbox showcase scenario fits a host key rule.

## Result
Written at delivery.
