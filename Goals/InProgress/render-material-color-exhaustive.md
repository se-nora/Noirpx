---
id: render-material-color-exhaustive
title: Cover every material in one shared per-cell color function
status: inprogress
priority: 12
track: infra
depends: []
blocked-by: []
areas: [rendering, renderer]
complexity: 3
---

## Why

`FixturePixels.isShimmerMaterial` and `palettePointers` have 16 entries, but
`sanctuaryWall` is material 16 and `crystal` is 17. `rasterize`,
`rasterizeFromRenderFrame`, `rasterizeChunk` and the renderer's shimmer scan
index those tables, so a chunk containing either material traps. Found by reading
the code; not observed in the app. The app does not currently call
`GameModel.nextLevel()`, so a player appears unable to reach the sanctuary: the
crash is latent until that is wired. Colour logic is also spread over several
copies, which blocks the parity tests of `renderer-atlas-effective-incremental`.

## Scope

- One exhaustive per-cell color function in `Sources/GamePresentation/`
  (material, burning state, tick), with an exhaustive switch so a new material
  fails to compile until it has a color.
- `FixturePixels`, `MaterialPassCPU` and `MaterialAtlas.sampleMaterial` use it.
  Any table that stays indexed by `rawValue` is built from `Material.allCases`.
- `sanctuaryWall` uses the solid palette and `crystal` the gold palette, which
  is what the render-graph screen path draws today.

Non-goals: color changes for materials 0-15, new art for crystal, changes to the
renderer's frame flow or atlas, `SimulationCore`, wiring the level transition.

## Acceptance

- A default-tier test covers every `Material.allCases` value, including empty,
  burning and cold pitch and oil, both shimmer phases, and chunk positions (0,0)
  and (-1,0): `rasterizeChunk`, `rasterize` and `MaterialPassCPU` agree byte for
  byte. On the code before this goal the test traps for materials 16 and 17.
- Colors of materials 0-15 are pinned to literal expected values captured before
  the change, so all paths cannot drift together.
- A headless test rasterizes every chunk of a world built by
  `SanctuaryWorldGenerator` without trapping.
- A test asserts that each material's `rawValue` equals its index in
  `Material.allCases`.
- Existing `ParityTest`, `FixturePixelsChunkTests`, `RenderGraphTests` and
  `MaterialAtlasTests` pass unmodified.
- `scripts/checks.sh <worktree> --quick` and `--full` pass, and a macOS Release
  build launches and renders the cave (screenshot).

## Result

Written at delivery.
