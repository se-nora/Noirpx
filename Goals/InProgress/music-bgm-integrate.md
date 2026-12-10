---
id: music-bgm-integrate
title: Play the generated BGM in the game (biome stems, screen music, streamed loading)
status: inprogress
priority: 1
complexity: 7
track: noita
depends: []
blocked-by: []
areas: [audio, host, assets]
group: audio
runner: claude
---

## Why

`Assets/audio/music/` now holds 46 first-pass tracks generated with ACE-Step
(see `docs/music-bgm-plan.md` and `Assets/audio/music/manifest.json`): per biome
two exploration loops and one combat loop, plus title, loading, sanctuary,
sandbox, run-summary, boss, overlay-state loops and seven stingers. None of
them plays yet. The bundled biome stems
(`AppleHost/Resources/Audio/music-<biome>-{base,layer1}.caf`) are 10 s loops,
menus and the death summary are silent, and entering the sanctuary stops the
music (`.ambientStop`).

The new loops are long (90-180 s, 48 kHz stereo), which changes two things
the engine assumes today:

- `AudioAssetLoader.load(named:)` only looks for `.caf`
  (`bundle.url(forResource:withExtension: "caf")`) and decodes the whole file
  into an `AVAudioPCMBuffer`; `AudioEngine.preloadAssets()` loads every
  `music-*` asset at start. A 120 s stereo float buffer is ~46 MB; all 16
  biome stems would be ~740 MB resident, far too much for iOS.
- Bundled as 16-bit LPCM they would add ~11.5 MB per minute to the app. The
  source files in `Assets/audio/music/` are already AAC `.m4a`.

Decision: the game ships music as **AAC in `.m4a`**. AVFoundation decodes it
natively (in hardware on iPhone) and `AVAudioFile` streams it from disk, so no
decoder library is added. The committed `.m4a` files are used as they
are, no re-encode. Ogg playback and AC-3 were considered
and rejected: Ogg needs a third-party decoder, AC-3 is a surround passthrough
format with uneven iOS support.

## Scope

**Before you start: Git LFS.** The `.m4a` files under `Assets/audio/music/` are stored
in Git LFS. Without it a checkout holds ~130-byte pointer files and nothing
decodes. Once per machine: `brew install git-lfs`, then `git lfs install`. In
this goal's worktree: `git lfs pull`. Check: every line of
`git lfs ls-files -I 'Assets/audio/music/**'` shows `*` (file present), not `-` (pointer
only), and `head -c 40` of any of the files does not print
`version https://git-lfs`. If the files stay pointers (no network, no LFS),
block the goal instead of working around it. `scripts/bundle-music-assets.sh` must refuse an LFS
pointer file with a clear message rather than bundle it.

1. **Asset copy** (`scripts/bundle-music-assets.sh`, new): copy
   `Assets/audio/music/**/*.m4a` into `AppleHost/Resources/Audio/` under the
   engine's keys: `biome/<slug>/explore_a` -> `music-<slug>-base.m4a`,
   `biome/<slug>/combat` -> `music-<slug>-layer1.m4a`,
   `biome/<slug>/explore_b` -> `music-<slug>-base-b.m4a`,
   `title/main_theme` -> `music-title-a.m4a`, and so on (one table in the
   script), and write the loop regions from `manifest.json` into
   `AudioManifest.json`. Remove the old `music-*.caf` stems and record
   bundle-size growth.
2. **Music memory and format**: music no longer goes through the preloaded
   PCM buffer path. Resolve music assets as `.m4a` (SFX stay `.caf`; the
   extension is a property of the asset kind, not a guess) and play them
   from file (`AVAudioFile` + `scheduleSegment` looping over the manifest's
   loop region, never the padded file edges, or a
   small decoded window), so only the current biome's (and,
   during a crossfade, the next biome's) stems are open. Base and layer1 stay
   sample-synchronised: both combat and explore_a share one loop length by
   construction (combat is a cover of explore_a). SFX keep the existing
   preloaded buffers.
3. **Replace the 10 s biome stems** with the new base/layer1 pair for all
   eight biomes. `AudioManifest.json` keys stay; existing crossfade and
   layer behaviour (and `audio-music-layer-intensity`, if merged) is
   unchanged.
4. **Exploration variants**: each biome entry picks `base` or `base-b`
   deterministically from the run seed and level. `base-b` has no matching
   layer1 (explore_b is not tempo-locked to combat), so while it plays the
   layer stays silent; document this in `docs/interfaces/host-and-input.md`.
5. **Screen music** (host only, no `Sources/SimulationCore` change): a
   host-side music state picks a looping track for the title screen
   (`title/main_theme` or `title/nocturne`, alternating per launch), the run
   loading screen (`loading/descent_hum`), the sandbox (`sandbox/workshop_a`
   / `_b`), the death summary (`run_summary/elegy` / `aftermath`) and the
   sanctuary (`sanctuary/hearth`; `ambientStop` crossfades to it instead of
   silence). Transitions use the existing 2 s equal-power crossfade.

