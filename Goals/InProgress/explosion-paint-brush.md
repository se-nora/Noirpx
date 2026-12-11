---
id: explosion-paint-brush
title: Draw explosions with the paint tool, sized by the brush radius
status: inprogress
priority: 3
complexity: 6
track: noita
depends: []
blocked-by: []
areas: [sim-rules, app-host, hud]
runner: claude
---

## Why

Nora wants to draw explosions with the material paint tool: the radius setting
sizes the blast, and the radius cap is lifted so blasts (and strokes) can be big.

## Scope

- Add an Explosion entry to the paint tool's selection, on macOS and iOS, next
  to the materials and visible in the HUD. It is a brush action, not a new
  `Material`.
- Painting with it sets off an explosion at the cursor whose radius is the brush
  radius. Power scales with radius where needed so a bigger blast is visibly
  bigger in rock too, not only a wider flash.
- Holding or dragging draws a trail: a click gives one blast, and the next one
  fires only after the cursor has moved about a radius or a short repeat
  interval has passed. No blast per tick at one spot.
- The explosion goes through the simulation command path and
  `applyExplosion`, deterministic and replayable. It hurts the player and
  creatures like any other explosion.
- Lift the brush cap of 10 (`GameModel.setBrushRadius`,
  `HeldInput.setBrushRadius`) for materials and explosions alike. Replace it
  with one named upper bound of 128 cells. Make large radii quick to reach
  (larger steps at larger sizes, or key repeat).
- Large blasts must not be cut off: `maxBlastCellsPerTick` is 512
  (`ExplosionConstants.swift`), less than the disk of a radius 13 blast. Raise,
  scale or spread the budget, keeping chain reactions bounded; check the debris
  limit with it.
- Large material strokes enqueue one entry per cell. Make that cheap enough at
  the new bound.
- Out of scope: retuning bomb and spell explosions
  (`explosion-power-tuning`), camera shake (`explosion-camera-shake`).

## Acceptance

- Core tests: blast radius equals brush radius at 1, 10, 32 and 128; the
  destroyed area grows with radius; no truncation at 128; same inputs give the
  same cells.
- A test: holding still gives blasts only at the repeat interval; dragging
  spaces them.
- A test: the radius goes past 10 and stops at the named bound.
- Existing bomb and explosive-spell results are unchanged.
- Measured Release tick time for one blast and one material stroke at radius 32,
  64 and 128 is in `## Result`; at 32 neither misses the 60 Hz tick budget, and
  any miss above that is stated.
- A showcase scenario draws small and large explosions.

## Result

The paint tool has an Explosion entry that blasts with the brush radius (power
280 + radius, no 512-cell cap, chains keep their caps). A click gives one
blast; holding or dragging gives a spaced trail. The brush cap of 10 is now one
bound of 128 for materials and explosions, with larger steps at larger sizes.
A stroke segment is queued as one item and filled row by row, instead of one
command per cell. Bomb and spell explosions and the existing scenario
fingerprints are unchanged. New scenario: `explosion-brush-craters`.

Painted blasts shake the camera like any other explosion. From the shake rules
(not measured or tested): holding the brush near the player at about radius 17
or more keeps the shake at its maximum.

Behaviour to know about: the damage rule is unchanged, so a painted blast takes
(280 + radius - d) x 30 HP from the player, where d is the Chebyshev distance
to the nearest player cell. In a Cave Run with creatures it kills a full-health
player out to 276 + radius cells (277 at radius 1, 404 at radius 128; one cell
less with the max-health perk) and does damage out to 279 + radius, unless
explosion immunity or damage protection applies. Creatures are hurt only within
4 cells of the centre. Brush strokes and painted blasts are not saved or
replayed, so a replay of a painted session does not reproduce them (`PLAN.md`,
"Brush work is transient input").

Release tick time in ms, median/max of 5
(`NOIRPX_BRUSH_TIMING=1 swift test -c release --filter BrushTimingProbe
--scratch-path .build`; arm64 Mac, load average about 6 to 10; idle tick
1.7 to 2.2):

| Radius | 32 | 64 | 128 |
|---|---|---|---|
| Blast tick | 6.1 / 8.0 | 28.1 / 29.0 (miss) | 143.4 / 160.8 (miss) |
| Worst of the 60 ticks after | 0.7 / 1.1 | 1.5 / 2.4 | 7.1 / 13.1 |
| Material dab tick | 1.0 / 1.0 | 3.5 / 3.8 | 13.8 / 13.9 |
| 32-cell drag, 1 segment | 1.4 / 1.5 | 4.7 / 5.0 | 16.4 / 16.7 (max miss) |
| 4 segments in one tick | 4.9 / 5.0 | 18.2 / 18.8 (miss) | 62.7 / 65.7 (miss) |
| 16 segments in one tick | 24.1 / 24.7 (miss) | 100.6 / 110.5 (miss) | 314.8 / 324.8 (miss) |

At radius 32 one blast and one stroke segment fit the 16.7 ms tick. Many queued
segments in one tick do not; merging queued segments is the likely fix.
Generating a 32-cell segment's rows and queuing it measured 0.01 to 0.02 ms.

Existing tests edited, none for the old limit of 10: `StandardHUDTests` (new
picker entry, header text), `HeadlessStateRouteTests` (streamed routes that
click) and `SandboxPlaybackCoverageTests` (new input kind).

Unverified: iOS long press and two-finger tap, touch ergonomics, any physical
iPhone and its performance, the Explosion brush on screen in a Cave Run, and
timing at the active-chunk limit or including the renderer's snapshot copy. Two
captures taken right after a drag (rock at radius 24, explosion at radius 12)
read about 31 FPS against 58 to 60 before; the cause was not investigated. No
windowed `--muted` launch: the Release app was launched headless
(`scripts/noirpx-headless`) and the runner denied a windowed one. The visual
check, repeated after the rebase onto newer `main`, is recorded UNVERIFIED: the
radius-1 click crater is too small to see in a capture, the Rock drag footprint
could not be measured against the brush width, and the radius of the Explosion
drag (the channel itself shows) was not read back. QA, on the captures from
before the rebase, measured the part of the Rock drag that fills open space as
the expected radius-24 capsule.

Follow-ups added: `explosion-damage-reach`, `brush-stroke-coalescing`,
`brush-radius-preview`. `replay-recorder`'s input snapshot has no
explosion-selected flag; its refinement should add one.
