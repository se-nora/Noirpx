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

- [ ] Tab in a run toggles only the inventory; `HudBar` stays visible in both
      states (tests pin both)
- [ ] With the map open, Tab closes the map and opens the inventory; M opens
      and closes the map regardless of inventory state
- [ ] `^` toggles the debug panel, drawn bottom-right inside the safe area
- [ ] The material picker hotkey opens the picker; a click selects a material
      and never paints the world
- [ ] No `hudVisible` / `toggleHUD` identifier left outside cutover notes
      (grep classified)
- [ ] Display-list tests for each new component and the standard tree's
      component list
- [ ] `swift test` passes; AppleHostTests pass (except the known
      pre-existing lighting-pass failure); macOS Release build launches and
      a screenshot shows each panel; iOS Simulator build succeeds
