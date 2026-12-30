---
id: witch-jump-and-landing-sounds
title: The witch is heard when she jumps and when she lands
status: todo
priority: 32
track: noita
depends: [streamed-run-sound-effects, audio-listener-own-event-lag]
blocked-by: []
areas: [audio, sim-rules, host]
runner: claude
complexity: 4
refinement-costs: 2.18
refinement-costs-architect: 0.69
refinement-costs-manager: 1.20
refinement-costs-po: 0.29
---

## Why

The witch's movement is silent, so a takeoff or a heavy fall is not felt
(PLAN.md pillar 6, readable atmospheric presentation). `AudioEvent.swift` has
no movement case, while `player/jump`, `player/land_soft` and
`player/land_hard` are recorded and marked "needs a hook" in
`docs/sfx-plan.md`.

## Scope

In, in both the Cave Run and the Streamed Run:

- A jump cue on a takeoff from the ground.
- A soft landing cue after a real drop: a drop of up to 3 cells is silent
  (she walks up steps of that height), 4 cells or more is heard. In code that
  is `lastLandingFallDistance >= 2`, because the measured distance is about two
  cells short of the drop off a ledge.
- A hard landing cue instead of the soft one when
  `lastLandingFallDistance > PlayerVitals.safeFallCells`. A hard landing that
  hurts plays the existing hurt cue too; a fatal one plays the hard landing
  and the death cue, no hurt cue.
- Cues at the body centre. Hard is louder than soft: jump and soft landing
  share a level group, hard has its own.

Design (from the refinement architect):

- A small stateless movement-audio type in `SimulationCore`, owned by this
  goal and called by both runs from `stepWitchBody` (the Streamed Run calls it
  after its world commit). `witch-footstep-sounds` and
  `witch-levitation-sound` extend it.
- A takeoff is `after.verticalVelocity == 12`, which only a jump sets; name
  the constant. A jump blocked at once by a ceiling gives no cue (accepted).
  Ruled out: a stored "jumped" flag, which would enter equality and the
  Streamed Run save validator.
- Landing cues come from `landedThisTick` and `lastLandingFallDistance`.
- The new events go on the player's own-event list that
  `audio-listener-own-event-lag` creates, and rank below every combat and hurt
  cue in voice priority.

Wiring each new event needs: its arms in the exhaustive switches
(`AudioEngine.swift` position, velocity, tick and key; `AudioRouter.swift`
priority, ducking, music intensity); rows in `scripts/bundle-sfx-assets.sh`
and a run of it; level groups in `scripts/measure-sfx-levels.py` and
`SoundCatalogTests.swift` (whose new-event table and bundled-file count also
change); the "Plays on" column of `docs/sfx-plan.md` and the matching
`-Event` strings in `scripts/generate-sfx.ps1`; "Sound effects" in
`docs/interfaces/host-and-input.md`.

Out: footsteps (`witch-footstep-sounds`), levitation
(`witch-levitation-sound`), kick and dig sounds, any change to movement or
fall damage.

## Acceptance

- One jump from the ground gives exactly one jump cue. Walking off a ledge and
  starting to levitate give no jump cue.
- A full jump on level ground gives one jump cue and then one soft landing
  cue.
- Drops of 1, 2 and 3 cells, and walking over slopes and steps of that height,
  give no landing cue. A drop of 4 cells gives one soft landing cue.
- A fall past the safe distance gives one hard landing cue and no soft one.
- A fall braked by levitation into a safe touchdown gives no hard cue.
- The same cues are heard in the Cave Run and the Streamed Run.
- The new cues rank below combat and hurt cues in voice priority, so they
  never cut one off.
- Each key has takes and a level group, and `SoundCatalogTests` passes,
  including the 48 MiB decoded-memory budget. Running the bundle script a
  second time changes nothing.
- A test runs one scripted run twice, with and without a recording sink. The
  sink hears the new cues, and `stateDigest` and save bytes match.
- No file in `Tests/ScenarioFingerprints` changes.
- Showcase exempt (audio only). Audible quality is not claimed.

## Result

Not started.
