---
id: audio-liquid-impact-splash
title: Splash sounds when material falls into liquid
status: inprogress
priority: 27
complexity: 3
track: noita
depends: [audio-material-contact]
blocked-by: []
areas: [audio, sim-engine, sim-rules]
group: audio
---

## Why

PLAN.md pillar 6 (presentation and feel): pouring water or dropping sand into a
pool should be audible. `audio-material-contact` covers reactions only; a splash
is movement, detected elsewhere.

## Scope

- Feed the existing contact aggregation from the vertical-move path of
  `Simulation.advance()` when a falling cell at or above a velocity threshold
  enters, or lands on, a liquid; the pair is (falling material, liquid).
- Splashes share the 16-event cap and rank below one-off reactions.
- Update the contract in `docs/interfaces/materials-reactions.md`.

Out of scope: character, creature, rigid-body or debris splashes, new sound
assets, host changes.

## Acceptance

- Water or sand dropped from height into a pool emits a contact event at the
  surface bucket; in the host it resolves to `water-splash` for a water pair.
- A resting pool emits no events over 600 ticks, and liquid levelling or
  flowing sideways without falling emits none.
- A continuous pour emits within the per-tick cap and does not displace a
  reaction event near the character.
- Same seed and commands give the same event sequence; per-tick digests are
  identical with and without a sink; golden digests unchanged.
- Release `SimBenchmark` with the audio sink: p95 at most 8 ms and at most
  0.2 ms above the run without it, on every scene.
- `scripts/checks.sh <worktree> --full` passes; the macOS app launches.

## Result
