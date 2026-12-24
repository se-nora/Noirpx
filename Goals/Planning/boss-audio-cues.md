---
id: boss-audio-cues
title: Sound cues for the boss's attacks, hits and adds
status: planning
priority: 30
complexity: 4
track: noita
depends: [creature-boss-encounters]
blocked-by: []
areas: [audio, host]
runner: claude
---

## Why

The Facet Regent's windups, strikes, hit flashes, summons and death are silent.
A player who looks away from a telegraph gets no warning. PLAN.md pillar 6.

## Scope

Sound effects for each attack windup and strike, a boss hit, a summon and the
defeat, driven by published boss state. `Sources/SimulationCore` gets no
playback code. The appear and defeated music stingers belong to
`boss-encounter-stingers` and are out of scope here.

## Acceptance

- A host test: each boss edge plays its cue exactly once, and a load baseline,
  a sandbox frame and a streamed frame play none.
- Existing audio tests pass, and digests and fingerprints are unchanged.
- Showcase exempt (audio only). Audible quality is not claimed.

## Result

Not started.
