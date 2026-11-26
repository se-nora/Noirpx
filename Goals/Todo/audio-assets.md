---
id: audio-assets
title: Sound asset bundle + loading
status: todo
priority: 24
track: noita
depends: [audio-host-engine]
blocked-by: []
areas: [audio, host]
# Previously incorrectly marked as merged (version 0.90.1).
# Worktree and branch exist but were never actually merged to main.
# The branch has a "fake merge commit" (5456f5f "audio-assets: merge agent/audio-assets into main")
# but no real merge commit on main. The goal was incorrectly marked done.
# Worktree: /Users/nora/Noirpx-worktrees/audio-assets
# Branch: agent/audio-assets
# Last commit: 5456f5f (ahead of main by N commits)
# Working tree: clean
# Action needed: Rebase branch onto current main, verify work, then run merge-goal.sh
# Note: 12 original .caf assets (3.68 MB) + AudioManifest.json already delivered in worktree
---

## Why

Playback engine exists but has no sounds. Need asset files (explosion, spell
cast, creature hurt/death, material contact, ambient beds) loaded into the
app bundle and available to `AudioEngine`.

## Scope

- Add original sound assets to `AppleHost/Resources/Audio/` (no copied game audio; original recordings):
  - `explosion.caf` — one-shots for small/medium/large explosions
  - `spell.caf` — per-spell-type cast sounds
  - `creature-hurt.caf`, `creature-death.caf`
  - `water-splash.caf`, `fire-crackle.caf`, `material-contact.caf`
  - `ambient-surface.caf`, `ambient-mine.caf`, ... (one per biome, loopable)
- `AudioAssetLoader.swift` — loads `.caf` files from bundle into `AVAudioPCMBuffer`
- `AudioEngine` uses loaded buffers for `play(_:)` instead of synthetic tones
- Asset metadata in `AudioManifest.json` mapping `AudioEvent` → asset path

## Acceptance

- Assets are in `AppleHost/Resources/Audio/` and included in the app bundle target
- `AudioAssetLoader.load(named:)` returns a valid `AVAudioPCMBuffer` for each asset
- `AudioEngine.play(.explosion(...))` plays the explosion buffer
- `AudioEngine.play(.spellCast(spellId: "fireball", ...))` selects spell-specific buffer by ID
- `AudioEngine.play(.ambientBed(biome: "surface", ...))` loops the surface ambient bed
- No missing-asset crash: unknown event → silent no-op with logged warning
- Asset total size bounded (target < 5 MB compressed)

## Non-Goals

- Procedural synthesis
- Streaming large ambient beds (load fully into memory is fine for now)
- Dynamic music transitions

## Result

Previously marked as merged but never actually merged to main. Worktree and branch exist at /Users/nora/Noirpx-worktrees/audio-assets with branch agent/audio-assets. Needs rebase and proper merge via merge-goal.sh.

Delivered 12 original .caf assets (3.68 MB < 5 MB) + AudioManifest.json; AudioAssetLoader loads buffers from bundle root with caching; AudioEngine plays loader-provided buffers with spell/biome fallbacks, ambient beds loop, missing asset silent no-op + warning; all tests pass (AudioAssetLoaderTests 8, AudioEngineTests 7, AudioRouterTests 6); scripts/checks.sh --full green; macOS app builds and launches locally.