---
id: level-complete-transition-wiring
title: Descending to the bottom leads to the sanctuary and the next level
status: inprogress
priority: 4
complexity: 7
track: noita
depends: [cave-bottom-freeze, level-transition-core, one-metal-hud, render-material-color-exhaustive]
blocked-by: []
areas: [app-host, ui, hud]
group: level-complete-transition-wiring
runner: claude
---

## Why

PLAN.md pillar 4 (descent and run structure). The app's HUD has no sanctuary
panel: the only sanctuary shop UI sits in the legacy `HUDLayout.gameUI`
builder, which `one-metal-hud` removes. So a player can pass through the
sanctuary but cannot buy or edit wands in it.

## Scope

- `cave-bottom-freeze` makes the host call `nextLevel`, adds a Continue control
  and refuses saving in the sanctuary; build the panel around them.
- A sanctuary panel component in the shared HUD factory shows offers, prices
  and gold, with Buy, Edit Wand and Continue, emitting the existing
  `.buySanctuarySpell`, `.buySanctuaryWand`, `.enterWandEdit` and
  `.exitSanctuary` action tags. It is also the way back into wand editing.
- The HUD shows the cells remaining to the exit, from the core's value. The
  `world.goal` marker leaves the world map.
- Play time continues across transitions.
- Save and Save & Quit are visibly disabled in the sanctuary (saving there
  throws today, and Save & Quit then loses the run).
- Drive the run with the existing `--headless` capture mode
  (`docs/interfaces/host-and-input.md`; no second mechanism), adding the commands
  it lacks: start with a seed, place the character just
  above the exit band and let the real rule fire, buy (the hook may grant gold),
  continue, and write a PNG at each stage.

Non-goals: perk picking UI, shop redesign, transition animation or audio, an
in-world exit (`level-exit-visuals`), saving in the sanctuary
(`sanctuary-run-save`), continuous descent (`world-continuous-descent`, which
later replaces level transitions, so keep this wiring small).

## Acceptance

- An `AppleHostTests` test: completion sends exactly one `.nextLevel` and yields
  a sanctuary bundle; the `.exitSanctuary` tag then yields a level-2 bundle with
  gold, wands, health, perks, flask, kills and play time carried over.
- With `.noSanctuary`, level 2 starts directly and no panel appears.
- Continue and the panel's other actions can be activated by keyboard, and by
  controller where the app maps one, pinned by a test that maps the Continue
  binding to `.exitSanctuary`.
- A component test pins the panel's hit regions to the four action tags. Buy
  deducts gold and removes the offer; an unaffordable offer changes nothing;
  closing Edit Wand returns to the panel.
- In the sanctuary, neither Save nor Save & Quit saves, quits or discards the
  run.
- The HUD readout falls as the character descends, and the map shows no goal
  marker.
- Screenshots of a macOS Release run driven by `--headless` show the exit
  readout, the sanctuary panel, the panel after a purchase, and level 2. The
  launched game is closed afterwards.
- A launch without `--headless` is unchanged (test).
- `swift test` passes, the macOS Release build launches, and the iOS target
  builds. iPhone touch use is reported as unverified.

## Result

Reaching the bottom of the cave leads to a working sanctuary. A shared-HUD panel
shows gold, offers with prices, buy (G H J K L U), Edit Wand (E) and Continue
(Return) and replaces the Continue-only control. Unaffordable rows are dimmed
and take no click. On landscape phones the offers lay out in two columns. The
HUD shows `Exit N` in a Cave Run and hides it in the sanctuary, Streamed Run and
sandbox. The world map has no goal marker. Play time carries across the
sanctuary and later levels with no save-format or rules-version change. Headless
mode has `grant-gold N`, usable only in the sanctuary.

No showcase scenario: scenarios draw no HUD, and the change is HUD, host wiring
and play-time bookkeeping.

Unverified:
- A windowed `--muted` launch of the Release build (permission denied in the
  pass); only the headless Release run launched it.
- iPhone touch, physical device, controller, hand-driven window mouse and keys.
- The panel rendered on a phone (layout tests only).
- Without a capture, test evidence only: the readout falling, greyed Save in the
  sanctuary, the `.noSanctuary` path, Edit Wand commit, carried gold and play
  time in level 2.
- The macOS key monitor is tested for first key-down and repeats only; keypad
  Enter does not trigger Continue.

Follow-ups: `sanctuary-panel-clears-player` (five or six rows cover the player),
`sanctuary-purchase-target-wand` (purchases always go to the first wand).
