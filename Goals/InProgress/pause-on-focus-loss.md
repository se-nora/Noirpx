---
id: pause-on-focus-loss
title: Pause a live run when the player switches away
status: inprogress
priority: 20
complexity: 3
epic: interface
depends: []
blocked-by: []
areas: [app-host]
runner: claude
refinement-costs: 6.24
refinement-costs-architect: 2.08
refinement-costs-manager: 3.76
refinement-costs-po: 0.40
---

## Why

When the Mac window loses focus, or the iPhone app is interrupted, held input is
cleared and the clock is reset, but the run is not paused. The player comes back,
or is still looking away, while creatures, fire and lava keep acting. A death is
permanent. Serves PLAN.md pillar 4 (Descent and run structure).

## Scope

- One `GameModel` entry point for "the game stopped being the active one": it
  resets the clock and all input as `resetClock()` does today, then pauses only
  when the screen is the playing screen. `resetClock()` itself does not pause
  (`onAppear`, the headless host and tests call it), and `togglePause()` is not
  used (it would resume).
- Triggers: on macOS, the game view's window resigning key (the observer in
  `AppleHost/InputMetalView_macOS.swift` that already resets input); in
  `AppleHost/HostView.swift`, a scene phase change from `.active` to anything
  else. Other phase changes keep today's reset. The phase rule is a small pure
  function so tests can cover it. No separate app-resigned-active observer is
  needed while switching apps also takes key status from the window.
- Applies to every run on the playing screen: Cave Run, Streamed Run, Daily Run,
  boss arena, the sanctuary included, and with the inventory, map, crafting grid,
  material picker, debug panel or wand edit open. Open panels survive the pause.
- A run that is still loading also ends on the pause menu, even if the player
  returned before loading finished. New run, restart and daily run are already on
  the playing screen. A slot load stays on the title screen until
  `handleLoadCompleted`, which clears `isPaused` and shows the playing screen:
  remember the event while the load is pending and finish on the pause menu
  without passing through the playing screen.
- Coming back does not resume. The player presses Resume.
- Only a change from active to not active counts. A window that opens behind and
  never becomes active does not pause.
- If `character-input-buffer-focus-clear` has landed, its input reset from this
  event still reaches the first tick after Resume.
- Docs: `docs/interfaces/host-and-input.md`, `PLAN.md` "Platform and
  lifecycle".
- Non-goals: saving, a setting to turn this off, the sandbox, pausing audio
  beyond what the pause menu already does, changes to what the loading screen
  draws.

## Acceptance

- [ ] Host tests, for a live Cave Run and a live Streamed Run: the window
      resigning key and the scene phase leaving active each show the pause menu,
      and stepping the worker afterwards advances no tick. Resume continues.
- [ ] Held movement, jump and cast are released by the same event.
- [ ] Becoming active again leaves the pause menu up.
- [ ] Only active to not active pauses (tested over all scene phase pairs).
      Another window's notification and a model that never was active do not
      pause.
- [ ] Title, slot picker, settings, death, sandbox and already paused screens
      keep their screen, and a pending Save & Quit still completes.
- [ ] With the inventory, map or crafting grid open the run pauses, and the panel
      is still open after Resume.
- [ ] Focus lost while a new run or a slot load is pending ends on the pause menu
      with the run at its starting or saved tick. A failed load behaves as today,
      and a run started later begins unpaused.
- [ ] Existing headless state routes still reach their states.
- [ ] Manual check on the built Mac app, muted: start a run, switch to another
      app, switch back and see the pause menu. The Result also records whether
      entering or leaving full screen pauses (recorded only, either outcome
      passes). What cannot be driven without taking the focus from the user, and
      iOS interruption on a device, are recorded as unverified.
- [ ] `docs/interfaces/host-and-input.md` and `PLAN.md` "Platform and lifecycle"
      say that leaving active pauses a run on the playing screen and that coming
      back does not resume it (file diff).
- [ ] Showcase scenario: exempt, because scenarios have no window focus. The
      Result says so.

## Result

A run on the playing screen now pauses when the app stops being the active one:
the scene phase leaves `.active` or, on macOS, the game window resigns key.
Held movement, jump and cast are released, and coming back does not resume. A
slot load pending at that moment ends on the pause menu, and a new run still
being built holds at its first tick. That last case needed a worker fix: it read
its paused flag before starting the run, so a pause during a long start let the
new run tick once under the pause menu.

The same holds when the pause arrives while a batch of catch-up ticks is
building a run (restart, new run, next level, sanctuary exit): the new run does
not tick before Resume.

Apart from the case under "Left as before", nothing sent or pressed around the
event acts late. Leaving active empties the
worker's input slot, so a jump or cast press no tick had consumed does not act
on Resume. A clock reset no longer returns the worker's tick count to zero, so a
paint or other command sent just after leaving (the click that reactivates the
window, a key under the pause menu, or between Resume and the first tick)
applies at the first tick after Resume.

Audio is suspended while the app is inactive, as before. On return the music cue
chosen at the event plays under the pause menu until Resume: the title track
after a paused slot load and the loading track after a paused new run.

Left as before: a command sent while a run is still being built is aimed at the
old run's tick count and survives the install, so it can act late in the new
run. It needs no focus loss (follow-up `stale-command-after-run-start`).

All 30 headless state routes still reach their states.

Showcase scenario: exempt, scenarios have no window focus.

Short chain: left, the change reaches the simulation worker.

Visual check: recorded UNVERIFIED, because headless mode has no command for focus
loss (follow-up `headless-focus-loss-command`) and a real window would take the
user's focus.

Not verified: switching apps by hand on the built Mac app, switching away during
New Run loading (the tests check only the screen and the ticks, not what is
drawn), and whether entering or leaving full screen pauses (all need the focus
taken from the user); an interruption on an iOS device; the iOS build (left to
the full check of `main`); returning by clicking the world outside the pause menu.
