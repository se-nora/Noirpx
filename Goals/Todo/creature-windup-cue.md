---
id: creature-windup-cue
title: Show a visible cue while a creature winds up
status: todo
priority: 38
complexity: 4
epic: creatures
depends: [creature-figures]
delivered-with: creature-figures
blocked-by: []
areas: [rendering, renderer]
runner: claude
refinement-costs: 3.56
refinement-costs-architect: 1.23
refinement-costs-manager: 2.33
---

## Why

A creature winding up is drawn like an attacking one, so a player cannot tell
that a shot or strike is coming. PLAN.md pillars 3 and 6.

## Scope

- One shared cue for every species with a wind-up, taken from published state
  (`Creature.state`, `windUpRemaining`): a wind-up progress value on
  `RenderCreature` drives one glow or tint that builds toward the strike. The
  look is a first choice.
- It shows from the first wind-up tick and is distinct from the white hit flash
  and the frozen ice tint.
- Progress uses the full length of the current wind-up. That is not always the
  species' `windUpTicks` (the Regent's attacks after `boss-as-creature` have
  their own lengths); derive it in one place.
- Every path that draws creatures shows it, Metal and CPU. `creature-figures`
  replaces the sprite drawing and draws the wind-up pose; build on that.
  `captures-draw-composed-frame` owns making the raster paths agree.

Non-goals: sound (`boss-audio-cues`), danger-area marks, longer wind-ups (that
changes gameplay), per-kind art, any simulation or digest change. Wind-ups of 3
or 4 ticks show for only 1 or 2 video frames; that is accepted here.

## Acceptance

- A headless render test loops over all species with `windUpTicks > 0` and
  shows that a winding-up creature's pixels differ from the same creature idle
  and attacking, at the same position and tick.
- The cue shows on the first and the last wind-up tick and is gone the tick
  after the attack completes or the wind-up is cancelled.
- A winding-up creature's picture differs from a hit-flashed and a frozen one.
- Metal and CPU agree within 2/255.
- Species that do not wind up draw unchanged. Digests and
  `Tests/ScenarioFingerprints` are unchanged.
- Showcase: update `hexmage-volley` (or add one) so the merge report renders
  it; frames opened show the cue, MP4 path in the QA evidence.
- `docs/interfaces/` describes the cue.

## Result

`RenderCreature.windUpProgress` runs over the length of the current wind-up and
drives one warm yellow outline and tint, for every species with a wind-up. It
starts on the first wind-up tick, ends with the attack or its cancellation, and
stays apart from the hit flash and the frozen tint. `CreatureFigureLayer` draws
it, so Metal, `FixturePixels` and the captures show the same cue.

- Tests: `CreatureWindUpCueTests`, `CreatureWindUpProgressTests`, and
  `CreatureFigureMetalTests` for Metal against CPU (within 2/255).
- Showcase: `hexmage-volley` (`.goal/showcase/hexmage-volley.mp4`); the cue also
  shows in `creature-species-gallery`.
- Seen in the app in the gallery and in a Cave Run.
- Unverified: the cue on screen in a streamed run, and any physical iPhone.
