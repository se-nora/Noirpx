---
id: audio-assets-music-layers-assets-dependency-fix
title: Fix unknown dependency 'audio-assets' on audio-assets-music-layers-assets goal file
status: planning
priority: 1
track: infra
depends: []
areas: [tests-infra, goals-infra]
---

## Why

`goalq validate rc=1` and `goalq ready rc=1` report `unknown dependency 'audio-assets'` on `Goals/Merged/0.95.0.audio-assets-music-layers-assets.md`, `Goals/Planning/audio-assets-creature-vocals.md`, `Goals/Todo/Audio/Audio.md`, `Goals/Todo/audio-assets-material-pairs.md`, and `Goals/Todo/audio-assets-music-layers.md`. 9 occurrences in the tooling digest. The dependency 'audio-assets' does not exist as a goal id, blocking dispatching of audio-related goals.

Root cause: commit cf5ece5932 marked audio-assets-music-layers-manifest done in Goals/Merged/0.96.0 but the audio-assets goal file (referenced as a dependency) was never properly delivered or its id doesn't match. The dependent goal files declare `depends: - audio-assets` but no goal with id 'audio-assets' exists in Goals/ (the actual goal is at Goals/Merged/Audio/0.90.1.audio-assets.md in a subfolder, which goalq does not find).

## Scope

On a feature branch, either (a) create the missing `audio-assets` goal with the correct id at the top level of Goals/Merged/, or (b) correct the `depends` field on all dependent goal files to reference an existing goal id that goalq can find. Do not modify game source files.

## Acceptance

- `goalq validate` exits 0 on main (no unknown dependency errors)
- `goalq ready --limit 2` exits 0
- No game source files modified