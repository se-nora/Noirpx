---
id: hud-split-panels
title: Split the in-game HUD into independent panels; Tab opens only the inventory
status: inprogress
priority: 1
complexity: 6
track: noita
depends: []
blocked-by: []
areas: [hud, input]
---

## Why

`one-metal-hud` (0.206.0) meant to unify the headless and in-game HUD on one
Metal component tree. It removed the left HUD panel instead of porting it:
the in-game debug data (version, seed, position, tick, depth, FPS, chunks)
and the material picker are gone. Tab now flips one `hudVisible` flag that
hides everything, including the health bar and the world map, so pressing
Tab while the map is open hides the map.

Nora wants each HUD element to be its own unit with its own trigger, and Tab
to open and close only the inventory:

- The health/energy/flask bar (`HudBar`) is always shown while playing.
- The world map opens and closes with M (and the touch MAP button) only.
  Tab while the map is open closes the map and opens the inventory.
- The inventory (left side) shows the wands and spells the player holds. It
  is the only thing Tab opens and closes; it grows into the full inventory
  later.
- The material picker for drawing opens with its own hotkey.
- The debug data floats at the bottom right and toggles with the `^` key.
- The wand editor stays its own unit (sanctuary entry, as today).

## Scope

- Replace the single `hudVisible` concept with one open-state per panel
  (inventory, material picker, debug, world map), hard cutover across
  `GameModel`, `DisplayListState`, action tags, touch controls, docs, and
  tests: no component reads a global HUD-visibility flag any more.
- `HudBar`, hover label, touch controls, and the wand edit panel do not
  depend on any panel toggle.
- New components in `GameUI.standard`, each a pure producer over
  `DisplayListState`:
  - `InventoryPanelComponent`: left side, inside the safe area; the active
    wand's slots in order (spell name per slot, empty slots, the slot that
    fires next, the selected slot), the wand's mana, and any other held wands
    and spells the model exposes. Slot hit regions keep `cycleWandSlot`-style
    selection where it exists.
  - `MaterialPickerComponent`: Erase plus discovered materials as swatches
    with names and their 1–9/0 shortcut, the selected one highlighted, the
    brush radius shown; clicking a swatch selects it.
  - `DebugPanelComponent`: bottom-right inside the safe area; version, run
    kind, seed, world size, position, tick, level/biome, depth, gold, FPS,
    rendered chunks, error message. Display-only (no hit regions).
- Keys (macOS): Tab toggles the inventory (closing the map first if it is
  open); M toggles the map; `^` toggles the debug panel (physical key left
  of 1: keyCode 10 on ISO keyboards, 50 on ANSI, also matched by the `^`
  character); Q toggles the material picker. Modified keys pass through as
  today.
- Touch: the HUD button becomes the inventory button; add a picker button.
- `CaptureComparison` and `HUDRender` keep using `GameUI.standard` with the
  app's default panel states.
- Non-goals: wand editor entry points, inventory item management, new art.

## Acceptance

- [x] Tab in a run toggles only the inventory; `HudBar` stays visible in both
      states (tests pin both)
- [x] With the map open, Tab closes the map and opens the inventory; M opens
      and closes the map regardless of inventory state
- [x] `^` toggles the debug panel, drawn bottom-right inside the safe area
- [x] The material picker hotkey opens the picker; a click selects a material
      and never paints the world
- [x] No `hudVisible` / `toggleHUD` identifier left outside cutover notes
      (grep classified)
- [x] Display-list tests for each new component and the standard tree's
      component list
- [x] `swift test` passes; AppleHostTests pass (except the known
      pre-existing lighting-pass failure); macOS Release build launches and
      a screenshot shows each panel; iOS Simulator build succeeds

## Result

Each in-game HUD element is its own component in `GameUI.standard` with its
own open flag in `DisplayListState`, and `hudVisible` / `toggleHUD` are gone.
Tab (`INV` on touch) toggles only the inventory: the wands held, each with
its stats and mana cap, its slots and spells, the slot that fires next, and
the selected slot. With the world map open, Tab closes the map and opens the
inventory. M toggles the map on its own. Q (`PAL`) opens the material
picker, whose swatches select a material without painting. `^` (ISO key
left of 1, ANSI grave, or any `^` character) toggles the debug panel at the
bottom right: version, run, seed, size, position, tick, level and biome,
depth, gold, FPS, chunks, errors. `HudBar` is always drawn. Nora added two
changes mid-goal. First, HudBar's MP row is now the active wand's current
mana, and levitation moved to its own LV row; the wand's mana cap is wand
info, so it lives in the inventory. Second, the hover material label sits
bottom-left, and nothing reserves room for it. `SnapshotBundle.activeWand`
is now the worker's live `WandController` wand, because `run.wands[0]` was a
stale copy. It also carries `nextWandSlotIndex`.

Checked:
- `swift test`: all bundles pass (GamePresentation 482, 1 skipped).
- AppleHostTests: 173, with the known lighting-pass failure.
  `AudioEngineTests.testInterruptionHandlerNoDeadlock` failed once under
  machine load and passes when run alone.
- macOS Release and iOS Simulator builds succeed.
- Release app, driven live on a German keyboard:
  - Tab opens and closes the inventory, and HP/MP/LV/FL stay visible.
  - M opens the map, and Tab then closes the map and opens the inventory.
  - Q opens and closes the picker, and a swatch click selects Water.
  - `^` opens and closes the debug panel, and no dead-key state is left
    pending (the next Q acts normally).
- `HUDRender --inventory --picker --debug` frame.

Review fixes:
- The whole picker panel is a `.hudPanel` hit region, a background that
  swallows the click and does nothing. Header, padding and empty-slot clicks
  never paint, and a hit-test test pins this.
- The `^` character fallback runs after the material and brush keys, so
  layouts that type `^` on those keys keep their binding. Key codes 10 and 50
  are still checked first.

Unverified:
- The picker-background fix was not checked live: background input from the
  test tool did not paint even on the open world.
- The iOS touch `INV` and `PAL` buttons were not tapped in the Simulator;
  that path is covered by build and unit tests only.
- On narrow portrait macOS windows (about 235 px of canvas) the inventory can
  overlap the HudBar, and the picker the debug panel.
- `saveRun` still serializes `run.wands`, which wand edits and slot cycling
  do not update. This predates the change.
