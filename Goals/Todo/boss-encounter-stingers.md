---
id: boss-encounter-stingers
title: Play the boss appear and defeated stingers
status: todo
priority: 46
complexity: 3
track: noita
depends: [creature-boss-encounters, music-stinger-hooks]
blocked-by: []
areas: [app-host, audio, host]
runner: claude
---

## Why

PLAN.md pillar 6. The generated stingers `boss_appears` and `boss_defeated` in
`Assets/audio/music/sting/` are not bundled and never play.

## Scope

- Add both rows to the stinger table in `scripts/bundle-music-assets.sh` and
  bundle them.
- Add two moments to `AppleHost/MusicMomentDetector.swift`, driven by the boss
  state that `creature-boss-encounters` publishes in the bundle: first engaged,
  and defeated. Death still wins; at most one stinger per frame. Confirm which
  bundle value marks defeat, so that the player dying or leaving the arena
  never counts as one, and test a disengage without a defeat.
- Update the stinger key list and the "Stinger moments" table in
  `docs/interfaces/host-and-input.md`, and the run-moment count in `PLAN.md`.
- `Sources/SimulationCore` gets no audio code.

## Acceptance

- Detector tests: the engage edge gives exactly one `sting/boss_appears` and the
  defeat edge exactly one `sting/boss_defeated`. No boss moment plays on a silent
  load baseline, a sandbox frame or a streamed frame.
- A death on the same frame as a boss edge gives the death stinger.
- `AudioManifest.json` lists seven stingers, and the bundle script is
  idempotent.
- Existing stinger and music tests pass; only expected stinger counts change.
- Showcase exempt (audio only). Audible quality is not claimed.
