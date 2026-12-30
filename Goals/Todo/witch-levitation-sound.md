---
id: witch-levitation-sound
title: Levitation has a sound that ends with the lift
status: todo
priority: 40
track: noita
depends: [witch-jump-and-landing-sounds]
blocked-by: []
areas: [audio, sim-rules, host]
runner: claude
complexity: 6
refinement-costs: 2.18
refinement-costs-architect: 0.69
refinement-costs-manager: 1.20
refinement-costs-po: 0.29
---

## Why

Levitation is a core move with limited energy (`FixtureCharacter.swift`) and it
is silent, so running dry is not heard (PLAN.md pillar 6, readable
presentation). The `player/levitation` loop takes are recorded and marked
"needs a hook" in `docs/sfx-plan.md`.

## Scope

In, in both the Cave Run and the Streamed Run:

- A loop that plays while levitation is lifting her and ends within about
  0.2 s of the lift stopping. Its end is how an empty store is heard.
- Bundle take 1 only.

Design (from the refinement architect):

- "Lifting" is the rule `WitchMotionInput.isLevitating` already uses (energy
  fell this tick). The simulation emits a "levitating" event on every lifted
  tick, from the movement-audio type of `witch-jump-and-landing-sounds`. The
  host starts the loop on the first, and after the last holds about 6 steps and
  fades about 6 steps (steps of 1/60 s).
- Ruled out: start and stop events. The worker stops ticking on pause, so a
  stop would never arrive.
- The engine has one loop, wired to fire (`AudioEngine.swift`,
  `AudioFireLoop.swift`). Make it one reusable loop with a hold and fade per
  loop (fire keeps 90 and 30). The loop uses no pool voice; a missing take is
  logged once and stays silent.
- A loop key with no one-shot of the same name must be allowed: today
  `SoundCatalog.swift` accepts only the fire key in loops, and
  `scripts/bundle-sfx-assets.sh` rejects such a key.
- The event goes on the player's own-event list of
  `audio-listener-own-event-lag`, and takes no voice from combat or hurt cues.

Wiring the new event needs: its arms in the exhaustive switches
(`AudioEngine.swift` position, velocity, tick and key; `AudioRouter.swift`
priority, ducking, music intensity); a loop row in the bundle script and a run
of it; a level group in `scripts/measure-sfx-levels.py` and
`SoundCatalogTests.swift` (whose new-event table and bundled-file count also
change); the "Plays on" column of `docs/sfx-plan.md` and the matching
`-Event` string in `scripts/generate-sfx.ps1`; "Sound effects" in
`docs/interfaces/host-and-input.md`. One take adds about 2.0 MiB of decoded
audio under the 48 MiB budget (estimate, not measured).

Out: a separate empty or low-energy warning, HUD changes, levitation tuning,
new takes.

## Acceptance

- 60 ticks of held levitation start the loop once, not once per tick.
- The loop is silent within 12 steps of the last lifted tick: on release, on
  empty energy with the button still held, and on landing.
- When no further events arrive (pause, death, sanctuary entry, return to
  title, run restart) it also ends within 12 steps. Engine restart or audio
  interruption closes both loops.
- A jump with the button released at once emits no levitating event. (A held
  button starts levitation a few ticks after takeoff.)
- A save loaded mid-levitation emits no event until she is lifted again.
- Fire and levitation loops can sound together. The assertions in
  `FireLoopTests` are unchanged.
- The same behaviour holds in the Cave Run and the Streamed Run.
- The key has takes and a level group, and `SoundCatalogTests` passes,
  including the 48 MiB decoded-memory budget. Running the bundle script a
  second time changes nothing.
- A test runs one scripted run twice, with and without a recording sink. The
  sink hears the new cue, and `stateDigest` and save bytes match.
- No file in `Tests/ScenarioFingerprints` changes.
- Showcase exempt (audio only). Audible quality is not claimed.

## Result

Not started.
