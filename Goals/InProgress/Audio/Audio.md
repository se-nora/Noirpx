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