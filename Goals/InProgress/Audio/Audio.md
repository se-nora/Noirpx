---
id: audio
title: Audio engine and sound events
status: inprogress
priority: 25
complexity: 2
track: noita
depends: [audio-core, audio-host-engine, audio-assets, audio-material-contact-host, audio-material-contact, audio-liquid-impact-splash, audio-creature, audio-ambient, audio-spatial, audio-settings]
blocked-by: []
areas: [audio, host]
group: audio
---

## Why

The game has no sound at all. PLAN.md pillar 6 (Presentation) lists "audio
(not yet queued)" as missing. Material interactions (water splashing, fire
crackling, explosions), spell casts, creature sounds, and ambient biome beds
are core to Noita-like atmosphere and gameplay feedback — players need to hear
what the world is doing.

## Scope

Parent umbrella goal for audio. Sub-goals deliver:
- `audio-core`: AudioEvent enum + AudioPlayback protocol in SimulationCore (platform independent)
- `audio-host-engine`: AVAudioEngine playback implementation in AppleHost
- `audio-assets`: Sound asset bundle + loading (explosion, spell, hurt, ambient)
- `audio-material-contact-host`: Contact sounds resolve to loadable assets and survive event floods
- `audio-material-contact`: Simulation emits material reactions and burning fire as audio events
- `audio-liquid-impact-splash`: Splashes when material falls into liquid
- `audio-creature`: Hook creature hurt/death → audio events (waits for creature framework)
- `audio-ambient`: Biome ambient bed loop per level (waits for biome roster + host engine)
- `audio-spatial`: Listener-relative panning/distance attenuation (optional polish)
- `audio-settings`: Master/music/sfx volume, mute, persistence (waits for settings UI)

The simulation core defines the contract only; it never plays sound. The Apple
host implements playback. Rendering, UI, and simulation never mutate audio
state; audio consumes game state only.

## Acceptance

All sub-goals merged and passing their acceptance criteria. The game has:
- Explosion sounds on detonation
- Spell cast sounds per spell type
- Creature hurt/death sounds
- Material contact sounds (water splash, fire crackle, etc.)
- Per-biome ambient beds
- Volume controls (master, SFX, music) persisted across runs
- No audible artifacts at 60 Hz tick

## Non-Goals

- Cross-platform audio engine (Apple-only host is fine)
- True 3D spatial audio (2D panning + distance is sufficient)
- Procedural synthesis (sample-based is fine)
- Voice chat or multiplayer audio

## Result

The sub-goals listed in `depends` are merged and give the Cave Run its sound.
This closing delivery changes documentation and goal files only.

| Criterion | State | Where |
|---|---|---|
| Explosion sounds | Delivered in the Cave Run | `Simulation` emits at detonation; `AudioRouter` picks low, medium or high by power |
| Cast sounds per spell | Delivered in the Cave Run | `AudioEngine.spellCastKeys`, one key for each of the 12 non-modifier spell blueprints |
| Creature hurt and death | Delivered in the Cave Run | `Simulation.emitCreatureHurtAudio` and `emitCreatureDeathAudio`, per species, with the generic take for a species that has none |
| Material contacts | Delivered in the Cave Run, fire in part | `MaterialContact`; burning fire repeats the ignite sound, the recorded crackle loop is not bundled |
| Ambient beds per biome | Delivered in the Cave Run | `MusicDirector`, eight biomes |
| Persisted master, SFX and music volume | Delivered | `AudioRouter`, `SettingsStore`, the audio settings tab |
| No audible artifacts at 60 Hz | NOT VERIFIED | nobody listened for any criterion in this delivery |

Checks on this delivery:

- `goalq.py validate`: ok, 822 goals with the four new ones; the same four
  warnings on merged goal files before and after the edits, no error.
- `git diff --check`: no findings.
- `scripts/checks.sh --quick`, run once on the current tree, exited 1: the
  `probe-pipe-hold-output` case of the `hosted-test-watchdog` self-test did not
  start its stand-in command (machine load is the guess, not proven). Before
  that step, 4391 XCTest tests passed with 50 skipped and 65 Swift Testing tests
  passed, with 0 warnings. That self-test passed when run alone, as did each
  step the script had not reached. It does not build the apps.
- Three audio suites of `SimulationCoreTests` (`AudioPlaybackHookTests`,
  `AudioContactDetectionTests`, `PlayerAudioEventTests`): 77 passed, 0 skipped.
- Two volume persistence tests of `AppleHostTests` passed in a testable Release
  build: `GameModelSettingsDispatchTests/testSliderVolumesPersistToANewRouterAndModel`
  (master, SFX and music through a `UserDefaults` suite) and
  `AudioRouterTests/testPersistenceRoundTrip` (master, SFX and mute through
  in-memory storage). `SettingsStoreTests/testRoundTripPersistence` also ran and
  passed, but covers no volume. The other audio suites of `AppleHostTests` run in
  the delivery checks of `merge-goal.sh`, not before.
- Visual check, UNVERIFIED: the Release build's settings screen shows the Audio
  tab with the Master, SFX and Music sliders and the mute button. A drag moved
  Master from 100% to 59% and the mute button switched to muted. After a
  relaunch the headless host shows 100% again, because it keeps settings in
  memory only, so persistence rests on the two tests above and was not seen
  across a relaunch. Nothing was heard.

Not covered: the Streamed Run and the sandbox get no simulation sound effects,
because the worker installs the audio sink on a `CaveRun` only. The Streamed
Run also has no music, bed or stinger during play.
`docs/interfaces/host-and-input.md`, `docs/interfaces/world-streaming.md` and
`PLAN.md` say so.

Unverified:

- Audible artifacts. Known candidates are a stolen voice playing its new sound
  late, after the old one (`audio-voice-steal-interrupt`), the lag of the
  player's own sounds (`audio-listener-own-event-lag`), and zipper noise from
  the music duck and the intensity layer, which `PLAN.md` lists as not heard on
  a device.
- Playback on a physical iPhone.

Follow-up goals:

- `streamed-run-sound-effects`: sound effects in the Streamed Run.
- `audio-fire-crackle-loop`: a crackle loop while fire burns nearby.
- `streamed-run-music-and-beds`: owner question on Streamed Run music and beds.
- `audio-cave-run-listening-pass`: the owner listens to the Cave Run; it takes
  over the open "No audible artifacts" criterion.

No showcase scenario: this delivery is documentation only.
