---
id: audio-engine-foundation
title: Audio engine foundation
status: inprogress
priority: 38
complexity: 3
track: noita
depends: [audio-event-velocity, audio-spatial-3d-doppler, audio-occlusion-stub, audio-deterministic-scheduler, audio-mixer-5bus-stealing, audio-sfx-pcm-encoding-fix, audio-assets-creature-vocals, audio-assets-music-layers, audio-listener-camera-smooth, audio-deterministic-ci, audio-material-contact-host, audio-material-contact, audio-liquid-impact-splash, audio-creature, audio-ambient]
blocked-by: []
areas: [audio, platform]
group: audio-engine
runner: claude
---

## Why

PLAN.md pillar 6 lists "audio engine (stub only)" as missing. The `audio-core` goal (0.73.0) added `AudioEvent` + `AudioPlayback` protocol in SimulationCore. The `audio-spatial` goal (0.93.0) added listener-relative panning/distance attenuation. A proper foundation engine adds: velocity on events for Doppler, deterministic scheduler (same events → same voice assignment/timing), material-pair sound bank lookup, listener smoothing with velocity, occlusion by material grid, 5-bus mixer with priority voice stealing and ducking, and the asset pipeline for material-pair impacts, creature vocals, and music layers. This unblocks simulation-side audio calls (impact, spell, creature) with a coherent, testable engine.

## Scope

Parent umbrella goal for the audio engine foundation. Sub-goals deliver:
- `audio-event-velocity`: Add `velocity: CellVelocity` to all positional `AudioEvent` cases (simulation contract)
- `audio-spatial-3d-doppler`: `SpatialAudio.mix3D(eventPos, eventVel, listenerPos, listenerVel)` → pan/gain/doppler; `AudioEngine` applies doppler via `AVAudioPlayerNode.rate`
- `audio-occlusion-stub`: `AudioEngine.occlusionGain(eventPos, listenerPos, world: ChunkGrid?)` → Float; raycast interface defined; stub returns 1.0
- `audio-deterministic-scheduler`: `AudioEngine(mode: .deterministic)` renders to fixed `AVAudioPCMBuffer`; bit-identical output for identical event sequence
- `audio-mixer-5bus-stealing`: 5 buses (master, SFX, ambient, music, voice); priority voice stealing (max 64 voices); SFX ducking music
- `audio-assets-material-pairs`: Material-pair impact .caf assets + manifest entries; fallback to generic
- `audio-sfx-pcm-encoding-fix`: Correctly encoded procedural SFX with a content test
- `audio-assets-creature-vocals`: Per-species creature vocal assets + manifest; creature audio events carry the species kind
- `audio-assets-music-layers`: Music stem .caf assets (min 2 layers); manifest; `AudioEngine` music player supports crossfade
- `audio-listener-camera-smooth`: `GameModel.cameraFollow(character)` → smoothed `listenerPosition` + `listenerVelocity` for `AudioEngine`
- `audio-deterministic-ci`: CI job running deterministic mode, hashing output buffer, failing on regression
- `audio-material-contact-host`: Contact sounds resolve to loadable assets and survive event floods
- `audio-material-contact`: Simulation emits material reactions and burning fire as audio events
- `audio-liquid-impact-splash`: Splashes when material falls into liquid
- `audio-creature`: Hook `creatures` hurt/death → audio events (existing goal)
- `audio-ambient`: Biome ambient bed loop per level (existing goal)

The simulation core defines the contract and deterministic scheduler; it never plays sound. The Apple host implements playback via AVAudioEngine. Audio consumes game state only; never mutates simulation.

Out of scope: specific sound asset creation (handled in asset goals), music composition, adaptive music system, HRTF/binaural, audio settings UI.

## Acceptance

