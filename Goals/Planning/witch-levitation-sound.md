---
id: witch-levitation-sound
title: Levitation has a sound that stops the moment the lift stops
status: planning
priority: 40
track: noita
depends: []
blocked-by: []
areas: [audio, sim-engine, sim-rules, host]
runner: claude
---

## Why

Levitation is a core move with limited energy (`FixtureCharacter.swift`) and it
is silent, so running dry is not heard. The `player/levitation` loop takes are
recorded and marked "needs a hook" in `docs/sfx-plan.md`.

## Scope

In: the loop plays while levitation is lifting her and stops when it is not. Its
end is how an empty store is heard. Cave Run; also the Streamed Run if
`streamed-run-sound-effects` has merged when this starts.

Out: a separate empty or low-energy warning, HUD changes, levitation tuning, new
takes.

## Acceptance

First cut:

- Held levitation starts the loop once, not once per tick.
- The loop stops on release, on empty energy with the button still held, on
  landing, death, sanctuary entry, pause, return to title and run restart.
- A plain jump with no levitation starts no loop.
- After loading a save made in mid-levitation, the loop is playing only if she
  is still being lifted.
- The loop key is bundled with a gain; running the bundle script again changes
  nothing.
- Digests, save bytes and `Tests/ScenarioFingerprints` are the same with and
  without an audio sink.
- Showcase exempt (audio only). Audible quality is not claimed.
