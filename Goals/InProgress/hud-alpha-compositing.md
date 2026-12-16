---
id: hud-alpha-compositing
title: Translucent HUD fills blend over the world instead of drawing opaque
status: inprogress
priority: 11
complexity: 5
track: feature
depends: []
blocked-by: []
areas: [renderer, ui, hud]
runner: claude
---

## Why

HUD fills that ask for alpha below 255 draw opaque in the app. The HUD is
rasterized onto a transparent canvas (`DisplayListRaster.overlay`) and blended
over the world by HUD alpha (`mix(base, hud.rgb, hud.a)` in the Metal fragment
shader, `HeadlessHUD.composite` on the CPU). `drawFillRect` and `drawPixel` in
`Sources/GamePresentation/DisplayListRaster.swift` write alpha 255 for every
pixel they touch and add the source colour to the destination without
weighting it by the source alpha. So the pause backdrop (`HUDLayout.swift`,
black at alpha 160) is solid black instead of dimming the game, and every
other translucent fill is affected the same way: panels at alpha 220, 160 and
140 in `HUDLayout.swift`, the slot dialogs, wand edit and crafting panels,
`InGameComponents.swift`, the loading screen, the world map overlay.
`docs/interfaces/hud.md` documents the defect as the reason the sandbox
playback panel is opaque.

A pause menu that blacks out the run hides the state the player paused to
look at (PLAN.md pillar 6, readable presentation).

## Scope

- `DisplayListRaster`: fills, round rects, strokes, text and swatch pixels
  composite with straight (non-premultiplied) source-over on the RGBA canvas:
  `outA = a + dstA * (255 - a) / 255`, colour weighted by the two alphas and
  divided by `outA`. Straight alpha is what the shader's `mix` and
  `HeadlessHUD.composite` expect, so neither of them changes.
  - On the transparent canvas a single translucent fill keeps its colour and
    its alpha.
  - On an opaque destination the result is the usual
    `(src * a + dst * (255 - a)) / 255` and stays opaque, with the rounding
    `HeadlessHUD.composite` uses.
- Paths that present the raster as an opaque base image keep doing so
  explicitly: `MetalRenderer.drawLoadingScreen` and `drawHUDOnly`, and the
  loading entry in `Sources/HUDRender/UICatalog.swift`. They composite the
  list over opaque black (`DisplayListRaster.rasterize` or equivalent), so a
  translucent loading panel never shows undefined texture content.
- Review every colour with alpha below 255 in `Sources/GamePresentation`
  (grep `rgba(` with a fourth component under 255, plus `panelBg` and
  `pillBg` in `DisplayList.swift`): each one either blends as its author
  intended or is set to alpha 255 because legibility needs an opaque panel.
  The sandbox playback panel stays opaque (its colours are alpha 255).
- `docs/interfaces/hud.md`: the Raster paragraph and the sandbox playback
  panel paragraph describe the blending raster.
- `UICatalog` gains no entry (no new screen or state); its pictures change
  where translucent fills overlap other HUD items.

Non-goals: HUD layout, new components, the shader, lighting of the HUD (it
stays unlit), premultiplied textures.

## Acceptance

- Unit tests (`Tests/GamePresentationTests`), named for intent:
  - a black alpha-160 fill on the transparent canvas yields (0,0,0,160);
  - the same fill over an opaque (200,100,50,255) destination yields the
    exact source-over bytes with alpha 255;
  - two stacked translucent fills yield the straight-alpha result of the
    formula above;
  - an alpha-255 fill and text glyphs are byte-identical to today;
  - `HeadlessHUD.composite` of the pause overlay state over a uniform bright
    frame leaves backdrop pixels strictly between black and the frame colour
    (dimmed, not black), and panel text pixels unchanged.
- Loading screen: the raster presented by `drawLoadingScreen` has alpha 255
  everywhere (unit test on the function that builds its pixels).
- `HUDRender --catalog <dir>` pictures before and after are attached in the QA
  evidence; every changed picture is explained by a translucent fill.
- Runtime evidence on both entry paths: a Release headless capture
  (`CaptureComparison` or `HUDRender`) and a screenshot of the launched macOS
  app, both of the pause overlay over a bright scene (lava), show the world
  dimmed behind the backdrop.
- Showcase: no sandbox scenario fits, because playback draws only the opaque
  playback panel and cannot open the pause overlay; `## Result` says so and
  the UI catalog pictures are the visual evidence.
- `scripts/checks.sh --full` passes.

## Result

