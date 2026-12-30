---
id: pause-on-focus-loss
title: Pause a live run when the player switches away
status: planning
priority: 20
complexity: 3
track: noita
depends: []
blocked-by: []
areas: [app-host]
runner: claude
---

## Why

When the Mac window loses focus, or the iPhone app is interrupted, held input is
cleared and the clock is reset, but the run is not paused. The player comes back,
or is still looking away, while creatures, fire and lava keep acting. A death is
permanent.

## Scope

- A Cave Run or Streamed Run on the playing screen goes to the pause menu when
  the game stops being the active one: the macOS window stops being key or the
  app resigns active, or the iOS scene phase leaves active.
- This includes live play with the inventory, map or crafting grid open.
- Coming back does not resume. The player presses Resume.
- Only a change from active to not active counts. A window that opens behind and
  never becomes active does not pause.
- This changes an assumption in two open goals. `streamed-resume-record` says
  `.inactive` does nothing: it now pauses, and saving stays on `.background`
  only. `streamed-mac-quit-save` says switching apps neither pauses nor saves: it
  now pauses and still does not save. Both lines came from a refinement pass, not
  from the project owner. Refinement of this goal updates them.
- `character-input-buffer-focus-clear` is separate and stays as written.
- Non-goals: saving, a setting to turn this off, the sandbox, pausing audio
  beyond what the pause menu already does.

## Acceptance

- [ ] A host test shows that losing key status, resigning active and leaving the
      active scene phase each move a live Cave Run and a live Streamed Run to the
      pause menu, and that the simulation tick stops advancing.
- [ ] Held movement, jump and cast are released by the same event.
- [ ] Becoming active again leaves the pause menu up.
- [ ] Title, death, settings, sandbox and already paused screens are unchanged by
      the same events.
- [ ] A model that was never active and receives no such change stays unpaused.
      Existing headless state routes still reach their states.
- [ ] Manual check on the built Mac app: start a run, switch to another app,
      switch back, and see the pause menu. If it cannot be run without stealing
      focus, the report says it was not checked.
- [ ] No showcase scenario fits, because scenarios have no window focus. The
      Result says so.

## Result

Written at delivery.
