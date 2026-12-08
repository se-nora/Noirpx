---
id: slot-picker-visual-polish
title: Save-mode slot picker chrome (pause outlines between cards, header spacing)
status: todo
priority: 35
track: noita
depends: [save-slots-ui-pause-gui-verify]
blocked-by: []
areas: [ui]
complexity: 3
---

## Why

PLAN.md pillar 6 (readable presentation). The save-mode slot picker (pause,
Save & Quit) is drawn over the whole pause menu: `HUDLayout.pauseOverlay` still
draws its panel and six buttons while the picker is open, and the picker's
scrim only dims them, so button outlines show between the cards and the
"Choose a slot to save" header sits against the Settings button's border. The
title screen does not have this problem because `HUDLayout.titleScreen` skips
its button panel while the picker is open.

On a 480x270 canvas the five-row cards put the save-mode Close button 3 px
below the canvas (`HUDLayout.slotPickerFrame`).

No confirmed delete of a corrupted slot has been captured on a Release build
that has the `NOIRPX_SAVE_DIR` override; this goal recaptures these screens
anyway, so it takes that check too.

## Scope

- `Sources/GamePresentation/HUDLayout.swift`: while the save picker is visible
  (`HUDLayout.slotPickerVisible`), `pauseOverlay` draws its dim scrim and
  nothing else, as `titleScreen` does for the load picker. The picker and the
  overlay together dim the world once, not twice.
- `Sources/GamePresentation/SlotPicker.swift`: `slotPickerFrame` keeps the
  header, the three cards and Close inside the canvas in save mode down to
  480x270, by tightening gaps or row pitch on short canvases only; the layout
  on the app's default canvas does not move.
- Update the layout tests (`PauseSaveSlotsLayoutTests`,
  `SlotPickerLayoutTests`, `PauseOverlayTests`) and the UI catalog pictures
  `slot-picker-save` and `overwrite-dialog`.

Non-goals: behaviour changes, hit regions and action tags, the load picker's
layout, error message wording (`save-error-player-messages`), findings of
`save-slots-ui-title-gui-verify` (that goal fixes what it finds).

## Acceptance

- `GamePresentationTests`: with `pauseOpen` and `slotPicker == .save`,
  `pauseOverlay` yields exactly one full-canvas fill and no stroke, round
  rect, text or hit region; with the picker closed its output is unchanged.
- The composed save-mode screen has one full-canvas dim fill, and every stroke
  and round rect in it belongs to a card, the Delete button or Close.
- For 480x270 and for the catalog canvas, in save mode with one occupied, one
  corrupted and one empty slot: the header, all three cards and Close lie
  inside the canvas, do not overlap, and the header is at least 6 px above the
  first card.
- The slot picker frame on the catalog canvas equals the frame before this
  change (cards and Close rects pinned by the existing layout tests,
  unmodified).
- `HUDRender --catalog <dir>`: `slot-picker-save` and `overwrite-dialog` show
  no pause-menu outlines; `slot-picker-load` and `delete-dialog` are
  byte-identical to `main`, so the Corrupted badge stays vertically centred.
  The four PNG paths are in the QA evidence.
- A macOS Release `--headless` run (its save folder is `<out>/saves`) with a
  corrupted slot placed there: PNGs of the save-mode picker, the delete
  confirmation and the picker after the confirmed delete. `shasum -a 256` of
  the folder before and after shows only that slot's files removed. The
  launched game is closed afterwards.
- Showcase: the pause save picker is a menu state, covered by the catalog
  pictures; `## Result` says no scenario fits.
- `swift test` passes; the existing AppleHost slot-picker and delete tests run
  with 0 failures; the macOS app builds and launches.

## Result

Written at delivery.
