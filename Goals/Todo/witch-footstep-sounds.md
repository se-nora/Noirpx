---
id: witch-footstep-sounds
title: Footsteps sound according to the ground the witch walks on
status: todo
priority: 38
track: noita
depends: [witch-jump-and-landing-sounds]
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

Walking on rock, sand, ice or through liquid is silent. Four sets of six takes
(`player/footstep_rock`, `_sand`, `_liquid`, `_ice`) are recorded and marked
"needs a hook" in `docs/sfx-plan.md`. Footsteps let the player hear which
material is underfoot (PLAN.md pillar 6, readable atmospheric presentation).

## Scope

In, in both the Cave Run and the Streamed Run:

- One step cue every 16 cells walked on the ground (one constant), counted
  again from zero when she comes to rest.
- Walking down slopes and steps of up to 3 cells keeps the flat-ground
  cadence: brief airborne ticks neither reset nor suppress the count. No step
  plays on a tick that plays a jump or landing cue.
- The set comes from what is under her: liquid when the body's bottom row
  holds a liquid cell (she is wading), else the blocking cell nearest the body
  centre in the row below.
- Every material is classed by an exhaustive switch with no `default`:
  - rock: solid, sanctuaryWall, crystal, bone, sandstone, denseRock,
    volcanicRock, coal, wood, metal, glass, pitch (pitch is static and blocks
    like rock)
  - sand: sand, gunpowder, ash, topsoil, corpse, gold
  - ice: ice, permafrost
  - liquid: water, oil, lava, acid, blood, slime, magicLiquid
  - no step sound: empty, fire, steam
- Cues at the body centre. The four keys share one level group, quieter than
  the soft landing.

Design (from the refinement architect):

- Extend the movement-audio type of `witch-jump-and-landing-sounds`.
- The walked distance is presentation-only state: not saved, digested or
  compared. `WitchMotion.phase` does not advance on airborne ticks, so counting
  its wraps alone would thin the steps on a downhill walk.
- The new events go on the player's own-event list of
  `audio-listener-own-event-lag`, and rank below every combat and hurt cue in
  voice priority.

Wiring each new event needs: its arms in the exhaustive switches
(`AudioEngine.swift` position, velocity, tick and key; `AudioRouter.swift`
priority, ducking, music intensity); rows in `scripts/bundle-sfx-assets.sh`
and a run of it; the level group in `scripts/measure-sfx-levels.py` and
`SoundCatalogTests.swift` (whose new-event table and bundled-file count also
change); the "Plays on" column of `docs/sfx-plan.md` and the matching
`-Event` strings in `scripts/generate-sfx.ps1`; "Sound effects" in
`docs/interfaces/host-and-input.md`. The footstep takes add about 2.7 MiB of
decoded audio under the 48 MiB budget (estimate, not measured).

Out: jump and landing (`witch-jump-and-landing-sounds`), swimming, wall slide
(`character-wall-climb`), creature footsteps, new takes.

## Acceptance

- Walking 64 cells from rest on flat rock, sand and ice, and wading that far
  through water, gives 4 cues each, all of the matching set.
- Walking the same horizontal distance down a slope or steps of up to 3 cells
  gives the same number of cues as flat ground.
- Standing still, pushing against a wall, jumping, falling and levitating give
  no step cue.
- A test loops over every material and finds its set, or no sound for empty,
  fire and steam.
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
