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

The witch is 7 x 16 cells, hit box included (she was 5 x 9), with a clearance of 9 x 18. In a 1920 x 1080 window she
stands 72 px high (about 40 before; Noita's character is about 72). Walking, jumping, levitation, step height, safe fall, creature
sizes and her colours are unchanged. "Before" below is the same `main` with the 5 x 9 body.

### What the owner can judge

| | 5 x 9 | 7 x 16 |
|---|---|---|
| jump rise, cells | 19 | 19 |
| jump rise, body heights | 2.1 | 1.2 |
| step up of 3 cells, body heights | 0.33 | 0.19 |
| safe fall of 24 cells, body heights | 2.7 | 1.5 |
| **fully submerged in lava, dead on tick** | **16** | **7** |
| **fully submerged in acid, dead on tick** | **10** | **4** |
| scripted course, lost to lava (of 100000) | 6323 | 5703 |
| to acid / a crawler's contact / a 28-row fall | 2905 / 8905 / 3320 | the same |

- Submerged she dies more than twice as fast, because more cells touch her. The shallow course does not show it. Why she loses
  slightly less to its lava was not looked into. The course is `WitchSizeCourseTests`; the two submerged rows were measured once
  while the change was built, with no raw log kept.
- The boss hovers 3 cells higher (`bossHome` row 22 -> 25), or he would overlap a standing witch. Every kill time measured is
  one tick shorter than before (588 for 589 ticks at a shot every 20, 878 for 879 at every 30). Row 26 leaves him with 8 health:
  each firebolt lands in the last one's fire, and too close to the roof the last hits fail.
- Creatures aim, dash and flee by the target's own cells instead of a fixed 5 x 9 box, also when they fight each other. The
  bomber's reach also grows 2 cells below her feet and diagonally.
- Flask, paint and dig reach is 4 cells instead of 3, or her own box would cover it.
- The wand light (radius 8) no longer reaches her soles.
- Runs saved before this version are refused as "from another game version" (rules 40, streamed format 11, terrain 8).

### Cost

Medians of 16 alternating pairs, in us, on a busy machine (load 20 to 22). The ratio is the median of the pairs' own ratios, with
their range. One pair of 16 was above 3 in each of the first two rows:

| | 5 x 9 | 7 x 16 | ratio |
|---|---|---|---|
| draw her, whole layer | 43.5 | 95.8 | 2.20 (1.81 to 3.25) |
| rasterizer alone (limit 3) | 22.4 | 54.2 | 2.42 (1.67 to 3.95) |
| write the pose | 0.22 | 0.24 | 1.11 (0.85 to 1.29) |
| body step, standing | 17.9 | 20.5 | 1.15 (0.82 to 1.40) |
| body step, walking | 23.7 | 26.4 | 1.08 (0.94 to 1.33) |
| body step, in collapse | 122.3 | 102.9 | 0.82 (0.78 to 0.90) |

Memory allocated per tick, in bytes (`SimBenchmark --snapshot-churn`, budgets unchanged):

| scene | 5 x 9 | 7 x 16 | budget |
|---|---|---|---|
| cave | 45,848 | 33,719 | 142,452 |
| streamed | 32,476 | 25,212 | 50,463 |

It fell because the rules now ask her box whether a cell touches her. They used to build a set of all her cells up to four times a
tick, which at 7 x 16 went over the streamed budget. Collected gold is now removed row by row, in a fixed order.

### Worlds

Measured on earlier commits of this branch, not again on the last one.

- 2,005 streamed starts: she stands free on solid ground in every one. In 14 she cannot walk left, in 15 not right, in none neither way.
  The start floor fills cells in 141 worlds (123 for 5 x 9); nothing else compared differs.
- 10,600 Cave Run worlds came out cell for cell as before, 200 of them with a boss arena. The boss arena's own route check for a
  5 x 9 body is gone, so that a narrow route could be closed is unlikely, not impossible.

### Look

One stride takes 28.4 ticks instead of 16. Steeper wand with a 5 x 5 px glow; eye and buckles are clearer; the hair hangs further
down; the skirt juts at the front knee; the far arm trails more in levitation. On the pose sheet, lying, she is a compact heap with
the wand at the end she faces, at most 3 sub-pixels in the floor; after a real collapse she lies stretched out on it. Standing, her
feet touch the ground. In mid-stride both are off it by about 1.25 cells (0.56 before). After a 3-cell step her body rises 1.9 cells
in one tick, and both feet hang above the ground for about 10 ticks. `witch-feet-land-after-step` is the goal to shorten
that; the old showcase had no 3-cell ledge, so the 5 x 9 witch was not compared.

### Decisions that differ from the plan

- Three limits of the picture tests grew with her: 3 sub-pixels into the floor when lying, 2 px off centre below the chest, and a
  drawing time of up to 3 times the 5 x 9 one (the hosted test measured 2.1 to 2.3).
- A corridor start centres on her middle row, so her whole body is in the corridor.
- Her collapse after death may take 180 steps (3 s) instead of 120, as a taller body needs longer to come to rest.
- One copy of the simulation per tick instead of two; the doubled one had let the test watchdog fire (4,359 ms against 4,000).
- The figure picture is 96 sub-pixels for her and still 64 for creatures.
- 46 showcase scenes were adjusted to her size (start, room, input or length) and 49 fingerprints recorded again as intended; no scene
  was deleted. Re-staged further, each still showing its interaction: `creature-species-gallery`, `corpse-burn-loot`,
  `streamed-band-boundary`, `audio-engine-foundation`, `witch-walk-step-jump` and the six thermal scenes. In `braked-fall` the video's title
  bar covers her at the top of the climb.

### Checks

- `scripts/checks.sh --full` with the daily world of 2027-01-03: exit 0. 5,706 XCTest and 67 Swift Testing tests passed, 12 skipped;
  1,173 hosted tests, 1 skipped, none failed. Warning gates (the one baselined warning per app build), ThreadSanitizer replay,
  replay gate, headless smoke and layout checks passed.
- Together with `daily-world-january-1-and-2-failures` (merged first, 0.490.4), on a temporary combination of both branches:
  `scripts/checks.sh --full` with the world of 01-01 passed. The world-generating and witch test classes, slow tests on, ran with
  the worlds of 01-02 to 01-10: 3,211 passed on each of seven days, and one test failed on each of two. 01-08, the coin test
  in `PickupSaveTests`: the coin lay inside her wider body, fixed here. 01-09, a creature test that fails on `main` too, fixed in the
  other goal. After the fixes `PickupSaveTests` and `WandPartSaveTests` ran on all ten days here. Only `testBlockBytesArePinned` on
  01-01 failed, which is one of the other goal's. The whole combination was not run again after the two fixes.
- An audit for other tests that still assumed her old size changed `PickupCollectionTests` and
  `FlaskTests/testPourFluidEmptyFlask`. Gold tests that pass whatever her reach is, also at 5 wide, are left to
  `gold-pickup-tests-check-reach`.
- On screen, Release app at 1920 x 1080: 72 px measured at a streamed start, feet on the floor.
- The visual check failed twice, only because the dead body did not lie on the ground in the app. That was asked for by mistake: the app
  stops the run at death, on `main` too, and the acceptance does not name it. With that point corrected the check passed.

### Not verified

- A physical iPhone, for look and speed.
- Her fall after death in the running app: the app stops the run when the death summary opens, as on `main`
  (`ragdoll-death-summary-delay` is to show it). Seen in the pose sheets and in the `witch-death-collapse` render only.
- Whole-frame time with the 427-cell view: measured in `witch-noita-size`.