Translucent HUD fills now blend over what is beneath them instead of turning
opaque. `DisplayListRaster` blends every primitive exactly once per pixel with
straight-alpha source-over (integer math, alpha 0 is a no-op) inside the
effective clip; round rects and strokes are drawn as spans, so no pixel is hit
twice. Two geometry changes are intended: the corner radius is clamped to half
the shorter side, and a negative origin is now intersected with the canvas
instead of shifting the shape. Degenerate outlines and rects changed too, for
opaque colours as well: an outline or round rect of zero width or height now
draws nothing, and an outline whose line is wider than the rect no longer
spills outside it. The loading screen
(`LoadingScreen.pixels`) and the HUD-only path rasterize over opaque black, and
`GameModel.showsRunWorld` sends title, sandbox list and settings opened from
them to the HUD-only path, so a quit run's stale frame never shows through a
translucent menu. The pause scrim over a lava frame now dims the lava to
(95,25,19) instead of hiding it.

Alpha review (every colour below alpha 255; all blend, none was made opaque;
scrims and panels are meant to dim, text stays opaque):

| Colour | Alpha | Purpose |
|---|---|---|
| HUDLayout settings, pause, death scrims | 160, 160, 140 | dim the run behind a menu |
| HUDLayout settings, pause, death panels | 220 | panel over the scrim |
| SlotConfirmDialog scrim, panel | 160, 220 | dialog over the slot picker |
| WandEditLayout panel; empty slot (100,100,100,80) | 220; 80 | slot blends once over the slot background |
| CraftingLayout panel | 220 | panel |
| WorldMapOverlay, StreamedWorldMapOverlay backdrops | 245 | near-opaque map backdrop |
| StreamedWorldMapOverlay, WorldMapOverlay legend boxes | 190, 200 | legend over the map |
| LoadingScreen backdrop, panel | 242, 128 | over black: (5,5,9) instead of (5,5,10); panel unchanged |
| InGameComponents hover pill, wand cell | 180 | |
| InGameComponents dash (120,120,120,180), cooldown (255,140,0,200) | 180, 200 | bars |
| InGameComponents touch buttons, HUDPanelStyle.background | 190 | |
| InGameComponents erase swatch (255,255,255,60) | 60 | faint grey over the 190 panel |
| DisplayList `material(.empty)` (0,0,0,0) | 0 | draws nothing |
| DisplayList `panelBg` 191, `pillBg` 179 | | no consumers: deleted |
| ScenarioRender caption | 160 | blends over the scenario frame (+-1 rounding) |

The selected-row highlight stays opaque on purpose (comment rewritten), and the
sandbox playback panel is opaque black so its text reads over any scenario.

Raster timing, median ms on the 895x511 canvas, Release
(`NOIRPX_BENCHMARK=1`, `HUDOverLavaEvidenceTests/testHUDRasterTiming`):
pause (64 items) 0.944 -> 0.402, world map (2101 items) 1.142 -> 0.289,
streamed map (81 items) 0.746 -> 0.169.

UI catalog (`HUDRender --catalog`), 22 of 36 pictures changed, each from a
translucent colour:
- the dash bar (120,120,120,180) over empty canvas 120 -> 85 (132 px):
  crafting, debug-panel, exit-readout, playing-hud, sanctuary-panel,
  streamed-hud, streamed-sanctuary-hud, touch-controls;
- the same dash under the 160 scrim plus +-1 on the bars: pause,
  pause-status-error (max delta 12), slot-picker-save; overwrite-dialog under
  its 160 scrim (max delta 4);
- erase swatch now faint grey, 255 -> 60 (168 px): material-picker,
  material-picker-explosion;
- empty wand slot now one blend over the slot background, 127 -> 59 (2664
  px): wand-edit;
- backdrop rounding, max delta 1: loading, loading-error, world-map,
  streamed-map, streamed-map-local, delete-dialog, death-summary.

The other 14 are byte-identical. Scenario fingerprints did not move.
Evidence (worktree `.goal/`): `catalog-before/`, `catalog-after/`,
`lava-before/` (pause over lava all black), `lava-after/`
(`pause-over-lava.png`, `map-over-lava.png`).

No showcase scenario: this is a raster and HUD compositing fix with no
simulation, material or scenario behaviour, and sandbox playback cannot open
the pause overlay; the catalog pictures and the HUD-over-lava PNGs are the
visual evidence.

Release macOS app captures (`scripts/noirpx-headless`, muted, worktree
`build/launch/`): title, HUD over painted lava, pause over lava (lava dimmed,
panel text crisp), settings from pause (run dimmed, then the run resumes),
death screen, map overlay, title after Quit to Menu (nothing of the ended run)
and settings from that title (panel over black, no run visible).

The real-lava evidence is these Release app captures; the `.goal/lava-*` PNGs
are the HUD composited on a flat lava-coloured frame by a Release-built,
env-gated test (`HUDOverLavaEvidenceTests`), not by `CaptureComparison` or
`HUDRender`, which cannot composite over a frame. In the captures the HUD
pills barely overlap lava, so their legibility over bright lava is not shown in
the app. One hosted test, `testStreamedRunSteadyStatePublication`, now starts
its run the way the app does (the title-screen rule would otherwise draw no
world for it); its assertions were added to, not weakened.

Not verified: physical iPhone and iOS visuals; a death caused by walking into
lava (the death screen was reached with `goto died`).
