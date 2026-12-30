---
id: witch-silhouette-readability
title: Make the witch easier to pick out in dark caves
status: todo
priority: 25
complexity: 4
epic: graphics
depends: [ragdoll-witch-cutover, witch-silhouette-spike]
blocked-by: [nora-decision-witch-look]
areas: [rendering, renderer]
group: witch-silhouette-readability
runner: claude
refinement-costs: 6.53
refinement-costs-architect: 2.22
refinement-costs-manager: 3.76
refinement-costs-po: 0.55
---

## Why

PLAN.md pillar 6 (readable, atmospheric presentation): the drawn witch is much less prominent than the flat block she
replaced, most of all in a dark cave. Her outline, hat and robe colours are close to the cave wall's, so more light
does not separate her. Cave Run and Streamed Run use the same default zoom.

## Scope

- Ship the look the project owner chose on the `witch-silhouette-spike` page (`docs/comparisons/witch-silhouette-spike/`):
  a light rim, lighter body colours, or both, at the width and strength shown there. Record the answer in `## Result`.
- Expected change: `Sources/GamePresentation/WitchRasterizer.swift` and its pins; with lighter robe colours also
  `PlayerOverlay.robeTone`. Update the witch render text in `docs/interfaces/ragdoll.md` if it no longer matches.
- If the owner keeps today's look, drop this goal and remove it from `witch-hazard-marks-spike`'s `depends`.
- Out of scope: hazard marks (`witch-hazard-marks-spike`), zoom, a halo, a body self-light floor, the player light,
  the wand light, ambient, poses, her size in cells, anything in SimulationCore, saves or the digest.

## Acceptance

- The app and the captures draw the chosen option.
- Before and after stills of a dark cave and a streamed run (same seed, tick and camera, default zoom, ambient 0.15)
  show at least the contrast figures the spike page states for that option, measured the same way.
- Metal and CPU differ by at most 2/255 per channel, lit and dark.
- A pose sheet (both facings, lit and dark) shows hat, face, body, legs and wand as distinct parts; the outline or rim
  is unbroken at 4 or more output pixels per cell.
- Her feet meet the ground with no new gap or floor overlap.
- Golden digests and existing scenario fingerprints are unchanged.
- A showcase scenario shows her walking in a dark cave at ambient 0.15 (`videoAmbient: .game`), framed closely enough
  to see her; its MP4 path is part of the QA evidence.

## Result
