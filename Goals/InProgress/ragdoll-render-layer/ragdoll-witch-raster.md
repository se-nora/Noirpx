---
id: ragdoll-witch-raster
title: Rasterise the witch from posed joints into a sub-pixel buffer
status: inprogress
priority: 9
complexity: 6
track: noita
depends: [witch-rig]
blocked-by: []
areas: [rendering]
runner: claude
group: ragdoll-render-layer
---

## Why

PLAN.md pillar 6 (readable, atmospheric presentation): the witch is designed at 4 sub-pixels per cell (about
36 sub-pixels tall standing). This goal produces her picture from the joints; `ragdoll-witch-cutover` puts it on
screen.

## Scope

- One new GamePresentation file plus tests, pure and unwired.
- Input: posed joints (Q8) under `witch-rig`'s stable joint names, facing, hat worn, wand held. A drawable point
  the rig does not carry is derived inside the rasteriser.
- Output: a caller-owned 64x64 RGBA sub-pixel buffer (64 so that a lying body fits) and its origin, which is a
  whole cell. Alpha distinguishes empty, lit and glow.
- Shapes: capsules, circles and polygons, three-tone cel shading with one fixed light direction, a 1 px outline.
- Palette (RGB): o 12,9,17; c0 20,14,30; c1 36,27,52; c2 56,42,80; c3 84,64,114; c4 118,92,150;
  s0 138,98,92; s1 196,150,130; s2 228,186,160; h0 24,18,26; h1 44,32,44; h2 74,54,62; l0 34,27,30;
  l1 66,52,48; l2 102,82,70; w0 92,60,38; w1 138,98,62; w2 176,134,88; g0 80,170,210; g1 160,232,255;
  g2 240,252,255; f0 50,120,66; f1 104,196,98; b1 196,160,70.
- Ramps (dark, mid, light): cloth c1 c2 c3; hat c0 c1 c2; far arm c0 c1 c1; skin s0 s1 s2; far skin s0 s0 s1;
  hair h0 h1 h2; leather (boots) l0 l1 l2; far boot l0 l0 l1; wood (wand) w0 w1 w2; green accent f0 f0 f1.
  `o` is the outline; `g0`, `g1`, `g2` are the only glow colours.
- The look follows the prototype `/Users/nora/ComfyUI/sprites/witch/pixel/w36.py`. It is outside the repo and is
  optional reference; build from this file if it cannot be read.
- Non-goals: wiring into any renderer or capture, light, blending with the world, Metal.

## Acceptance

- Pinned pixels for the reference pose: both facings, without the hat, without the wand.
- The same joints give identical bytes, including at negative coordinates.
- Moving every joint by one whole cell changes only the origin.
- Every non-empty pixel is a listed palette colour; only `g0`, `g1`, `g2` carry the glow mark.
- Joints outside the buffer clip without a trap.
- No allocation after setup; the median Release time of one rasterisation is recorded in `## Result`.
- A sheet of the reference pose, a lying pose and hand-set running, rising and falling joint fixtures, in both
  facings, at 1x and enlarged, over a lit and a dark cave colour, is part of the QA evidence; hat, face, body,
  legs and wand are each distinguishable.
- Showcase scenario: exempt, nothing is drawn in game.

## Result

`WitchRasterizer` (GamePresentation) turns the witch's posed joints into a 64x64 RGBA sub-pixel picture and a
whole-cell origin, with integer arithmetic only and no allocation per call. Nothing in the game calls it yet; the
input and output contract is in `docs/interfaces/ragdoll.md`, "Witch picture". Four full-buffer pictures are
pinned (right, left, no hat, no wand).

Timing: median 13.7 us, p95 13.8 us per call on the reference pose (2001 calls, Release, this Mac, shared use;
limit 100 us), from
`NOIRPX_BENCHMARK=1 swift test -c release --scratch-path .build --filter WitchRasterizerEvidenceTests/testRasterizeTiming`.

The picture sheets (every pose, both facings, 1x and 4x, lit and dark) are written by
`NOIRPX_WITCH_RASTER_SHEET="$PWD/.goal/witch-raster" python3 scripts/run-unit-tests.py -c release --filter WitchRasterizerEvidenceTests --scratch-path .build`.

What reads poorly:

- At 1x the eyes, nose, mouth, strap and wand stick are lost and the legs run together; the glow and the green
  flask stand out most.
- On the dark background the outline disappears, the far boot and back hair nearly do, and the hat and robe are
  low in contrast.
- The wand shaft is very short, so the wand reads mostly as its glow; in the rising pose the glow covers the front
  of the face.
- Standing, the legs read as nearly one leg even at 4x; mainly the boots show that there are two.
- The near arm has no edge against the torso, the lying boots look like upright bars, and the falling pose is close
  to the running one.
- Lying, the outline reaches 2 sub-pixels (half a cell) into the floor; the cutover has to lift the figure or
  accept the overlap.

Not verified: how she looks in game against terrain and light (nothing draws her until
`ragdoll-witch-cutover`), iPhone timing, and the project owner's judgement of the look. No showcase scenario:
nothing changes in the game.
