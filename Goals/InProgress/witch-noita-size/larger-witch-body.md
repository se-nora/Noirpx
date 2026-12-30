---
id: larger-witch-body
title: Grow the witch to 16 cells tall, hit box included
status: inprogress
priority: 8
complexity: 8
epic: player
depends: [cave-room-for-larger-witch]
blocked-by: []
areas: [character, ragdoll, entities, sim-rules, streaming, persistence-core, rendering, renderer]
group: witch-noita-size
runner: claude
---

## Why

PLAN.md pillar 6. The witch is 9 cells tall; Noita's character stands 16. Measurements: `witch-noita-size`. The
picture and the hit box grow together, or she would overlap walls and ceilings.

## Scope

- `FixtureCharacter.width` 5 becomes 7 and `height` 9 becomes 16. The width is an assumption: her drawn body is about
  3 cells wide today and scales to about 6, and an odd width keeps a centre column.
- `WitchRig`, `WitchPoseTargets`, `WitchMotion` and `WitchBody`: reference pose, ground radii, strides, step poses,
  hat and hair scale by 16/9, so she reaches from sole 0 to hat tip 16 cells. Scale from one place rather than
  retyping each number where that is clean. Retune ragdoll limits (joint speed, collapse) only where a test or a clip
  shows the larger body needs it.
- `WitchRasterizer` and `WitchLayer`: the picture is 64 x 64 sub-pixels, 16 cells at 4 per cell, and a 16-cell witch
  fills it with no margin for a stretched pose or her hat. It must hold her lying at full length in any direction. Keep 4 sub-pixels per cell and scale the
  shape sizes with the pose. Rows are single `UInt64` masks today, so a wider picture needs more than one word a row.
- `DetachedPiece`, the wand tip and cast origin, the wand light and body shadow, hazard marks and `PlayerOverlay`:
  they follow the new size.
- Every other use of the box (contact damage, creature targeting, boss attacks, `StartExclusion`, streamed-save
  limits, `SimulationWorker`, `TestWatch`): check that the meaning still holds, not only that it compiles.
- Replace the generator's planned-size constants from `cave-room-for-larger-witch` with the body's own size.
- Saves from before this change: she loads in free space, or the save is refused with the existing incompatible-save
  message. She never loads inside rock.
- Update literal 5 x 9 text in `Sources`, `docs/game-states.md`, `docs/interfaces/` and open goal files.
- Out of scope: movement numbers (walk 1 cell per tick, jump, levitation, `maximumStepHeight` 3, the 24-cell safe
  fall), creature and boss sizes, her colours, the view width.

## Acceptance

- Standing, she measures 16 cells from soles to hat tip and her box is 7 x 16.
- Tests cover walking, a 3-cell step, a jump under a low ceiling, landing, and that a 6-wide gap and a 15-tall gap stop
  her while a 7-wide and a 16-tall one do not.
- No pose is cut off by the picture's edge: a test lays her out at full length in eight directions, both facings.
- A pose sheet (stand, walk, step, jump, fall, collapse, hat blown off; both facings) was looked at: proportions match
  today's, and her feet touch the ground with no gap or overlap.
- Her body never ends a tick inside rock in the existing ragdoll tests and in a 10,000-tick Cave Run replay.
- Metal and CPU differ by at most 2/255 per channel.
- Time to pose, step and draw her, before and after, is in `## Result`.
- `## Result` states jump height in cells and in body heights (about 19 cells: 2.1 bodies before, 1.2 after), and damage
  taken in the same scripted run before and after, so the owner can judge whether movement or damage needs its own goal.
- A save made on `main` before this goal is loaded in a test and ends in one of the two allowed outcomes.
- Changed digests and scenario fingerprints are recorded as intended. Scenarios whose advertised interaction no
  longer happens are re-staged, not deleted.
- The `witch-walk-step-jump` scenario, or a successor, shows the larger witch walking, stepping and jumping; its MP4
  path is part of the QA evidence.

## Result
