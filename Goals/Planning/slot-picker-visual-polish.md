---
id: slot-picker-visual-polish
title: Save-mode slot picker chrome (pause outlines between cards, header spacing)
status: planning
priority: 4
track: noita
depends: [save-slots-ui-pause-gui-verify, save-slots-ui-title-gui-verify]
blocked-by: []
areas: [app-host, ui]
---

## Why

Release captures from `save-corrupted-handling-gui-verify` show two cosmetic
problems in the save-mode (pause Save & Quit) slot picker: pause-menu outlines
show between the picker cards, and the picker header crowds the Settings
border. The "Corrupted" badge inset seen in the same captures is already fixed
on main (`SlotPickerStyle.corruptedBadgeItems`).

On a 480x270 canvas (not a listed `HUDCanvas` destination) the five-row slot
cards put the save-mode Close button 3 px below the canvas.

No Release GUI run has yet confirmed a delete on a build with the
`NOIRPX_SAVE_DIR` override and the Application Support default. The host tests
already pass on that build, and this pass recaptures these screens anyway, so
it closes that gap cheaply.

## Scope

- Fix the save-mode picker's layering and header spacing. Take in anything
  else the two sibling GUI checks found in the save-mode picker.
- Out of scope: behaviour changes, new features, error message wording
  (`save-error-player-messages`).

## Acceptance

- A draft for the refinement pass:
  - The Release save-mode picker shows no pause-menu outlines between cards,
    with clear space between the header and the Settings border.
  - A regression capture of the title picker shows the Corrupted badge still
    vertically centred.
  - The app is launched with `NOIRPX_SAVE_DIR=<worktree>/.goal/saves`. One
    confirmed delete of a corrupted slot is captured, and a `shasum` of the
    folder before and after shows only that slot's files removed.
  - The existing AppleHost slot-picker and delete tests run with 0 failures.

## Result

Written at delivery.
