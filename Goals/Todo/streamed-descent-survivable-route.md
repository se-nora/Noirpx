---
id: streamed-descent-survivable-route
title: Keep the streamed run's main way down survivable
status: todo
priority: 17
complexity: 8
epic: world
depends: [streamed-run-vitals-core, boss-arena-daily-seeds]
blocked-by: []
areas: [worldgen, streaming]
runner: claude
refinement-costs: 9.13
refinement-costs-architect: 5.11
refinement-costs-manager: 3.47
refinement-costs-po: 0.55
---
## Why
PLAN.md pillar "Descent and run structure". The streamed run uses Cave Run's
fall damage: none up to 28 cells, then 1 HP per 5 cells past 24 plus 1 HP per
cell past 200, on 100 HP, so a fall of 254 cells kills. The guide corridor is the
streamed world's main way down and nothing limits a drop in it: on seed 351 a
character starting at depth 1,000 falls 1,215 cells and dies (showcase
`streamed-fall-death`). After this goal a player who only walks can follow the
corridor from the spawn pad to the bottom of the world without losing health to
a fall.

## Scope
Decided in refinement: the world generator breaks up the falls; damage, health,
healing, levitation and movement numbers stay. Drops of at most 28 cells cost
0 HP with the existing formula. Anything longer on the route would add up to
death within a band, so "no single fall is lethal" is not enough. The geometry
below was worked out from the code and not run: its numbers are starting values
and may change while Acceptance holds. If a case breaks the 28-cell bound, change
the ledge shape or placement, not the bound, the damage rule or the test.

First: measure today's longest corridor fall per band over the test seeds and
record it in `## Result`. Then settle the route geometry with a scan test before
changing generated cells.

- Plan the route once per generator, top-down, as the sanctuary rooms are
  (`StreamedWorldGenerator` init); `material(at:)` and `materials(in:)` both
  read that plan. `corridorCenterX` does not change.
- Gentle drift (below about 0.6 column per row): thin solid ledges on
  alternating corridor sides, about 15 wide, 2 thick, with a 10-wide opening the
  7x16 body passes, 15 to 28 rows apart, closer where the corridor drifts more.
- Steep drift: no ledges; the wall the corridor slides onto is written solid as
  a stair a walker can follow. The last ledge above opens onto it.
- Side caverns: a thin wall lining on the opening's side down to the next ledge,
  so a walker cannot drift out of the route; the other side stays open.
- Galleries: not lined; ledges extend past the corridor wall as shelves.
- Spawn: a floor from the spawn pad to the corridor and a first ledge within
  reach. Bottom: the last ledge is at most 28 above the border.
- Sanctuaries: rooms are unchanged. The walk through them is already possible
  without jumping, and the 44 to 46 cell drop into a hall does no damage because
  rooms take none. The last ledge above a shell is at most 28 above its top edge;
  the first ledge below is within reach of the undercroft floor.
- `startPosition` for corridor starts (`StreamedRun`) lifts a body that would
  overlap a ledge.
- `terrainVersion` 4 to 5: existing streamed saves are refused with the existing
  error. No migration. Cave Run saves are unaffected.
- Re-record the streamed fingerprints and pins, saying why each moved. Rework
  what relies on natural corridor falls: showcases `streamed-fall-death`,
  `guide-corridor-descent` and the other streamed scenarios' timings; headless
  routes `streamed-died`, `streamed-hurt`, `streamed-corridor`; streamed tests
  that assume an empty corridor. A death by fall needs an off-route or dug
  shaft (streamed scenarios cannot paint today).
- Update `docs/interfaces/world-streaming.md`,
  `docs/interfaces/save-format.md`, `docs/game-states.md`, and record the
  decision in PLAN.md.

`## Result` also reports the planner's cost per generator init, and tells the
owner that falls no longer matter on the walking route.

Not covered: creatures, lava or material that flows in later; dug or blasted
terrain; jumps off a ledge; levitating up and dropping; falls inside side
caverns; walking away from the route (into a gallery); climbing back up.
Reversing direction in mid-air can miss one ledge (about 56 cells, a few HP).
Also out: liquid pools as fall breakers, indestructible ledges, Cave Run.

## Acceptance
- A test over the five daily seeds (`DailyWorld.seeds`) moves the
  character with the real character movement and only left and right (no jump, levitation or digging), walking toward the
  next opening after each landing. With the direction held, and with it released
  once airborne, it gets from the spawn pad to the bottom border through every
  sanctuary, never stuck or sealed in, and takes 0 fall damage.
- The test reports the longest drop per band that lands outside a sanctuary room
  and fails if any exceeds 28 cells. It fails on the terrain before this goal.
- On the day's seed (`DailyWorld.seed`) a walk-only streamed run keeps full
  health over its descent from the spawn pad through the first sanctuary.
- No added cell lies inside a sanctuary room or shell, and `corridorCenterX` is
  unchanged at sampled rows.
- `material(at:)` equals `materials(in:)` over corridor rectangles that cross
  chunk edges and ledges; a resumed run has the same ledges.
- For at least two seeds, every corridor start depth from 80 to 32,000 puts the
  body in empty cells; creature safe-distance tests pass unchanged.
- A streamed save with `terrainVersion` 4 is refused with the existing error.
- Cave Run goldens, fingerprints, saves and behaviour are unchanged.
- A showcase shows a walk-only descent past at least three ledges with health
  unchanged; the rendered MP4 is opened and described. `streamed-fall-death`
  still ends in a fall death by a deliberate off-route or dug fall, or is
  replaced with a stated reason; `streamed-died` still reaches the death screen.
- The streaming benchmark stays within its budgets.
