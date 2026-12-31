---
id: streamed-biome-ambient-light
title: Biome ambient light and colour in streamed runs
status: todo
priority: 40
complexity: 6
epic: world
depends: [world-biome-transitions, streamed-pocket-readability-spike]
blocked-by: []
areas: [rendering, renderer, app-host]
runner: claude
group: world-biome-variety
refinement-costs: 7.14
refinement-costs-architect: 2.04
refinement-costs-manager: 4.60
refinement-costs-po: 0.50
---

## Why

As the witch descends a streamed run, the darkness itself changes colour:
violet in the Fungal Hollow, ember orange in the Ember Shafts, cold blue in the
flooded and frozen depths, shifting gradually across each boundary. PLAN.md
pillar 4 (distinct biomes on a vertical descent) and pillar 6 (readable,
atmospheric presentation) ask for this. The eight biomes declare an ambient
colour and light level (`BiomeRegistryEntry.swift`, `CaveBiomeRoster.swift`),
but neither reaches the screen: every frame uses one grey level
(`RenderLightSource.defaultAmbientLevel`, 0.15).

## Scope

One goal; the parts below only make sense together.

- **World read.** A public, read-only accessor on `StreamedWorldGenerator` for
  the two bands and the blend weight at a column and depth. Do not copy the
  boundary formula outside the world code.
- **Mapping.** New `Sources/GamePresentation/BiomeAmbient.swift`:
  `ambient = base * (0.5 + ambientLight) * mix(white, color / Y(color), s)`,
  with `Y = 0.2126 R + 0.7152 G + 0.0722 B`. The colour supplies hue only;
  `ambientLight` scales the level around 0.5 as neutral. `base` is the global
  ambient level shipping at implementation time, never a second hard-coded
  0.15. `s` is the one hue-strength constant, default 1; no channel may go
  below 0 (at these registry values Ember limits `s` to about 1.45).
- **Granularity.** One RGB value per frame: the band blend at the camera
  focus's column and depth on that tick (the character, not the shaken or
  eased camera), mixed by the weight across the 128-row zone. The blend is
  integer or fixed-point; conversion to float happens last.
- **Carrying colour.** The ambient type goes from one float to RGB through
  `RenderFrame`, `RenderFrameBuilder`, `FixturePixels`, `WitchLayer`,
  `RenderGraph`, `LightingShaderSource`, both ambient sites and the shader in
  `AppleHost/MetalRenderer.swift`, the streamed site of
  `AppleHost/SnapshotPublisher.swift`, and `Sources/CaptureComparison`
  (`ScenarioRender`, `LitScene`, `main`), where streamed scenarios with game
  ambient read the frame's value. HUD, title and loading keep neutral ambient.
- **Docs.** PLAN.md "Lighting model" (including the "at least 65 %" self-light
  sentence and the list of things not blended across boundaries) and
  `docs/interfaces/host-and-input.md` where they describe a grey ambient.
- **Composes with** `surface-daylight`, `light-tint-perceptibility` and
  `world-background-biome-blend`: if a tinted water ambient has landed, it
  multiplies the biome value per cell.
- **Non-goals:** per-texel ambient or a new texture, background pattern tint
  (`world-background-biome-blend`), changing the global brightness, editing
  registry colours, Cave Run lighting, the light map, water glint, and
  simulation, saves or replays.

Predicted from the registry values, not measured: Coal Works is grey in the
registry and will look like today's; Mossy Surface and Collapsed Mine will be
subtle; Ember Shafts is the strongest.

## Acceptance

- [ ] In a streamed run, unlit terrain takes the hue of the band blend at the
  camera focus, and the cave stays dark: a test over all eight biomes shows
  ambient luma equal to `base * (0.5 + ambientLight)` (0.128 to 0.195 at base
  0.15) with no channel below 0.
- [ ] The colour changes gradually, with no jump or flicker: a test over all
  seven boundaries at several columns shows the value is the band's own
  outside the zone, monotonic per channel across it, and continuous at both
  edges and between neighbouring columns.
- [ ] A player can tell the hued biomes from today's grey: a test composites a
  Stone patch, ambient only and half-lit, for all eight biomes and pins the
  CIE76 delta E against grey ambient. Fungal Hollow, Flooded Galleries, Frozen
  Vault, Ember Shafts and Crystal Lab reach at least 2.3 ambient only, raising
  `s` (not brightness) if needed; a biome still short at the channel limit is
  named in `## Result` with its figure.
- [ ] `## Result` lists before and after stills of all eight biomes at seed 1
  and default zoom, with what each shows, including any that look unchanged,
  and names the two constants to adjust (hue strength, level scaling).
- [ ] A new streamed showcase scenario with game ambient crosses the Fungal
  Hollow to Ember Shafts boundary (depth about 24640 to 25024) within its time
  box; a test shows the hue change happens, its fingerprint is recorded, and
  the MP4 path is in the QA evidence.
- [ ] A Release visual check, muted, shows the biome hue on both sides of a
  boundary, reached headlessly (`goto streamed-run --streamed-run
  corridor:<depth>` and `until depth=N`; a run started there can die of the
  fall, so check the chosen start).
- [ ] Cave Run, fixture and `.bright` scenario output stays byte-identical;
  simulation digests are unchanged; title, loading and HUD pixels are
  unchanged.
- [ ] CPU and Metal agree with a coloured ambient within the existing parity
  tolerance (the shared-function probe at 1/255 and a hosted streamed frame
  against the CPU composite).
- [ ] The renderer-proxy benchmark does not regress beyond its spread
  (`## Result` says so if the proxy does not run the composite).
- [ ] `swift test --parallel -c release` passes; tests added.

## Result
