---
id: overlay-color-channel-order
title: Draw projectiles, debris, and blast flashes in their material's colour and fade the flash
status: inprogress
priority: 13
complexity: 4
track: noita
depends: [render-material-color-exhaustive]
blocked-by: []
areas: [rendering, renderer]
runner: claude
---

## Why

Fire and its effects must read as fire (PLAN.md pillar 6).
`FixturePixels.materialColor` mixes two byte orders: sand, water, and fire are
written `0xAARRGGBB`, most others `0xAABBGGRR` like the cell palettes. Consumers
also decode it two ways (`ParticlePass` and the debris emitter colour in
`RenderFrameBuilder` read ARGB; `ProjectilePass`, the `FixturePixels` overlays,
and the flash in `RenderGraph` and `MetalRenderer` read ABGR). So the fire blast
flash draws blue (60,76,231), water projectiles draw orange, and app debris of
lava draws blue. The flash also never fades: it computes an alpha by age but
does not apply it to the flash colour. Found by reading the code; not observed
in the app.

## Scope

- `FixturePixels.materialColor` uses one documented byte order, the cell
  palettes' (`0xAABBGGRR`), and every consumer decodes it that way.
- One shared flash blend, source-over with alpha by age, used by both
  `FixturePixels` paths, `RenderGraph`, and `AppleHost/MetalRenderer.swift`.
- Assumption: crystal's overlay colour is violet (153,102,255).

Non-goals: cell palettes, creature colours (an open question in
`emissive-self-light-readability`), HUD swatches, lighting the flash, flash
lifetime or shockwave shape, new art.

## Acceptance

- A default-tier test pins the displayed RGB of the overlay colour for every
  `Material.allCases` value, including fire (231,76,60), water (52,152,219),
  sand (244,208,63), lava (255,68,51), blood (136,34,51), gold (255,204,51),
  ice (170,221,238), oil (155,140,67), magic liquid (153,51,204), and crystal
  (153,102,255). Expected values are literals, not calls to `materialColor`.
- For fire, water, sand, lava, blood, and gold, a test gets the same RGB from
  `ProjectilePass`, `ParticlePass` debris, the `rasterize` and
  `rasterizeFromRenderFrame` overlays, and the debris emitter colour in
  `RenderFrameBuilder`.
- On a single-cell fixture over black, before lighting, the flash is
  (231,76,60) at age 0 and (115,37,29) within 1 at age 6, and gets strictly
  weaker with each tick. At age 12 or more the output is byte-identical to the
  same frame without a flash.
- `MetalRenderer`, `RenderGraph`, and `FixturePixels` call the shared blend; a
  grep finds no other per-channel flash arithmetic.
- Cell rendering is unchanged: the tests added by
  `render-material-color-exhaustive` pass unmodified.
- The existing assertion "The blast flash is lit" passes unmodified. Every
  other edited test is listed with the wrong byte order or missing fade it
  encoded.
- `scripts/checks.sh <worktree> --quick` and `--full` pass, and the macOS
  Release build launches.
- A headless PNG of an explosion fixture shows a red-orange flash. The report
  says whether it was also seen in the app.

## Result

Overlay colours now use one byte order, 0xAABBGGRR, the same as the cell
palettes (documented on FixturePixels.materialColor and in
docs/interfaces/debris-particles.md). Every consumer decodes it through the
shared FixturePixels accessors: ProjectilePass, ParticlePass, both
FixturePixels rasterize paths, and the RenderFrameBuilder debris and explosion
emitters. Only four literals were byte-swapped: sand, water, fire, and crystal
(violet 153,102,255). The blast flash is now one age-faded source-over blend,
FixturePixels.blendBlastFlash, called by FixturePixels, RenderGraph, and
MetalRenderer. It fades from (231,76,60) at age 0 to nothing at age 12; before
this the flash drew blue and never faded. New OverlayColorTests pin all 18
overlay colours with literals, check that the consumers agree, and pin the
per-age fade table. New showcase `explosion-flash`: one ignition, burst pinned
at tick 9, fade finished inside durationTicks 21 (8-tick lead-in, labelled).

Evidence: focused tests 102/0; checks.sh --quick exit 0 (2042 passed, 36
skipped; swift-testing 31 passed); macOS Debug and Release builds succeeded;
MetalRendererTests 7/7; the Release app launched headless to the title screen;
a headless capture of the running Release app (Metal path, explosion-flash
scenario, tick 16 = flash age 7) shows a faint red-orange tint and ring, no
blue.

Deviations and limits:
- ProjectilePass cannot draw sand: no blueprint has sand as its main material.
  The test pins that absence instead of a colour.
- HUD swatches (DisplayList.materialPalette) still differ from the overlay
  colours (non-goal); only their incorrect comment was fixed.
- The steam overlay (255,232,232) is faint pink because that is its cell
  palette colour.
- Ring pixels covered by more than one flash cell are blended once per cell
  (pre-existing). "Strictly weaker each tick" is pinned for a single-cell
  fixture only.

Unverified: checks.sh --full in this pass (run by the merge gate); the fix was
not shown failing on main first (the sandbox blocked that run; main's own test
pinned the flash as blue [61,77,233,255]); the Metal flash path has no pixel
test (it calls the same shared function as the pinned CPU path); the flash was
seen in the app by eye only, in one headless capture at age 7, mixed with fire
and debris, no RGB sample; no earlier-age app capture;
showcase MP4 frames not inspected; no iPhone check; frame rate not measured.

Edited pre-existing tests:
- GamePresentationTests.testBlastFlashOverlayRendersFlashCells:
  [61,77,233,255] -> [212,71,57,255]. The old value encoded the fire colour
  written as ARGB but read as ABGR (blue), blended additively with no fade.
- RenderGraphTests.testActiveBlastFlash: comments, assertion messages, and
  local variable names only (byte 0 = R); assertion values unchanged.
