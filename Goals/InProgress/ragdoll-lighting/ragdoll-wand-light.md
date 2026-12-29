---
id: ragdoll-wand-light
title: The wand tip glows
status: inprogress
priority: 9
complexity: 4
track: noita
depends: [ragdoll-render-layer]
blocked-by: []
areas: [rendering, renderer]
runner: claude
group: ragdoll-lighting
---

## Why

PLAN.md pillar 6 (readable, atmospheric presentation): the held wand becomes a visible light that moves with the
witch's arm.

## Scope

- One `.player` light at the wand tip while the wand is held, with its own id, distinct from every other source.
  Colour, radius and intensity are named constants. Default: colour (0.2, 0.55, 1.0), intensity 0.4, radius 8
  (the falloff reaches zero at 16). The pass may match the hue to the sprite's tip if the contrast criterion
  below still holds.
- The position is the whole cell that holds the wand tip as the render layer draws it: one function, the same
  blended joints and the same interpolation alpha for sprite and light. Metal, the CPU light map and the capture
  tool (`Sources/CaptureComparison`) use the same value. Both light collectors (`RenderFrameBuilder` and the
  fixture one in `LightingPass`) stay equal.
- If another goal has already added blended light positions
  (`projectile-origin-and-light-interpolation`), use that path, not a second one.
- A per-scenario ambient setting for showcase videos (reuse it if it exists): they render at 0.5, where the
  player light already clips to full and hides the glow. This scenario uses the game's ambient; existing
  scenarios keep theirs.
- Non-goals: moving the cast origin, changing the player light, sub-cell light positions, body shadows.

## Acceptance

- At alpha 0, 0.5 and 1 the light's cell is the cell of the drawn tip.
- With the wand held there is exactly one more packed light than today; with the wand not held the packed lights
  and the light map are byte-identical to today.
- A teleport, new run or level change never puts the light between the old and new positions.
- Emitter merging never takes the light: if `emissive-light-merging` has merged, a test shows it unchanged beside
  emitters of the same colour.
- With the tip in a wall cell, off screen and at negative coordinates, CPU and Metal agree within 2/255.
- `sessionDigest`, `stateDigest`, save bytes, projectiles and cast origins are unchanged.
- At the game's ambient, with the player light on, a lit air cell near the tip has a blue minus red light factor
  (`clamp(ambient + light, 0, 1)`) of at least 0.12; without the wand light it is 0.
- Showcase scenario: the witch walks through a dark cave, turns, and the glow slides along the walls; a
  test confirms the advertised effect within the time box, and the rendered MP4 path is part of the QA evidence.
  The QA report describes the glow from the opened frames; if the numbers pass but it cannot be seen, it says so.

## Result

The held wand now has a blue light at its drawn tip (colour 0.2/0.55/1.0, intensity 0.4, radius 8). It is render-only
(`Sources/GamePresentation/WandLight.swift`); the simulation is unchanged. New showcase scenario
`wand-light-dark-cave` (110 ticks, at the game's ambient), MP4 at
`/Users/nora/Noirpx-worktrees/ragdoll-wand-light/.goal/showcase/wand-light-dark-cave.mp4`.

The wand glow is subtle. In the dark-cave showcase it is a soft blue band on the floor and ceiling that follows the
witch and changes side when she turns. In the running game it is a faint teal-green halo around her, clearest in open
cave air and barely visible in the streamed run; on green cave backgrounds it does not look blue. The contrast figure
passes (0.17 against 0.12), but at normal zoom a player may not notice the light. No capture from before the change
was made for comparison. `wand-glow-readability-spike` offers the choice of a stronger glow.

Expected values that moved, because frames built without a given witch now carry the idle witch's wand light:

- lava light count 2_897 to 2_898 (`LightingMetalTests`, `LightTileListsTests`); cave light count 17 to 18
- golden light-map digests: cave `8977212b…96c2bd` to `26a74fe6…d6f0b8`, lava `056c8dc4…8a65ee` to `4d5eee21…2dd368`

Measurements that changed: the water-glint showcase test now measures under the player light alone (nothing asserts
the glint under the wand light); the player-light tests in `CapturePipelineLightingTests` and
`EmissiveClassificationTests` pass a witch with the wand put away; the water tint perceptibility measurements now
include the wand light. The emitter-merging criterion does not apply (only the spike has merged). A drawn witch that
holds no wand gets no wand light. A collapsing or dead witch keeps her wand, so the light stays on its drawn tip.

Unverified: no run test covers the Metal host's call that picks the drawn lights; light motion in the live app,
including new run and level change; the light during the death collapse (read from the code only); the glow on a side
wall; water glint compared with the earlier build; iPhone look and performance. The game captures were taken from a
Release build before the later rebases onto main.
