---
id: witch-jump-and-landing-sounds
title: The witch is heard when she jumps and when she lands
status: planning
priority: 32
track: noita
depends: []
blocked-by: []
areas: [audio, sim-engine, sim-rules, host]
runner: claude
---

## Why

Movement is silent. `AudioEvent.swift` has no movement case, while
`player/jump`, `player/land_soft` and `player/land_hard` are recorded and marked
"needs a hook" in `docs/sfx-plan.md`. `FixtureCharacter` already knows the
takeoff (`jumpBuffer` in its step), `landedThisTick` and
`lastLandingFallDistance`.

## Scope

In: a cue on a jump from the ground, a soft landing cue after a real drop, a
hard landing cue after a fall past the safe distance
(`PlayerVitals.safeFallCells`). A hard landing that hurts plays both the landing
and the existing hurt cue. Cave Run; also the Streamed Run if
`streamed-run-sound-effects` has merged when this starts.

Out: footsteps (`witch-footstep-sounds`), levitation
(`witch-levitation-sound`), kick and dig sounds, listener panning
(`audio-listener-own-event-lag`, which should count these as the player's own
events), any change to movement or fall damage.

## Acceptance

First cut:

- One jump from the ground gives exactly one jump cue; walking off a ledge and
  starting to levitate give none.
- Walking over one or two cell bumps and slopes gives no landing cue.
- A safe drop gives one soft landing cue; a fall past the safe distance gives
  one hard landing cue and no soft one.
- A fall braked by levitation into a safe touchdown gives no hard cue.
- Each cue resolves to a bundled key at the witch's position, with a gain.
- Digests, save bytes and `Tests/ScenarioFingerprints` are the same with and
  without an audio sink. Running the bundle script again changes nothing.
- Showcase exempt (audio only). Audible quality is not claimed.
