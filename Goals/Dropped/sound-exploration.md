---
id: sound-exploration
title: Explore adding sound system and create sub-goals
status: dropped
priority: 80
track: noita
depends: []
blocked-by: []
areas: [host, hud, sim-rules, docs-interfaces]
---

## Why
Noita's audio (ambient cave sounds, material reactions, spell casting, creature noises, music) is a core part of its feel. Noirpx has no sound. This goal investigates what's needed (AVAudioEngine? AudioKit? custom?), creates a design, and breaks it into multiple implementation goals.

## Scope
Research audio frameworks suitable for macOS/iOS game (AVAudioEngine, AudioKit, FMOD, SoLoud). Design the sound architecture: event-driven playback from simulation (material reactions, spell casts, impacts, creature sounds), ambient loops per biome, music system. Create 5-10 sub-goals in GOALS.md (e.g., audio-engine-setup, ambient-cave-sounds, spell-cast-sounds, material-reaction-sounds, creature-sounds, music-system, ui-sounds, audio-settings). Do NOT implement — just research, design, and create goals.

## Acceptance
- Sound architecture document in docs/interfaces/audio.md. - GOALS.md has 5-10 new sound-related goals with proper fields. - No implementation work done in this goal.
