---
id: witch-noita-size
title: Make the witch as large on screen as Noita's character
status: inprogress
priority: 8
complexity: 3
track: noita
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
