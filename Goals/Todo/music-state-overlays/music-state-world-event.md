---
id: music-state-world-event
title: Play the world-event music while a world event is active
status: todo
priority: 31
complexity: 4
track: noita
depends: [music-state-low-health, world-dynamic-events-scheduler]
blocked-by: []
areas: [audio, host]
group: music-state-overlays
runner: claude
---

## Why

PLAN.md pillar 6. A world event (collapse, gas, debris) is a warning moment and
`state/world_event` (60 s loop, 120 bpm alarm pulses) is made for it, but nothing
plays it.

## Scope

Files: `AppleHost/MusicDirector.swift` (`MusicBundleInput` gains a world-event
flag, default false), the host line that builds it, `scripts/bundle-music-assets.sh`,
`AppleHost/Resources/Audio/`, `AppleHostTests`, `docs/interfaces/host-and-input.md`.

1. The flag is true while an event is active, the same signal the event HUD
   warning shows (`world-dynamic-events-scheduler`, `world-dynamic-events-hud`);
   the pass reads what the scheduler exposes to the host and uses it, adding no
   audio code to `Sources/SimulationCore`.
2. `state/world_event` plays while the flag is true and low health is not active;
   applies on playing biome runs only, per the parent's rules.
3. Serialized after `music-state-low-health` because both edit `MusicDirector`'s
   cue rule.

Non-goals: per-event-kind tracks, layering, new assets.

## Acceptance

- Director test: flag true gives `state/world_event`; flag false returns to the
  biome cue; flag true with low health active gives `state/low_health`.
- With the flag always false (no events in a run), every cue equals the
  `music-state-low-health` result.
- Bundle script idempotent and `AudioManifest.json` updated; existing music
  tests pass unmodified.

## Result
