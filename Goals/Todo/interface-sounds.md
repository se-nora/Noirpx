---
id: interface-sounds
title: Menu, inventory, map and crafting actions make interface sounds
status: todo
priority: 34
track: noita
depends: []
blocked-by: []
areas: [audio, app-host, host, game-presentation, hud, docs-interfaces]
runner: claude
complexity: 5
refinement-costs: 3.48
refinement-costs-architect: 1.46
refinement-costs-manager: 1.70
refinement-costs-po: 0.32
---

## Why

No button, panel or refusal makes a sound on either platform, so a press gives
no audible answer and a refused purchase or craft looks like a missed tap
(PLAN.md pillar 6, readable presentation). The only playback calls in
`AppleHost/GameModel.swift` are the listener, stingers, ambience and music. The
`ui/` takes are recorded and marked "needs a hook" in `docs/sfx-plan.md`.

## Scope

In, mouse, keys, Escape and touch alike:

| Sound | Actions |
|---|---|
| `ui/confirm` | accepted menu or panel choice: title modes, modifier toggle, seed Random and Start, slot picker pick (save, load, delete), sandbox scenario, page and restart, pause, restart, new run (R and N too), settings open, tabs and toggles, save and quit, map view switch, material picker open, crafting grid open, successful craft (on delivery), wand editor enter and commit, wand assembly open, cycle and assemble, sanctuary buy, reroll and continue |
| `ui/back` | back, close, cancel or discard: slot picker and seed entry close, sandbox back, resume from pause, settings close, quit to menu, summary to title, map close, material picker close, crafting grid close, crafting cell clear, wand editor discard and spell removal, wand assembly cancel |
| `ui/inventory_open`, `ui/inventory_close` | inventory |
| `ui/map_open` | map open |
| `ui/grid_place` | filling an empty crafting cell with the selected material; a completed wand move or drop |
| `ui/error` | a craft that yields nothing (no recipe, empty grid included, or not delivered); a sanctuary offer or reroll the player lacks the gold for |

- Sounds obey the effects volume and mute, and play while paused and on the
  title screen.
- Escape plays the sound of what it does. Tab over an open map plays only
  `ui/inventory_open`.
- Silent: seed digits, backspace and clear, volume slider drags, choosing a
  material or erase, the debug panel, touch movement and in-play controls (cast,
  brush, wand and material cycling, flask), picking a wand editor source slot,
  taking a perk (it has a stinger), Quit, every other press that changes nothing
  visible (M on the title or pause screen, C outside a sanctuary, a used reroll,
  a sold offer, a second craft while one is pending), a later save or load
  failure (it already shows a message), and any pause or panel change the player
  did not ask for.
- An unaffordable offer row and reroll keep their hit region, so the attempt
  reaches the host. Drawing and layout do not change; the only visible effect is
  that they become accessibility elements announced as unaffordable.

Out: `ui/menu_move` (no moving menu highlight exists; it belongs with whatever
adds one), perk choice and level complete (music stingers already), the
sanctuary entry take (`sanctuary-entry-sound`), any other layout or behaviour
change, anything in `Sources/SimulationCore`.

Assumptions, cheap to change after listening: the table above. Resume is back
because it closes the menu. Two very fast clicks on one offer may play confirm
twice before the next frame; that is a known edge, not a behaviour to test as
correct.

## Design notes

From refinement on 2026-12-30; verify against the code before relying on them.

- Play at the user input boundary in `GameModel` (`handleActionTag`,
  `handleEscape`, the direct key methods), never inside methods that also run
  without a press. One pure mapping from action plus before and after state to a
  key or none, exhaustive over `DisplayActionTag` with no `default`. Do not send
  R and N through their tags: the sandbox would drop them.
- A host-only string key played by a new one-shot entry on `AudioEngine`, like
  `playStinger`: no `AudioEvent` case. `play(_:)` does not fit, because its
  cooldown counts simulation ticks, which stand still while paused. The entry
  records key and volume to a test sink and does nothing in `.disabled` and
  `.deterministic` engines.
- Rows in `scripts/bundle-sfx-assets.sh`, a new level group in
  `scripts/measure-sfx-levels.py` and `SoundCatalogTests`, and its bundled file
  count. Goals adding sounds share these; the second to merge regenerates.
- `editing-session`, `run-discard-confirm`, `crafting-result-preview` and
  `sanctuary-shop-keyboard-reach` change some of these actions. Whichever lands
  second maps the new action to confirm, back or silent by the rules above.

## Acceptance

- A host test drives each sounding action in the table through its `GameModel`
  entry and records exactly its one key once. An action reachable by tag and by
  key or Escape is tested through each route and never records two keys.
- A test covers the silent cases listed under Scope, including a repeated key
  that changes nothing, a title start during a load, run load completion, and
  shared methods called without a press (leaving the sanctuary during a wand
  edit, dismissing seed entry, a run reset with panels open, adapter run
  controls). Each records nothing.
- A craft with no recipe and an undelivered craft each record only `ui/error`.
  A delivered craft records nothing on the press and one `ui/confirm` on
  delivery.
- An unaffordable offer and a reroll short of gold, by tap and by
  `handleSanctuaryPanelKey`, each record only `ui/error`, with gold and stock
  unchanged.
- A panel test shows the unaffordable row and reroll have a hit region, an
  accessibility label that says unaffordable, and unchanged drawn items.
- While paused with no tick advancing, two presses record two sounds; resume
  from the pause menu and title screen presses are recorded.
- With mute on or effects volume at zero the recorded volume is 0. Music volume
  at zero does not change it.
- `.disabled` and `.deterministic` engines record no interface sound.
- The seven `ui/` keys are in the audio manifest with a gain and in exactly one
  level group. `SoundCatalogTests` and `scripts/measure-sfx-levels.py` pass, and
  a second run of `scripts/bundle-sfx-assets.sh` leaves `git status` clean.
- `git diff --stat main -- Sources/SimulationCore` is empty.
- `docs/sfx-plan.md` and `docs/interfaces/host-and-input.md` match the wired
  keys; `ui/menu_move` still reads "needs a hook".
- `## Result` states why no showcase scenario fits (a scenario presses no menu).
  Audible quality and loudness balance by ear are not claimed.

## Result

Not started.