**Later (own goals, not this one):** stingers (needs level-exit, perk,
new-best and death hooks), `state/low_health` and `state/world_event`
overlays (health thresholds, `world-dynamic-events`), boss phase music
(`creature-boss-encounters`), and sanctuary `merchant`/`threshold` once the
walkable sanctuary has stations (`sanctuary-gameplay-space`). If layering
`combat` over `explore_a` clashes in practice, switching
`audio-music-layer-intensity` to a crossfade is its own change too. Their tracks
stay in `Assets/audio/music/` until then.

## Acceptance

- All eight biomes play their new base stem, loop without a click, and
  crossfade on biome change; layer1 behaviour is unchanged.
- Variant pick: the same seed and level give the same variant; tests cover
  both variants and the silent layer during `base-b`.
- Memory: with music playing, no more than four music files are open at a
  time, and no music asset is decoded fully into memory (test on the loader
  or engine; report resident memory before and after on macOS).
- Screen music: title, loading, sandbox, death summary and sanctuary each
  start their track and crossfade between screens (engine tests in
  `.skipped` mode, like `AudioEngineMusicLayersTests`).
- Bundle growth from music is reported. The tracks in scope are ~70 min, so
  the committed 192 kbps AAC adds ~100 MB; if that is too much for iOS,
  re-export at 128 kbps (~68 MB) and record the choice in PLAN.md.
- Existing audio tests pass, and `scripts/checks.sh <worktree> --full`
  passes. macOS app launch: music audible on title, in two biomes, the
  sanctuary and the death summary; report as unverified if no output device.
- No showcase scenario: audio only, scenario MP4s carry no sound. Say so in
  `## Result`.

## Result

The game plays the generated music: biome stems with the `base-b` variant,
title, loading, sandbox, run-summary and sanctuary tracks, with the 2 s
equal-power crossfade. Music ships as the committed 192 kbps AAC `.m4a`
unchanged, streamed from disk over the manifest loop regions with at most four
files open. SFX keep their preloaded `.caf` buffers. `Sources/SimulationCore`
and the scenario fingerprints are unchanged.

Bundle size: 32 tracks add 103,085,777 B and the 16 removed `.caf` loops take
away 30,785,536 B (net +72,300,241 B). The Release macOS app grows from
38,196 KB to 108,876 KB.

Memory: the audio engine's own `phys_footprint` is about 22 MB against about
81 MB before this change. Measured inside the Debug XCTest host (readings
before and after a real-output engine plays and crossfades music, two runs per
tree), not in a launched app. No iOS figure.

Assumption: `run_summary/aftermath` (summary-a) and `sandbox/workshop_a`
(sandbox-a) play first; the order is one line each in the table of
`scripts/bundle-music-assets.sh`.

Saving in a sanctuary is refused (`SaveError.sanctuaryActive`), so there is no
sanctuary save to load; sanctuary entry and exit crossfades are tested instead,
through a test seam.

Removed from `AudioEngineTests`, with the behaviour that still exists covered
in `AudioEngineMusicLayersTests` (the first cue at full gain and the biome slug
fallback are gone on purpose): testDualLayerAmbientBed(+RealMode),
testDualLayerBiomeSwitch(+RealMode), testMusicVolumeScalesBothLayers,
testMusicVolumeChangeScalesRealModePlayers, testBiomeSlugFallback,
testOnlyOneAmbientBiomeAtATime, testSameBiomeReentryGuard,
testSameBiomeReentryDuringCrossfade, testAmbientStopStopsCurrentAmbientRealMode,
testAmbientStopThenAmbientBedRestarts, testMixedDrainBatchAmbientBedThenStop,
testMixedDrainBatchAmbientStopThenBed, testRapidTransitionsABC,
testMissingLayer1BufferCrossfade, testCrossfadeEqualPower,
testCrossfadeCompletion, testCrossfadeRealModeVolumes,
testCrossfadeSurvivesInterruption.

Known gaps: rapid screen changes can make the four-file cap drop the quietest
track while it is still audible; loading a save shows no loading screen, so the
previous track plays until the loaded run's first frame; an iOS interruption
that ends without `shouldResume` stays silent, as before; music is mixed down
to mono.

Not in this goal: stingers, the `low_health` and `world_event` overlays, boss
music, and the sanctuary merchant and threshold tracks.

No showcase scenario: the change is audio only and scenario MP4s carry no
sound.

Unverified: how it sounds (loop seams, crossfades, combat layered over
explore_a), because launching the app was denied and headless runs have audio
disabled; memory of a launched app; physical iPhone; a capture of the loading
screen. `scripts/checks.sh --full` runs as part of the delivery merge.
