---
id: witch-noita-size
title: Make the witch as large on screen as Noita's character
status: todo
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
| Character height, cells | 9 | about 17 | about 17 |
| Cells across the screen | 509 | about 361 | 427 |
| Pixels per cell | 3.8 | 5.3 | 4.5 |
| Character height, pixels | 34 | about 91 | about 77 |

Both causes count: her body is 1.9x too short and the view is 1.2x wider than Noita's default. The ragdoll did not
make her shorter (34 pixels in 0.423.1 too), only narrower and darker.

The 17 cells come from one mid-air pose and can be off by one. The 427 x 242 default view is the figure on the Noita
wiki (Modding: Magic Numbers), not measured in the game.

## Scope

Parent goal. Sub-goals:

- `cave-room-for-larger-witch`: generated worlds leave room for a 7 x 17 body.
- `larger-witch-body`: her hit box and her drawn body grow to that size.
- `noita-view-width`: the view shows 427 cells across.

Closing pass after the sub-goals: measure the result, and fix whatever the three together left inconsistent in
`PLAN.md`, `README.md`, `docs/game-states.md` and `docs/interfaces/`.

Out of scope: how she stands out from the background (`witch-silhouette-readability`), and creature and boss sizes.

## Acceptance

- `scripts/noirpx-headless goto cave-run` at 1920 x 1080 shows her standing 74 to 80 pixels tall, hat tip to soles.
- A labelled still beside the 0.476.4 frame of the same seed (42) is part of the QA evidence.
- No current document says her box is 5 x 9 cells or that the view is 509 cells wide. Dated measurements keep their
  original numbers.

## Result
