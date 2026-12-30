---
id: controls-reference-panel
title: A Controls panel shows what each key and button does
status: planning
priority: 47
complexity: 4
track: noita
depends: [keyboard-mouse-host-wiring]
blocked-by: []
areas: [hud, app-host]
runner: claude
---

## Why
PLAN.md pillar 6 (readable presentation). The game has about twenty keys and
mouse buttons, listed in README.md "Playing Cave Run". The app has no controls
screen, so a new player is not told that the right mouse button casts or that C
opens crafting.

## Scope
- A Controls button on the title screen and in the pause menu opens one panel.
  Escape or a tap on its close button returns to where it was opened.
- macOS rows show the current bindings from the loaded `BindingStore`, so a
  rebound key shows as rebound. Fixed keys without an `InputAction` (F, Q, 1-0,
  sanctuary panel keys, debug) are listed too.
- With touch controls the panel lists the on-screen buttons and drag to paint,
  and no keyboard rows.
- One or two lines say what to do in a run: descend, what the sanctuary offers,
  death ends the run.
- Same panel in Cave Run and the Streamed Run. Opening it from pause keeps the
  game paused.
- Add it to `UICatalog`, add a headless state route and its line in
  `docs/game-states.md`.
- No rules or save change.
- Out of scope: automatic first-run hints or a tutorial, a rebinding screen,
  gamepad glyphs (`gamepad-host-wiring`), shop key hints
  (`sanctuary-shop-keyboard-reach`).

## Acceptance
- [ ] The panel opens from the title screen and from pause and returns to each.
  No simulation tick advances while it is open from pause.
- [ ] A test walks every `InputAction` that has a default binding: each has a row.
  A new action without a label fails the build.
- [ ] With a `bindings.json` that moves jump, a headless capture shows the new
  key.
- [ ] The `UICatalog` pictures show a macOS panel and an 852x393 touch panel with
  all rows on screen and none overlapping the touch controls.
- [ ] Rows and the close button have accessibility labels.

## Result

Written at delivery.
