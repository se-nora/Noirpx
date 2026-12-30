---
id: controls-reference-panel
title: The Controls tab in Settings shows what each key and button does
status: todo
priority: 47
complexity: 4
epic: interface
depends: [keyboard-mouse-host-wiring]
blocked-by: []
areas: [hud, app-host, input-adapters]
runner: claude
refinement-costs: 7.62
refinement-costs-architect: 2.95
refinement-costs-manager: 4.07
refinement-costs-po: 0.60
---

## Why
PLAN.md pillar 6 (readable presentation). The game has about twenty keys and
mouse buttons, listed only in README.md. Settings has a Controls tab, reachable
from the title screen and from pause, but it says "Coming soon". A new player is
not told that the right mouse button casts or that C opens crafting.

## Scope
- Replace the Controls stub in Settings (`HUDLayout.settingsScreen`) with a
  read-only list of rows: input, what it does. Opening, closing, pausing and
  returning stay as Settings does them now. No new `AppScreen` and no new title
  or pause button (an extra button does not fit the small layouts).
- Row data is a plain type in `GamePresentation`, carried on
  `DisplayListState`. The host supplies keyboard rows on macOS and touch rows
  on iOS.
- Keyboard rows are built in `InputAdapters` from the bindings the app plays
  with, as loaded by keyboard-mouse-host-wiring:
  - An exhaustive switch without `default` names every `InputAction`; the
    analog actions have no row. A row may cover a pair (left and right, wand
    previous and next, brush smaller and larger, restart and new run).
  - An action with several bindings lists them; one with none says "Unbound".
  - Key names follow US key positions, and one line says so. Every default
    binding has a readable name (Space, Up, Esc, Tab, Left mouse); "Key N" is
    only for a code a player binds that has no name. The font is ASCII only, so
    arrow keys are words.
- Fixed keys without an `InputAction` (F, Q, 1-0) come from one table. A key
  the player has bound to an action is not also listed for its fixed use. One
  line covers the sanctuary panel keys (`SanctuaryPanelKey`). Debug keys are
  not listed.
- Touch rows list what the iOS host does today, built from the
  `TouchControlsComponent` button lists (each `Button` gets a required help
  text) plus the gestures: drag paints, two-finger tap shrinks the brush,
  holding the material button grows it. Do not build them from
  `BindingStore.defaults.touch`, which lists a long-press cast the host does
  not do. No keyboard rows.
- One or two lines say what to do in a run: go down, what a sanctuary gives,
  death ends the run. They must be true in Cave Run and in the Streamed Run,
  whose sanctuaries restore health but have no shop or perks today.
- Two columns where the width allows, otherwise one. The row pitch may tighten;
  no scrolling, and no row is dropped to fit.
- Each row is a static-text accessibility element.
- `UICatalog`: keep `settings-controls`; add the touch tab. Add a
  `settings-controls` headless state route and its line in
  `docs/game-states.md`. Update `docs/interfaces/hud.md` and the README
  controls tables where they miss keys or gestures.
- No rules, save, digest or replay change.
- Out of scope: the Graphics tab, a rebinding screen, live reload,
  layout-aware key names, first-run hints or a tutorial, gamepad glyphs
  (`gamepad-host-wiring`), shop key hints (`sanctuary-shop-keyboard-reach`),
  a macOS VoiceOver overlay.

## Acceptance
- [ ] Settings > Controls, opened from the title screen and from pause, shows
  the rows; Close, Escape and a scrim tap each return to the screen it came
  from. No simulation tick advances while it is open from pause.
- [ ] A test walks every `InputAction`: each digital action is covered by
  exactly one row with a readable key name, each analog action by none. The
  label switch has no `default`, so a new action without a label fails the
  build.
- [ ] Row builder tests: a moved jump shows the new key and not the old one; an
  action bound to `[]` reads "Unbound"; a code with no name shows "Key N"; F
  bound to an action is no longer listed for cycling the material.
- [ ] No row or hint text has a character the font lacks.
- [ ] A headless run with a `<out>/saves/bindings.json` that moves jump to J,
  placed beforehand, captures the tab showing J for jump.
- [ ] A test compares the touch rows with the `TouchControlsComponent` button
  lists: every button appears once, the three gestures are present, and there
  is no keyboard, mouse, cast or craft row while iOS has neither cast nor
  crafting. A new button without help text does not compile.
- [ ] `SettingsLayoutFitTests` passes on all its canvases, 480x270 and portrait
  included, with full rows (keyboard rows on Mac canvases, touch rows on phone
  canvases): every row and hint line is drawn inside the panel and safe area,
  overlapping neither each other, the tabs, the close button nor the credit.
- [ ] The `UICatalog` pictures show the macOS tab and the touch tab at 852x393,
  all rows readable.
- [ ] `HUDAccessibility.elementSpecs` gives one static-text element per row,
  labelled with the input and what it does, and still exactly one "Close
  Settings" button. Activating a row does nothing.
- [ ] `goto settings-controls` reaches the tab; the stub-tab test covers only
  Graphics.
- [ ] Replay and scenario fingerprints unchanged; zero new warnings. No
  showcase scenario: sandbox playback has no Settings screen.

## Result

Written at delivery.
