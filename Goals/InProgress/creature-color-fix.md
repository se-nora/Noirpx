---
id: creature-color-fix
title: Creature palette colours draw as intended (no red/blue swap, no grey species)
status: inprogress
priority: 9
complexity: 3
track: noita
depends: [biome-creature-rosters, overlay-color-channel-order]
blocked-by: []
areas: [rendering, creature-rendering]
---

## Why

Creatures draw in the wrong colours. The project owner asked for the fix:
"fix the creature colors, but don't fix it by how color is created, red/blue
was swapped and this was apparently fixed". That answers decision G3 of
`emissive-self-light-readability` with "fix all creature colours".

The cause is in the palette table, not in the shared colour packing.
`FixturePixels.creatureColorsByPaletteKey`
(`Sources/GamePresentation/FixturePixels.swift`) holds literals written as
0xAARRGGBB, while the project convention is 0xAABBGGRR (byte 0 is red; set by
`overlay-color-channel-order`). The raster paths that store the value
little-endian therefore show red and blue swapped: emberwing, written as
orange `0xffff7700`, draws blue (0,119,255) while its light is orange.
`CreatureSpriteAtlas.generateAtlas` and `FixturePixels.lighter(color:)` shift
the value as ARGB, so the paths disagree with each other, and
`RenderGraphTests` pins the swapped crawler bytes.

Thirteen of the 21 species in `CreatureSpecies.swift` have no table entry and
draw the grey default `0xff888888`, so they cannot be told apart (PLAN.md
pillar 6, readable presentation).

## Scope

- `creatureColorsByPaletteKey`: every literal in 0xAABBGGRR. Intended RGB of
  the eight existing entries: crawler (85,102,119), basher (136,68,17),
  scuttler (204,136,34), bounder (119,68,170), skitter (221,68,51), emberwing
  (255,119,0), slimeskimmer (0,204,102), crystalstalker (68,170,136).
- An entry for each of the other 13 palette keys (spitling, chargeshade,
  burstback, turretmoth, healmender, cowardmite, suicidegrub, smallWorm,
  largeWorm, broodmaw, broodmite, splitwing, splitling): original colours,
  pairwise distinct, chosen to read against rock and against lava.
- A species without an entry is a programming error caught by a test, not a
  silent grey: `creatureColor(kind:)` has no fallback colour that a test can
  miss.
- Every reader decodes with the shared accessors (`FixturePixels.loadRGBA` /
  `storeRGBA` and the 0xAABBGGRR channel order): `CreatureSpriteAtlas`,
  `FixturePixels.lighter(color:)`, and the `FixturePixels` and `RenderGraph`
  creature raster paths show the same RGB for one species.
- Assumption taken from the owner's wording: the shared colour packing and the
  material palettes stay untouched; only creature data and creature readers
  change.
- `Tests/GamePresentationTests/RenderGraphTests.swift`: the crawler pin
  follows the intended colour.

Non-goals: creature light colours and intensities
(`RenderFrameBuilder`), sprite shapes, new species
(`creature-roster-breadth` adds its own entries), glow or ambient changes
(`emissive-self-light-readability`).

## Acceptance

- Unit test looping over every `Creature.Kind` / species catalog entry: the
  palette lookup yields an explicit entry, all entries are pairwise distinct
  RGB, and the eight colours above match exactly.
- Unit test: for one species, the pixel drawn by `RenderGraph.composite`, by
  the `FixturePixels` rasterize path, and the base colour of
  `CreatureSpriteAtlas` are the same RGB; for emberwing that RGB is
  (255,119,0) with red in byte 0.
- `lighter(color:)` of emberwing brightens to (255,159,40): red stays the
  strongest channel.
- Showcase: a new scenario `creature-palette-lineup` in
  `Sources/SandboxScenarios/Scenarios/` (one line in `SandboxCatalog.all`)
  places an emberwing and at least five other species, including two that
  drew grey, on a lit floor; its test asserts the emberwing pixel is orange
  and the species are distinguishable within the time box. Render with
  `.build/release/CaptureComparison --scenario creature-palette-lineup --out .goal/showcase/creature-palette-lineup.mp4`
  and put the absolute MP4 path in the QA evidence. The existing
  `creatures-lava-trench` scenario test still passes.
- `scripts/checks.sh --full` passes; the macOS app builds and launches.

## Result

Written at delivery.
