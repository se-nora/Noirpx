---
id: witch-noita-size
title: Make the witch as large on screen as Noita's character
status: inprogress
priority: 8
complexity: 3
epic: player
depends: [cave-room-for-larger-witch, larger-witch-body, noita-view-width]
blocked-by: []
areas: [character, rendering]
group: witch-noita-size
runner: claude
---

## Why

PLAN.md pillar 6 (readable, atmospheric presentation). The project owner finds the witch far too small and wants her
the same size as Noita's character. Measured on 1920 x 1080 frames (2026-12-29):

| | Noirpx 0.476.4 | Owner's Noita screenshot | Noita's default view |
| --- | --- | --- | --- |
| Character height, cells | 9 | about 17 (mid-air) | 16 (standing) |
| Cells across the screen | 509 | about 361 | 427 |
| Pixels per cell | 3.8 | 5.3 | 4.5 |
| Character height, pixels | 34 | about 91 | about 72 |

Both causes count: her body is 1.8x too short and the view is 1.2x wider than Noita's default. The ragdoll did not
make her shorter (34 pixels in 0.423.1 too), only narrower and darker.

The target is her standing height, 16 cells. Cross-checked 2026-12-29:

- Noita wiki sprites at native size: `Monster_playerstand_full.gif` is 16 cells tall upright (its idle animation bobs
  between 14 and 16) and `Demo_Mina_StandingLeft_Amulet.png` is 16. Both are about 6 cells wide.
- The 16 official Steam store screenshots (1920 x 1080): figures standing on ground measure 15 to 16 cells. A
  levitating one measures 17, like the owner's screenshot: legs and hood stretch in the air.
- The view: 15 of those 16 screenshots have a pixel grid of 4.496, which is 1920 / 427. One uses 5.0 (384 cells). The
  Noita wiki (Modding: Magic Numbers) also gives 427 x 242 as the default.

## Scope

Parent goal. Sub-goals:

- `cave-room-for-larger-witch`: generated worlds leave room for a 7 x 16 body.
- `larger-witch-body`: her hit box and her drawn body grow to that size.
- `noita-view-width`: the view shows 427 cells across.

Closing pass after the sub-goals: measure the result, and fix whatever the three together left inconsistent in
`PLAN.md`, `README.md`, `docs/game-states.md` and `docs/interfaces/`.

Out of scope: how she stands out from the background (`witch-silhouette-readability`), and creature and boss sizes.

## Acceptance

- `scripts/noirpx-headless goto cave-run` at 1920 x 1080 shows her standing 70 to 75 pixels tall, hat tip to soles.
- A labelled still beside the 0.476.4 frame of the same seed (42) is part of the QA evidence.
- No current document says her box is 5 x 9 cells or that the view is 509 cells wide. Dated measurements keep their
  original numbers.

## Result

The witch stands 72 pixels tall at 1920 x 1080, hat tip to soles, the height of Noita's character in Noita's default view.
Before this group of goals she was 34. Both come from `goto cave-run` with seed 42, counted in pixel rows with her outline.

| | 0.476.4 | 0.491.0 | Noita, default view |
| --- | --- | --- | --- |
| Character height, cells | 9 | 16 | 16 |
| Cells across the screen | 509 | 427 | 427 |
| Pixels per cell | 3.8 | 4.5 | 4.5 |
| Character height, pixels | 34 | 72 | about 72 |

Delivered by `noita-view-width` (0.485.0), `cave-room-for-larger-witch` (0.487.0) and `larger-witch-body` (0.491.0). This last
step changes text only.

### Evidence

`.goal/evidence/witch-before-after.png` shows both frames whole at the same scale, labelled; `witch-before-after-crop.png` shows
a 64 x 96 pixel crop around her from each, enlarged 8 times. The caves differ between the two because cave generation changed
between the versions, mostly in 0.487.0. Without her outline she is 70 pixels tall (32 before).

### Whole-frame time

The 427-cell view does not take longer to draw than the 509-cell one. Same code except for the width, Apple M3, Release, 1920 x
1080, five alternating pairs of 301 timed frames. Medians in ms; the difference is the median of the pairs with their range. The
machine was busy (load 23 to 42 on 8 cores), so the differences count, not the absolute times.

| | 427 | 509 | 509 minus 427 |
| --- | --- | --- | --- |
| CPU, no creatures | 4.02 | 5.31 | +1.15 (+0.94 to +1.48) |
| GPU, no creatures | 1.10 | 1.38 | +0.24 (-0.13 to +0.48) |
| CPU, 162 creatures | 13.78 | 14.92 | +1.49 (-0.23 to +2.57) |
| GPU, 162 creatures | 2.27 | 2.28 | +0.02 (-0.04 to +0.04) |

Measured with `CreatureFigureFrameTimingTests` in a scratch copy, with the picture size fixed for both widths and the test's
reference picture removed, which needs whole pixels per cell. That also removed its check that the 162 creatures are in view.

### Text

No current document gives her box as 5 x 9 or the view as 509 cells any more. `docs/interfaces/cave-world-and-cave-run.md` now says
that `repairConnectivity` carves 9 x 18, and `docs/interfaces/host-and-input.md` that the exit-shaft window is 9 columns, as the
code does. `docs/interfaces/liquid-flow-velocity.md` now gives her 7 cells of width. Eight open goals were brought up to the new
sizes. In `character-liquid-buoyancy` the cell counts were derived again for 7 x 16, and its pool depths come from a paper model,
not a run. In `entity-entry-splash` the proposed column formula was changed so that it gives the player's result at the new width.
Dated measurements keep their numbers.

### Not verified

- Simulation and loading time per frame, frame pacing in the app, and anything on an iPhone.
- She also measures 72 pixels in `goto streamed-run` (seed 7). Other scenes and poses were not measured.
- How smooth she looks in motion: play was judged from single frames, in a Cave Run and a streamed run.

Follow-ups: `witch-feet-land-after-step`, `gold-pickup-tests-check-reach`. Creature and boss sizes stayed out of scope, so she is now
large next to most creatures.

Short chain: complexity 3, text only, with no design decision open.