All sub-goals merged and passing their acceptance criteria. The foundation provides:
- Deterministic event→voice scheduling (replay verification passes via `audio-deterministic-ci`)
- Material-pair sound bank lookup with generic fallback
- Listener position/velocity smoothing (no audible pops on camera lerp; Doppler works)
- 5-bus mixer with priority voice stealing and music ducking under SFX
- Occlusion raycast interface (stubbed, ready for implementation)
- Velocity field on `AudioEvent` consumed for Doppler
- Headless deterministic mode produces identical buffers for identical event sequences
- Asset pipeline loads material-pair impacts, creature vocals, music layers

## Non-Goals

- Cross-platform audio engine (Apple-only host is fine)
- True 3D spatial audio (2D panning + distance + Doppler is sufficient)
- Procedural synthesis (sample-based is fine)
- Voice chat or multiplayer audio

## Result

Umbrella closed: all 15 `depends` sub-goals are merged, and
`audio-assets-material-pairs` (0.115.0, in Scope) is merged too. Occlusion
already shipped live (`audio-occlusion-live-wiring`, 0.383.0), beyond the
"stubbed" wording under Acceptance. No engine code or audio asset changes. This delivery adds one showcase,
`audio-engine-foundation` (Cave Run, seed 10, 69 ticks), its tests and its
fingerprint `8569207eb524581a`.

The showcase test asserts, in order, the audio events the replay emits:
`ambientBed`, `materialContact` twice (sand into water), `playerHurt`,
`spellCast`, `creatureHurt`, `spellHit`, `explosion`, `creatureDeath`,
`goldPickup`. A silent replay, so it proves emission, not sound.

Test coverage per acceptance bullet (`AppleHostTests/`; the delivery's
`checks.sh --full` run is what executes them, not this pass):

| Bullet | Tests |
|---|---|
| Deterministic scheduling | `AudioDeterministicGoldenTests.testRenderMatchesGoldenSHA256` |
| Material-pair bank | `ContactSoundResolutionTests.testAllMaterialPairsResolveToAKeyWithTakes`, `SoundCatalogTests.testEveryEventResolvesToAKeyWithTakes` |
| Listener smoothing | `AudioEngineListenerSmoothingTests`, `GameModelListenerWiringTests` |
| 5-bus mixer, stealing, ducking | `AudioEngineMixerTests` |
| Occlusion | `AudioEngineOcclusionTests`, `AudioOcclusionLiveWiringTests` |
| Velocity consumed for Doppler | `AudioEngineDopplerTests` |
| Identical headless buffers | `AudioEngineDeterministicTests.testSameThousandEventSequenceIsByteIdenticalAcrossEngines` |
| Asset pipeline | `SoundCatalogTests.testRealBundleManifestParses`, `MusicAssetTests`, `AudioCreatureVocalTests` |

The showcase does not cover, against the brief's list (which also asked for
300 ticks):

- Ambience bed switch and music crossfade: host-driven, not visible in a sim
  replay. Covered by `AmbienceBedTests.testTwoRealBedsSwitch`,
  `GameModelMusicTests.testBedFollowsTheBiomeAndStopsOutsideARun` and
  `AudioEngineMusicLayersTests.testCrossfadeCurve`.
- Camera follow: a streamed run has no audio sink, so the showcase is a Cave
  Run, and a Cave Run scenario has a fixed `SandboxCamera`.

The new entry also appears in the app's sandbox list, where it has no sound
effects (the sandbox plays music only).

Seen on screen (Release, headless): the playing screen, the new sandbox list
entry and the scenario running in the app to Finished.

Not verified: the blast inside the running app (seen in the showcase video
only), any sound by ear, so the "no audible pops on camera lerp" criterion is
covered by smoothing tests only (listening check: Todo goal
`audio-cave-run-listening-pass`, blocked on a person listening),
physical-iPhone behavior, and audio in Streamed Run, which emits none (Todo goal
`streamed-run-sound-effects`). Before delivery only
`checks.sh --quick` and the hosted `GameModelSandboxTests` ran; the full-only
items (golden buffer hash and other hosted suites, iOS Simulator build, replay
gates, headless smoke) are left to the delivery gate.
