---
id: slot-picker-visual-polish
title: Slot picker visual polish (Corrupted badge inset, save-mode picker chrome)
status: planning
priority: 4
track: noita
depends: [save-slots-ui-pause-gui-verify, save-slots-ui-title-gui-verify]
blocked-by: []
areas: [app-host, ui]
---

## Why

Release captures from `save-corrupted-handling-gui-verify` show three cosmetic
problems: the "Corrupted" badge text sits flush with the top of its red box, in
the picker and in the delete confirmation; pause-menu outlines show between the
save-mode picker cards; and the picker header crowds the Settings border.

## Scope

- Fix the shared badge style's text inset and the save-mode picker's layering
  and header spacing. Take in anything else the two sibling GUI checks find in
  the save-mode picker.
- Out of scope: behaviour changes, new features, error message wording
  (`save-error-player-messages`).

## Acceptance

- A draft for the refinement pass: Release PNGs of the title picker, delete
  confirmation, save-mode picker and overwrite dialog show the badge text
  vertically centred; the save-mode picker shows no pause-menu outlines between
  cards and clear space between header and Settings border; the existing
  AppleHost slot-picker and delete tests run with 0 failures.

## Result

Written at delivery.
