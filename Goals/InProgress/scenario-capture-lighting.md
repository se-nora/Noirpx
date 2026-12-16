---
id: scenario-capture-lighting
title: Light scenario capture videos with the frame's transient light sources
status: inprogress
priority: 30
complexity: 4
track: noita
depends: []
blocked-by: []
areas: [tooling, capture-tools]
runner: claude
---

## Why

`ScenarioRender.lit` lights showcase MP4s with
`FixturePixels.lightMap(snapshot:viewport:character:)`, whose sources are the
emissive cells and a player light only (`LightingPass.fixtureLightSources`).
The app builds its lights with `RenderFrameBuilder.make`
(`Sources/GamePresentation/RenderFrameBuilder.swift`, `computeLightSources`),
which adds the spell and explosion emitters (`.magic`, `.explosion`, fading by
age) and emberwing creatures, and gives the player a `.player` light (radius
110, intensity 0.6). A scenario whose interaction is lit by one of these (a
blast flash, a spell impact, an emberwing) therefore shows a different light
in the MP4 than in the game, which misleads QA on lighting and atmosphere
goals (PLAN.md pillar 6). Debris and blood are not light sources in the app
and stay unlit in the video.

## Scope

- `ScenarioRender.lit` and its streamed counterpart `streamedLitCells`
  (`Sources/CaptureComparison/ScenarioRender.swift`) build the frame's lights
  the way `Tests/SandboxScenariosTests/SandboxShowcaseTests.swift` does for
  `light-through-liquids`: `RenderFrameBuilder.make(...)` for the tick's
  snapshot, then `FixturePixels.lightMapFromRenderFrame(renderFrame:viewport:camera:snapshot:)`
  (the function `AppleHost/MetalRenderer.swift` falls back to), then
  `applyLightMap` as now. No second lighting formula.
- The video ambient level `ScenarioRender.ambientLevel` (0.5) stays, and the
  light map ambient entry stays out of the composite exactly as in the app
  path.
- The app collects emissive cells from the chunks of its own 509-cell viewport
  around the character, the capture from the capture viewport's chunks; that
  difference stays, and the result states it.
- Out of scope: simulation rules, the lighting model, Metal in the capture
  tool, the HUD, the `--ref` capture modes, and
  `Tests/ScenarioFingerprints` (no simulation state changes).
- `showcase-frame-export` and `capture-comparison-ref-mode` edit the same
  tool; the shared `capture-tools` area serializes them.

## Acceptance

- `testRenderAppliesLightingOverScenarioAmbient`
  (`Tests/SandboxScenariosTests/ScenarioCaptureTests.swift`) is updated to the
  new light path, and a new test on `explosion-flash` at a tick inside the
  flash shows the cells within the flash radius of the blast centre lit
  brighter than the fixture-only light map of the same tick, and cells outside
  that radius equal to it.
- A test over the catalog finds the scenarios with no `.magic` or `.explosion`
  emitter and no emberwing in any frame; for one of them (named in the test)
  the frames of the new path are byte-identical to the frames of the fixture
  path, except where the `.player` light type changes the result, which the
  test measures and records (at most 2/255 per channel, or the goal states the
  real figure in `## Result`).
- `swift run -c release CaptureComparison --list-scenarios` lists the same ids
  and `Tests/ScenarioFingerprints` are unchanged (the fingerprint test passes
  without re-recording).
- Render time: the longest scenario by tick count is rendered once with
  `.build/release/CaptureComparison --scenario <id> --out .goal/showcase/<id>.mp4`
  before and after, wall times written in `## Result` with the machine's
  1-minute load; no fixed threshold, a growth above 2x is called out.
- QA evidence names the absolute MP4 path of `explosion-flash`, rendered with
  the new build; `--frames` frames of it once `showcase-frame-export` has
  merged.
- `scripts/checks.sh --full` passes.

## Result

Scenario capture videos are now lit from the game's frame light sources
(`RenderFrameBuilder.make` and `FixturePixels.lightMapFromRenderFrame`):
emissive cells, the fading blast flash, live emberwings and the player light,
over the unchanged capture ambient of 0.5. Cave and streamed captures share the
path (`ScenarioRender.frameLightMap`). Tooling change, so no showcase scenario.

Where this differs from the text above:

- Emissive cells now come from the builder's 509-cell box around the character,
  as in the app, not from the capture viewport's chunks. An emitter outside the
  view can light cells inside it.
- Light reaches twice its radius (`LightingPass`), so the flash test asserts
  equality from 2 x radius outward, not from the radius.
- Spell-impact lights appear neither in captures nor in the app. The simulation
  removes an impacted projectile before publishing
  (`Simulation.swift:1786,1813,1831,570`), so `RenderFrameBuilder.swift:294` is
  never reached. Follow-up: `projectile-impact-light-publication`.

Catalog sweep over every captured frame:

- `.magic` emitter: none.
- `.explosion` emitter: explosion-flash, explosion-blast-shape,
  timer-payload-bomb, explosion-brush-craters, painted-blast-creature-reach,
  bomb-crater (all from the blast flash).
- Emberwing: creature-palette-lineup.

Quiet cave check: `lava-meets-water` matches the old fixture path exactly on
every frame (0/255 difference). Streamed check: `streamed-lava-band` matches the
builder path on every frame, but none of the seven streamed scenarios has a
frame where the old and new paths differ, so that test cannot tell them apart.
That `streamedLitCells` passes `run.residentChunks` on was checked by review
only. The one changed existing test is
`testRenderAppliesLightingOverScenarioAmbient`, which built its expected light
through the old path.

Render wall times, release build, seconds (1-minute load), before then after:

- streamed-fall-death (442 ticks, longest): 1.44 (5.8), 3.99 (35.5). That is
  2.8x. Re-timed at closer loads: 1.83 (25.8), 1.34 (22.0).
- streamed-lava-band: 0.38 (5.8), 0.71 (35.5). Re-timed: 0.39 (25.8),
  0.37 (22.0).

The growth in the first pair did not repeat in the re-timing, so it is read as
machine load. Both streamed videos are byte-identical before and after.

Visible change: `explosion-flash` frame 4 is slightly brighter on the floor and
crater below the blast ring; by eye it is subtle.
MP4: `/Users/nora/Noirpx-worktrees/scenario-capture-lighting/.goal/showcase/explosion-flash.mp4`.
Stills: `.goal/before/explosion-flash-frame4.png` and
`.goal/showcase/explosion-flash-frame4.png` (`--frames` has not merged, so a
scratch AVFoundation script extracted them).

Checks: `scripts/checks.sh <worktree> --quick` passed; focused capture and
fingerprint tests 35 passed; `--list-scenarios` output and
`Tests/ScenarioFingerprints` unchanged. Full checks run at delivery.

Unverified: how the MP4s compare with the app's Metal output on screen; the
timings above come from one pass's measurements on a loaded machine and were
not repeated independently.
