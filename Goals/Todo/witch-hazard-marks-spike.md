---
id: witch-hazard-marks-spike
title: Choose how the burning witch stays visible
status: todo
priority: 35
complexity: 4
epic: graphics
depends: [witch-silhouette-readability]
blocked-by: []
areas: [rendering]
runner: claude
---

## Why

Fire, burning oil and burning pitch in the witch's box are marked as whole cells drawn over her
(`PlayerOverlay.hazardMarks`, `WitchLayer.hideHazardMarks`). While her whole box burns, only the boot soles show, so
her pose and facing cannot be read. Whether to trade some of the danger signal for a readable witch is the project
owner's call, asked on its own after the look question is answered and shipped.

## Scope

- On the shipped witch, compare today's marks with: marks only on the border of her box, and a checker pattern with
  her visible between the marks. No shipping value changes.
- Which cells count as hazardous and how much they hurt do not change. No zoom, light or colour changes.
- If `witch-silhouette-readability` was dropped, run this on today's look.

## Acceptance

- `docs/comparisons/witch-hazard-marks-spike/index.html` shows the three treatments on the same seed, tick and camera,
  with synced video.
- Scenes are partial contact, a fully burning box and burning oil or pitch around her, lit and dark, in a Cave Run and
  a streamed run, at ambient 0.15 and the default zoom.
- Each treatment states how much of her stays visible with the whole box burning, and its stills show whether the
  danger still reads at the default zoom.
- Labelled `overview*.png` files sit beside the page.
- `scripts/render-page.sh` (the loop skill's script) reports `PAGE OK`, and its `page.png` was looked at.
- No shipping pixel, golden or fingerprint changes.
- `## Result` names the page, states what was not verified, recommends a treatment, and ends with one plain-words
  question, including "keep as is".

## Result
